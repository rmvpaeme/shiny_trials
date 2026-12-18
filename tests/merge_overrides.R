#!/usr/bin/env Rscript
# Merge overrides read at D_consolidate --apply (registry.R, merge_overrides_*).
#
#   Rscript tests/merge_overrides.R
#
# Pure function test plus one temp file; no pipeline state is read or written.
suppressPackageStartupMessages({ library(dplyr); library(tibble) })
ROOT <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."))
source(file.path(ROOT, "helper_scripts", "llm_norm", "registry.R"))

fails <- 0L
check <- function(label, ok) {
  cat(if (isTRUE(ok)) "  ok    " else "  FAIL  ", label, "\n")
  if (!isTRUE(ok)) fails <<- fails + 1L
}

proposed <- tribble(
  ~loser_id, ~winner_id, ~loser_canonical,                              ~winner_canonical,                     ~confidence, ~reason,
  "e1",      "e2",       "CMC Ambroise Paré",                           "Centre Hospitalier Ambroise Paré",    "0.95",      "r",
  "e3",      "e4",       "Centre Hospitalier Régional Universitaire",   "CHRU de Besançon",                    "0.92",      "r",
  "e5",      "e6",       "Janssen Biologics",                           "Janssen",                             "0.76",      "r",
  "e7",      "e8",       "Leeds Dental Institute",                      "Leeds Teaching Hospitals NHS Trust",  "0.57",      "r",
  "e9",      "e10",      "Medical University of Vienna",                "Medizinische Universität Wien",       "0.96",      "r",
  "e11",     "e12",      "IRST",                                        "Istituto Scientifico Romagnolo (IRST)", "0.96",    "r",
  "e13",     "e14",      "Blue Earth Therapeutics",                     "Blue Earth Diagnostics",              "0.95",      "r"
)
ov <- tribble(
  ~loser_canonical,                              ~winner_canonical,                    ~action,   ~note,
  "CMC AMBROISE PARE",                           "Centre Hospitalier Ambroise Pare",   "veto",    "folded match",
  "Centre Hospitalier Régional Universitaire",   "*",                                  "veto",    "any winner",
  "Janssen Biologics",                           "Janssen",                            "accept",  "below the gate",
  "IRST",                                        "Istituto Scientifico Romagnolo (IRST)", "accept", "guard exemption",
  "Blue Earth Therapeutics",                     "Blue Earth Diagnostics",             "accept",  "accept ...",
  "Blue Earth Therapeutics",                     "Blue Earth Diagnostics",             "veto",    "... but veto wins",
  "Nobody",                                      "Nothing",                            "accept",  "matches nothing"
)
out <- merge_overrides_apply(proposed, ov, min_confidence = 0.8)
has <- function(l) l %in% out$loser_id

cat("== merge_overrides_apply\n")
check("veto drops a confident merge, names matched after folding (case, accents)", !has("e1"))
check("winner '*' vetoes the loser into any winner", !has("e3"))
check("accept lets a 0.76 merge past the 0.8 gate", has("e5") && out$.override[out$loser_id == "e5"] == "accept")
check("an unlisted merge below 0.8 stays out", !has("e7"))
check("an unlisted merge at 0.96 goes through, not marked", has("e9") && is.na(out$.override[out$loser_id == "e9"]))
check("an accepted merge is marked, so the mis-index guard skips it", out$.override[out$loser_id == "e11"] %in% "accept")
check("veto beats accept for the same pair", !has("e13"))
check("vetoed rows are reported", setequal(attr(out, "vetoed")$loser_id, c("e1", "e3", "e13")))
check("an override that matched no proposal is reported", identical(attr(out, "unused")$loser_canonical, "Nobody"))
check("accept never creates a merge the model did not propose", !any(out$loser_canonical == "Nobody"))

cat("== no overrides: behaves like the old 0.8 gate\n")
none <- merge_overrides_apply(proposed, merge_overrides_read(NULL), min_confidence = 0.8)
check("same rows as confidence >= 0.8", setequal(none$loser_id, proposed$loser_id[as.numeric(proposed$confidence) >= 0.8]))
check("missing file reads as an empty table", nrow(merge_overrides_read(tempfile())) == 0L)

cat("== merge_overrides_read\n")
f <- tempfile(fileext = ".csv")
writeLines(c("loser_canonical,winner_canonical,action,note", "A,B, Veto ,x"), f)
check("action is trimmed and lower-cased", identical(merge_overrides_read(f)$action, "veto"))
writeLines(c("loser_canonical,winner_canonical,action", "A,B,maybe"), f)
check("an unknown action stops", inherits(try(merge_overrides_read(f), silent = TRUE), "try-error"))
writeLines(c("loser_canonical,action", "A,veto"), f)
check("a missing column stops", inherits(try(merge_overrides_read(f), silent = TRUE), "try-error"))

cat("\n"); if (fails) { cat(fails, "check(s) failed\n"); quit(status = 1L) }
cat("merge overrides OK\n")
