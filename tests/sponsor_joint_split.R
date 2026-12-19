# Joint sponsors: a string naming two sponsors becomes two sponsor lines.
#
#   Rscript tests/sponsor_joint_split.R
#
# Covers the split vote (consensus_split), applying splits to the export
# (sponsor_split_apply), and the app side (attach_sponsor_labels and friends,
# evaluated from app.R and its R/ files WITHOUT sourcing them, so no data is
# loaded). Temp files only.

suppressPackageStartupMessages({
  library(dplyr); library(stringr); library(tidyr); library(readr); library(tibble)
})

failures <- character()
check <- function(cond, msg) {
  if (isTRUE(cond)) cat(sprintf("  ok     %s\n", msg))
  else { cat(sprintf("  FAIL   %s\n", msg)); failures <<- c(failures, msg) }
}

source("helper_scripts/llm_norm/hpc.R")
source("helper_scripts/llm_norm/consensus.R")
source("helper_scripts/sponsor_norm_pipeline/split_apply.R")

# ── consensus_split ───────────────────────────────────────────────────────────
cat("consensus_split\n")
raw <- "University of Edinburgh / NHS Lothian"
item <- tibble(raw_sponsor = raw, key = "k1")
two  <- list(parts = list("University of Edinburgh", "NHS Lothian"), confidence = 0.9)
two_rev <- list(parts = list("NHS Lothian", "University of Edinburgh "), confidence = 0.8)
one  <- list(parts = list(raw), confidence = 0.7)
bad  <- list(parts = list("University of Edinburgh", "NHS Scotland"), confidence = 0.9)

r <- consensus_split(list(two, two_rev, two, one, NULL), item)
check(r$ok && r$agreement == 3L && length(r$value$parts) == 2L,
      "3 of 5 runs split the same way (order ignored) -> split")
check(identical(unlist(r$value$parts), c("University of Edinburgh", "NHS Lothian")),
      "parts keep the string's order")
r <- consensus_split(list(two, two, bad, bad, one), item)
check(r$agreement == 0L && identical(unlist(r$value$parts), raw),
      "an invented part is no vote; 2 of 5 -> kept whole")
r <- consensus_split(list(one, one, one, two, two), item)
check(r$agreement == 3L && identical(unlist(r$value$parts), raw), "3 of 5 say one organisation -> whole")
check(isTRUE(split_parts_valid("Kings College London / Guys and St Thomas NHS Foundation Trust",
                               list("Kings College London", "Guys and St Thomas NHS Foundation Trust"))),
      "verbatim parts are valid")
check(identical(split_parts_clean(raw, list("NHS Lothian", "nhs lothian")), raw),
      "duplicate parts collapse; a single part means the whole string")

# ── candidates ────────────────────────────────────────────────────────────────
check(all(sponsor_split_candidate(c(raw, "Inserm-ANRS / X", "Guy's and St Thomas'"))) &&
        !sponsor_split_candidate("Novartis Pharma AG"),
      "candidate filter catches separators, skips plain names")

# ── sponsor_split_apply ───────────────────────────────────────────────────────
cat("sponsor_split_apply\n")
tmp <- tempfile("split"); dir.create(tmp)
rows <- tibble(`_id` = c("t1", "t2", "t3"),
               raw_sponsor = c(raw, "Novartis Pharma AG", "BI International / BI Espana"),
               is_commercial = c(FALSE, TRUE, TRUE))
check(is.null(sponsor_split_read(file.path(tmp, "S_split.csv"))), "no decision file -> NULL")
same <- sponsor_split_apply(rows, NULL)
check(identical(same$raw_sponsor, rows$raw_sponsor) && identical(same$raw_sponsor_full, rows$raw_sponsor),
      "no splits -> rows unchanged, raw_sponsor_full = raw_sponsor")
