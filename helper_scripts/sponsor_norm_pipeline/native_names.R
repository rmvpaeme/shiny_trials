# Native names for sponsor entities (user decision 2026-12-18: an organisation
# is named in its own language, everywhere). Used by D_native_names.R.
#
# The models were told to keep the organisation's own language and often did
# not: 'Aarhus University Hospital', 'University Medical Center Groningen'.
# This picks a native name ONLY from names that already exist for the same
# entity (other runs' answers, rows merged into it, earlier labels). It never
# writes a name itself, and every candidate must pass three checks:
#   native   the name carries a non-English institutional word
#   kind     hospital vs university vs other agree (a university is not its
#            hospital: Goethe University Frankfurt != Universitätsklinikum
#            Frankfurt)
#   place    EVERY distinctive word of the English name is found in the native
#            one (Groningen, Graz), allowing for exonyms (Munich / München) and
#            a 4-letter prefix (Antwerp / Antwerpen, Psychiatry / Psychiatrie):
#            'Aalborg Psychiatric Hospital' is not 'Aalborg Universitetshospital'
#   not English  a candidate that contains the whole English name only adds a
#            legal form or a branch ('Fondazione European Myeloma Network
#            Italy'): the English name is the organisation's own
# A name that is already native ('Bispebjerg Hospital', 'St. Olavs Hospital')
# has no candidate that differs, so it is left alone.

# stringi, not iconv: macOS iconv transliterates 'ä' to '"a', which splits
# 'Universitätsmedizin' into two words and hides it from every pattern.
native_fold <- function(x) {
  x <- tolower(stringi::stri_trans_general(dplyr::coalesce(x, ""), "Latin-ASCII"))
  gsub("[^a-z0-9' ]", " ", x)
}

NATIVE_RX <- paste0(
  "univers(itet|iteit|itair|itaet|itat|idad|idade|ita|ite|itario|itaria|itari|itaire|itets)|",
  "ziekenhuis|sjukhus|sygehus|sykehus|hospitalet|klinikum|kliniken|medizin|krankenhaus|",
  "ospedal|azienda|istituto|fondazione|fundaci|instituto|\\binstitut\\b|hopita|hospitalier|",
  "medisch|centrum|stichting|stiftung|szpital|uniwersytet|nemocnice|egyetem|yliopisto|",
  "sairaala|\\bcentro\\b|policlinico|\\bklinik|hospitalar|regione|landsting|yhtyma|helse|",
  "gesellschaft|verein|scientifique|recherche|investigaci|ricerca|forschung|onderzoek|",
  "forskning|hochschule|akademiska|regionshospital|oogziekenhuis|zentralinstitut|onkolo|",
  "\\bog\\b|\\boch\\b|\\bund\\b")   # Danish/Norwegian, Swedish, German "and"

EN_WORDS <- c("university", "universities", "medical", "center", "institute", "foundation",
              "of", "the", "clinics", "research", "hospitals",
              "college", "school", "trust", "society", "sciences", "network", "council",
              "agency", "department", "academic", "national", "regional", "eye")

name_is_native <- function(x) grepl(NATIVE_RX, native_fold(x))

name_is_english <- function(x) {
  w <- strsplit(native_fold(x), " +")
  en <- vapply(w, function(t) {
    t <- t[nzchar(t)]
    any(t %in% EN_WORDS) || (length(t) > 1L && utils::tail(t, 1L) == "hospital")
  }, logical(1))
  en & !name_is_native(x)
}

HOSPITAL_RX <- paste0("hospital|ziekenhuis|sjukhus|sygehus|sykehus|klinikum|kliniken|hopita|",
                      "hospitalier|ospedal|sairaala|medisch centrum|medical cent|\\bumc|",
                      "universitatsmedizin|universitaetsmedizin|policlinic|nemocnice|szpital|",
                      "hospitalar|\\bchu\\b|\\bchru\\b|\\bclinic|\\bklinik|oogziekenhuis")
UNIVERSITY_RX <- "univers|egyetem|yliopisto|uniwersytet|hochschule|college|\\bschool\\b"

name_kind <- function(x) {
  f <- native_fold(x)
  ifelse(grepl(HOSPITAL_RX, f), "hospital", ifelse(grepl(UNIVERSITY_RX, f), "university", "other"))
}

