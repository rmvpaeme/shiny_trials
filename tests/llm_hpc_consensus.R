#!/usr/bin/env Rscript
# Consensus over repeated HPC answers (helper_scripts/llm_norm/consensus.R) and
# the sponsor fold key / re-join (registry.R). Offline, no fixtures, no state.
#
#   Rscript tests/llm_hpc_consensus.R

suppressPackageStartupMessages({ library(dplyr); library(tibble) })
root <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."))
project_root <- root
source(file.path(root, "helper_scripts", "llm_norm", "client.R"))
source(file.path(root, "helper_scripts", "llm_norm", "registry.R"))
source(file.path(root, "helper_scripts", "llm_norm", "hpc.R"))
source(file.path(root, "helper_scripts", "llm_norm", "consensus.R"))

fails <- 0L
check <- function(label, ok) {
  if (isTRUE(ok)) cat("  ok    ", label, "\n") else { cat("  FAIL  ", label, "\n"); fails <<- fails + 1L }
}

# ── choice ────────────────────────────────────────────────────────────────────
cat("consensus_choice\n")
item <- tibble(cands = list(tibble(entity_id = paste0("e", 1:4))))
ch <- function(i, c = 0.9, r = "x") list(chosen_index = i, confidence = c, reason = r)

o <- consensus_choice(list(ch(2), ch(2), ch(2), ch(2), ch(2)), item)
check("5/5 -> chosen, confidence = mean x 1", o$value$chosen_index == 2 && abs(o$value$confidence - 0.9) < 1e-9)
o <- consensus_choice(list(ch(2), ch(2), ch(2), ch(3), ch(0)), item)
check("3/5 -> chosen at <= 0.6 confidence (review queue)", o$value$chosen_index == 2 && o$value$confidence <= 0.6)
check("3/5 reason carries the vote", grepl("^\\[3/5\\]", o$value$reason))
o <- consensus_choice(list(ch(2), ch(2), ch(3), ch(3), ch(1)), item)
check("2/2/1 tie -> abstain (0)", o$value$chosen_index == 0 && o$agreement == 0)
o <- consensus_choice(list(ch(2), ch(2), ch(2), NULL, NULL), item)
check("failed runs are no-votes but 3 of 5 still wins", o$value$chosen_index == 2 && o$agreement == 3)
o <- consensus_choice(list(ch(2), ch(2), NULL, NULL, NULL), item)
check("2 valid of 5 -> abstain, not a 2/2 win", o$value$chosen_index == 0)
o <- consensus_choice(list(ch(9), ch(9), ch(9), ch(1), ch(1)), item)
check("out-of-range votes are discarded", o$value$chosen_index == 0)
o <- consensus_choice(list(ch(-1), ch(-1), ch(-1), ch(0), ch(2)), item, lo = -1L)
check("-1 (not a substance) can win where allowed", o$value$chosen_index == -1)
o <- consensus_choice(list(ch(-1), ch(-1), ch(-1), ch(0), ch(2)), item)
check("-1 is not a vote where lo = 0", o$value$chosen_index == 0)
o <- consensus_choice(list(NULL, NULL, NULL, NULL, NULL), item)
check("all runs failed -> ok = FALSE", isFALSE(o$ok))

# ── clusters ──────────────────────────────────────────────────────────────────
cat("consensus_clusters\n")
cl <- function(...) list(clusters = list(...))
c1 <- function(canon, idx, type = "industry", conf = 0.9) {
  list(canonical = canon, member_indices = as.list(idx), entity_type = type,
       legal_entity = NA, parent = NA, confidence = conf, reason = "r")
}
runs <- list(
  cl(c1("Novartis", 1:3), c1("Sandoz", 4)),
  cl(c1("Novartis AG", 1:3), c1("Sandoz", 4)),            # legal suffix: same vote
  cl(c1("novartis", 1:2), c1("Novartis Pharma", 3), c1("Sandoz", 4)),
  cl(c1("Novartis", 1:3), c1("Sandoz", 4)),
  cl(c1("Novartis", 1:4))                                  # wrong partition, still votes
)
o <- consensus_clusters(runs, NULL, n_members = 4, attrs = c("legal_entity", "parent"),
                        fold = sponsor_fold_key)