write_csv(tibble(
  cache_key = c("a", "b", "c"), raw_sponsor = c(raw, "BI International / BI Espana", "Old"),
  n_parts = c(2L, 2L, 2L),
  parts = c("University of Edinburgh || NHS Lothian", "BI International || BI Espana", "O || ld"),
  prompt_version = c("sponsor-split-v1", "sponsor-split-v1", "sponsor-split-v0"),
  decided_at_utc = "2026-12-02T00:00:00Z"), file.path(tmp, "S_split.csv"))
sp <- sponsor_split_read(file.path(tmp, "S_split.csv"))
check(nrow(sp) == 2L, "only the newest prompt version is read")
out <- sponsor_split_apply(rows, sp)
check(nrow(out) == 5L && identical(out$`_id`, c("t1", "t1", "t2", "t3", "t3")),
      "split trials get one row per part, in trial order")
check(identical(out$raw_sponsor[1:2], c("University of Edinburgh", "NHS Lothian")) &&
        all(out$raw_sponsor_full[1:2] == raw), "parts in string order, original kept")
check(identical(split_part_generic(c("Hospital", " University Hospital", "Hôpital", "NHS Lothian",
                                     "Karolinska Institutet", "")),
                c(TRUE, TRUE, TRUE, FALSE, FALSE, FALSE)),
      "generic parts: only generic words (accents folded); an empty part is not 'generic'")
write_csv(tibble(
  cache_key = c("g1", "g2"), raw_sponsor = c("Karolinska Institutet/ Hospital", "Hospital / University Hospital"),
  n_parts = 2L, parts = c("Karolinska Institutet || Hospital", "Hospital || University Hospital"),
  prompt_version = "sponsor-split-v1", decided_at_utc = "2026-12-02T00:00:00Z"), file.path(tmp, "S_split.csv"))
sp <- sponsor_split_read(file.path(tmp, "S_split.csv"))
check(identical(sp$parts[[1]], "Karolinska Institutet"),
      "a generic part is dropped: the string maps to the one organisation it names")
check(identical(sp$parts[[2]], c("Hospital", "University Hospital")),
      "all parts generic: the split is left as it was")
g <- sponsor_split_apply(tibble(`_id` = "t9", raw_sponsor = "Karolinska Institutet/ Hospital"), sp)
check(nrow(g) == 1L && g$raw_sponsor == "Karolinska Institutet" &&
        g$raw_sponsor_full == "Karolinska Institutet/ Hospital", "one row, no 'missing' sponsor row")

# ── app functions (app.R and the R/ files it loads) ──────────────────────────
cat("app.R and R/\n")
want <- c("SPONSOR_SEP", "sponsor_long", "matches_sponsor_label", "matches_substance_label", "matches_any_value",
          "extract_choices", "choices_with_aliases", "sponsor_filter_choices",
          "build_alias_lookup", "build_sponsor_alias_lookup", "attach_sponsor_labels",
          "read_human_sponsor_decisions", "fold_alias", "MAX_ALIASES_PER_LABEL", "ALIAS_SEP")
source("tests/helpers/app_defs.R")   # app_source_files(): R/ files + app.R
exprs <- unlist(lapply(app_source_files(), function(f) as.list(parse(f, keep.source = FALSE))),
                recursive = FALSE)
app <- new.env()
for (e in exprs) {
  if (is.call(e) && (identical(e[[1]], as.name("<-")) || identical(e[[1]], as.name("="))) &&
      is.name(e[[2]]) && as.character(e[[2]]) %in% want) eval(e, app)
}
missing_fns <- setdiff(want, ls(app))
# fold_alias is optional (only if build_alias_lookup needs a helper of that name)
missing_fns <- setdiff(missing_fns, "fold_alias")
check(!length(missing_fns), paste("app functions found:", paste(missing_fns, collapse = ", ")))

ledger <- file.path(tmp, "review_decisions.csv")
write_csv(tibble(row_key = c("NHS Lothian", "Kings College London / Guys and St Thomas NHS Foundation Trust"),
                 action = c("edit", "edit"), final_value = c("NHS Lothian (curated)", "King's College London"),
                 domain = "sponsor", decided_at_utc = "2026-12-01T00:00:00Z"), ledger)
