# Sidebar filters match the chosen values literally.
#
#   Rscript tests/trial_filters.R
#
# apply_trial_filters() (then in app.R's server, now in R/filters.R) built a regex from the selected
# organ classes, conditions, countries and phases, so "Neoplasms benign,
# malignant and unspecified (incl cysts and polyps)" matched 0 trials (the
# parentheses are a regex group), and the free-text search stopped with a
# regex error on "(" or "[". A selection is now matched as a whole value
# against the " / "-separated values of its column, and the text search is a
# case-insensitive substring. Evaluated from R/filters.R without sourcing the
# app, on a small made-up table.
#
# Exit 0 = pass, 1 = fail.

suppressPackageStartupMessages({ library(dplyr); library(stringr); library(lubridate) })
source("tests/helpers/app_defs.R")

failures <- character()
check <- function(cond, msg) {
  if (isTRUE(cond)) cat(sprintf("  ok     %s\n", msg))
  else { cat(sprintf("  FAIL   %s\n", msg)); failures <<- c(failures, msg) }
}

app <- app_defs(c("SPONSOR_SEP", "matches_any_value", "matches_substance_label",
                  "matches_sponsor_label", "has_filter_values", "first_filter_value",
                  "text_search_pattern", "apply_trial_filters"))
neo <- "Neoplasms benign, malignant and unspecified (incl cysts and polyps)"
df <- tibble(
  `_id` = paste0("t", 1:5),
  status = "Ongoing", register = "EUCTR",
  first_registration_date = as.Date("2020-01-01"), analysis_year = 2020L,
  MEDDRA_organ_class = c(neo, paste("Infections and infestations", neo, sep = " / "),
                         "Infections and infestations", NA, "Blood disorders (incl. anaemia)"),
  MEDDRA_term = c("Neuroblastoma", "Acute lymphoblastic leukaemia (ALL)", "Asthma", NA, "Anaemia"),
  Member_state = c("Belgium", "Belgium / Northern Ireland", "Ireland", "France", NA),
  phase = c("Phase I", "Phase II", "Phase I / Phase II", NA, "Phase III"),
  sponsor_label = c("A", "B; C", "C", NA, "D"),
  substance_label = c("X", "Y / Z", NA, "X", "Z"),
  Full_title = c("Study (A+B) of [x]", "Study 2", "Trial of leukaemia", "Other", "x"),
  DIMP_product_name = "p", DIMP_inn_name = NA_character_,
  trial_identifiers = NA_character_, CT_number = paste0("CT", 1:5))
ids <- function(s) app$apply_trial_filters(df, s)$`_id`

check(identical(ids(list(organ_class_filter = neo)), c("t1", "t2")),
      "an organ class with parentheses matches its trials (was 0)")
check(identical(ids(list(organ_class_filter = "Blood disorders (incl. anaemia)")), "t5"),
      "'.' and parentheses in a value are plain characters")
check(identical(ids(list(condition_filter = "Acute lymphoblastic leukaemia (ALL)")), "t2"),
      "a condition with parentheses matches")
check(identical(ids(list(condition_filter = "Acute lymphoblastic leukaemia")), character(0)),
      "a condition matches whole values, not a prefix")
check(identical(ids(list(country_filter = "Ireland")), "t3"),
      "'Ireland' does not match 'Northern Ireland'")
check(identical(ids(list(country_filter = c("Belgium", "France"))), c("t1", "t2", "t4")),
      "several countries: any of them")
check(identical(ids(list(phase_filter = "Phase I")), c("t1", "t3")),
      "'Phase I' does not match Phase II or III")
check(identical(ids(list(sponsor_filter = "C")), c("t2", "t3")),
      "the second sponsor of a joint trial matches")
check(identical(ids(list(product_search = "Z")), c("t2", "t5")), "products match whole values")
# The search text is a regular expression; text that is not a valid one is
# searched as plain text instead of stopping the filter with an error.
r <- tryCatch(ids(list(text_search = "(A+B")), error = function(e) conditionMessage(e))
check(identical(r, "t1"), sprintf("text search that is not a valid pattern is a plain substring (%s)",
                                  paste(r, collapse = ",")))
check(identical(ids(list(text_search = "NEUROBLASTOMA|anaemia")), c("t1", "t5")),
      "text search takes a pattern: 'a|b' finds either, case-insensitively")
check(identical(ids(list(text_search = "^trial")), "t3"), "text search pattern: '^' anchors the start")
check(identical(ids(list(text_search = "[X]")), c("t1", "t5")),
      "text search pattern: a valid character class is a pattern, not plain text")
check(identical(ids(list(text_search = "LEUKAEMIA")), c("t2", "t3")),
      "text search still finds a substring in title or condition")
check(identical(ids(list()), df$`_id`), "no filter values: every trial")

m <- app$matches_any_value
check(identical(m(c("a / b", NA, "", "ab"), "b"), c(TRUE, FALSE, FALSE, FALSE)),
      "matches_any_value: whole values only; NA and '' never match")
check(identical(m(c("a", NA), character(0)), c(TRUE, TRUE)), "matches_any_value: nothing selected = all")
check(identical(app$matches_substance_label(c("X / Y", "Y"), c(" X ", NA)), c(TRUE, FALSE)),
      "matches_substance_label keeps its behaviour (selection trimmed, NA ignored)")

cat("\n")
if (length(failures)) { cat(sprintf("%d check(s) FAILED\n", length(failures))); quit(status = 1) }
cat("All checks passed.\n")
