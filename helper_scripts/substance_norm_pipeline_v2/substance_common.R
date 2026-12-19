# Shared substance-string helpers for the v2 pipeline.
#
# The cleaning and candidate-ladder functions are ported UNCHANGED from v1's
# normalise_substances.R. They are the part of the old pipeline that worked, and
# every coverage number in PLANS/archive/substance-normalisation-v2.md was measured with
# them. Do not "improve" them without re-measuring: 68.6% of trial-substance
# pairs resolve through this ladder against ChEMBL alone.
#
# The junk filter is NOT ported. See below — v1's is a measured defect.

`%||%` <- function(a, b) if (!is.null(a)) a else b

suppressPackageStartupMessages({
  library(dplyr)
  library(stringr)
  library(stringi)
})

# ── Cleaning (v1, verbatim) ───────────────────────────────────────────────────

clean_alias <- function(x) {
  x |>
    str_to_lower() |>
    str_replace_all("[  ​‌‍]", " ") |>
    str_replace_all("[®™]", "") |>
    str_replace_all("[‘’]", "'") |>
    str_replace_all("[–—−]", "-") |>
    str_replace_all("\\s+", " ") |>
    str_squish()
}

# Combination separators normalise to "|". A combination product is one
# canonical, not an ambiguous alias — "amoxicillin|clavulanic acid" is a single
# substance label, and the app has displayed it that way since v1.
clean_substance <- function(x) {
  x |>
    clean_alias() |>
    str_replace_all("\\s*/\\s*", "|") |>
    str_replace_all("\\s*;\\s*", "|") |>
    str_replace_all("\\s*\\|\\s*", "|") |>
    str_squish() |>
    restore_name_slashes()
}

# Some slashes belong to a NAME, not between two substances: influenza strains
# ("a/california/7/2009 (h1n1)"), isolates and strains ("nz 98/254", "ra 27/3"),
# ratios ("hydroxyethyl starch 130/0.4"). clean_substance() turns every slash
# into the combination separator "|", which made "a|california|7|2009" look
# like a four-part combination to the snap, the one-component guard and the
# synonym audit. This puts those slashes back. It is idempotent, so it also
# repairs reference caches cleaned before the fix (A_resolve, D_consolidate).
#   - a strain: type letter A/B | place | isolate | 2- or 4-digit year
#   - any "|" with a digit on both sides
# The mint cache can hold more than one PROMPT LINE: the general mint
# ("substance-mint-v4") and the vaccine mint ("substance-mint-vaccine-v1"). A
# new version retires the older versions of ITS line only; versions compare by
# number (v10 > v4), never as text. A string minted by both lines keeps the
# vaccine line's answer. (A plain max() of the version strings kept only
# "substance-mint-vaccine-v1", because "a" sorts after "4", and silently
# dropped every general cluster.)
.prompt_line <- function(v) sub("-v[0-9]+$", "", v)
.prompt_num  <- function(v) suppressWarnings(as.integer(sub("^.*-v([0-9]+)$", "\\1", v)))
newest_prompt_versions <- function(cl, prefer = "substance-mint-vaccine") {
  if (!"prompt_version" %in% names(cl) || !nrow(cl)) return(cl)
  v <- unique(stats::na.omit(cl$prompt_version))
  if (!length(v)) return(cl)
  keep <- tibble::tibble(v = v, line = .prompt_line(v), num = .prompt_num(v)) |>
    dplyr::group_by(line) |> dplyr::slice_max(num, n = 1L, with_ties = FALSE) |> dplyr::ungroup()
  cl <- cl[cl$prompt_version %in% keep$v, , drop = FALSE]
  if (nrow(keep) > 1L && "raw_substance" %in% names(cl)) {
    in_pref <- .prompt_line(cl$prompt_version) == prefer
    cl <- cl[in_pref | !cl$raw_substance %in% cl$raw_substance[in_pref], , drop = FALSE]
  }
  cl
}

# Vaccine-like text (a reference substance or a raw string). Used where vaccines
# need their own rule: EPAR products beat ChEMBL trade names (A_resolve), and the
# vaccine route (PLANS/2026-12-06_substance_vaccine_step.md).
VACCINE_PATTERN <- paste0(
  "(?i)vaccin|virus|antigen|toxoid|polysaccharide|oligosaccharide|papillomavirus|",
  "serotype|serogroup|ha?emagglutinin|l1 protein|meningitidis|pertussis|pertactin|",
  "pneumococc|influenza|strain|fhbp|nhba|nada protein|outer membrane vesicle")
is_vaccine_text <- function(x) !is.na(x) & grepl(VACCINE_PATTERN, x, perl = TRUE)

# The trial export (1_export_trial_substances.R) splits the registry field on
# " / ", and the cache already has spaces around EVERY slash, so one influenza
# trial's "Haemagglutinin A / California / 7 / 2004 / H3N2" became the
# "substances" California, 7, 2004 and H3N2. Run on the whole field BEFORE the
# split, this re-joins what is one name:
#   - a strain: type letter A/B / place / isolate (has a digit) / 2- or 4-digit
#     year; "A / Capecitabine / Gemcitabine / Vinorelbine" has no isolate number
#     and still splits
#   - a lone subtype piece right after a re-joined strain's year ("/ H3N2")
#   - a digit on both sides of the slash ("NZ98 / 254", "RA 27 / 3",
#     "Insuman Comb 25 / 75"): a bare number is never a substance of its own
rejoin_slash_names <- function(x) {
  x <- str_replace_all(x, paste0(
    "(?i)(^|[^a-z0-9])([ab]) / ([a-z][a-z .'-]{1,30}?) / ",
    "([a-z]{0,4}[0-9-]*[0-9]) / ([0-9]{2}(?:[0-9]{2})?)(?![0-9])"), "\\1\\2/\\3/\\4/\\5")
  # The same without the type letter, which a list of strains sometimes shares:
  # "Haemagglutinin from A / New Caledonia / 20 / 99 / Wisconsin / 67 / 2005"
  x <- str_replace_all(x, paste0(
    "(^| / )([A-Z][A-Za-z .'-]{2,30}?) / ([A-Za-z]{0,4}[0-9-]*[0-9]) / ",
    "([0-9]{2}(?:[0-9]{2})?)(?![0-9])"), "\\1\\2/\\3/\\4")
  x <- str_replace_all(x, "(?i)(/[0-9]{2}(?:[0-9]{2})?) / (\\(?h[0-9]{1,2}n[0-9]{1,2}\\)?)(?= / |\\s*$)",
                       "\\1 \\2")
  # The number after the slash must end there: "ZK 283197 / 17beta-Estradiol" is
  # two substances.
  str_replace_all(x, "(?<=[0-9]) / (?=[0-9]+(?:[.,][0-9]+)?(?![0-9A-Za-z]))", "/")
}

