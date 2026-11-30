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

cat("\n5. Member States that never authorised the trial (flaw 5)\n")
ms <- ctis_authorised_member_states(
  c("Germany / Belgium", "France", "Spain / Italy", NA),
  list(c(4L, 11L), 9L, 4L, NULL))
check(identical(ms$ms_kept[1], "Germany"), "a Member State with 'Not authorised' (11) is dropped")
check(identical(ms$ms_kept[2], ""), "an expired-only application keeps no country")
check(is.na(ms$ms_kept[3]), "misaligned names and codes: NA, so the register's list is kept")
check(identical(ms$ms_status[1], "Germany: 4 / Belgium: 11"), "each country's status is kept beside it")

cat("\n6. EudraCT record choice and age flags (flaw 6)\n")
pk <- pick_euctr_record(
  id            = c("2019-000001-11-DE", "2019-000001-11-FR", "2019-000001-11-BE",
                    "2020-000002-22-NL", "2020-000002-22-AT"),
  trial_base_id = c(rep("2019-000001-11", 3), rep("2020-000002-22", 2)),
  x6            = c("2019-03-01", "2019-01-10", "2021-02-01", "2020-05-01", "2020-02-01"))
check(identical(pk$`_id`[pk$trial_base_id == "2019-000001-11"], "2019-000001-11-FR"),
      "the first-entered record is kept, even when a Belgian record exists")
check(identical(pk$`_id`[pk$trial_base_id == "2020-000002-22"], "2020-000002-22-AT"),
      "the same rule for every trial, not a random pick")
pk2 <- pick_euctr_record(c("2021-000004-44-NL", "2021-000004-44-BE"), rep("2021-000004-44", 2), c(NA, NA))
check(identical(pk2$`_id`, "2021-000004-44-BE"), "no entry dates: lowest _id")
au <- euctr_age_union(c("A", "A", "B"), c("No", "Yes", NA), c("Yes", "Yes", "true"), c(NA, NA, "No"))
check(identical(au$f11_any, c(TRUE, FALSE)), "under-18: any country record saying yes")
check(identical(au$f12_any, c(TRUE, TRUE)) && identical(au$f13_any, c(FALSE, FALSE)),
      "adult flags: union too")

cat("\n7. residual cross-register duplicates (flaw 11)\n")
t1 <- "A randomised double-blind placebo controlled phase three study of drug X in children with disease Y"
rd <- find_residual_duplicates(
  id       = c("2019-000001-11-BE", "2023-500001-01-00", "2018-000002-22-DE", "2023-500002-02-00",
               "2017-000003-33-FR", "2023-500003-03-00"),
  register = c("EUCTR", "CTIS", "EUCTR", "CTIS", "EUCTR", "CTIS"),
  title    = c(t1, toupper(t1), paste(t1, "two"), paste(t1, "two"), paste(t1, "three"), paste(t1, "three")),
  sponsor  = c("Acme NV / Other", "ACME nv", "Foo", "Bar", "Acme", "Acme"),
  inn      = c("DRUGX", "drugx", "A", "B", "C", "C"),
  euctr_end_status = c(NA, NA, NA, NA, "Completed", NA))
check(identical(rd$euctr_id, "2019-000001-11-BE"), "same title + same sponsor: the EUCTR copy is dropped")
check(!"2018-000002-22-DE" %in% rd$euctr_id, "same title, different sponsor and INNs: kept")
check(!"2017-000003-33-FR" %in% rd$euctr_id, "a trial declared completed in EudraCT is not the CTIS one")

cat("\n8. sites outside the EEA (flaw 9)\n")
ne <- euctr_non_eea_union(c("A", "A", "B", "C"), c("FALSE", "TRUE", "FALSE", NA), c(NA, NA, "FALSE", NA))
check(identical(ne$euctr_non_eea, c(TRUE, FALSE, NA)), "EUCTR: any country record with sites outside the EEA")
check(identical(derive_non_eea_sites(c("EUCTR", "CTIS", "CTIS", "CTIS"), c(TRUE, NA, NA, NA), c(NA, 120, 0, NA)),
                c("Yes", "Yes", "No", "Unknown")),
      "CTIS: rest-of-world planned > 0")

cat("\n9. EudraCT status from all country records (flaws 6 and 7)\n")
st <- derive_euctr_status(c("Completed / GB - no longer in EU/EEA", "Ongoing", "Prematurely Ended / Ongoing",
                            "GB - no longer in EU/EEA / Trial now transitioned", NA, "Not Authorised",
                            "Restarted / Temporarily Halted"))
