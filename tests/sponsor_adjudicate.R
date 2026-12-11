# Adjudication of disputed mint names (B2_adjudicate.R, adjudicate_apply.R).
#
#   Rscript tests/sponsor_adjudicate.R
#
# Covers finding the disputed strings from the mint's run votes
# (sponsor_disputed), reading decisions (sponsor_adjudicate_read) and applying
# them to the mint rows before the registry is built (sponsor_adjudicate_apply),
# plus the vote the import uses (consensus_choice with 0 = keep the mint).
# Temp files only.

suppressPackageStartupMessages({
  library(dplyr); library(readr); library(tibble)
})

failures <- character()
check <- function(cond, msg) {
  if (isTRUE(cond)) cat(sprintf("  ok     %s\n", msg))
  else { cat(sprintf("  FAIL   %s\n", msg)); failures <<- c(failures, msg) }
}

source("helper_scripts/llm_norm/registry.R")
source("helper_scripts/llm_norm/hpc.R")
source("helper_scripts/llm_norm/consensus.R")
source("helper_scripts/sponsor_norm_pipeline/adjudicate_apply.R")

# One block (request k1), four strings, prompt v3; plus an older v2 row.
clusters <- tibble(
  cache_key = c("k1", "k1", "k1", "k1", "k0"),
  block_id = "b1",
  cluster_no = c(1, 2, 2, 3, 1),
  canonical = c("Novartis", "Radboudumc", "Radboudumc", "Amsterdam UMC", "Radboudumc"),
  entity_type = c("industry", "hospital", "hospital", "hospital", "hospital"),
  legal_entity = NA_character_, parent = NA_character_,
  raw_sponsor = c("Novartis Pharma AG", "Radboud UMC", "Stichting Radboud", "AMC", "Radboud UMC"),
  confidence = c(1, 0.4, 0.4, 0.4, 0.9), reason = "x",
  model_id = "q", prompt_version = c(rep("sponsor-mint-v3", 4), "sponsor-mint-v2")
)
v <- function(key, raw, names) tibble(cache_key = key, block_id = "b1", raw_sponsor = raw,
                                      run = seq_along(names), name = names, confidence = 0.9,
                                      model_id = "q", prompt_version = "sponsor-mint-v3")
votes <- bind_rows(
  # spelling and legal-suffix variants are one vote: 5/5
  v("k1", "Novartis Pharma AG", c("Novartis", "NOVARTIS", "Novartis AG", "Novartis", "Novartis")),
  # 2-2-1 tie
  v("k1", "Radboud UMC", c("Radboudumc", "Radboud Universitair Medisch Centrum", "Radboudumc",
                            "Radboud Universitair Medisch Centrum", "Radboud University Medical Center")),
  v("k1", "Stichting Radboud", c("Radboudumc", "Radboud Universitair Medisch Centrum", "Radboudumc",
                                  "Radboud Universitair Medisch Centrum", "Radboud University Medical Center")),
  # 2 votes, no tie, two runs gave nothing
  v("k1", "AMC", c("Amsterdam UMC", "Academisch Medisch Centrum", "Amsterdam UMC", NA, NA)),
  # votes from an older request for the same string: ignored
  v("kOLD", "Novartis Pharma AG", c("A", "B", "C", "D", "E"))
)

cat("sponsor_disputed\n")
d <- sponsor_disputed(clusters, votes)
check(nrow(d) == 3L && setequal(d$raw_sponsor, c("Radboud UMC", "Stichting Radboud", "AMC")),
      "below 3/5 or tied -> disputed; a 5/5 with spelling variants is not")
check(all(d$mint_prompt_version == "sponsor-mint-v3"), "only the newest mint prompt version")
check(isTRUE(d$tied[d$raw_sponsor == "Radboud UMC"]) && !d$tied[d$raw_sponsor == "AMC"] &&
        d$top_votes[d$raw_sponsor == "AMC"] == 2L, "tie and vote count per string")
check(d$pattern[d$raw_sponsor == "Radboud UMC"] == d$pattern[d$raw_sponsor == "Stichting Radboud"] &&
        d$pattern[d$raw_sponsor == "AMC"] != d$pattern[d$raw_sponsor == "Radboud UMC"],
      "strings the runs named identically share one pattern (one question)")
n1 <- d$names[[which(d$raw_sponsor == "AMC")]]
check(identical(n1$name, c("Amsterdam UMC", "Academisch Medisch Centrum")) && identical(n1$votes, c(2L, 1L)),
      "candidate names with their votes, most first")
check(nrow(sponsor_disputed(clusters, votes[0, ])) == 0L, "no votes -> nothing disputed")

cat("consensus_choice (the import's vote)\n")
item <- tibble(key = "a", cands = list(tibble(label = c("Radboudumc", "Radboud UMC"))))
pick <- function(i) list(chosen_index = i, confidence = 0.9, reason = "r")
r <- consensus_choice(list(pick(1), pick(1), pick(1), pick(2), NULL), item, lo = 0L)
check(r$value$chosen_index == 1L && r$value$confidence < 0.75, "3/5 chooses, confidence stays under review threshold")
r <- consensus_choice(list(pick(1), pick(1), pick(2), pick(2), NULL), item, lo = 0L)
check(r$value$chosen_index == 0L, "2-2 tie -> 0, the mint's answer stands")
r <- consensus_choice(list(pick(1), pick(1), pick(1), pick(1), pick(1)), item, lo = 0L)
check(r$value$chosen_index == 1L && r$value$confidence >= 0.9, "5/5 at 0.9 leaves the review queue")
low <- function(i) list(chosen_index = i, confidence = 0.6, reason = "r")
ag <- function(a) consensus_choice(a, item, lo = 0L, confidence = "agreement")$value
r <- ag(list(low(1), low(1), low(1), low(1), low(1)))
check(r$confidence == 1 && grepl("^\\[5/5 answered\\]", r$reason),
      "agreement: 5/5 = 1 whatever the self-rating")