.STRAIN_PIPE <- "(?i)(^|[^a-z0-9])([ab])\\|([a-z][a-z .'-]{1,30}?)\\|([a-z]{0,4}[0-9-]*[0-9])\\|([0-9]{2}(?:[0-9]{2})?)(?![0-9])"
restore_name_slashes <- function(x) {
  x <- str_replace_all(x, .STRAIN_PIPE, "\\1\\2/\\3/\\4/\\5")
  str_replace_all(x, "(?<=[0-9])\\|(?=[0-9])", "/")
}

.dose_pattern <- paste0(
  "\\b\\d+[,.]?\\d*\\s*",
  "(mg|mcg|microgram|micrograms|mikrogramm|g|ml|l|iu|ui|mbq|gbq|%|ppm|mmol|",
  "nmol|molar|units?|i\\.?u\\.?|mg/ml|mg/kg|g/l)\\b"
)

.form_pattern <- paste0(
  "\\b(",
  paste(c(
    "solution", "suspension", "concentrate", "powder",
    "lyophilised", "lyophilized",
    "tablet", "tablets", "capsule", "capsules",
    "hard capsule", "hard capsules",
    "film.?coated", "modified.?release", "prolonged.?release",
    "extended.?release", "immediate.?release",
    "injection", "infusion", "intravenous", "intra.?venous",
    "subcutaneous", "intramuscular", "intrathecal", "intravitreal",
    "oral", "topical", "transdermal", "ophthalmic", "nasal",
    "inhaler", "inhalation", "nebuliser", "nebulizer", "spray",
    "pre.?filled syringe", "prefilled syringe",
    "pen", "autoinjector", "auto.?injector",
    "vial", "ampoule", "ampule", "bag",
    "dispersion", "emulsion", "granules", "patch", "implant", "depot",
    "foam", "rinse", "gel", "cream", "ointment", "lotion", "drops",
    "for injection", "for infusion", "for oral use",
    "for intravenous use"
  ), collapse = "|"),
  ")\\b"
)

# ── Candidate ladder (v1, verbatim) ───────────────────────────────────────────

generate_candidates <- function(raw) {
  x0 <- clean_alias(raw)
  x_no_dose <- str_remove_all(x0, regex(.dose_pattern, ignore_case = TRUE)) |> str_squish()
  x_no_form <- str_remove_all(x_no_dose, regex(.form_pattern, ignore_case = TRUE)) |> str_squish()

  first_token <- str_extract(x_no_form, "^[a-z0-9][a-z0-9\\-]*")
  # A short first token extracted from a longer string is a spurious alias hit
  # waiting to happen ("same" from "same excipients...", "18f" from
  # "18F-DPA-714"). Keep it only when it is specific, or when it IS the string.
  if (!is.na(first_token) && nchar(first_token) < 5 && first_token != x0) {
    first_token <- NA_character_
  }
  unique(stats::na.omit(c(x0, x_no_dose, x_no_form, first_token)))
}

display_substance <- function(x) str_to_sentence(x)

is_placebo <- function(x) str_detect(str_to_lower(coalesce(as.character(x), "")), "\\bplacebo\\b")

# ── Junk filter ───────────────────────────────────────────────────────────────
#
# NOT a port. v1's is_exploratory_substance() (3_build_substance_labels.R:67-82)
# rejects any string CONTAINING a dosage-form word, and measured against real
# corpus strings that is backwards on exactly the cases that matter:
#
#   Pembrolizumab concentrate for solution for infusion  -> REJECTED by v1
#   Humira 40 mg solution for injection                  -> REJECTED by v1
#   Methotrexat 10mg Tabletten                           -> REJECTED by v1
#   Rx Abemaciclib Ramiven 50 mg film coated tablets     -> REJECTED by v1
#   Not yet assigned                                     -> KEPT by v1
#   California                                           -> KEPT by v1
#
# Four real drugs discarded; a placeholder and an influenza strain name kept.
#
# The correct question is not "does this string mention a dosage form" but
# "is there anything left once the dosage language is removed". So the filter
# strips dose, form and route words — reusing the same patterns the candidate
# ladder already applies — and rejects only what has no substance content left.
# "Pembrolizumab concentrate for solution for infusion" reduces to
# "pembrolizumab" and survives; "mL concentrate for solution for infusion"
# reduces to nothing and does not.
#
# This filter is deliberately CONSERVATIVE. Anything it cannot confidently call
# junk goes to the model, which has an explicit not_a_substance answer. A string
# wrongly kept costs one cheap request; a string wrongly rejected is silently
# gone, and nothing downstream will ever ask about it again.

.PLACEHOLDER <- paste0(
  "^(n/?a|none|unknown|dose|other|others|nil|null|missing|test|blank)$|",
  "not available|not applicable|not yet available|not yet assigned|",
  "not assigned|not established|not yet established|not known|not specified|",
  "not disclosed|to be determined|to be confirmed|\\bno data\\b|",
  "no ha sido asignado|non attribu|nicht zugewiesen"
)