cls <- o$value$clusters
nov <- Filter(function(x) x$canonical == "Novartis", cls)
check("spelling variants of one name are one vote; exact spelling = most frequent",
      length(nov) >= 1 && all(1:2 %in% unlist(lapply(nov, `[[`, "member_indices"))))
san <- Filter(function(x) x$canonical == "Sandoz", cls)
check("member 4: Sandoz 4/5 wins over Novartis 1/5",
      length(san) == 1 && identical(unlist(san[[1]]$member_indices), 4L))
check("every member is in exactly one cluster",
      setequal(unlist(lapply(cls, `[[`, "member_indices")), 1:4) &&
        !anyDuplicated(unlist(lapply(cls, `[[`, "member_indices"))))
m3 <- Filter(function(x) 3L %in% unlist(x$member_indices), cls)[[1]]
check("member 3 (4/5 Novartis incl. suffix variant) joins Novartis", m3$canonical == "Novartis")

runs <- list(cl(c1("A drug", 1:2)), cl(c1("B drug", 1:2)), cl(c1("C drug", 1:2)),
             cl(c1("A drug", 1:2)), cl(c1("B drug", 1:2)))
o <- consensus_clusters(runs, NULL, n_members = 2, attrs = character(), fold = fold_name)
check("no majority -> plurality name kept, low confidence (review)",
      length(o$value$clusters) == 1 && o$value$clusters[[1]]$confidence <= 0.4)

runs <- list(cl(c1("BNT162b1", 1)), cl(c1("BNT162b2", 1)), cl(c1("BNT162b2", 1)),
             cl(c1("BNT-162b2", 1)), cl(c1("BNT162b1", 1)))
o <- consensus_clusters(runs, NULL, n_members = 1, attrs = character(), fold = fold_name)
check("digits never merge: BNT162b2 3/5 (incl. 'BNT-162b2') beats BNT162b1 2/5",
      o$value$clusters[[1]]$canonical == "BNT162b2" && o$agreement == 3)

runs <- list(cl(c1("Universitatsklinikum Koln", 1)), cl(c1("Universitätsklinikum Köln", 1)),
             cl(c1("Universitaetsklinikum Koln", 1)), cl(c1("Uniklinik Koln", 1)),
             cl(c1("Universitätsklinikum Köln", 1)))
o <- consensus_clusters(runs, NULL, n_members = 1, attrs = character(), fold = sponsor_fold_key)
check("accents + a one-letter variant ('ae') count as one name (4/5)",
      o$agreement == 4 && o$value$clusters[[1]]$canonical == "Universitätsklinikum Köln")

runs <- list(cl(c1("Cisplatin", 1)), cl(c1("Carboplatin", 1)), cl(c1("Cisplatin", 1)),
             cl(c1("Carboplatin", 1)), cl(c1("Carboplatin", 1)))
o <- consensus_clusters(runs, NULL, n_members = 1, attrs = character(), fold = fold_name)
check("look-alike INNs are NOT merged by the near-match step", o$agreement == 3 &&
        o$value$clusters[[1]]$canonical == "Carboplatin")

bad <- list(cl(c1("X", c(1, 1))), NULL, NULL, NULL, NULL)
o <- consensus_clusters(bad, NULL, n_members = 2, attrs = character())
check("a run that does not partition the block is discarded", isFALSE(o$ok))

# ── merge ─────────────────────────────────────────────────────────────────────
cat("consensus_merge\n")
mg <- function(v, c = 0.9) list(merge_into = as.list(v), confidence = as.list(rep(c, length(v))), reason = "r")
o <- consensus_merge(list(mg(c(1, 1, 3)), mg(c(1, 1, 3)), mg(c(2, 2, 3)), mg(c(1, 1, 3)), mg(c(1, 2, 3))), NULL, 3)
check("pair (1,2) in 4/5 runs merges; survivor = most pointed at",
      identical(unlist(o$value$merge_into), c(1L, 1L, 3L)))
