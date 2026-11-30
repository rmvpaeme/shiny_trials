# Derived-column definitions (R/derive.R), checked on hand-built inputs.
#
#   Rscript tests/derive.R
#
# Sources R/derive.R only — never app.R — so it runs in seconds and cannot
# trigger a cache rebuild. Exit 0 = pass, 1 = fail.
#
# Each block names the flaw in manuscript/reanalysis/preprocessing_flaws.md it
# guards against.

suppressPackageStartupMessages({ library(dplyr); library(stringr) })
source("R/derive.R")

failures <- character()
check <- function(cond, msg) {
  if (isTRUE(cond)) cat(sprintf("  ok    %s\n", msg))
  else { cat(sprintf("  FAIL  %s\n", msg)); failures <<- c(failures, msg) }
}
D <- as.Date

cat("1. first registration: one definition across registers (flaw 1)\n")
# Trial A has three country records; BE was added last. The kept record is
# usually BE, which used to make 2021 the trial's year.
ids <- c("2019-000001-11-DE", "2019-000001-11-FR", "2019-000001-11-BE",
         "2020-000002-22-NL", "2018-000003-33-IT")
x6  <- c("2019-03-01", "2019-05-10", "2021-02-01", NA, "2018-12-30")
fe <- euctr_first_entry_by_trial(ids, x6)
check(identical(fe$euctr_first_entry[fe$trial_base_id == "2019-000001-11"], D("2019-03-01")),
      "earliest x6 over all country records, not the kept record's")
check(!"2020-000002-22" %in% fe$trial_base_id, "a trial whose only x6 is NA has no first entry")

out <- derive_first_registration(
  register                  = c("EUCTR", "EUCTR", "CTIS", "CTIS", "CTIS", "CTIS"),
  trial_base_id             = c("2019-000001-11", "2020-000002-22",
                                "2018-000003-33", "2017-000009-99",
                                "2023-500001-01", "2019-000001-11"),
  transition_eudract_number = c(NA, NA, "2018-000003-33", "2017-000009-99", NA,
                                "2021-000777-77 / 2019-000001-11"),
  ctis_submission_date      = D(c(NA, NA, "2023-06-01", "2023-07-01", "2023-08-15", "2024-01-01")),
  first_entry               = fe)
check(identical(out$analysis_year[1], 2019L), "EUCTR: year of the earliest country record")
check(identical(out$analysis_year[2], 2020L) && is.na(out$first_registration_date[2]),
      "EUCTR with no x6 at all: year from the EudraCT number, date NA")
check(identical(out$first_registration_date[3], D("2018-12-30")),
      "transitioned CTIS: EudraCT first entry, not the CTIS submission")
check(identical(out$analysis_year[4], 2017L) &&
        out$first_registration_source[4] == "EudraCT number year (no first-entry date)",
      "transitioned CTIS with no EUCTR record: EudraCT-number year, labelled as such")
check(identical(out$first_registration_date[5], D("2023-08-15")) &&
        out$first_registration_source[5] == "CTIS first submission",
      "CTIS-native: first CTIS submission")
check(identical(out$first_registration_date[6], D("2019-03-01")),
      "several transition numbers: the earliest first entry among them")
check(nrow(derive_first_registration(character(), character(), character(),
                                     as.Date(character()), fe)) == 0,
      "empty input gives an empty result")

cat("\n2. CTIS phases: every phase named, EUCTR format (flaw 4)\n")
# Every distinct trialPhase string in the CTIS download (Nov 2026).
ctis_phase <- c(
  "Therapeutic exploratory (Phase II)"                                = "Phase II",
  "Therapeutic confirmatory  (Phase III)"                             = "Phase III",
  "Therapeutic use (Phase IV)"                                        = "Phase IV",
  "Human Pharmacology (Phase I)-  Other"                              = "Phase I",
  "Human Pharmacology (Phase I)- First administration to humans"      = "Phase I",
  "Human Pharmacology (Phase I)- Bioequivalence Study"                = "Phase I",
  "Phase I and Phase II (Integrated)- Other"                          = "Phase I / Phase II",
  "Phase I and Phase II (Integrated)- First administration to humans" = "Phase I / Phase II",
  "Phase I and Phase II (Integrated)- Bioequivalence Study"           = "Phase I / Phase II",
  "Phase II and Phase III (Integrated)"                               = "Phase II / Phase III",
  "Phase III and phase IV (Integrated)"                               = "Phase III / Phase IV")
got <- map_ctis_phase(names(ctis_phase))
for (i in seq_along(ctis_phase))
  check(identical(got[i], unname(ctis_phase[i])),
        sprintf("%-66s -> %s", names(ctis_phase)[i], ctis_phase[i]))
check(is.na(map_ctis_phase(NA)) && is.na(map_ctis_phase("")), "missing stays NA")
check(identical(map_ctis_phase("Something new"), "Something new"),
      "an unrecognised string is kept, so it shows in the normalisation log")

cat("\n3. planned participants are worldwide in both registers (flaw 2)\n")
check(identical(sum_count_list(list(c(55L, 10L, 55L), NULL, NA)), c(120, NA, NA)),
      "per-MS counts are summed with repeats kept (55 + 10 + 55)")
pp <- planned_participants(
  register            = c("EUCTR", "CTIS", "CTIS", "CTIS"),
  euctr_f422          = c("300 / 300", NA, NA, NA),
  ctis_eea_sum        = c(NA, 218, NA, NA),
  ctis_total_enrolled = c(NA, 218, "138", NA),
  ctis_row            = c(NA, 704, NA, 50))
check(identical(pp$participants_planned[1], 300) && is.na(pp$participants_planned_eea[1]),
      "EUCTR: f422 is already worldwide")
check(identical(pp$participants_planned[2], 922) && identical(pp$participants_planned_eea[2], 218),
      "CTIS: EEA planned + rest of world")
check(identical(pp$participants_planned[3], 138), "CTIS: totalNumberEnrolled when the per-MS sum is missing")
check(is.na(pp$participants_planned[4]), "CTIS: rest of world alone is not a planned total")

cat("\n4. PIP and orphan: one meaning of No (flaw 3)\n")
pip <- derive_pip(
  c("EUCTR", "EUCTR", "EUCTR", "CTIS", "CTIS", "CTIS", "CTIS"),
  c("Yes", "No", NA, "EMEA-000000-PIP00-00", NA,
    "EMEA-003085-PIP01-21", "EMEA-000000-PIP00-00 / EMEA-001090-PIP02-21"))
check(identical(pip[1:3], c("Yes", "No", "Unknown")), "EUCTR: stated Yes/No, missing Unknown")
check(identical(pip[4], "No"), "CTIS: the placeholder PIP number alone is No")
check(identical(pip[5], "No"), "CTIS: no PIP listed is No")
check(identical(pip[6:7], c("Yes", "Yes")), "CTIS: a real PIP number is Yes, placeholder or not")
orph <- derive_orphan(
  register          = c("EUCTR", "EUCTR", "EUCTR", "CTIS", "CTIS", "CTIS"),
  euctr_d25         = c("No / Yes", "No / No", NA, NA, NA, NA),
  ctis_designation  = c(NA, NA, NA, "EU/3/11/939", NA, NA),
  ctis_has_products = c(NA, NA, NA, TRUE, TRUE, FALSE))
check(identical(orph, c("Yes", "No", "Unknown", "Yes", "No", "Unknown")),
      "orphan: any product Yes; CTIS products without a number are No")

if (length(failures)) {
  cat(sprintf("\n%d check(s) failed.\n", length(failures)))
  quit(save = "no", status = 1L)
}
cat("\nAll checks passed.\n")