# Unit and packaging words the form pattern does not carry, so that a string
# made only of these reduces to nothing.
.UNIT_ONLY <- paste0(
  "\\b(mg|ml|mcg|kg|iu|ui|mbq|gbq|mmol|nmol|g|l|dose|doses|unit|units|",
  "each|per|and|or|the|of|for|with|in|to|a|an|no|not|yet|available|assigned|",
  "solution|solutions|solucion|soluci|losung|lsung|solutie|otopina|roztwor|",
  "konzentrat|herstellung|einer|zur|pour|perfusion|perfusao|diluer|",
  "injektionslosung|injektionslsung|infusionslosung|infusionslsung|",
  "iniettabile|inyectable|injectable|polvo|polvere|poudre|pulver|proszek|",
  "comprimido|comprimidos|comprime|comprimes|tabletten|tableta|tabletas|",
  "kapsel|kapseln|capsula|capsulas|recubiertos|pelicula|pelcula|",
  "sobre|flacon|ampulle|use|oral|orale|film|coated|rx|",
  # Dutch, Nordic and Finnish. Added after reading real slates: without them
  # "ml oplossing voor injectie" (26 trials) survived the filter and then
  # retrieved Aldesleukin, Amoxicillin and Amphotericin B at score 1.00 — a full
  # slate of unrelated drugs for a string that names no substance at all.
  "oplossing|oplossingen|concentraat|injectie|injecties|infusie|poeder|voor|",
  "verdunning|druppels|zalf|zetpil|injectievloeistof|suspensie|",
  "losning|lsning|opplosning|injektionsvatska|injektionsvaetska|",
  "injeksjonsvaeske|pulver|tabletter|koncentrat|ogondroppar|ojendraber|",
  "liuos|injektioneste|jauhe|tabletti|kuiva|aine)\\b"
)

# Added 2026-12-18 after the mint pilots: ~126 residue strings such as
# "ml solucion inyectable y para perfusion EFG" or "ml, roztwor do infuzji"
# reached the model (which then called them not_a_substance). The words left
# over were connectives (3+ letters; shorter ones never count as content), the
# Spanish generic marker EFG, and form words. Kept apart from .UNIT_ONLY so a
# code name is still judged on the old list: "ET-700", "IM-101", "AMP 224"
# keep their letters there.
.FORM_EXTRA <- paste0(
  "\\b(und|oder|fur|ein|con|para|efg|",
  "infuzji|infuziju|infuzio|injektio|suste|solvent|solvant|losungsmittel|",
  "colirio|collirio|collyre|eye\\s+drops?|eye\\s+gel|drops?|creme|crema|crme|kram|",
  "krem|zel|salbe|pomada|geeli|shampoo|gel|vaginal|kutan|cutanea|buvable|sirop|",
  "syrup|liquid|spinaal|rectale|ampullen|ampoule|amp|patrone|sterile|prep|sol|",
  "ivim|inf|prick|emulsion|dispersion|suspension|suspensie|prolonged|release|",
  "granules|intramuscular|intravenous|",
  # Endings across the EU languages in the residue (it, pt, ro, pl, cs, sk, lt,
  # lv, hu, fi, sv, no, da, nl, de, fr, es). Explicit endings, never an open
  # stem: "solu\\w*" also removed SOLUMEDROL, Solupred and Soluvit, "perfu\\w*"
  # Perfusalgan, and "til" the TIL cell therapy.
  "solu(?:tion|tions|cion|ciones|cao|zione|zioni|tie|tia|tiei)|solv(?:ent|ente|ant|ens|ensa)|",
  "infus(?:ion|ions|ione|ioni|ie|ao|e)\\w*vatska|infus(?:ion|ione|ioni|ie|ao|e)s?|",
  "infusions\\w*|infusj\\w*|infuz(?:ji|iju|ijam|io|iohoz|ni|ny|e|ii|ia)|infuu\\w*|infusioon\\w*|",
  "inyec(?:table|tables|cion|ciones)|injek(?:tion\\w*|ci\\w*|tio\\w*|cn\\w*|nios)|",
  "injec(?:tion|tions|tie|table|tables|tabil\\w*|cao)|injet(?:avel|aveis)|iniett(?:abile|abili)|",
  "perfu(?:sion|sao|zion|zabil\\w*|zij\\w*)|",
  "concentr(?:ate|ato|ado|at|aat|ation)|koncentr(?:at|atas|atu|atum|atem)|konsentr(?:at|aatti)|",
  "roztw(?:or|oru)|roztok|oldat\\w*|tirpal\\w*|wstrzyk\\w*|sporzadz\\w*|",
  "sospensione|suspensi(?:on|ones|ota|e|a|jon)|suspensjon|emulsi(?:on|one|ja)|liuos\\w*|",
  "oppl\\w*sning|losning|lsning|prefilled|preremplie|precargada|voorgevulde|",
  "fertigspritze|seringue|jeringa|spuit|syringe|pen|cartridge|sachet|unidose|",
  "multidose|recipient|container|varten|pentru|pulbere|till|zum|pro|por|",
  "per|een|sans|conservateur|anwendung|gebruik|bruk|anvandning|einnehmen|",
  "administration|parenteral|parenterale|intraveneuze|intravenosa|orali|gocce|",
  "augentropfen|oogdruppels|nebuliseur|inhalation|lyophilisate|tablete?|",
  "filmdragerade|filmtabletten|medicinal|medicinaal|pfsyr|pref|enfants|vaeske|",
  "vatska|neusspray|spray|pricktestlosung|provokationstestlosung|verdunnungsmittel|",
  "lyofilizat|proszku|proszek|kapslar|kapsler|kapseli|kuiva|aine|neste)\\b"
)

