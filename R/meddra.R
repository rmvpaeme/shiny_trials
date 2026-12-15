# MedDRA cleaning for prepare_trial_data(): the CTIS system-organ-class code
# lookup and the term / organ-class normalisers. Pure functions, no Shiny.

# ── EMA CTIS MedDRA SOC code lookup ──────────────────────────────────────────
ctis_soc_lookup <- c(
  "100000004848" = "Investigations",
  "100000004849" = "Cardiac disorders",
  "100000004850" = "Congenital, familial and genetic disorders",
  "100000004851" = "Blood and lymphatic system disorders",
  "100000004852" = "Nervous system disorders",
  "100000004853" = "Eye disorders",
  "100000004854" = "Ear and labyrinth disorders",
  "100000004855" = "Respiratory, thoracic and mediastinal disorders",
  "100000004856" = "Gastrointestinal disorders",
  "100000004857" = "Renal and urinary disorders",
  "100000004858" = "Skin and subcutaneous tissue disorders",
  "100000004859" = "Musculoskeletal and connective tissue disorders",
  "100000004860" = "Endocrine disorders",
  "100000004861" = "Metabolism and nutrition disorders",
  "100000004862" = "Infections and infestations",
  "100000004863" = "Injury, poisoning and procedural complications",
  "100000004864" = "Neoplasms benign, malignant and unspecified (incl cysts and polyps)",
  "100000004865" = "Surgical and medical procedures",
  "100000004866" = "Vascular disorders",
  "100000004867" = "General disorders and administration site conditions",
  "100000004868" = "Pregnancy, puerperium and perinatal conditions",
  "100000004869" = "Social circumstances",
  "100000004870" = "Immune system disorders",
  "100000004871" = "Hepatobiliary disorders",
  "100000004872" = "Reproductive system and breast disorders",
  "100000004873" = "Psychiatric disorders"
)

# Sentence-case a single term string, preserving short all-caps medical acronyms
# (HIV, COPD, ADHD, ...) that are ≤5 uppercase letters, optionally followed by
# digits/hyphens (HIV-1, CAR-T). Longer all-caps words (NERVOUS, SYSTEM) are
# treated as wrongly-cased and lowercased like any other word.
sentence_case_term <- function(s) {
  if (is.na(s) || s == "") return(s)
  words <- strsplit(s, " ")[[1]]
  acronym <- grepl("^[A-Z]{2,5}([-/][A-Z0-9]+)*$", words)
  lowered <- tolower(s)
  out     <- strsplit(lowered, " ")[[1]]
  out[1]  <- paste0(toupper(substr(out[1], 1, 1)), substr(out[1], 2, nchar(out[1])))
  out[acronym] <- words[acronym]
  paste(out, collapse = " ")
}

clean_meddra_term <- function(x) {
  if (is.na(x) || x == "") return(NA_character_)
  parts <- trimws(strsplit(x, " / ")[[1]])
  # American → MedDRA preferred British spelling (case-insensitive)
  parts <- gsub("hemophilia",    "haemophilia",    parts, ignore.case = TRUE)
  parts <- gsub("leukemia",      "leukaemia",      parts, ignore.case = TRUE)
  parts <- gsub("\\btumors?\\b", "tumour",         parts, ignore.case = TRUE, perl = TRUE)
  parts <- gsub("diarrhea",      "diarrhoea",      parts, ignore.case = TRUE)
  parts <- gsub("gastroesophag", "gastrooesophag", parts, ignore.case = TRUE)
  parts <- gsub("(?<![oO])esophag", "oesophag",    parts, ignore.case = TRUE, perl = TRUE)
  parts <- gsub("tyrosinemia",   "tyrosinaemia",   parts, ignore.case = TRUE)
  parts <- gsub("localized",     "localised",      parts, ignore.case = TRUE)
  # Roman numeral type notation → Arabic (IV before III before II before I)
  parts <- gsub("\\btype iv\\b",  "type 4", parts, ignore.case = TRUE)
  parts <- gsub("\\btype iii\\b", "type 3", parts, ignore.case = TRUE)
  parts <- gsub("\\btype ii\\b",  "type 2", parts, ignore.case = TRUE)
  parts <- gsub("\\btype i\\b",   "type 1", parts, ignore.case = TRUE)
  # Collapse staging / disease-state qualifiers to base pathology name.
  # Leading qualifier (space-separated only — "Relapsing-remitting MS" is untouched
  # because of the hyphen; "Refractory" excluded here since it can be a core disease
  # descriptor e.g. "Refractory hypertension").
  parts <- gsub(
    "^(metastatic|advanced|recurrent|relapsed|unresectable|locally advanced|progression of)\\s+",
    "", parts, ignore.case = TRUE, perl = TRUE)
  # Trailing qualifier (refractory safe to strip here — it follows the disease name)
  parts <- gsub(
    "\\s+(metastatic|recurrent|refractory|relapse|relapsed)$",
    "", parts, ignore.case = TRUE, perl = TRUE)
  # WHO clinical stage / NYHA class — run before generic stage so no residue remains
  parts <- gsub("\\s+WHO\\s+clinical\\s+stage\\s+\\w+", "", parts, ignore.case = TRUE)
  parts <- gsub("\\s+NYHA\\s+class\\s+\\w+",            "", parts, ignore.case = TRUE)
  # Trailing stage designation: "stage IV", "stage IIIB", "stage unspecified"
  # "End stage renal disease" is safe — "renal" is not a Roman/Arabic numeral.
  parts <- gsub(
    "\\s+stage\\s+([IVXivx0-9]+[A-Za-z]?|unspecified)(\\s.*)?$",
    "", parts, ignore.case = TRUE, perl = TRUE)
  parts <- trimws(parts)
  # Sentence-case: collapses all case variants into one canonical form
  parts <- vapply(parts, sentence_case_term, character(1))
  parts <- unique(trimws(parts[!is.na(parts) & parts != ""]))
  if (length(parts) == 0) NA_character_ else paste(parts, collapse = " / ")
}

clean_organ_class <- function(x) {
  if (is.na(x) || x == "") return(NA_character_)
  parts <- trimws(strsplit(x, " / ")[[1]])
  cleaned <- sapply(parts, function(p) {
    if (grepl("^[0-9]+ - ", p)) {
      sub("^[0-9]+ - ", "", p)                    # EUCTR: strip numeric prefix
    } else if (grepl("^[0-9]+$", trimws(p))) {
      lbl <- ctis_soc_lookup[trimws(p)]
      if (!is.na(lbl)) unname(lbl) else NA_character_ # CTIS: look up code
    } else {
      p
    }
  })
  # Normalise "unspecified incl cysts and polyps" (EUCTR) to canonical form with parens (CTIS)
  cleaned <- sub("unspecified incl cysts and polyps",
                 "unspecified (incl cysts and polyps)", cleaned, fixed = TRUE)
  cleaned <- vapply(cleaned, sentence_case_term, character(1))
  cleaned <- unique(trimws(cleaned[!is.na(cleaned)]))
  if (length(cleaned) == 0) NA_character_ else paste(cleaned, collapse = " / ")
}
