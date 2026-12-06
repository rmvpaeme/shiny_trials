#!/usr/bin/env Rscript
# Vaccine fixes that come before the vaccine step
# (PLANS/2026-12-06_substance_vaccine_step.md, R1-R3):
#
#   Rscript tests/substance_vaccines.R
#
#   R1  the trial export keeps influenza strains, isolates and ratios whole
#       (rejoin_slash_names) instead of splitting "A / California / 7 / 2004"
#       into the substances California, 7 and 2004
#   R2  clean_substance() keeps a slash that belongs to a name ("nz 98/254",
#       "a/victoria/4897/2022") instead of making it a combination separator;
#       caches cleaned before the fix are repaired (restore_name_slashes)
#   R3  A_resolve: an EPAR vaccine product beats a ChEMBL trade name, so
#       Gardasil and Gardasil 9 resolve to two different entities
# Synthetic fixtures in a temp dir; config/ and data/ are not touched.
suppressMessages({ library(dplyr); library(readr) })
root <- normalizePath(".")
pp <- function(...) file.path(root, ...)
failures <- character()
check <- function(cond, msg) {
  ok <- isTRUE(cond)
  cat(if (ok) "  ok    " else "  FAIL  ", msg, "\n", sep = "")
  if (!ok) failures <<- c(failures, msg)
}
source(pp("helper_scripts", "substance_norm_pipeline_v2", "substance_common.R"))
split_field <- function(x) strsplit(rejoin_slash_names(x), " / ", fixed = TRUE)[[1L]]

cat("\n== R1: the export keeps strain names whole ==\n")
f <- paste("Hemaglutinin strain A / New Caledonia / 20 / 99H1N1 / Haemagglutinin A / California / 7 / 2004 / H3N2",
           "/ Haemagglutini B / Shangai / 361 / 2002")
p <- split_field(f)
check(identical(p, c("Hemaglutinin strain A/New Caledonia/20/99H1N1", "Haemagglutinin A/California/7/2004 H3N2",
                     "Haemagglutini B/Shangai/361/2002")),
      "a real cache field gives three strains, not 13 fragments")
check(!any(c("California", "7", "2004", "H3N2", "Shangai") %in% p), "no place, number or subtype piece survives")
check(identical(split_field("A / SINGAPORE / GP1908 / 2015, IVR-180 / B / Phuket / 3073 / 2013"),
                c("A/SINGAPORE/GP1908/2015, IVR-180", "B/Phuket/3073/2013")),
      "an isolate code with letters (GP1908) and a two-strain field")
check(identical(split_field("Haemagglutinin from A / New Caledonia / 20 / 99 IVR-116 / Wisconsin / 67 / 2005 NYMCX-161 / Haemagglutinin from B / Malaysia / 2506 / 2004"),
                c("Haemagglutinin from A/New Caledonia/20/99 IVR-116", "Wisconsin/67/2005 NYMCX-161",
                  "Haemagglutinin from B/Malaysia/2506/2004")),
      "a strain listed without its type letter stays whole")
check(identical(split_field("A / Capecitabine / GEMCITABINE / VINORELBINE"),
                c("A", "Capecitabine", "GEMCITABINE", "VINORELBINE")),
      "drug arms that start with 'A' still split (no isolate number)")
check(identical(split_field("amoxicillin / clavulanic acid"), c("amoxicillin", "clavulanic acid")),
      "a real combination still splits")
check(identical(split_field("A / H1N1 - like virus antigen / B / Yamagata - like"),
                c("A", "H1N1 - like virus antigen", "B", "Yamagata - like")),
      "no place/isolate/year: left as it was (the vaccine step handles it)")
check(identical(split_field("Insuman Comb 25 / 75 / metformin"), c("Insuman Comb 25/75", "metformin")) &&
        identical(split_field("rubella RA 27 / 3 strain"), "rubella RA 27/3 strain") &&
        identical(split_field("OMV NZ98 / 254"), "OMV NZ98/254"),
      "a digit on both sides of the slash stays one name")
check(identical(split_field("ZK 283197 / 17beta-Estradiol"), c("ZK 283197", "17beta-Estradiol")) &&
        identical(split_field("Symbicort Turbohaler 160 / 4,5 microgr."), "Symbicort Turbohaler 160/4,5 microgr."),
      "a second substance that starts with a digit still splits")
check(identical(rejoin_slash_names(rejoin_slash_names(f)), rejoin_slash_names(f)), "re-joining is idempotent")

cat("\n== R2: clean_substance keeps name slashes ==\n")
check(clean_substance("Outer membrane vesicles from N. meningitidis group B (strain NZ 98/254)") ==
        "outer membrane vesicles from n. meningitidis group b (strain nz 98/254)",
      "an isolate keeps its slash")