# Returns the reason a string is junk, or NA if it is not.
junk_reason <- function(x) {
  s   <- coalesce(as.character(x), "")
  # Accents are folded BEFORE matching, not after. Matching first leaves
  # "Infusionslösung" unmatched against the ASCII "infusionslosung" in the word
  # list, so "ml Konzentrat zur Herstellung einer Infusionslösung" — pure
  # packaging language, 100 trials — survived as though it named a substance.
  key <- str_squish(str_to_lower(stringi::stri_trans_general(s, "Latin-ASCII")))

  # What survives stripping dose, form, route and unit language.
  #
  # DIGITS ARE KEPT. An earlier version stripped them here and also demanded a
  # run of three letters, which discarded every investigational compound code in
  # the corpus — PF-06480605, KT-621, K201, PF-07868489 are Pfizer and Kyorin
  # compounds, not junk. v1 had the same defect (grepl("[A-Za-z]{3,}", ...)).
  # For a code name the digits ARE the content, so the test below accepts
  # "letters AND digits" as substance content in its own right.
  residual <- key |>
    str_remove_all(regex(.dose_pattern, ignore_case = TRUE)) |>
    str_remove_all(regex(.form_pattern, ignore_case = TRUE)) |>
    str_remove_all(regex(.UNIT_ONLY,    ignore_case = TRUE))
  words_left <- residual |> str_remove_all(regex(.FORM_EXTRA, ignore_case = TRUE)) |>
    str_remove_all("[^[:alnum:] ]") |> str_squish()
  residual <- residual |> str_remove_all("[^[:alnum:] ]") |> str_squish()

  # A word of 3+ letters, or any letter-plus-digit combination (a code name),
  # the code judged before .FORM_EXTRA is removed.
  has_content <- str_detect(words_left, "[a-z]{3,}") |
    (str_detect(residual, "[a-z]") & str_detect(residual, "[0-9]"))

  case_when(
    nchar(str_trim(s)) < 3                                   ~ "shorter than 3 characters",
    str_detect(key, regex(.PLACEHOLDER, ignore_case = TRUE)) ~ "placeholder text, not a substance",
    !has_content ~ "only dose/form/unit language remains after stripping",
    TRUE                                                     ~ NA_character_
  )
}

is_junk_string <- function(x) !is.na(junk_reason(x))


# ── Snap minted names to the registry ─────────────────────────────────────────
# Shared by C_mint --materialise, A_resolve's dedup, audit_synonyms.R,
# check_priority.R and the tests, so every one of them runs the same rule.
#
# THE REGISTRY VOCABULARY COMES FIRST. A model mints free text, and free text
# for a substance the registry already knows is a synonym waiting to become a
# second entity: "Acetaminophen", "Metformin HCl", "Paracetamol 500 mg",
# "Pembrolizumabb". Before a minted name is accepted, it is resolved the way
# A_resolve resolves a raw string, and the registry name wins on the first
# UNAMBIGUOUS hit:
#
#   1 canonical       exact fold of a live canonical (resolved through merges)
#   2 alias           exact ChEMBL/EPAR alias naming one entity
#   3 alias_identity  an alias naming several entities, one of which IS it
#   4 ladder          dose / form text stripped (A_resolve's ladder, without the
#                     first-token rung: a minted "Insulin degludec" must not
#                     become "Insulin"); the result must be a registry CANONICAL
#   5 salt            a salt/hydrate suffix stripped; the base must be a
#                     registry canonical
#   6 inn             inn_names.csv (USAN -> INN)
#   7 punct           identical once punctuation and spacing are dropped
#                     ("BI 894999" / "BI-894999", "[18F]MK-6240"), one entity only
#
# NO EDIT-DISTANCE RULE. Measured on the Claude state: even one edit joins
# different drugs (Linolenic / Linoleic acid, Pertactin / Periactin =
# cyproheptadine, onabotulinumtoxin / prabotulinumtoxin). INN stems differ by a
# letter by design. Spelling slips ("Paracalcitol") go to the model's
# pick-from-list instead (C2_adjudicate), where a human-readable choice is made.
#
# Combinations ("a|b") are snapped per component and re-sorted. Rules 2-7 only
# ever point at registry or human entities. A hit that names several entities is
# NOT snapped: it is reported as ambiguous and left for the adjudication pass.

SALT_SUFFIX <- c(
  "sodium", "potassium", "calcium", "magnesium", "hydrochloride", "hcl",
  "sulfate", "sulphate", "phosphate", "acetate", "maleate", "tartrate",
  "bitartrate", "succinate", "fumarate", "citrate", "mesylate", "mesilate",
  "besylate", "besilate", "tosylate", "malate", "lactate", "gluconate",
  "bromide", "chloride", "nitrate", "oxalate", "stearate", "palmitate",
  "valerate", "propionate", "dipropionate", "furoate", "xinafoate",
  "dihydrate", "trihydrate", "monohydrate", "hydrate", "anhydrous",
  "hemihydrate", "hydrobromide", "dipotassium", "disodium", "carbonate",
  "pamoate", "embonate", "decanoate", "enantate", "enanthate", "undecanoate"
)

# A base that is an element or simple ion is NOT a drug that its salt rolls up
# to. Without this, "sodium chloride" rolls into "sodium" and "calcium
# carbonate" into "calcium" — both of which are real ChEMBL pref_names, so the
# registry check alone does not catch it. This is the whole collision class.
ELEMENTAL_BASE <- c(
  "sodium", "potassium", "calcium", "magnesium", "zinc", "iron", "lithium",
  "ammonium", "aluminium", "aluminum", "copper", "manganese", "selenium",
  "chromium", "iodine", "fluoride", "phosphorus", "silver", "gold", "barium",
  "strontium", "water", "oxygen", "nitrogen", "carbon", "hydrogen"
)

salt_pattern <- paste0("^(.*?)[ -]+(", paste(SALT_SUFFIX, collapse = "|"), ")$")

# ── Name clashes a merge must never cross (D_consolidate guard) ───────────────
# Measured on the merge pilot (su-merge-pilot, 2026-12-18), 50 merges of which
# about 6 were wrong: meningococcal group C -> group A, H5N1 / H5N8 / H9N2
# haemagglutinin -> generic influenza A haemagglutinin, bimatoprost grenod ->
# bimatoprost, gemcitabine elaidate -> gemcitabine. Three name tests, each
# returning a reason (or NA when the merge may go ahead):
#   letter    the single-letter words differ (group a / c, influenza a / b,
#             hepatitis b / hepatitis)
#   code      a word with a digit is on one side only (h5n1, 19a, 2a, 21-...)
#   not_salt  one name is the other plus extra words, and an extra word is not
#             a salt, hydrate, ester or form word (grenod, elaidate)
# A merge held back here goes to the reader, not into the registry.
MERGE_FORM_WORDS <- c(
  tolower(SALT_SUFFIX),
  "hemisuccinate", "phosphoric", "acid", "free", "base", "freebase", "diacid",
  "tromethamine", "ditromethamine", "trometamol", "meglumine", "lysine",
  "arginine", "dimeglumine", "camsylate", "edisylate", "esilate", "isetionate",
  "napsylate", "hyclate", "pentahydrate", "medoxomil", "axetil", "cilexetil",
  "pivoxil", "proxetil", "mofetil", "etexilate", "rdna", "recombinant", "human",
  "crystalline", "amorphous", "micronised", "micronized", "powder", "di",
  "mono", "tri", "hemi", "sesquihydrate", "salt", "hydrogen", "dihydrogen",
  "bisulfate", "hydrogensulfate", "sulfate", "sulphate",
  # vaccine preparation words (not "conjugate": PPV and PCV are different vaccines)
  "inactivated", "attenuated", "live", "adsorbed", "purified", "split", "virion"
)

