# The deterministic vaccine step (PLANS/2026-12-06_substance_vaccine_step.md).
#
# Vaccines were the model's worst substances: many components, strain letters
# that decide the antigen (serotype 19A vs 19F, influenza A vs B, serogroup Y vs
# C), single components that look like the whole vaccine, and place names cut
# out of strain notation. Two curated tables place them before any model sees
# them, with the same standing as a ChEMBL/EPAR match (decided_by = "registry"):
#
#   vaccine_products.csv  brand -> one entity per product and valency
#                         (Gardasil != Gardasil 9, Prevenar 13 != 20)
#   vaccine_rules.csv     component patterns -> one entity per component
#                         ("Pneumococcal polysaccharide serotype 19A"), plus a
#                         vaccine FAMILY tag so the app can group components
#
# Products are tried first, then rules, each in file order; the first match
# wins. Patterns are ICU regexes matched against vaccine_key(): lower case,
# ASCII, single spaces, punctuation kept.
#
# canonical:
#   "epar:<alias>"  the entity EPAR files that product under (A_resolve resolves it)
#   "REJECT"        a fragment, not a substance (a bare number cut from a strain)
#   anything else   the canonical; matched case-insensitively against the live
#                   registry first, so a rule never mints a second name for a
#                   component the registry already has. {1} is the first
#                   capture group: upper-cased, roman I-III -> 1-3, W-135 -> W.
#   "a|b|c"         a combination; components are sorted like everywhere else.
#   "{list:<name>}" every serotype/type the string LISTS, each one a component
#                   (VACCINE_LISTS): "serotypes 1, 3, 4 and 6A" -> four
#                   components, never the model's guess of the whole set. A
#                   list that is exactly a product's set, in a string that says
#                   "vaccine" and not "protein", is that product.
#
# context = "influenza": the rule applies only to a string all of whose trials
# also carry an influenza string. "California" or "2004" on its own is a strain
# fragment there and nothing anywhere else.
#
# Needs: dplyr, readr, stringr, stringi.

VACCINE_RULES_VERSION <- "vaccine-rules-v3"   # v2: serotype/type lists, valencies, generic names; v3: DTP-family combinations

vaccine_key <- function(x) {
  x <- stringi::stri_trans_general(as.character(x), "Latin-ASCII")
  stringr::str_squish(tolower(gsub("[®™]", "", x)))
}

.vaccine_read <- function(path, need) {
  if (!file.exists(path)) stop("missing ", path, call. = FALSE)
  t <- readr::read_csv(path, show_col_types = FALSE, progress = FALSE,
                       col_types = readr::cols(.default = "c"), na = "")
  miss <- setdiff(need, names(t))
  if (length(miss)) stop(basename(path), " lacks column(s): ", paste(miss, collapse = ", "), call. = FALSE)
  bad <- vapply(t[[need[[3L]]]], function(p) inherits(try(stringr::str_detect("x", p), silent = TRUE), "try-error"),
                logical(1))
  if (any(bad)) stop(basename(path), ": invalid pattern in row(s) ", paste(which(bad), collapse = ", "), call. = FALSE)
  dup <- t[[need[[1L]]]][duplicated(t[[need[[1L]]]])]
  if (length(dup)) stop(basename(path), ": duplicate id(s) ", paste(dup, collapse = ", "), call. = FALSE)
  t
}
vaccine_rules_read <- function(path) {
  t <- .vaccine_read(path, c("rule_id", "family", "pattern", "canonical", "context"))
  t$context[is.na(t$context)] <- ""
  t
}
vaccine_products_read <- function(path) {
  t <- .vaccine_read(path, c("product_id", "family", "brand_pattern", "canonical"))
  t |> dplyr::rename(rule_id = product_id, pattern = brand_pattern) |> dplyr::mutate(context = "")
}