check(clean_substance("A/Victoria/4897/2022 (H1N1)pdm09-like strain; B/Austria/1359417/2021-like strain") ==
        "a/victoria/4897/2022 (h1n1)pdm09-like strain|b/austria/1359417/2021-like strain",
      "two strains: slashes inside each, '|' between them")
check(clean_substance("amoxicillin/clavulanic acid") == "amoxicillin|clavulanic acid" &&
        clean_substance("paracetamol / codeine") == "paracetamol|codeine" &&
        clean_substance("A/Capecitabine/Gemcitabine") == "a|capecitabine|gemcitabine",
      "combinations still split")
check(clean_substance("Hydroxyethyl starch 130/0.4") == "hydroxyethyl starch 130/0.4", "a ratio keeps its slash")
old <- c("a|california|7|2009 (h1n1)pdm09|b|phuket|3073|2013-like strain", "rubella virus wistar ra 27|3 strain",
         "amoxicillin|clavulanic acid")
check(identical(restore_name_slashes(old),
                c("a/california/7/2009 (h1n1)pdm09|b/phuket/3073/2013-like strain",
                  "rubella virus wistar ra 27/3 strain", "amoxicillin|clavulanic acid")),
      "a cache cleaned before the fix is repaired, a real combination is not")
check(identical(clean_substance(clean_substance(old)), clean_substance(old)), "clean_substance is idempotent")
check(!names_one_component("Haemagglutinin strain B", "a/victoria/4897/2022 (h1n1)pdm09-like strain"),
      "a single strain is no longer read as a four-part combination")

cat("\n== R3: Gardasil and Gardasil 9 are two products ==\n")
tmp <- tempfile("su_vax_"); dir.create(tmp)
V2 <- file.path(tmp, "v2"); DATA <- file.path(tmp, "data"); dir.create(V2); dir.create(DATA)
hpv4 <- "human papillomavirus type 6 l1 protein|human papillomavirus type 11 l1 protein|human papillomavirus type 16 l1 protein|human papillomavirus type 18 l1 protein"
hpv9 <- "human papillomavirus vaccine [types 6, 11, 16, 18, 31, 33, 45, 52, 58] (recombinant, adsorbed)"
write_csv(tibble(alias_clean = c("gardasil", "gardasil 9", "keytruda"),
                 substance_clean = c(hpv4, hpv9, "pembrolizumab"),
                 alias_type = "ema_product_name", source = "epar"), file.path(V2, "epar_cache.csv"))
write_csv(tibble(alias_clean = c("gardasil", "gardasil 9", "human papillomavirus vaccine", "keytruda", "pembrolizumab",
                                 "paracetamol"),
                 substance_clean = c(rep("human papillomavirus, l1 protein virus-like particles", 3),
                                     "pembrolizumab", "pembrolizumab", "paracetamol"),
                 alias_type = c("trade_name", "trade_name", "chembl_synonym", "trade_name", "chembl_synonym",
                                "chembl_synonym"),
                 source = "chembl"), file.path(V2, "chembl_cache.csv"))
write_csv(tibble(`_id` = c("t1", "t2", "t3", "t4"), raw_substance = c("Gardasil", "Gardasil 9", "Keytruda", "Paracetamol")),
          file.path(DATA, "trial_substances_raw.csv"))
out <- system2("Rscript", c(pp("helper_scripts", "substance_norm_pipeline_v2", "A_resolve.R"), "--force"),
               env = c(paste0("SUBSTANCE_V2_DIR=", V2), paste0("DATA_DIR=", DATA)), stdout = TRUE, stderr = TRUE)
asg <- read_csv(file.path(V2, "assignments.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
reg <- read_csv(file.path(V2, "registry.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
canon_of <- function(s) reg$canonical[match(asg$entity_id[match(s, asg$raw_substance)], reg$entity_id)]
check(any(grepl("vaccine products: 2 ChEMBL trade-name row", out)), "the two ChEMBL vaccine trade names are dropped (logged)")
check(!is.na(canon_of("Gardasil")) && !is.na(canon_of("Gardasil 9")) && canon_of("Gardasil") != canon_of("Gardasil 9"),
      "Gardasil and Gardasil 9 resolve to two registry entities")
check(grepl("type 6 l1", canon_of("Gardasil"), ignore.case = TRUE) && grepl("types 6, 11", canon_of("Gardasil 9")),
      "each to its own EPAR product")
check(identical(tolower(canon_of("Keytruda")), "pembrolizumab"), "a non-vaccine brand is unaffected")
unlink(tmp, recursive = TRUE)

cat(sprintf("\n%s (%d failure%s)\n", if (!length(failures)) "ALL CHECKS PASSED" else "CHECKS FAILED",
            length(failures), if (length(failures) == 1L) "" else "s"))
quit(save = "no", status = if (length(failures)) 1L else 0L)