check(identical(st[1], "Completed"), "ended in one country beats a UK administrative record")
check(identical(st[2], "Unknown"), "EudraCT-only and still 'Ongoing': unknown, not ongoing")
check(identical(st[3], "Completed"), "ended somewhere, stale 'Ongoing' elsewhere: Completed")
check(identical(st[4], "Administrative"), "only administrative records: Administrative")
check(identical(st[5], "Unknown"), "no status at all: Unknown (was filled in as Ongoing)")
check(identical(st[6], "Not Authorised"), "refused only: Not Authorised")
check(identical(st[7], "Unknown"), "restarted / halted: also stale")
st2 <- derive_euctr_status(c("Ended / Ongoing", "Completed / Authorised", "Ongoing / Under evaluation",
                             "Suspended by CA", "Revoked"))
check(identical(st2[1], "Completed"), "a CTIS 'Ended' counts as an end")
check(identical(st2[2], "Ongoing"), "running in CTIS after transition: Ongoing, even if a country completed")
check(identical(st2[3], "Ongoing"), "a CTIS status beats a stale EudraCT 'Ongoing'")
check(identical(st2[4], "Unknown"), "Suspended by CA on a EudraCT-only trial: stale")
check(identical(st2[5], "Not Authorised"), "revoked: Not Authorised")

cat("\n10. population denominators by year (flaw 14)\n")
by <- data.frame(country = "Belgium", year = 2004:2006, child_pop = c(2200, 2240, 2300), total_pop = 10000)
st <- data.frame(country = c("Belgium", "United States"), child_pop = c(9999, 73000),
                 total_pop = c(1, 340000), adult_pop = c(1, 267000))
pl <- population_lookup(c("Belgium", "Belgium", "Belgium", "United States"), c(2005, 2010, NA, 2005),
                        "child_pop", by, st)
check(identical(pl, c(2240, 2300, 2300, 73000)),
      "the trial's own year; nearest year outside the table; static table for other countries")
check(identical(population_lookup("Belgium", 2004, "adult_pop", by, st), 7800),
      "adults = total minus children")
ep <- effective_population(c("Belgium", "Belgium"), c(2004, 2006), "child_pop", by, st)
check(isTRUE(all.equal(2 / (ep$pop / 1000), 1000 / 2200 + 1000 / 2300)),
      "effective population reproduces the sum of per-trial rates")

cat("\n11. flags behind the 2021 registry spike (flaw 20)\n")
check(identical(is_covid19_trial(c("Vaccine against SARS-CoV-2", "Asthma in children", NA),
                                 c(NA, "Asthma", "COVID-19")), c(TRUE, FALSE, TRUE)),
      "COVID-19 from the title or the MedDRA term")
check(identical(late_first_eea_record(
  c("EudraCT first entry", "EudraCT first entry", "EudraCT first entry (transitioned)", "CTIS first submission"),
  c(2021L, 2020L, 2022L, 2023L),
  c("2017-000001-11", "2018-000002-22", "2019-000003-33", NA)), c(TRUE, FALSE, TRUE, NA)),
  "first EEA record >= 3 years after the EudraCT number; not applicable outside EudraCT")

cat("\n12. transitioned trials keep their CTIS record (dedup gap)\n")
tw <- ctis_twins_for_euctr(
  kept_euctr_ids          = c("2019-000001-11-DE", "2018-000002-22-FR", "2017-000003-33-BE"),
  ctis_ids                = c("2024-500001-01-00", "2024-500001-01-01", "2024-500002-02-00",
                              "2025-500003-03-00", "2024-500009-09-00"),
  ctis_transition_numbers = c("2019-000001-11", "2019-000001-11", "2018-000002-22",
                              "2018-000002-22", NA))
check(identical(tw$ctis_id[tw$euctr_id == "2019-000001-11-DE"], "2024-500001-01-01"),
      "the latest CTIS version replaces the EUCTR record, whatever its status")
check(setequal(tw$ctis_id[tw$euctr_id == "2018-000002-22-FR"], c("2024-500002-02-00", "2025-500003-03-00")),
      "a trial split into two CTIS trials keeps both")
check(!"2017-000003-33-BE" %in% tw$euctr_id, "no CTIS twin: the EUCTR record stays")

if (length(failures)) {
  cat(sprintf("\n%d check(s) failed.\n", length(failures)))
  quit(save = "no", status = 1L)
}
cat("\nAll checks passed.\n")