.ROMAN <- c(i = "1", ii = "2", iii = "3", one = "1", two = "2", three = "3")
.vaccine_cap <- function(v) {
  v <- gsub("\\s+", "", toupper(v))          # "23 F" -> "23F"
  r <- .ROMAN[tolower(v)]
  v <- ifelse(!is.na(r), r, v)
  sub("^W-?135$", "W", v)
}
# Lists of serotypes / types. `token`'s groups are alternatives (pneumo: a
# designation with a letter, which may run into the next number as in "9V14",
# or a bare number). `drop` removes
# numbers that are not designations (doses, valencies, carrier, product codes)
# before the tokens are read.
.VAX_LIST_DROP <- c("\\b[0-9]+(?:[.,][0-9]+)?\\s*(?:mg|ug|mcg|microg\\w*|ml|%|iu|units?|x\\s*10\\S*)\\b",
                    "crm[ -]?197", "\\b[0-9]+[ -]?valent\\b", "\\b[0-9]+\\s+s\\w*ro\\w*",
                    "\\b(?:mixture|mix)\\s+of\\s+[0-9]+", "\\bpcv[ -]?[0-9]+", "\\bv[0-9]{3}\\b")
VACCINE_LISTS <- list(
  pneumo = list(
    token = paste0("(?<![0-9.])(?:(6[abc]|7[af]|9[nv]|10a|11a|12f|15[abc]|16f|17f|18c|19[af]|20[ab]|22f|23[abf]|24f|33f|35[bf])(?![a-z])",
                   "|(38|31|20|14|8|5|4|3|2|1)(?![0-9a-z]))"),
    component = "Pneumococcal polysaccharide serotype %s", min = 2L, sets = character()),
  hpv = list(
    token = "(?<![0-9.])(68|59|58|56|52|51|45|39|35|33|31|18|16|11|6)(?![0-9])",
    component = "Human papillomavirus type %s L1 protein", min = 2L,
    sets = c("11,16,18,6" = "epar:gardasil", "16,18" = "epar:cervarix",
             "11,16,18,31,33,45,52,58,6" = "epar:gardasil 9"),
    set_when = "vaccin", set_unless = "protein"))

.vaccine_list <- function(name, key) {
  cfg <- VACCINE_LISTS[[name]]
  if (is.null(cfg)) stop("unknown vaccine list '", name, "'", call. = FALSE)
  k <- gsub("(?<=[0-9a-z])ps-", " ps-", key, perl = TRUE)        # "18CPS-DT" -> "18C PS-DT"
  for (d in .VAX_LIST_DROP) k <- gsub(d, " ", k, perl = TRUE)
  m <- stringr::str_match_all(k, cfg$token)[[1L]]
  g <- m[, -1L, drop = FALSE]; g[is.na(g)] <- ""
  tok <- unique(toupper(apply(g, 1L, paste, collapse = "")))   # one group matches per token
  tok <- tok[!is.na(tok) & nzchar(tok)]
  if (length(tok) < cfg$min) return(NA_character_)
  tok <- tok[order(suppressWarnings(as.integer(gsub("[A-Z]", "", tok))), tok)]
  set <- paste(sort(tolower(tok)), collapse = ",")
  if (length(cfg$sets) && !is.na(cfg$sets[set]) && grepl(cfg$set_when, key) && !grepl(cfg$set_unless, key)) {
    return(unname(cfg$sets[set]))
  }
  paste(sprintf(cfg$component, tok), collapse = "|")
}