r <- ag(list(low(1), low(1), low(1), low(1), NULL))
check(r$confidence == 1 && grepl("1 no answer", r$reason), "agreement: a cut-off run does not count against")
check(ag(list(low(1), low(1), low(1), low(1), low(2)))$confidence == 0.8, "agreement: 4 agree + 1 other = 0.8")
check(ag(list(low(1), low(1), low(1), low(2), low(2)))$confidence == 0.6, "agreement: 3 + 2 = 0.6")
check(ag(list(low(1), low(1), NULL, NULL, NULL))$chosen_index == 0L,
      "agreement: still needs 3 agreeing runs")

cat("sponsor_adjudicate_read / apply\n")
tmp <- tempfile(fileext = ".csv")
write_csv(tibble(
  cache_key = c("a1", "a1", "a2", "a3", "old"),
  mint_cache_key = c("k1", "k1", "k1", "k1", "k1"),
  block_id = "b1",
  raw_sponsor = c("Radboud UMC", "Stichting Radboud", "AMC", "Novartis Pharma AG", "AMC"),
  mint_canonical = c("Radboudumc", "Radboudumc", "Amsterdam UMC", "Novartis", "Amsterdam UMC"),
  chosen_index = c(2, 2, 0, 1, 1),
  canonical = c("Radboud Universitair Medisch Centrum", "Radboud Universitair Medisch Centrum",
                NA, "Novartis", "Something Old"),
  entity_type = c(NA, NA, NA, NA, NA), parent = NA,
  confidence = c(0.54, 0.54, 0, 0.9, 0.9), reason = "[3/5] r",
  model_id = "q",
  prompt_version = c(rep("sponsor-adjudicate-v1", 4), "sponsor-adjudicate-v0"),
  mint_prompt_version = "sponsor-mint-v3", decided_at_utc = "t", batch_id = "hpc:x"
), tmp)
a <- sponsor_adjudicate_read(tmp)
check(nrow(a) == 3L && !"Something Old" %in% a$canonical && !"AMC" %in% a$raw_sponsor,
      "read keeps the newest version's chosen names; 0 (keep the mint) is not applied")
out <- sponsor_adjudicate_apply(clusters, a, verbose = FALSE)
rad <- out |> filter(cache_key == "k1", grepl("Radboud", raw_sponsor))
check(all(rad$canonical == "Radboud Universitair Medisch Centrum") && all(rad$confidence == 0.54) &&
        all(grepl("^\\[adjudicated\\]", rad$reason)), "chosen name, confidence and reason applied")
check(length(unique(rad$cluster_no)) == 1L && rad$cluster_no[[1]] > 1000,
      "decided strings get their own cluster number")
check(all(rad$entity_type == "hospital"), "entity_type kept when the candidate has none")
check(out$canonical[out$raw_sponsor == "AMC"] == "Amsterdam UMC", "an undecided string keeps the mint name")
old <- out |> filter(cache_key == "k0")
check(old$canonical == "Radboudumc" && old$confidence == 0.9,
      "a row from another mint request (re-mint) is untouched")
check(identical(names(out), names(clusters)), "no helper columns left behind")
check(identical(sponsor_adjudicate_apply(clusters, NULL), clusters), "no decisions -> unchanged")
check(is.null(sponsor_adjudicate_read(tempfile())), "no file -> NULL")

cat("sponsor_adjudicate_decided (export skips settled groups)\n")
# Cache from an earlier round: group g1 (mint k1, strings A + B) answered under
# key c_old; string Z answered 0 (keep the mint); one failed row (NA).
cache <- tibble(cache_key = c("c_old", "c_old", "c_zero", "c_fail"),
                mint_cache_key = c("k1", "k1", "k1", "k2"),
                raw_sponsor = c("A", "B", "Z", "F"),
                chosen_index = c("2", "2", "0", NA))
dec <- sponsor_adjudicate_decided(
  keys            = c("c_old", "c_new", "c_new2", "c_new3", "c_new4", "c_new5", "c_new6"),
  mint_cache_keys = c("k1",    "k1",    "k9",     "k1",     "k1",     "k2",     "k1"),
  strings         = list(c("A", "B"), c("A", "B"), c("A", "B"), c("A", "C"), "Z", "F", character()),
  cache = cache)
check(dec[[1]], "same cache key -> decided (old behaviour)")
check(dec[[2]], "new candidate list, same mint answer, every string answered -> decided")
check(!dec[[3]], "re-mint (other mint_cache_key) -> asked again")
check(!dec[[4]], "one string not answered yet -> asked")
check(dec[[5]], "an answer of 0 (keep the mint) counts as decided")
check(!dec[[6]], "a failed call (NA) does not count")
check(!dec[[7]], "an empty group is never decided")
check(identical(sponsor_adjudicate_decided("x", "k1", list("A"), NULL), FALSE), "no cache -> nothing decided")

cat("\n")
if (length(failures)) { cat(length(failures), "check(s) failed\n"); quit(status = 1L) }
cat("all adjudication checks passed\n")
