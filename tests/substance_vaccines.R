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
source(pp("helper_scripts", "llm_norm", "registry.R"))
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
ch <- read_csv(file.path(V2, "chembl_cache.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
write_csv(bind_rows(ch, tibble(alias_clean = c("penicillin g", "estriol", "vasopressin"),
                               substance_clean = c("penicillin g", "estriol", "vasopressin"),
                               alias_type = "chembl_synonym", source = "chembl")), file.path(V2, "chembl_cache.csv"))
write_csv(tibble(substance_clean = c("penicillin g", "estriol", "vasopressin"),
                 inn_clean = c("benzylpenicillin", "estriol succinate", "vasopressin injection")),
          file.path(V2, "chembl_inn_cache.csv"))
write_csv(tibble(`_id` = c("t1", "t2", "t3", "t4", "t5", "t6", "t7"),
                 raw_substance = c("Gardasil", "Gardasil 9", "Keytruda", "Paracetamol", "Penicillin G", "Estriol", "Vasopressin")),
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
eu <- read_csv(file.path(V2, "eu_renames.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
check(canon_of("Penicillin G") == "Benzylpenicillin" && tolower(canon_of("Estriol")) == "estriol" &&
        tolower(canon_of("Vasopressin")) == "vasopressin" && "Benzylpenicillin" %in% eu$to,
      "EU name for a ChEMBL name without a USAN tag; a preparation or a salt 'INN' is not a rename; logged in eu_renames.csv")
unlink(tmp, recursive = TRUE)

cat("\n== V1: vaccine rules and products ==\n")
source(pp("helper_scripts", "substance_norm_pipeline_v2", "vaccine.R"))
VR <- vaccine_rules_read(pp("helper_scripts", "substance_norm_pipeline_v2", "vaccine_rules.csv"))
VP <- vaccine_products_read(pp("helper_scripts", "substance_norm_pipeline_v2", "vaccine_products.csv"))
vc <- function(x, raw = NULL) {
  r <- vaccine_classify(x, raw, VR, VP)
  setNames(r$canonical[match(x, r$raw_substance)], x)
}
must <- c(
  "PNEUMOCOCCAL POLYSACCHARIDE SEROTYPE 19A CONJUGATED TO CRM197" = "Pneumococcal polysaccharide serotype 19A",
  "Pneumococcal polysaccharide serotype 19F" = "Pneumococcal polysaccharide serotype 19F",
  "PNEUMOCOCCAL POLYSACCHARIDE SEROTYPE 23 F CONJ. TO PROTEIN D" = "Pneumococcal polysaccharide serotype 23F",
  "NEUMOCOCO ANTIGENO POLISACARIDO CAPSULAR SEROTIPO 6B" = "Pneumococcal polysaccharide serotype 6B",
  "PS-TT for serotype 18C" = "Pneumococcal polysaccharide serotype 18C",
  "N. meningitidis serogroup Y polysaccharide PSY conjugated to tetanus toxoid TT" = "Neisseria meningitidis serogroup Y polysaccharide",
  "Meningococcal group W135 oligosaccharide" = "Neisseria meningitidis serogroup W polysaccharide",
  "Neisseria meningitidis group C polysaccharide conjugated to tetanus toxoid carrier protein" = "Neisseria meningitidis serogroup C polysaccharide",
  "Recombinant Neisseria meningitidis group B NHBA fusion protein" = "Neisseria meningitidis neisserial heparin binding antigen",
  "Purified pertussis toxoid PT" = "Bordetella pertussis toxin",
  "Filamentous Haemagglutinin FHA" = "Bordetella pertussis filamentous hemagglutinin",
  "Pertactin" = "Bordetella pertussis pertactin autotransporter",
  "Haemophilus influenzae type b polysaccharide PRP conjugated to tetanus toxoid TT" = "Haemophilus influenzae type b polysaccharide",
  "Purified diphtheria toxoid D" = "Diphtheria toxoid",
  "TOXOIDE TETANICO" = "Tetanus toxoid",
  "Hepatitis B virus surface antigen recombinant S protein" = "Hepatitis b surface antigen",
  "Inactivated Type 3 poliovirus Saukett" = "Poliovirus type 3 (inactivated)",
  "VIRUS POLIO TIPO III" = "Poliovirus type 3 (inactivated)",
  "Poliovirus types 1, 2 and 3, inactivated" = "Poliovirus vaccine inactivated",
  "Polio Sabin Mono Two" = "Poliovirus type 2 (live, oral)",
  "HPV type 58 L1 protein" = "Human papillomavirus type 58 L1 protein",
  "Haemagglutinin from B/Malaysia/2506/2004" = "Influenza b virus hemagglutinin",
  "Haemagglutinin strain B" = "Influenza b virus hemagglutinin",
  "Yamagata - like virus antigen" = "Influenza b virus hemagglutinin",
  "H3N2-LIKE VIRUS ANTIGEN" = "Influenza a virus hemagglutinin",
  "A/California/7/2009 H1N1pdm09-like strain" = "Influenza a virus hemagglutinin",
  "An A/New Caledonia/20/99 H1N1-like virus, A/California/7/2004 H3N2-like virus, B/Shanghai/361/2002" = "Influenza virus vaccine",
  "FLUAD-H5N1" = "Influenza a virus hemagglutinin (H5N1)",
  "Live attenuated measles virus Schwarz strain" = "Measles virus, live attenuated",
  "Live attenuated rubella vaccine, RA 27/3 strain" = "Rubella virus, live attenuated",
  "Morbilli, combinations with parotitis and rubella, live attenuated" =
    "Measles virus, live attenuated|Mumps virus, live attenuated|Rubella virus, live attenuated",
  "Clostridium botulinum type A toxin - haemagglutinin complex" = "Botulinum toxin type a",
  "Salmonella Typhi Ty21a" = "Salmonella typhi, live attenuated",
  "Gardasil" = "epar:gardasil", "Gardasil 9 suspension for injection" = "epar:gardasil 9",
  "Prevenar 13" = "epar:prevenar 13", "Prevenar 20" = "epar:prevenar 20 (previously apexxnar)",
  "Prevenar" = "epar:prevenar",
  "Boostrix" = "Bordetella pertussis filamentous hemagglutinin|Bordetella pertussis pertactin autotransporter|Bordetella pertussis toxin|Diphtheria toxoid|Tetanus toxoid",
  "Comirnaty" = "Tozinameran", "COVID-19 Vaccine Moderna" = "Elasomeran", "BOTOX 100 Allergan Units" = "Onabotulinumtoxina")
got <- vc(names(must))
bad <- names(must)[is.na(got) | got != must]
check(!length(bad), sprintf("%d vaccine strings land on their component/product%s", length(must),
                            if (length(bad)) paste0(" (wrong: ", paste(bad, collapse = "; "), ")") else ""))
apart <- list(c("Pneumococcal polysaccharide serotype 19A", "Pneumococcal polysaccharide serotype 19F"),
              c("Pneumococcal polysaccharide serotype 6A", "Pneumococcal polysaccharide serotype 6B"),
              c("Neisseria meningitidis serogroup Y polysaccharide", "Neisseria meningitidis serogroup C polysaccharide"),
              c("Haemagglutinin from A", "Haemagglutinin from B"), c("Gardasil", "Gardasil 9"),
              c("Prevenar 13", "Prevenar 20"), c("Inactivated poliovirus type 1", "Inactivated poliovirus type 3"))
check(all(vapply(apart, function(p) { g <- vc(p); !anyNA(g) && g[[1]] != g[[2]] }, logical(1))),
      "look-alikes stay apart: 19A/19F, 6A/6B, Y/C, flu A/B, Gardasil/9, Prevenar 13/20, polio 1/3")
never <- c("Platelet-rich plasma PRP", "PRP autologo", "Radio-Flu 0,1 - 4 GBq", "HPV16 E6", "SLP-HPV-01",
           "CHADOX1.HTI", "adeno-associated virus, serotype 9 (AAV9)", "HRV", "Comirnaty Omicron XBB.1.5 30 micrograms",
           "Botox type A, Dysport type A, Xeomin type A, Neurobloc", "Measles virus encoding NIS",
           "Hepatitis B immune globulin", "California", "2004")
got <- vc(never)
check(all(is.na(got)), paste0("not vaccines, lists or variants are not placed",
                              if (any(!is.na(got))) paste0(" (placed: ", paste(never[!is.na(got)], collapse = "; "), ")") else ""))
flu <- tibble(`_id` = c("f1", "f1", "f1", "x1"), raw_substance = c("Haemagglutinin from B/Malaysia/2506/2004", "California",
                                                                  "2004", "Wisconsin"))
g <- vc(c("California", "2004", "Wisconsin"), flu)
check(identical(unname(g), c("Influenza virus vaccine", "REJECT", NA)),
      "a strain place in an influenza trial is the influenza vaccine, a bare year is rejected, a place without influenza is left")

cat("\n== V2: lists, valencies, generic names (pilot 2026-12-07) ==\n")
pn <- function(...) paste(sprintf("Pneumococcal polysaccharide serotype %s", c(...)), collapse = "|")
hp <- function(...) paste(sprintf("Human papillomavirus type %s L1 protein", c(...)), collapse = "|")
lists <- c(
  "23 srotypes pneumococciques: 1, 2, 3, 4, 5, 6B, 7F, 8, 9N, 9V, 10A, 11A, 12F, 14, 15B, 17F, 18C, 19A, 19F, 20, 22F, 23F, 33F" =
    pn(1, "10A", "11A", "12F", 14, "15B", "17F", "18C", "19A", "19F", 2, 20, "22F", "23F", 3, "33F", 4, 5, "6B", "7F", 8, "9N", "9V"),
  "PS-PD for serotypes1,3,4,6B,7F,9V,14,23F PS-TT for 18CPS-DT for 19F" = pn(1, 14, "18C", "19F", "23F", 3, 4, "6B", "7F", "9V"),
  "PS-PD for serotypes 1,4,5,6B,7F,9V14,23F PS-TT for 18C,PS-DT for 19F" = pn(1, 14, "18C", "19F", "23F", 4, 5, "6B", "7F", "9V"),
  "Pneumococcal polysaccharide serotype 1, 3, 4 and 6A conjugated to the CRM197 carrier protein and adsorbed on aluminium phosphate 0.125 mg aluminium" =
    pn(1, 3, 4, "6A"),
  "Mixture of 7 pnemococcal CRM 197 conjugate serotypes 4, 6B, 9V, 14, 18C, 19F,23F" = pn(14, "18C", "19F", "23F", 4, "6B", "9V"),
  "Human Papilloma virus type 6, 11,16 and 18 L1 protein adsorbed on amorphous aluminium" = hp(11, 16, 18, 6),
  "HUMAN PAPILLOMAVIRUS VACCINE TYPES 6, 11, 16, 18 RECOMBINANT, ADSORBED" = "epar:gardasil",
  "Prophylactic HPV-16/18 L1 vaccine adjuvanted with AS04" = "epar:cervarix",
  "Human Papillomavirus Quadrivalent Types 6, 11, 16, and 18 Vaccine, Recombinant" = "epar:gardasil",
  "13-valent pneumococcal conjugate vaccine" = "epar:prevenar 13",
  "PNEUMOCOCCAL POLYSACCHARIDE CONJUGATE VACCINE 13-VALENT, ADSORBED" = "epar:prevenar 13",
  "7-valent Pneumocoocal Conjugate Vaccine" = "epar:prevenar",
  "10-valent Streptococcus pneumoniae conjugate vaccine" = "epar:synflorix",
  "PNEUMOCOCCAL CONJUGATE VACCINE" = "Pneumococcal vaccine", "Pneumococcal Polysaccharide" = "Pneumococcal vaccine",
  "MENINGOCOCCAL VACCINE" = "Meningococcal vaccine", "Covid-19 vaccine" = "COVID-19 vaccine",
  "HUMAN PAPILLOMAVIRUS VACCINE" = "Human papillomavirus vaccine",
  "3 strain" = "REJECT", "B Strain" = "REJECT",
  "Polisaccaride pneumococcico sierotipo 19A" = "Pneumococcal polysaccharide serotype 19A",
  "Toxoide diftrico" = "Diphtheria toxoid",
  # brand-less DTP-family combinations (pilot 2026-12-09)
  "DIPHTHERIA, TETANUS, PERTUSSIS vaccine" = "Diphtheria toxoid|Pertussis vaccine|Tetanus toxoid",
  "DIPHTHERIA, TETANUS, PERTUSSIS ACELLULAR, COMPONENT, HEPATITIS B RDNA, POLIOMYELITIS INACT. AND HAEMOPHILUS TYPE B CONJUGATE VACCINE ADSORBED" =
    "Diphtheria toxoid|Haemophilus influenzae type b polysaccharide|Hepatitis b surface antigen|Pertussis vaccine|Poliovirus vaccine inactivated|Tetanus toxoid",
  "Diphtheria toxoid, tetanus toxoid, pertussis toxoid, filamentous haemagglutinin, pertactin" =
    "Bordetella pertussis filamentous hemagglutinin|Bordetella pertussis pertactin autotransporter|Bordetella pertussis toxin|Diphtheria toxoid|Tetanus toxoid",
  "Tdap vaccine booster" = "Diphtheria toxoid|Pertussis vaccine|Tetanus toxoid")
got <- vc(names(lists))
bad <- names(lists)[is.na(got) | got != lists]
check(!length(bad), sprintf("%d lists/valencies/generic strings are read exactly%s", length(lists),
                            if (length(bad)) paste0(" (wrong: ", paste(substr(bad, 1, 50), collapse = "; "), ")") else ""))
never2 <- c("RECOMBINANT OSPA TYPE 1/2 ANTIGEN CONTAINING PROTECTIVE ELEMENTS FROM SEROTYPE 1 AND 2",
            "AAV serotype 2 and 9", "Dengue serotypes 1, 2, 3 and 4", "11-valent Streptococcus pneumoniae conjugate vaccine",
            "Pneumococcal 21-valent Conjugate Vaccine", "Pneumococcal polysaccharide-Protein D conjugates", "HPV16 E6/E7 peptides",
            "111In-DTPA-octreotide", "CHX A-DTPA anti-CD66 antibody")
got <- vc(never2)
check(all(is.na(got)), paste0("other serotype lists, unknown valencies and carrier-only strings are left to the model",
                              if (any(!is.na(got))) paste0(" (placed: ", paste(never2[!is.na(got)], collapse = "; "), ")") else ""))
check(any(grepl("Pneumococcal polysaccharide serotype <serotype/type>", vaccine_prompt_patterns(VR), fixed = TRUE)) &&
        !grepl("{list:", vaccine_prompt_patterns(VR), fixed = TRUE),
      "the prompt shows a list rule as its component pattern")
check(!grepl("{combo:", vaccine_prompt_patterns(VR), fixed = TRUE), "the prompt shows the DTP rule as its components")
regc <- registry_empty()
for (cn in c("Diphtheria toxoid", "Tetanus toxoid", "Pneumococcal polysaccharide serotype 18C"))
  regc <- registry_add(regc, canonical = cn, confidence = 1, decided_by = "registry", model_id = "chembl+epar")$registry
sn <- snap_names(c("diphtheria toxoid|Tetanus toxoid|bordetella pertussis antigens",
                   "pneumococcal polysaccharide serotype 18c|pneumococcal polysaccharide serotype 4"),
                 snap_index(regc))
check(identical(sn$target, c("Bordetella pertussis antigens|Diphtheria toxoid|Tetanus toxoid",
                             "Pneumococcal polysaccharide serotype 18C|pneumococcal polysaccharide serotype 4")),
      "a minted combination takes the registry's spelling of each component it knows")

cat("\n== V3: A_resolve places vaccines before the model ==\n")
tmp <- tempfile("su_vax3_"); dir.create(tmp)
V2 <- file.path(tmp, "v2"); DATA <- file.path(tmp, "data"); dir.create(V2); dir.create(DATA)
write_csv(tibble(alias_clean = c("gardasil", "gardasil 9"), substance_clean = c(hpv4, hpv9),
                 alias_type = "ema_product_name", source = "epar"), file.path(V2, "epar_cache.csv"))
write_csv(tibble(alias_clean = c("pertactin autotransporter", "diphtheria toxoid", "paracetamol"),
                 substance_clean = c("bordetella pertussis pertactin autotransporter", "diphtheria toxoid", "paracetamol"),
                 alias_type = "chembl_synonym", source = "chembl"), file.path(V2, "chembl_cache.csv"))
raw3 <- tibble(`_id` = c("t1", "t1", "t2", "t3", "t3", "t3", "t4", "t5", "t6"),
               raw_substance = c("PNEUMOCOCCAL POLYSACCHARIDE SEROTYPE 19A CONJUGATED TO CRM197",
                                 "Pneumococcal polysaccharide serotype 19F", "Pertactin",
                                 "Haemagglutinin from B/Malaysia/2506/2004", "California", "2004",
                                 "Gardasil 9 suspension for injection", "Wisconsin", "Paracetamol"))
write_csv(raw3, file.path(DATA, "trial_substances_raw.csv"))
out <- system2("Rscript", c(pp("helper_scripts", "substance_norm_pipeline_v2", "A_resolve.R"), "--force"),
               env = c(paste0("SUBSTANCE_V2_DIR=", V2), paste0("DATA_DIR=", DATA)), stdout = TRUE, stderr = TRUE)
asg <- read_csv(file.path(V2, "assignments.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
reg <- read_csv(file.path(V2, "registry.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
res <- read_csv(file.path(DATA, "substance_residue.csv"), show_col_types = FALSE)
rej <- read_csv(file.path(DATA, "substance_rejected.csv"), show_col_types = FALSE)
fam <- read_csv(file.path(V2, "vaccine_families.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
row_of <- function(s) asg[match(s, asg$raw_substance), ]
canon_of <- function(s) reg$canonical[match(row_of(s)$entity_id, reg$entity_id)]
v <- asg |> filter(model_id == "vaccine_rules")
check(nrow(v) == 5L && all(v$decided_by == "registry") && all(v$channel %in% c("vaccine_rule", "vaccine_product")),
      "five vaccine strings are placed with registry standing (protected from every model pass)")
check(row_of("Gardasil 9 suspension for injection")$model_id == "chembl+epar",
      "an exact EPAR product match comes first; the vaccine step only sees what it left")
check(canon_of("PNEUMOCOCCAL POLYSACCHARIDE SEROTYPE 19A CONJUGATED TO CRM197") == "Pneumococcal polysaccharide serotype 19A" &&
        canon_of("Pneumococcal polysaccharide serotype 19F") == "Pneumococcal polysaccharide serotype 19F",
      "19A and 19F are two entities")
check(row_of("Pertactin")$entity_id == reg$entity_id[tolower(reg$canonical) == "bordetella pertussis pertactin autotransporter"][1] &&
        !any(reg$model_id %in% "vaccine_rules" & grepl("pertactin", reg$canonical, ignore.case = TRUE)),
      "a rule reuses the registry's existing entity instead of minting a synonym")
check(grepl("types 6, 11", canon_of("Gardasil 9 suspension for injection")), "the product brand lands on its EPAR product")
check(canon_of("California") == "Influenza virus vaccine" && "Wisconsin" %in% res$raw_substance &&
        grepl("strain fragment", rej$reason[rej$raw_substance == "2004"]),
      "influenza context: the place is placed, a place without context goes to the model, the year is rejected")
pc <- fam$family[fam$entity_id == row_of("Pneumococcal polysaccharide serotype 19F")$entity_id]
check(identical(pc, "Pneumococcal vaccine") && nrow(fam) >= 5L, "vaccine_families.csv tags each vaccine entity")
check(any(grepl("=== vaccines: 5 strings", out)), "A_resolve reports the vaccine step")

cat("\n== V4: E_emit writes the families the app can group by ==\n")
eo <- system2("Rscript", pp("helper_scripts", "substance_norm_pipeline_v2", "E_emit.R"),
              env = c(paste0("SUBSTANCE_V2_DIR=", V2), paste0("DATA_DIR=", DATA)), stdout = TRUE, stderr = TRUE)
fo <- read_csv(file.path(DATA, "substance_families.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
lab <- read_csv(file.path(DATA, "trial_substance_labels.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
check(identical(names(fo), c("substance_label", "family")), "substance_families.csv has substance_label,family")
labs <- unique(unlist(strsplit(lab$substance_label, " / ", fixed = TRUE)))
check(all(fo$substance_label %in% labs), "every family row names a label the app shows")
fam_of <- function(l) fo$family[tolower(fo$substance_label) == tolower(l)]
check(identical(fam_of("Pneumococcal polysaccharide serotype 19A"), "Pneumococcal vaccine") &&
        identical(fam_of("Influenza virus vaccine"), "Influenza vaccine") &&
        identical(fam_of("Bordetella pertussis pertactin autotransporter"), "Pertussis vaccine"),
      "components carry their family")
check(identical(fam_of(hpv9), "HPV vaccine"), "an exact EPAR product match gets its family from the strings assigned to it")
check(!length(fam_of("Paracetamol")), "a non-vaccine has no family")

cat("\n== V5: the vaccine mint ==\n")
cl <- tibble(raw_substance = c("a", "b", "c", "a", "d"),
             prompt_version = c("substance-mint-v3", "substance-mint-v4", "substance-mint-vaccine-v1",
                                "substance-mint-vaccine-v1", "substance-mint-v10"))
nv <- newest_prompt_versions(cl)
check(setequal(nv$prompt_version, c("substance-mint-v10", "substance-mint-vaccine-v1")) &&
        identical(sort(nv$raw_substance), c("a", "c", "d")),
      "newest version per prompt line, by number (v10 > v4); the vaccine line wins a shared string")
check(identical(vaccine_family_hint(c("PS-PD for serotypes 1, 4, 5", "Purified pertactin PRN", "B/Phuket/3073/2013-like strain",
                                      "Dendritic cell vaccine")),
                c("pneumococcal", "pertussis", "influenza", "other_vaccine")),
      "each vaccine string gets one coarse family for blocking")
pt <- vaccine_prompt_patterns(VR)
check(grepl("Pneumococcal polysaccharide serotype <serotype/type>", pt, fixed = TRUE) &&
        grepl("Bordetella pertussis pertactin autotransporter", pt, fixed = TRUE) && !grepl("REJECT|epar:", pt),
      "the prompt's name patterns come from vaccine_rules.csv")
HPCD <- file.path(tmp, "hpc"); dir.create(HPCD)
wl <- tibble(raw_substance = c("Pneumococcal 21-valent Conjugate Vaccine", "21-valent pneumococcal conjugate vaccine",
                               "Purified pertussis antigen batch X", "Purified pertussis antigen batch Y",
                               "VELCADE 1 mg powder", "Velcade 3.5 mg powder"),
             n_trials = c(3L, 2L, 2L, 1L, 4L, 2L))
write_csv(wl, file.path(tmp, "worklist.csv"))
env5 <- c(paste0("SUBSTANCE_V2_DIR=", V2), paste0("DATA_DIR=", DATA), paste0("LLM_HPC_DIR=", HPCD))
cm <- function(...) system2("Rscript", c(pp("helper_scripts", "substance_norm_pipeline_v2", "C_mint.R"), ...),
                            env = env5, stdout = TRUE, stderr = TRUE)
o1 <- cm("--vaccines", paste0("--only=", file.path(tmp, "worklist.csv")), "--hpc-export=tv")
o2 <- cm("--no-vaccines", paste0("--only=", file.path(tmp, "worklist.csv")), "--hpc-export=tg")
jv <- jsonlite::fromJSON(file.path(HPCD, "jobs", "tv", "job.json"))
jg <- jsonlite::fromJSON(file.path(HPCD, "jobs", "tg", "job.json"))
rq <- function(t) paste(readLines(file.path(HPCD, "jobs", t, "requests.jsonl")), collapse = "\n")
check(jv$prompt_version == "substance-mint-vaccine-v3" && grepl("ONE COMPONENT IS NOT THE VACCINE", jv$system) &&
        jg$prompt_version == "substance-mint-v4" && !grepl("ONE COMPONENT IS NOT THE VACCINE", jg$system),
      "--vaccines exports with the vaccine prompt, --no-vaccines with the general one")
check(grepl("21-valent", rq("tv")) && !grepl("VELCADE", rq("tv"), ignore.case = TRUE) &&
        grepl("VELCADE", rq("tg")) && !grepl("21-valent", rq("tg")),
      "vaccine strings go to the vaccine job only, the rest to the general job only")
users <- vapply(readLines(file.path(HPCD, "jobs", "tv", "requests.jsonl")),
                function(l) jsonlite::fromJSON(l)$user, character(1))
check(length(users) == 2L && !any(grepl("pneumococcal", users, ignore.case = TRUE) & grepl("pertussis", users, ignore.case = TRUE)),
      "one family per block: pneumococcal and pertussis strings are in different requests")
for (t in c("tv", "tg")) system2("python3", c(pp("tests", "llm_hpc_fake_answers.py"), file.path(HPCD, "jobs", t)), stdout = FALSE)
invisible(cm("--hpc-import=tv")); invisible(cm("--hpc-import=tg"))
mc <- read_csv(file.path(V2, "C_mint_clusters.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
check(setequal(unique(mc$prompt_version), c("substance-mint-vaccine-v3", "substance-mint-v4")) &&
        all(mc$prompt_version[grepl("valent", mc$raw_substance)] == "substance-mint-vaccine-v3") &&
        all(grepl("^vblk_", mc$block_id[mc$prompt_version == "substance-mint-vaccine-v3"])),
      "a vaccine job imports under the vaccine prompt version whatever flags are given")
om <- cm("--materialise")
a5 <- read_csv(file.path(V2, "assignments.csv"), show_col_types = FALSE, col_types = cols(.default = "c"))
check(any(grepl("using substance-mint-v4 \\+ substance-mint-vaccine-v3", om)) &&
        all(c("VELCADE 1 mg powder", "Pneumococcal 21-valent Conjugate Vaccine") %in% a5$raw_substance),
      "materialise keeps both prompt lines: general and vaccine strings are both assigned")
unlink(tmp, recursive = TRUE)

cat(sprintf("\n%s (%d failure%s)\n", if (!length(failures)) "ALL CHECKS PASSED" else "CHECKS FAILED",
            length(failures), if (length(failures) == 1L) "" else "s"))
quit(save = "no", status = if (length(failures)) 1L else 0L)