.merge_words <- function(x) {
  t <- strsplit(tolower(stringi::stri_trans_general(as.character(x), "Latin-ASCII")),
                "[^a-z0-9]+")[[1L]]
  t[nzchar(t)]
}

.flu_generic <- function(x) {
  w <- .merge_words(x)
  "influenza" %in% w && !any(grepl("[0-9]", w)) && !any(grepl("^[a-z]$", w)) &&
    !any(w %in% c("hemagglutinin", "haemagglutinin", "neuraminidase"))
}
.flu_strain <- function(x) grepl("(^|[^a-z])[ab]/[a-z]", tolower(x))

merge_name_clash <- function(a, b) {
  # Decision 2026-12-06: a strain-named influenza vaccine string goes to the
  # generic influenza vaccine. Its strain letters and years are not a clash.
  if ((.flu_strain(a) && .flu_generic(b)) || (.flu_strain(b) && .flu_generic(a))) return(NA_character_)
  wa <- .merge_words(a); wb <- .merge_words(b)
  la <- unique(wa[grepl("^[a-z]$", wa)]); lb <- unique(wb[grepl("^[a-z]$", wb)])
  if (!setequal(la, lb)) return("letter")
  da <- unique(wa[grepl("[0-9]", wa)]); db <- unique(wb[grepl("[0-9]", wb)])
  if (!setequal(da, db)) return("code")
  if (grepl("|", a, fixed = TRUE) || grepl("|", b, fixed = TRUE)) return(NA_character_)
  # Base + extra words: the shorter name is the start or the end of the longer
  # one (word-wise), as in pick_winner(). A word inserted in the middle is a
  # rewording, not a salt, and is left to the model.
  long <- if (length(wa) >= length(wb)) wa else wb
  short <- if (length(wa) >= length(wb)) wb else wa
  n <- length(short)
  if (!n || length(long) == n) return(NA_character_)
  extra <- if (identical(long[seq_len(n)], short)) long[-seq_len(n)]
           else if (identical(utils::tail(long, n), short)) utils::head(long, length(long) - n)
           else character()
  if (length(extra) && !all(extra %in% MERGE_FORM_WORDS | grepl("hydrate$", extra))) return("not_salt")
  NA_character_
}

substance_fold <- function(x) {
  tolower(stringr::str_squish(stringi::stri_trans_general(as.character(x), "Latin-ASCII")))
}
.snap_key <- function(x) {
  gsub("[^a-z0-9]", "", tolower(stringi::stri_trans_general(as.character(x), "Latin-ASCII")))
}
.snap_digits <- function(k) gsub("[^0-9]", "", k)

# ── One component is not the combination ─────────────────────────────────────
# A raw string that names ONE component of a multi-component substance is that
# component, not the combination: "PNEUMOCOCCAL POLYSACCHARIDE SEROTYPE 8" is not
# the 20-valent vaccine, "Live attenuated measles virus" is not MMR. The Qwen
# pilot (2026-12-06) picked the combination whenever it was the closest
# candidate. A component is "named" when the raw string carries one of the
# component's own words (words no other component has: "8", "19a", "measles").
# A raw string naming none (a brand, a code: "MK-7684A") can still be the
# combination; naming two or more can be too.
.words <- function(x) {
  t <- strsplit(tolower(stringi::stri_trans_general(x, "Latin-ASCII")), "[^a-z0-9]+")[[1L]]
  unique(t[nzchar(t)])
}
names_one_component <- function(raw, canonical) {
  if (is.na(raw) || is.na(canonical) || !grepl("|", canonical, fixed = TRUE)) return(FALSE)
  parts <- strsplit(canonical, "|", fixed = TRUE)[[1L]]
  parts <- parts[nzchar(trimws(parts))]
  if (length(parts) < 2L) return(FALSE)
  pw <- lapply(parts, .words)
  rw <- .words(raw)
  named <- vapply(seq_along(pw), function(i) {
    own <- setdiff(pw[[i]], unlist(pw[-i]))
    any(own %in% rw)
  }, logical(1))
  sum(named) == 1L
}

SNAP_RULES <- c("canonical", "alias", "alias_identity", "ladder", "salt", "inn", "punct", "combo")