# English exonym -> native forms, folded. Only places that appear in sponsor names.
EXONYMS <- list(
  munich = c("munchen", "muenchen"), cologne = c("koln", "koeln"), vienna = "wien",
  ghent = "gent", gothenburg = c("goteborg", "goteborgs"), copenhagen = c("kobenhavn", "kobenhavns"),
  zealand = c("sjaelland", "sjaellands", "sjallands"), scania = c("skane", "skanes"),
  lisbon = "lisboa", prague = c("praha", "praze"), warsaw = c("warszawa", "warszawie"),
  brussels = c("bruxelles", "brussel"), florence = "firenze", turin = "torino", milan = "milano",
  naples = "napoli", rome = "roma", venice = "venezia", genoa = "genova", padua = "padova",
  seville = "sevilla", zurich = "zuerich", geneva = "geneve", athens = "athina",
  bucharest = "bucuresti", cracow = c("krakow", "krakowie"), krakow = "krakowie",
  leuven = "louvain", liege = "luik", helsinki = c("helsingin", "helsingfors"),
  oulu = "oulun", turku = "turun", tampere = "tampereen", kuopio = "kuopion",
  hanover = "hannover", nuremberg = c("nurnberg", "nuernberg"), frankfurt = "frankfurt",
  giessen = c("giessen", "gieen"), southern = "syddansk", vilnius = "vilniaus", kaunas = "kauno",
  utrecht = "utrecht", porto = "porto", canary = "canarias", malmo = "malmo",
  oncology = c("onkoloski", "onkologie", "oncologia", "oncologie", "onkologi"),
  canary = "canarias", islands = "canarias")

# TRUE when every distinctive word of `english` is matched in `native`.
names_share_place <- function(native, english) {
  w_en <- strsplit(native_fold(english), " +")[[1L]]
  generic <- c(EN_WORDS, "hospital", "university", "and", "of", "de", "di", "der", "des",
               "du", "la", "le", "el", "il", "i", "in", "van", "von", "st", "san", "saint",
               "general", "central", "city", "state", "medicine")
  w_en <- unique(w_en[nchar(w_en) >= 3L & !w_en %in% generic])
  if (!length(w_en)) return(FALSE)
  dn <- strsplit(native_fold(native), " +")[[1L]]
  dn <- dn[nchar(dn) >= 3L]
  pn <- unique(substr(dn[nchar(dn) >= 4L], 1L, 4L))
  all(vapply(w_en, function(w) {
    forms <- c(w, EXONYMS[[w]] %||% character())
    any(forms %in% dn) || (nchar(w) >= 4L && substr(w, 1L, 4L) %in% pn)
  }, logical(1)))
}

# One canonical, its candidates (name, n, tier: lower tier wins). Returns the
# chosen native name or NA, with the reason a candidate was dropped.
# Tier 3 is the model's own answer to "what is the official native name"
# (D_native_names --ask, kept only at 4/5 runs or better): it may translate a
# descriptive word ('Netherlands Cancer Institute' -> 'Nederlands Kanker
# Instituut'), so the native-wording and every-word checks do not apply to it;
# the kind check and the branch check still do.
native_pick <- function(canonical, cands) {
  none <- list(name = NA_character_, why = "no native candidate")
  if (!nrow(cands)) return(none)
  c1 <- cands[!is.na(cands$name) & nzchar(cands$name), , drop = FALSE]
  model <- c1$tier >= 3L
  c1 <- c1[(model | name_is_native(c1$name)) & !grepl("[,;()/]", c1$name) &
             c1$name != toupper(c1$name) & sponsor_fold_key(c1$name) != sponsor_fold_key(canonical), ,
           drop = FALSE]
  model <- c1$tier >= 3L
  if (!nrow(c1)) return(none)
  en_f <- trimws(gsub(" +", " ", native_fold(canonical)))
  contains_en <- vapply(c1$name, function(n) grepl(en_f, trimws(gsub(" +", " ", native_fold(n))), fixed = TRUE),
                        logical(1))
  ok_kind <- name_kind(c1$name) == name_kind(canonical)
  ok_place <- model | vapply(c1$name, names_share_place, logical(1), english = canonical)
  c2 <- c1[ok_kind & ok_place & !contains_en, , drop = FALSE]
  if (!nrow(c2)) {
    return(list(name = NA_character_,
                why = if (all(contains_en)) "the English name is the organisation's own"
                      else if (!any(ok_kind)) "candidates are another kind (university vs hospital)"
                      else "candidates do not name the same place / unit"))
  }
  # Spelling variants of one name count together; the variant with accents
  # (the encoding-damaged raw strings lose them) and the most votes is shown.
  c2$key <- sponsor_fold_key(c2$name)
  c2$accent <- grepl("[^\\x01-\\x7F]", c2$name, perl = TRUE)
  agg <- stats::aggregate(n ~ key, data = c2, FUN = sum)
  agg$tier <- stats::aggregate(tier ~ key, data = c2, FUN = min)$tier
  best <- agg$key[order(agg$tier, -agg$n)][[1L]]
  v <- c2[c2$key == best, , drop = FALSE]
  v <- v[order(-v$accent, -v$n), , drop = FALSE]
  list(name = v$name[[1L]], why = NA_character_, tier = min(v$tier))
}