check("loser confidence = mean x 4/5", abs(o$value$confidence[[2]] - 0.9 * 4 / 5) < 1e-9)
o <- consensus_merge(list(mg(c(1, 1, 3)), mg(c(1, 1, 3)), mg(c(1, 2, 3)), mg(c(1, 2, 3)), mg(c(1, 2, 3))), NULL, 3)
check("pair in 2/5 runs is not merged", identical(unlist(o$value$merge_into), 1:3))
# 1-2 in 3 runs, 2-3 in 3 runs, 1-3 together only in 1 run.
o <- consensus_merge(list(mg(c(1, 1, 3)), mg(c(1, 1, 3)), mg(c(1, 2, 2)), mg(c(1, 2, 2)),
                          mg(c(1, 1, 1))), NULL, 3)
mi <- unlist(o$value$merge_into)
check("no transitive merge: every loser has >= 3 direct votes with its survivor",
      sum(mi != 1:3) <= 1)
o <- consensus_merge(list(mg(c(1, 1)), mg(c(1, 1, 1)), NULL, NULL, NULL), NULL, 2)
check("wrong-length answers are discarded", identical(unlist(o$value$merge_into), 1:2))

# ── text ──────────────────────────────────────────────────────────────────────
cat("consensus_text\n")
tx <- function(s) list(english_name = s, confidence = 0.8)
bag <- function(x) vapply(strsplit(tolower(x), " +"), function(w) paste(sort(w), collapse = ""), "")
o <- consensus_text(list(tx("Ghent University Hospital"), tx("University Hospital Ghent"),
                         tx("Ghent University Hospital"), tx("UZ Gent"), tx("UZ Gent")),
                    NULL, "english_name", fallback = "Universitair Ziekenhuis Gent", fold = bag)
check("word order is one vote (3/5)", o$value$english_name == "Ghent University Hospital")
o <- consensus_text(list(tx("A"), tx("B"), tx("C"), tx("A"), tx("B")), NULL, "english_name",
                    fallback = "Orig")
check("no majority -> echo the input at confidence 0",
      o$value$english_name == "Orig" && o$value$confidence == 0)

# ── sponsor fold key + re-join ────────────────────────────────────────────────
cat("sponsor_fold_key / sponsor_rejoin_canonicals\n")
check("legal suffixes fold away",
      length(unique(sponsor_fold_key(c("Novartis", "Novartis AG", "NOVARTIS A.G.", "Novartis, Inc.")))) == 1)
check("S.p.A. / GmbH / B.V. fold away",
      identical(sponsor_fold_key(c("Chiesi Farmaceutici S.p.A.", "Bayer GmbH", "Galapagos B.V.")),
                c("chiesifarmaceutici", "bayer", "galapagos")))
check("Merck KGaA and Merck & Co. stay apart",
      sponsor_fold_key("Merck KGaA") != sponsor_fold_key("Merck & Co., Inc."))
check("a name made only of a legal token is not emptied", nzchar(sponsor_fold_key("AG")))

reg <- registry_empty()
reg <- registry_add(reg, canonical = c("Novartis", "Merck KGaA", "Hospital X", "Hospital X Ltd"),
                    decided_by = "model")$registry
cls <- tibble(canonical = c("Novartis AG", "Merck KGaA", "Hospital X Inc", "NewCo GmbH", "NewCo", "NewCo"),
              raw_sponsor = paste0("r", 1:6))
out <- suppressMessages(sponsor_rejoin_canonicals(cls, reg))
check("'Novartis AG' joins the live 'Novartis'", out$canonical[[1]] == "Novartis")
check("an exact live canonical is untouched", out$canonical[[2]] == "Merck KGaA")
check("a fold matching TWO live entities is left alone", out$canonical[[3]] == "Hospital X Inc")
check("new variants in one batch unify on the most used spelling", all(out$canonical[4:6] == "NewCo"))
out2 <- suppressMessages(sponsor_rejoin_canonicals(out, reg))
check("re-join is idempotent", identical(out, out2))

cat("\n")
if (fails) { cat(fails, "check(s) failed\n"); quit(status = 1L) }
cat("all consensus checks passed\n")