# Build the lookup tables once per run.
#
# only_protected = TRUE indexes registry/human entities alone: the audit asks
# "would this MODEL entity snap to a registry one?", which an index that holds
# the model entity itself would always answer with itself.
snap_index <- function(reg, alias_path = NULL, inn_path = NULL, only_protected = FALSE) {
  live <- reg |> dplyr::filter(is.na(merged_into))
  if (only_protected) live <- live |> dplyr::filter(decided_by %in% c("registry", "human"))
  term <- tibble::tibble(
    canonical = reg$canonical,
    entity_id = resolve_entity(reg, reg$entity_id),
    is_live   = is.na(reg$merged_into)
  ) |>
    dplyr::filter(!is.na(canonical), nzchar(canonical), entity_id %in% live$entity_id) |>
    dplyr::mutate(k = substance_fold(canonical)) |>
    dplyr::arrange(dplyr::desc(is_live)) |>
    dplyr::distinct(k, .keep_all = TRUE)
  prot <- live$entity_id[live$decided_by %in% c("registry", "human")]

  al <- tibble::tibble(entity_id = character(), k = character())
  if (!is.null(alias_path) && file.exists(alias_path)) {
    al <- readr::read_csv(alias_path, show_col_types = FALSE, progress = FALSE,
                          col_types = readr::cols(.default = "c")) |>
      dplyr::mutate(entity_id = resolve_entity(reg, entity_id)) |>
      dplyr::filter(entity_id %in% live$entity_id) |>
      dplyr::transmute(entity_id, k = substance_fold(alias)) |>
      dplyr::filter(!is.na(k), nzchar(k)) |>
      dplyr::distinct()
  }
  n_per <- al |> dplyr::count(k, name = "n")
  one   <- al |> dplyr::semi_join(n_per |> dplyr::filter(n == 1L), by = "k")
  multi <- al |> dplyr::semi_join(n_per |> dplyr::filter(n > 1L), by = "k")

  inn <- character()
  if (!is.null(inn_path) && file.exists(inn_path)) {
    x <- readr::read_csv(inn_path, show_col_types = FALSE, progress = FALSE,
                         col_types = readr::cols(.default = "c")) |>
      dplyr::filter(!is.na(chembl_pref_name), !is.na(inn), nzchar(inn))
    inn <- stats::setNames(substance_fold(x$inn), substance_fold(x$chembl_pref_name))
  }

  canon_name <- stats::setNames(live$canonical, live$entity_id)
  # Rule 7: punctuation/spacing-free key -> entity ids (registry/human only).
  pk <- dplyr::bind_rows(
    tibble::tibble(entity_id = prot, txt = unname(canon_name[prot])),
    al |> dplyr::filter(entity_id %in% prot) |> dplyr::transmute(entity_id, txt = k)
  ) |>
    dplyr::mutate(key = .snap_key(txt)) |>
    dplyr::filter(nchar(key) >= 4L) |>
    dplyr::distinct(entity_id, key)
  punct <- split(pk$entity_id, pk$key)

  list(
    canon      = stats::setNames(term$entity_id, term$k),
    prot       = prot,
    alias_one  = stats::setNames(one$entity_id, one$k),
    alias_multi = split(multi$entity_id, multi$k),
    inn        = inn,
    canon_name = canon_name,
    decided    = stats::setNames(live$decided_by, live$entity_id),
    punct      = punct
  )
}

# One key through rules 1-3. Returns list(id, rule, amb) or NULL.
.snap_lookup <- function(k, ix, any_live = TRUE) {
  if (is.na(k) || !nzchar(k)) return(NULL)
  id <- unname(ix$canon[k])
  if (!is.na(id) && (any_live || id %in% ix$prot)) return(list(id = id, rule = "canonical"))
  id <- unname(ix$alias_one[k])
  if (!is.na(id)) return(list(id = id, rule = "alias"))
  m <- ix$alias_multi[[k]]
  if (!is.null(m)) {
    ident <- m[substance_fold(ix$canon_name[m]) == k]
    if (length(ident) == 1L) return(list(id = ident, rule = "alias_identity"))
    return(list(id = NA_character_, rule = "ambiguous_alias", amb = m))
  }
  NULL
}

.snap_punct <- function(name, ix) {
  key <- .snap_key(name)
  if (nchar(key) < 4L) return(NULL)
  ids <- unique(ix$punct[[key]])
  if (!length(ids)) return(NULL)
  if (length(ids) == 1L) return(list(id = ids, rule = "punct"))
  list(id = NA_character_, rule = "ambiguous_punct", amb = ids)
}

# Snap one name. Returns list(id, rule, amb, canonical); canonical is set when
# the name was rewritten without reaching one entity (a combination).
.snap_one <- function(name, ix, allow_combo = TRUE) {
  k0 <- substance_fold(name)
  amb <- NULL
  # An exact name on a MODEL entity is the last resort: every registry rule
  # is tried first, so a model "Acetaminophen" never outranks Paracetamol.
  model_exact <- function(k) {
    id <- unname(ix$canon[k])
    if (!is.na(id)) list(id = id, rule = "canonical") else NULL
  }
  if (allow_combo && grepl("|", k0, fixed = TRUE)) {
    whole <- .snap_lookup(k0, ix, any_live = FALSE)
    if (!is.null(whole) && !is.na(whole$id)) return(whole)
    raw_parts <- trimws(strsplit(as.character(name), "|", fixed = TRUE)[[1L]])
    raw_parts <- raw_parts[nzchar(raw_parts)]
    # Each component in the registry's own spelling where it snaps, else as the
    # model wrote it; the fold decides identity, the display name the label.
    disp <- vapply(raw_parts, function(p) {
      r <- .snap_one(p, ix, allow_combo = FALSE)
      if (!is.null(r$id) && !is.na(r$id)) ix$canon_name[[r$id]] else p
    }, character(1), USE.NAMES = FALSE)
    snapped <- substance_fold(disp)
    keep <- !duplicated(snapped)
    disp <- disp[keep][order(snapped[keep])]
    combo <- paste(sort(unique(snapped)), collapse = "|")
    r <- .snap_lookup(combo, ix, any_live = FALSE)
    if (!is.null(r) && !is.na(r$id)) return(list(id = r$id, rule = "combo"))
    r <- model_exact(combo)
    if (!is.null(r)) return(if (identical(combo, k0)) r else list(id = r$id, rule = "combo"))
    label <- paste(disp, collapse = "|")
    substr(label, 1L, 1L) <- toupper(substr(label, 1L, 1L))
    if (!identical(combo, k0) || !identical(label, as.character(name))) {
      return(list(id = NA_character_, rule = "combo", canonical = label))
    }
    return(list(id = NA_character_, rule = NA_character_))
  }
  r <- .snap_lookup(k0, ix, any_live = FALSE)
  if (!is.null(r)) { if (!is.na(r$id)) return(r); amb <- r }
  # 4: the ladder without its first-token rung.
  x_no_dose <- stringr::str_squish(stringr::str_remove_all(
    clean_alias(name), stringr::regex(.dose_pattern, ignore_case = TRUE)))
  x_no_form <- stringr::str_squish(stringr::str_remove_all(
    x_no_dose, stringr::regex(.form_pattern, ignore_case = TRUE)))
  # A STRIPPED form must hit a registry CANONICAL, not an alias: stripping makes
  # a short key, and short aliases are where the reference tables are loosest
  # ("ringer's" is an alias of Sodium chloride, so "Ringer's solution" and
  # "Ringer's lactate" would both have become Sodium chloride).
  canon_hit <- function(k) {
    id <- unname(ix$canon[k])
    if (!is.na(id) && id %in% ix$prot) id else NA_character_
  }
  for (k in setdiff(unique(substance_fold(c(x_no_dose, x_no_form))), k0)) {
    id <- canon_hit(k)
    if (!is.na(id)) return(list(id = id, rule = "ladder"))
  }
  # 5: salt suffix.
  m <- stringr::str_match(k0, salt_pattern)
  base <- stringr::str_squish(m[, 2])
  if (!is.na(base) && nzchar(base) && !base %in% ELEMENTAL_BASE) {
    id <- canon_hit(base)
    if (!is.na(id)) return(list(id = id, rule = "salt"))
  }
  # 6: USAN -> INN.
  t <- unname(ix$inn[k0])
  if (!is.na(t)) {
    r <- .snap_lookup(t, ix, any_live = FALSE)
    if (!is.null(r) && !is.na(r$id) && r$id %in% ix$prot) return(list(id = r$id, rule = "inn"))
  }
  # 7: punctuation and spacing.
  r <- .snap_punct(name, ix)
  if (!is.null(r)) { if (!is.na(r$id)) return(r); if (is.null(amb)) amb <- r }
  if (!is.null(amb)) return(list(id = NA_character_, rule = amb$rule, amb = amb$amb))
  r <- model_exact(k0)
  if (!is.null(r)) return(r)
  list(id = NA_character_, rule = NA_character_)
}