# Brand-less DTP-family combinations ("DIPHTHERIA, TETANUS, PERTUSSIS ACELLULAR,
# COMPONENT, HEPATITIS B RDNA, POLIOMYELITIS INACT. AND HAEMOPHILUS TYPE B
# CONJUGATE VACCINE"): the combination of the components the string names, in
# the registry's component names. The model minted these with long free-text
# components (pilot 2026-12-09). Pertussis is split into its antigens only when
# the string names them; otherwise it is the generic "Pertussis vaccine" (the
# number of acellular antigens differs between products: 2, 3 or 5).
.DTP_PARTS <- list(
  list(re = "diph?th?e?ri|dipt|difter|dift",  name = "Diphtheria toxoid",  family = "Diphtheria vaccine"),
  list(re = "tetan|tetn",                     name = "Tetanus toxoid",     family = "Tetanus vaccine"),
  list(re = "hepatit\\w*\\s*b\\b|\\bhbsag\\b|\\bhep\\s*b\\b|\\bhbv\\b",
       name = "Hepatitis b surface antigen", family = "Hepatitis B vaccine"),
  list(re = "haemophil|hemophil|\\bhib\\b|polyribosyl",
       name = "Haemophilus influenzae type b polysaccharide", family = "Hib vaccine"))
.DTP_PERT <- c("Bordetella pertussis toxin" = "pertussis\\s+tox|\\bpt\\b|toxoide?\\s+pertuss",
               "Bordetella pertussis filamentous hemagglutinin" = "filament|fibrillar|\\bfha\\b",
               "Bordetella pertussis pertactin autotransporter" = "pertactin|\\bprn\\b",
               "Bordetella pertussis fimbriae 2 and 3" = "fimbri|\\bfim\\b")
.DTP_FAMILY_ORDER <- c("Diphtheria vaccine", "Tetanus vaccine", "Pertussis vaccine", "Hepatitis B vaccine",
                       "Polio vaccine", "Hib vaccine")
.vaccine_dtp <- function(key) {
  parts <- character(); fam <- "Pertussis vaccine"
  abbr <- grepl("\\b(?:t?dap|dtp|dtwp)\\b", key, perl = TRUE)     # Tdap, DTaP, DTP, DTwP: D + T + P (not DTPA, a chelator)
  for (p in .DTP_PARTS) {
    if (grepl(p$re, key, perl = TRUE) || (abbr && p$name %in% c("Diphtheria toxoid", "Tetanus toxoid"))) {
      parts <- c(parts, p$name); fam <- c(fam, p$family)
    }
  }
  pert <- names(.DTP_PERT)[vapply(.DTP_PERT, grepl, logical(1), x = key, perl = TRUE)]
  parts <- c(parts, if (length(pert)) pert else "Pertussis vaccine")
  if (grepl("polio|\\bipv\\b|\\bopv\\b", key, perl = TRUE)) {
    parts <- c(parts, if (grepl("\\blive\\b|\\boral\\b|\\bopv\\b|sabin", key, perl = TRUE))
      "Poliovirus vaccine live oral" else "Poliovirus vaccine inactivated")
    fam <- c(fam, "Polio vaccine")
  }
  if (length(parts) < 2L) return(NA_character_)
  fam <- intersect(.DTP_FAMILY_ORDER, fam)
  structure(paste(unique(parts), collapse = "|"), family = paste(fam, collapse = "|"))
}

.vaccine_fill <- function(template, caps, key = NA_character_) {
  if (startsWith(template, "{list:")) return(.vaccine_list(sub("^\\{list:([a-z]+)\\}$", "\\1", template), key))
  if (identical(template, "{combo:dtp}")) return(.vaccine_dtp(key))
  if (!grepl("{1}", template, fixed = TRUE)) return(template)
  v <- caps[!is.na(caps) & nzchar(caps)]
  if (!length(v)) return(NA_character_)
  sub("{1}", .vaccine_cap(v[[1L]]), template, fixed = TRUE)
}
.vaccine_sort_combo <- function(x) {
  ifelse(grepl("|", x, fixed = TRUE) & !startsWith(x, "epar:"),
         vapply(strsplit(x, "|", fixed = TRUE), function(p) paste(p[order(tolower(p))], collapse = "|"),
                character(1)),
         x)
}

