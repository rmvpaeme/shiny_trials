#!/usr/bin/env Rscript
# Review routing: the sponsor mint rule (registry.R, SPONSOR_MINT_ROUTING).
#
#   Rscript tests/review_routing.R
#
# Pure function test, no state read or written. Checks that a mint row with
# 3+ agreeing runs routes on the MODEL confidence (stored / (k/5)), that every
# other row keeps the stored-confidence rule, that the high-impact clause still
# fires, and that without mint_rule the function behaves exactly as before.
suppressPackageStartupMessages({ library(dplyr); library(tibble) })
ROOT <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."))
source(file.path(ROOT, "helper_scripts", "llm_norm", "registry.R"))

fails <- 0L
check <- function(label, ok) {
  cat(if (isTRUE(ok)) "  ok    " else "  FAIL  ", label, "\n")
  if (!isTRUE(ok)) fails <<- fails + 1L
}

# One row per case; stored confidence = model x k/5 for consensus mint rows.
rows <- tribble(
  ~raw_sponsor,     ~entity_id, ~confidence,      ~channel,    ~reason,                                  ~decided_by, ~n_trials,
  "m3_hi",          "e1",       0.97 * 3 / 5,     "mint",      "[3/5] cosmetic spelling difference",      "model",     2L,
  "m3_edge",        "e1",       0.57,             "mint",      "[3/5] model said exactly 0.95",           "model",     1L,
  "m3_mid",         "e1",       0.93 * 3 / 5,     "mint",      "[3/5] middling",                          "model",     1L,
  "m4_hi",          "e1",       0.97 * 4 / 5,     "mint",      "[4/5] fine",                              "model",     3L,
  "m4_mid",         "e1",       0.93 * 4 / 5,     "mint",      "[4/5] middling",                          "model",     3L,
  "m5_mid",         "e1",       0.92,             "mint",      "[5/5] unanimous, 0.92",                   "model",     1L,
  "m5_low",         "e1",       0.85,             "mint",      "[5/5] unanimous, 0.85",                   "model",     1L,
  "m2",             "e1",       0.97 * 2 / 5,     "mint",      "[2/5] no majority",                       "model",     1L,
  "m3_big",         "e2",       0.97 * 3 / 5,     "mint",      "[3/5] big sponsor",                       "model",     40L,
  "m4_big",         "e2",       0.97 * 4 / 5,     "mint",      "[4/5] big sponsor",                       "model",     274L,
  "adj",            "e3",       1.0,              "mint",      "[adjudicated] [5/5 answered] fine",       "model",     5L,
  "adj_low",        "e3",       0.6,              "mint",      "[adjudicated] [3/5 answered] split",      "model",     5L,
  "assign3",        "e4",       0.6,              "token_idf", "[3/5] assign, not a mint",                "model",     1L,
  "human",          "e5",       0.1,              "mint",      "[3/5] but a person decided",              "human",     9L,
  "unassigned",     NA,         NA,               "mint",      NA,                                        "model",     1L
)
impact <- rows |> select(raw_sponsor, n_trials)
asg <- rows |> select(-n_trials)

old <- route_for_review(asg, impact)
new <- route_for_review(asg, impact, mint_rule = SPONSOR_MINT_ROUTING)
why <- function(q, s) { r <- q$review_reason[q$raw_sponsor == s]; if (length(r)) r else NA_character_ }

cat("== without mint_rule: unchanged behaviour\n")
check("every 3/5 mint row is queued as low confidence",
      all(vapply(c("m3_hi", "m3_edge", "m3_mid"), function(s) identical(why(old, s), "low confidence"), logical(1))))
check("4/5 at model 0.97 is not queued (0.776 >= 0.75)", is.na(why(old, "m4_hi")))
check("4/5 at model 0.93 is queued (0.744 < 0.75)", identical(why(old, "m4_mid"), "low confidence"))
check("no row gets the new reason", !any(old$review_reason == "low model confidence"))

cat("== with SPONSOR_MINT_ROUTING\n")
check("3/5 at model 0.97 leaves the queue", is.na(why(new, "m3_hi")))
check("3/5 at model exactly 0.95 leaves the queue (rounding)", is.na(why(new, "m3_edge")))
check("3/5 at model 0.93 stays, as 'low model confidence'", identical(why(new, "m3_mid"), "low model confidence"))
check("4/5 at model 0.97 stays out", is.na(why(new, "m4_hi")))
check("4/5 at model 0.93 stays in, as 'low model confidence'", identical(why(new, "m4_mid"), "low model confidence"))
check("5/5 at 0.92 is out (unanimous cutoff 0.90)", is.na(why(new, "m5_mid")))
check("5/5 at 0.85 is in, as 'low model confidence' (was out before)",
      identical(why(new, "m5_low"), "low model confidence") && is.na(why(old, "m5_low")))
check("a 2/5 winner keeps the stored rule (low confidence)", identical(why(new, "m2"), "low confidence"))
check("3/5 on a 40-trial sponsor is still checked (high impact)",
      identical(why(new, "m3_big"), "high impact, middling confidence"))
check("4/5 on a 274-trial sponsor is still checked (high impact)",
      identical(why(new, "m4_big"), "high impact, middling confidence"))
check("an adjudicated row is not read as [k/5] (stays out at 1.0)", is.na(why(new, "adj")))
check("an adjudicated row at 0.6 keeps the stored rule", identical(why(new, "adj_low"), "low confidence"))
check("an assign row (token_idf) keeps the stored rule", identical(why(new, "assign3"), "low confidence"))
check("human rows never reach the queue", is.na(why(new, "human")))
check("unassigned rows are still queued", identical(why(new, "unassigned"), "unassigned"))
check("output keeps the input columns plus review_reason (no helper column leaks)",
      identical(sort(names(new)), sort(c(names(asg), "n_trials", "review_reason"))))
check("queue is ordered by trials, most first", identical(new$n_trials, sort(new$n_trials, decreasing = TRUE)))

cat("== substance-shaped input (no channel/reason columns) still works\n")
sub <- tibble(raw_substance = c("a", "b"), entity_id = c("x", "y"), confidence = c(0.5, 0.9), decided_by = "model")
q <- route_for_review(sub, tibble(raw_substance = c("a", "b"), n_trials = c(1L, 1L)), raw_col = "raw_substance")
check("substance routing unchanged: only the 0.5 row is queued", identical(q$raw_substance, "a"))

cat("\n"); if (fails) { cat(fails, "check(s) failed\n"); quit(status = 1L) }
cat("review routing OK\n")