# Vectorised: one row per distinct name. `entity_id` / `target` are the hit
# (target = the live canonical to write); `ambiguous` lists entity ids that tie.
snap_names <- function(names, ix) {
  u <- unique(names[!is.na(names) & nzchar(names)])
  rows <- lapply(u, function(n) {
    r <- .snap_one(n, ix)
    id <- r$id %||% NA_character_
    tibble::tibble(
      name      = n,
      entity_id = id,
      target    = if (!is.na(id)) unname(ix$canon_name[[id]]) else (r$canonical %||% NA_character_),
      rule      = r$rule %||% NA_character_,
      ambiguous = if (length(r$amb)) paste(unique(r$amb), collapse = ";") else NA_character_
    )
  })
  dplyr::bind_rows(rows, tibble::tibble(name = character(), entity_id = character(),
                                        target = character(), rule = character(),
                                        ambiguous = character()))
}

# Rewrite each cluster's canonical to the registry name it snaps to. Returns the
# clusters, with attr "snaps": every name that was rewritten or found ambiguous.
snap_to_registry <- function(clusters, reg, alias_path = NULL, inn_path = NULL,
                             verbose = TRUE, ix = NULL) {
  if (!nrow(clusters)) return(clusters)
  live <- reg |> dplyr::filter(is.na(merged_into))
  if (!nrow(live)) return(clusters)
  ix <- ix %||% snap_index(reg, alias_path, inn_path)
  sn <- snap_names(clusters$canonical, ix)
  # A name that is already a live canonical stays as it is, byte for byte.
  sn <- sn |> dplyr::mutate(
    target = dplyr::if_else(name %in% live$canonical & rule %in% "canonical", name, target))
  map <- stats::setNames(sn$target, sn$name)
  new <- unname(map[clusters$canonical])
  clusters$canonical <- dplyr::coalesce(new, clusters$canonical)
  changed <- sn |> dplyr::filter(!is.na(target), target != name)
  amb <- sn |> dplyr::filter(!is.na(ambiguous))
  if (verbose) {
    if (nrow(changed)) {
      message(sprintf("snapped %d minted name(s) to the registry (%s):", nrow(changed),
                      paste(names(table(changed$rule)), table(changed$rule), sep = " ", collapse = ", ")))
      for (i in seq_len(min(8L, nrow(changed)))) {
        message(sprintf("    %-38s -> %-30s [%s]", substr(changed$name[[i]], 1, 38),
                        changed$target[[i]], changed$rule[[i]]))
      }
    }
    if (nrow(amb)) message(sprintf("  %d minted name(s) match several registry entities: left for adjudication", nrow(amb)))
  }
  attr(clusters, "snaps") <- dplyr::bind_rows(changed, amb) |> dplyr::distinct(name, .keep_all = TRUE)
  clusters
}

# ── Registry candidates for a raw string (C_mint references, C2 questions) ────
# The same index B_assign builds: canonicals' observed surface forms plus the
# whole ChEMBL/EPAR alias table. Placebo contributes nothing (see B_assign.R).
SUBSTANCE_NGRAM_N         <- 3L
SUBSTANCE_NGRAM_THRESHOLD <- 0.30

substance_retrieval_index <- function(reg, asg, alias_path = NULL) {
  live <- reg |> dplyr::filter(is.na(merged_into))
  surface <- registry_surface_forms(reg, asg |> dplyr::filter(!channel %in% "placebo"),
                                    raw_col = "raw_substance")
  aliases <- if (!is.null(alias_path) && file.exists(alias_path)) {
    readr::read_csv(alias_path, show_col_types = FALSE, progress = FALSE,
                    col_types = readr::cols(.default = "c")) |>
      dplyr::mutate(entity_id = resolve_entity(reg, entity_id)) |>
      dplyr::filter(entity_id %in% live$entity_id) |>
      dplyr::transmute(entity_id, label = alias)
  } else tibble::tibble(entity_id = character(), label = character())
  vocab <- dplyr::bind_rows(surface, aliases) |>
    dplyr::filter(!is.na(label), nzchar(trimws(label)), entity_id %in% live$entity_id) |>
    dplyr::distinct(entity_id, label)
  idx <- build_index(vocab$label, ids = match(vocab$entity_id, live$entity_id),
                     ngram_n = SUBSTANCE_NGRAM_N, generic = SUBSTANCE_GENERIC_TOKENS,
                     drop_numeric = TRUE)
  list(idx = idx, live = live)
}