# One pass over a table: the first matching row per key. Returns rule_id,
# family, canonical (filled) for every key, NA where nothing matched.
.vaccine_pass <- function(keys, tab) {
  out <- tibble::tibble(rule_id = rep(NA_character_, length(keys)), family = NA_character_,
                        canonical = NA_character_, source = NA_character_)
  todo <- seq_along(keys)
  for (i in seq_len(nrow(tab))) {
    if (!length(todo)) break
    m <- stringr::str_match(keys[todo], tab$pattern[[i]])
    hit <- !is.na(m[, 1L])
    if (!any(hit)) next
    idx <- todo[hit]
    caps <- m[hit, -1L, drop = FALSE]
    filled <- lapply(seq_along(idx), function(j) .vaccine_fill(tab$canonical[[i]], caps[j, ], keys[idx[j]]))
    canon <- vapply(filled, function(v) as.character(v)[[1L]], character(1))
    fam <- vapply(filled, function(v) attr(v, "family") %||% tab$family[[i]], character(1))
    ok <- !is.na(canon)
    out$rule_id[idx[ok]] <- tab$rule_id[[i]]
    out$family[idx[ok]] <- fam[ok]
    out$canonical[idx[ok]] <- .vaccine_sort_combo(canon[ok])
    todo <- setdiff(todo, idx[ok])
  }
  out
}

# Strings whose trials make them influenza context: every trial that carries the
# string also carries a string an influenza rule or product placed, or that
# names influenza outright.
.FLU_CONTEXT <- paste0("influen[sz]|\\bgrip|griep|h(?:a?e)?m+ag+lut+in|hemaglut|(?:^|[^a-z])[ab]/[a-z]|",
                       "\\bh[1-9]\\s?n[1-9]\\b|yamagata")
.FLU_NOT <- "haemophil|influenzae|botul|filament|fibrillar|parainfluen"

# strings: raw strings to classify. raw: the trial table (`_id`, raw_substance),
# for influenza context. Returns one row per matched string: raw_substance,
# rule_id, family, canonical, source ("product" / "rule").
vaccine_classify <- function(strings, raw, rules, products) {
  strings <- unique(strings[!is.na(strings)])
  empty <- tibble::tibble(raw_substance = character(), rule_id = character(), family = character(),
                          canonical = character(), source = character())
  if (!length(strings)) return(empty)
  keys <- vaccine_key(strings)
  p <- .vaccine_pass(keys, products); p$source[!is.na(p$rule_id)] <- "product"
  # A string naming two different products ("Botox, Dysport, Xeomin") is a list,
  # not one of them: it goes to the model.
  n_prod <- Reduce(`+`, lapply(products$pattern, function(pt) stringr::str_detect(keys, pt)))
  multi <- n_prod > 1L
  p[multi, c("rule_id", "family", "canonical", "source")] <- NA_character_
  free <- rules[!nzchar(rules$context), ]
  ctx  <- rules[nzchar(rules$context), ]
  todo <- is.na(p$rule_id) & !multi
  r <- .vaccine_pass(keys[todo], free); r$source[!is.na(r$rule_id)] <- "rule"
  res <- p; res[todo, ] <- r

  # Influenza context, judged on the whole trial table.
  todo <- which(is.na(res$rule_id) & !multi)
  if (length(todo) && nrow(ctx) && !is.null(raw)) {
    allk <- vaccine_key(raw$raw_substance)
    flu_str <- grepl(.FLU_CONTEXT, allk, perl = TRUE) & !grepl(.FLU_NOT, allk, perl = TRUE)
    placed_flu <- strings[!is.na(res$family) & grepl("Influenza", res$family, fixed = TRUE)]
    flu_trials <- unique(raw$`_id`[flu_str | raw$raw_substance %in% placed_flu])
    cand <- strings[todo]
    tr <- raw[raw$raw_substance %in% cand, c("_id", "raw_substance")]
    all_flu <- tapply(tr$`_id` %in% flu_trials, tr$raw_substance, all)
    in_ctx <- todo[!is.na(all_flu[cand]) & all_flu[cand]]
    if (length(in_ctx)) {
      c2 <- .vaccine_pass(keys[in_ctx], ctx); c2$source[!is.na(c2$rule_id)] <- "rule"
      res[in_ctx, ] <- c2
    }
  }
  dplyr::bind_cols(tibble::tibble(raw_substance = strings), res) |> dplyr::filter(!is.na(rule_id))
}

