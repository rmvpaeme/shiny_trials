# Shared links (?f=) and saved filter files keep restoring.
#
#   Rscript tests/filter_state.R
#
# The sidebar filter state travels in two forms: the ?f= query string (base64
# of the state's JSON), which the app rewrites as filters change, and the
# JSON file Tools > Save downloads. Links that people shared and files they
# saved must keep working after the refactor, including ones from versions
# that did not have every filter yet. This replays the states recorded from
# the running dashboard in tests/fixtures/filter_state/ (see its README)
# through encode_filter_state() / decode_filter_state() in R/filters.R, and
# checks that FILTER_KEYS is what the server actually writes. No app, no data.
#
# Exit 0 = pass, 1 = fail.

suppressPackageStartupMessages({ library(dplyr); library(stringr); library(lubridate) })

failures <- character()
check <- function(cond, msg) {
  if (isTRUE(cond)) cat(sprintf("  ok     %s\n", msg))
  else { cat(sprintf("  FAIL   %s\n", msg)); failures <<- c(failures, msg) }
}

source("tests/helpers/app_defs.R")
app <- app_defs(c("SPONSOR_SEP", "matches_any_value", "matches_substance_label", "matches_sponsor_label",
                  "FILTER_KEYS", "encode_filter_state", "decode_filter_state", "has_filter_values",
                  "first_filter_value", "text_search_pattern", "apply_trial_filters", "report_filter_values"))

cat("1. FILTER_KEYS is what the server writes\n")
# make_filter_settings() builds the state from the inputs; it lives inside a
# server function, wherever that is, so search every definition in depth.
find_def <- function(e, name) {
  if (is.call(e)) {
    if ((identical(e[[1]], as.name("<-")) || identical(e[[1]], as.name("="))) &&
        identical(e[[2]], as.name(name))) return(e[[3]])
    # e[[i]] directly: an empty argument (x[, 1]) cannot be bound to a variable.
    for (i in seq_along(e)[-1]) if (is.call(e[[i]])) {
      r <- find_def(e[[i]], name); if (!is.null(r)) return(r)
    }
  }
  NULL
}
mfs <- NULL
for (f in app_source_files()) for (e in as.list(parse(f, keep.source = FALSE))) {
  if (is.null(mfs)) mfs <- find_def(e, "make_filter_settings")
}
body_list <- if (!is.null(mfs)) mfs[[3]] else NULL
if (is.call(body_list) && identical(body_list[[1]], as.name("{"))) body_list <- body_list[[2]]
written <- if (is.call(body_list) && identical(body_list[[1]], as.name("list"))) names(as.list(body_list))[-1] else NULL
check(identical(written, app$FILTER_KEYS),
      sprintf("make_filter_settings() writes exactly FILTER_KEYS, in order (%s)", paste(written, collapse = ", ")))

cat("2. recorded links and files\n")
dir <- "tests/fixtures/filter_state"
urls <- list.files(dir, pattern = "\\.url\\.txt$", full.names = TRUE)
check(length(urls) >= 4, sprintf("%d recorded states found", length(urls)))
for (u in urls) {
  nm <- sub("\\.url\\.txt$", "", basename(u))
  f <- sub("^\\?f=", "", readLines(u, warn = FALSE)[1])
  json_path <- sub("\\.url\\.txt$", ".json", u)
  s <- app$decode_filter_state(f)
  saved <- jsonlite::read_json(json_path, simplifyVector = TRUE)
  check(identical(names(s), app$FILTER_KEYS), sprintf("%s: the link decodes to the %d filter keys", nm, length(app$FILTER_KEYS)))
  check(identical(s, saved), sprintf("%s: the link and the saved file hold the same state", nm))
  check(identical(app$encode_filter_state(s), f), sprintf("%s: decoding and re-encoding gives the same link", nm))
  check(identical(app$encode_filter_state(saved), f), sprintf("%s: the saved file's state encodes to the recorded link", nm))
  check(identical(as.character(jsonlite::toJSON(saved, auto_unbox = TRUE)), readLines(json_path, warn = FALSE)[1]),
        sprintf("%s: writing the state again gives the same file", nm))
}
mono <- app$decode_filter_state(sub("^\\?f=", "", readLines(file.path(dir, "multi_sponsor.url.txt"))[1]))
check(identical(mono$sponsor_filter, c("GSK", "Novartis", "Roche")) && is.character(mono$status_filter) &&
        length(mono$status_filter) == 5 && identical(mono$register_filter, c("EUCTR", "CTIS")),
      "selections come back as character vectors")