# The retrieval indexes drop numbers, so a code name ("MK-4830", "BI 690517")
# retrieves on its prefix alone and scores 1 against every entity with any
# "MK-…" alias (measured: 34 of 51 audit suspects in the 2026-12-07 pilot).
# For a code-shaped query — digits plus only short letter words — a hit is kept
# only if one of its labels has the same digits (the snap's and consensus.R's
# digit rule). hits: retrieve() output; idx: the index it searched.
code_digit_filter <- function(query, hits, idx) {
  if (!nrow(hits)) return(hits)
  qd <- .snap_digits(query)
  words <- strsplit(gsub("[^a-z]+", " ", tolower(query)), " ", fixed = TRUE)[[1L]]
  words <- words[nzchar(words)]
  if (!nzchar(qd) || any(nchar(words) > 4L)) return(hits)
  f <- idx$forms[idx$forms$label_id %in% hits$label_id, c("label_id", "label")]
  hits[hits$label_id %in% unique(f$label_id[.snap_digits(f$label) == qd]), , drop = FALSE]
}

substance_candidates <- function(raw, ri, k = 10L) {
  hits <- retrieve(raw, ri$idx, k = 3L * k, use_ngram = TRUE, use_acronym = FALSE,
                   ngram_threshold = SUBSTANCE_NGRAM_THRESHOLD, interleave = TRUE)
  if (nrow(hits)) {
    hits <- code_digit_filter(raw, hits, ri$idx)
    # retrieve() returns a row per label of each hit entity: keep k entities.
    hits <- hits[hits$label_id %in% utils::head(unique(hits$label_id), k), , drop = FALSE]
  }
  if (!nrow(hits)) {
    return(tibble::tibble(entity_id = character(), label = character(), matched = character(),
                          salt_form = character(), decided_by = character(),
                          score = numeric(), channel = character()))
  }
  hits |>
    dplyr::mutate(entity_id = ri$live$entity_id[label_id]) |>
    dplyr::left_join(ri$live |> dplyr::select(entity_id, canonical, salt_form, decided_by),
                     by = "entity_id") |>
    dplyr::transmute(entity_id, label = canonical, matched = label, salt_form, decided_by,
                     score, channel) |>
    dplyr::distinct(entity_id, .keep_all = TRUE)
}

# ── Synonym audit: model entities the registry already knows ──────────────────
# One row per live MODEL entity with a registry/human counterpart:
#   rule  a snap rule (deterministic: the snap should have caught it),
#         "combo_rename" (components have registry names, the whole does not),
#         "ambiguous_*" (several registry entities match), or
#         "retrieval" (score >= min_score on the name; only when ri is given).
# Read-only. Used by audit_synonyms.R and check_priority.R.
synonym_audit <- function(reg, asg, alias_path = NULL, inn_path = NULL, ri = NULL,
                          min_score = 0.8) {
  live <- reg |> dplyr::filter(is.na(merged_into))
  mod  <- live |> dplyr::filter(decided_by %in% "model")
  empty <- tibble::tibble(entity_id = character(), canonical = character(), n_strings = integer(),
                          rule = character(), target_id = character(), target = character())
  if (!nrow(mod)) return(empty)
  n_str <- asg |> dplyr::filter(!is.na(entity_id)) |>
    dplyr::mutate(e = resolve_entity(reg, entity_id)) |> dplyr::count(e, name = "n_strings")
  ix <- snap_index(reg, alias_path, inn_path, only_protected = TRUE)
  sn <- snap_names(mod$canonical, ix)
  out <- mod |> dplyr::select(entity_id, canonical) |>
    dplyr::inner_join(sn |> dplyr::rename(target_id = entity_id), by = c("canonical" = "name")) |>
    dplyr::filter(!is.na(rule)) |>
    dplyr::transmute(entity_id, canonical,
                     rule = dplyr::if_else(rule == "combo" & is.na(target_id), "combo_rename", rule),
                     target_id, target = dplyr::coalesce(target, ambiguous))
  if (!is.null(ri)) {
    rest <- mod |> dplyr::filter(!entity_id %in% out$entity_id)
    rt <- purrr::map_dfr(seq_len(nrow(rest)), function(i) {
      h <- substance_candidates(rest$canonical[[i]], ri, k = 3L) |>
        dplyr::filter(decided_by %in% c("registry", "human"), score >= min_score)
      if (!nrow(h)) return(NULL)
      tibble::tibble(entity_id = rest$entity_id[[i]], canonical = rest$canonical[[i]],
                     rule = "retrieval", target_id = h$entity_id[[1L]], target = h$label[[1L]])
    })
    out <- dplyr::bind_rows(out, rt)
  }
  out |> dplyr::left_join(n_str, by = c("entity_id" = "e")) |>
    dplyr::mutate(n_strings = dplyr::coalesce(n_strings, 0L)) |>
    dplyr::select(entity_id, canonical, n_strings, rule, target_id, target) |>
    dplyr::arrange(rule, dplyr::desc(n_strings))
}

SYNONYM_DETERMINISTIC <- c("canonical", "alias", "alias_identity", "ladder", "salt", "inn",
                           "punct", "combo")

# ── B_assign: a match needs every run to agree ───────────────────────────────
# Measured on rb-su-assign (2026-12-19), against the Claude reference: matches
# with 3/5 or 4/5 runs agreeing were wrong about half the time (Holoxan ->
# Cefotaxime, Albyl-E -> Diclofenac, erotinib -> Icotinib), because the model
# picks a nearby candidate when the right one is not on the slate. 5/5 matches
# were wrong about 6% of the time, close to Claude. A match below `min_agree`
# runs becomes an abstention, so the string goes to C_mint, which sees the same
# registry names and can still choose one. Only matches are demoted:
# abstentions and not-a-substance answers keep the normal consensus rule.
# `res` is a consensus_choice() result.
assign_require_agreement <- function(res, min_agree) {
  if (is.null(res) || !isTRUE(res$ok)) return(res)
  i <- suppressWarnings(as.integer(res$value$chosen_index))
  if (length(i) != 1L || is.na(i) || i <= 0L) return(res)
  if (isTRUE(res$agreement >= min_agree)) return(res)
  res$value$reason <- sprintf("[below %d agreeing runs: candidate %d abstained] %s",
                              min_agree, i, res$value$reason %||% "")
  res$value$chosen_index <- 0L
  res
}