# ── For the vaccine mint (C_mint --vaccines) ──────────────────────────────────
# A coarse family per raw string, so vaccine mint blocks never mix families (a
# pertussis block must not see pneumococcal references). NA = no family word.
VACCINE_FAMILY_HINTS <- c(
  pneumococcal  = "pneumo|neumoc|serot[iy]p|\\bpcv|prevenar|prevnar|synflorix|vaxneuvance",
  meningococcal = "mening|serogroup|\\bmen[acwyb]\\b|\\bmen[acwyb]-|nhba|\\bnada\\b|fhbp|\\bomv\\b|outer membrane",
  pertussis     = "pertuss|pertactin|filament|\\bfha\\b|fimbri|\\bprn\\b",
  diphtheria_tetanus = "diphth|dipht|difter|tetan|toxoid|anatox",
  hepatitis     = "hepatit|\\bhbsag\\b|\\bhav\\b",
  polio         = "polio|mahoney|saukett|sabin",
  hib           = "haemophil|hemophil|\\bhib\\b|polyribosyl",
  hpv           = "papilloma|\\bhpv",
  influenza     = "influen|\\bgrip|griep|h(?:a?e)?m+ag+lut+in|hemaglut|(?:^|[^a-z])[ab]/[a-z]|\\bh[1-9]\\s?n[1-9]\\b|yamagata|\\bivr\\b|nymc|-like",
  mmrv          = "measl|morbil|mumps|parotit|rubel|varicel|zoster|\\bvzv\\b|\\boka\\b",
  covid         = "covid|sars-?cov|ncov|spike",
  rsv           = "\\brsv\\b|syncytial",
  rotavirus     = "rota\\s?virus|\\bhrv\\b",
  botulinum     = "botul",
  other_vaccine = "vaccin|vacuna|impfstoff|antigen|virus|strain")
vaccine_family_hint <- function(x) {
  k <- vaccine_key(x)
  out <- rep(NA_character_, length(k))
  for (f in names(VACCINE_FAMILY_HINTS)) {
    hit <- is.na(out) & grepl(VACCINE_FAMILY_HINTS[[f]], k, perl = TRUE)
    out[hit] <- f
  }
  out
}

# The canonical name patterns the vaccine prompt shows, generated from
# vaccine_rules.csv so the prompt and the rules cannot drift apart.
vaccine_prompt_patterns <- function(rules) {
  r <- rules[rules$canonical != "REJECT" & !startsWith(rules$canonical, "epar:") &
               !nzchar(rules$context), , drop = FALSE]
  is_list <- startsWith(r$canonical, "{list:")
  r$canonical[is_list] <- vapply(sub("^\\{list:([a-z]+)\\}$", "\\1", r$canonical[is_list]),
                                 function(n) sprintf(VACCINE_LISTS[[n]]$component, "{1}"), character(1))
  r$canonical[r$canonical == "{combo:dtp}"] <- paste(
    "Diphtheria toxoid|Tetanus toxoid|Pertussis vaccine (or the named pertussis antigens)",
    "(+ Hepatitis b surface antigen, Poliovirus vaccine inactivated,",
    "Haemophilus influenzae type b polysaccharide when named)")
  r$canonical <- gsub("{1}", "<serotype/type>", r$canonical, fixed = TRUE)
  r <- r[!duplicated(r$canonical), , drop = FALSE]
  by_fam <- split(r$canonical, r$family)
  paste(vapply(names(by_fam), function(f) sprintf("  %s: %s", f, paste(sprintf("'%s'", by_fam[[f]]), collapse = "; ")),
               character(1)), collapse = "\n")
}