assign("REVIEW_LEDGER_PATH", ledger, envir = app)
environment(app$read_human_sponsor_decisions) <- app
formals(app$read_human_sponsor_decisions)$path <- ledger
for (f in setdiff(ls(app), "SPONSOR_SEP")) if (is.function(app[[f]])) environment(app[[f]]) <- app

kcl <- "Kings College London / Guys and St Thomas NHS Foundation Trust"
write_csv(tibble(
  `_id`         = c("t1", "t1", "t2", "t3", "t3", "t4", "t4"),
  raw_sponsor   = c("University of Edinburgh", "NHS Lothian", "Novartis Pharma AG",
                    "BI International", "BI Espana", "Kings College London",
                    "Guys and St Thomas NHS Foundation Trust"),
  sponsor_clean = c("University of Edinburgh", "NHS Lothian", "Novartis",
                    "Boehringer Ingelheim", "Boehringer Ingelheim", "King's College London",
                    "Guy's and St Thomas' NHS Foundation Trust"),
  sponsor_parent = NA, sponsor_type = c("academic", "hospital", "industry", "industry", "industry",
                                        "academic", "hospital"),
  match_status = "accepted",
  raw_sponsor_full = c(raw, raw, "Novartis Pharma AG", "BI International / BI Espana",
                       "BI International / BI Espana", kcl, kcl)), file.path(tmp, "trial_sponsor_labels.csv"))
d <- tibble(`_id` = c("t1", "t2", "t3", "t4", "t5"),
            sponsor_name_raw = c(raw, "Novartis Pharma AG", "BI International / BI Espana", kcl, "Lonely Sponsor"),
            sponsor_name = c(raw, "Novartis Pharma AG", "BI International / BI Espana", kcl, "Lonely Sponsor"))
a <- suppressMessages(app$attach_sponsor_labels(d, tmp))
lab <- setNames(a$sponsor_label, a$`_id`)
check(nrow(a) == 5L, "still one row per trial")
check(identical(lab[["t1"]], "University of Edinburgh; NHS Lothian (curated)"),
      "two sponsors in one cell; a human decision applies to its part")
check(identical(lab[["t2"]], "Novartis"), "unsplit trial unchanged")
check(identical(lab[["t3"]], "Boehringer Ingelheim"), "two parts of one company -> one sponsor")
check(identical(lab[["t4"]], "King's College London"),
      "a human decision on the WHOLE string of a split trial still wins")
check(identical(lab[["t5"]], "Lonely Sponsor"), "trial with no label row falls back to its raw name")
check(identical(a$sponsor_type[a$`_id` == "t1"], "academic"), "per-trial type = first sponsor's")

f <- a |> filter(app$matches_sponsor_label(sponsor_label, "NHS Lothian (curated)"))
check(identical(f$`_id`, "t1"), "sponsor filter finds the trial under its second sponsor")
long <- app$sponsor_long(a)
check(nrow(long) == 6L && sum(long$`_id` == "t1") == 2L,
      "sponsor_long: one row per (trial, sponsor); trial totals unaffected")
ch <- app$sponsor_filter_choices(a, lookup = NULL)
check(all(c("University of Edinburgh", "NHS Lothian (curated)") %in% ch$value) &&
        !any(grepl(";", ch$value)), "filter choices list each sponsor separately")
al <- app$build_sponsor_alias_lookup(a |> mutate(sponsor_name_raw = sponsor_name_raw))
check(is.data.frame(al) && nrow(al) > 0, "alias lookup builds on multi-sponsor trials")

unlink(tmp, recursive = TRUE)
if (length(failures)) {
  cat(sprintf("\n%d FAILED\n", length(failures))); quit(save = "no", status = 1L)
}
cat("\nall joint-sponsor checks passed\n")