check(!app$has_filter_values(mono$organ_class_filter) && !app$has_filter_values(mono$product_search),
      "an empty selection ({}) counts as no filter")
adult <- app$decode_filter_state(sub("^\\?f=", "", readLines(file.path(dir, "adult_ctis.url.txt"))[1]))
check(identical(adult$register_filter, "CTIS") && identical(adult$age_group_filter, "≥ 18 years"),
      "a single selection and a non-ASCII value survive")

cat("3. the state as the server builds it encodes to the recorded link\n")
# Inputs with nothing selected are NULL, the date range is character.
built <- list(status_filter = c("Ongoing", "Completed", "Withdrawn", "Administrative", "Unknown"),
              register_filter = c("EUCTR", "CTIS"), date_range = c("2004-05-13", "2026-12-15"),
              organ_class_filter = NULL, condition_filter = NULL, country_filter = NULL,
              phase_filter = NULL, pip_filter = "All", orphan_filter = "All", covid_filter = "All",
              age_group_filter = "< 18 years", sponsor_filter = c("GSK", "Novartis", "Roche"),
              text_search = "", product_search = NULL, mononational_filter = FALSE)
check(identical(names(built), app$FILTER_KEYS), "the hand-built state has the filter keys")
check(identical(app$encode_filter_state(built),
                sub("^\\?f=", "", readLines(file.path(dir, "multi_sponsor.url.txt"))[1])),
      "multi_sponsor: built from input values, it encodes to the recorded link byte for byte")

cat("4. older links, without the newer keys\n")
# Before COVID-19, orphan, product and single-country filters existed.
old <- list(status_filter = c("Ongoing", "Completed"), register_filter = "EUCTR",
            date_range = c("2010-01-01", "2020-12-31"), organ_class_filter = NULL,
            condition_filter = NULL, country_filter = "Belgium", phase_filter = NULL,
            pip_filter = "Yes", age_group_filter = "< 18 years", sponsor_filter = NULL,
            text_search = "asthma")
old_f <- base64enc::base64encode(charToRaw(jsonlite::toJSON(old, auto_unbox = TRUE)))
s_old <- app$decode_filter_state(old_f)
check(identical(names(s_old), names(old)) && is.null(s_old$covid_filter) && is.null(s_old$mononational_filter),
      "an old link decodes with only its own keys; the newer ones are absent (NULL)")
check(identical(s_old$register_filter, "EUCTR") && identical(s_old$country_filter, "Belgium"),
      "its values come back")
check(identical(app$encode_filter_state(s_old), old_f), "and it re-encodes unchanged")
d <- tibble::tibble(`_id` = paste0("t", 1:3), status = c("Ongoing", "Completed", "Ongoing"),
                    register = "EUCTR", first_registration_date = as.Date("2015-06-01"),
                    analysis_year = 2015L, MEDDRA_organ_class = NA_character_,
                    MEDDRA_term = c("Asthma", "Asthma", "Eczema"), Member_state = c("Belgium", "Belgium", "France"),
                    phase = "Phase II", has_PIP = c("Yes", "Yes", "No"), is_orphan = "No", is_covid19 = "No",
                    age_group = "Paediatric", n_countries = 1L, sponsor_label = "A", substance_label = "X",
                    Full_title = "t", DIMP_product_name = "p", DIMP_inn_name = NA_character_,
                    trial_identifiers = NA_character_, CT_number = paste0("CT", 1:3))
r <- tryCatch(app$apply_trial_filters(d, s_old)$`_id`, error = function(e) conditionMessage(e))
check(identical(r, c("t1", "t2")), sprintf("an old state filters the table; absent keys filter nothing (%s)",
                                         paste(r, collapse = ",")))
rep <- app$report_filter_values(s_old)
check(identical(rep$orphan, "All") && identical(rep$covid19, "All") && identical(rep$product, "All") &&
        identical(rep$mononational, "All") && identical(rep$country, "Belgium"),
      "the reports show 'All' for the keys an old state lacks")

cat("5. a broken link is an error the caller catches\n")
bad <- tryCatch({ app$decode_filter_state("not base64 json!"); "no error" }, error = function(e) "error")
check(identical(bad, "error"), "decode_filter_state() stops on a string that is not base64 JSON")

cat("\n")
if (length(failures)) { cat(sprintf("%d check(s) FAILED\n", length(failures))); quit(status = 1) }
cat("All checks passed.\n")
