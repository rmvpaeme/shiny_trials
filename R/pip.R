# PIP (paediatric investigation plan) substance matching for
# prepare_trial_data() and the PIP tab: substance-token normalisation, the EMA
# decisions lookup (PIP_DECISIONS_PATH) and the two substance indexes the cache
# carries as attributes. Pure functions, no Shiny.

# Normalise a raw substance string to lowercase tokens suitable for joining.
# Strips concentrations, common salt/formulation suffixes, then splits on ; and /.
# Returns a character vector (length 0 for empty input).
norm_pip_substance <- function(x) {
  if (is.na(x) || !nchar(str_trim(as.character(x)))) return(character(0))
  x <- tolower(str_squish(as.character(x)))
  x <- str_remove_all(x, "\\d+[,.]?\\d*\\s*(mg|mcg|micrograms?|µg|ug|g|ml|l|%)/?[a-z]*\\b")
  x <- str_remove_all(x,
    "\\b(hydrochloride|hydrobromide|sulfate|sulphate|phosphate|acetate|maleate|fumarate|tartrate|citrate|mesylate|tosylate|besylate|monohydrate|dihydrate|trihydrate|sesquihydrate|sodium|potassium|calcium|magnesium|zinc|aluminum|aluminium|monosodium|disodium)\\b")
  tokens <- str_squish(unlist(str_split(x, "[;/]")))
  unique(tokens[nchar(tokens) >= 4])
}

is_exploratory_substance <- function(x) {
  key <- str_to_lower(coalesce(as.character(x), ""))
  nchar(key) >= 3 &
    str_detect(key, "[[:alpha:]]") &
    !str_detect(key, regex("^\\d+[,.]?\\d*\\s*%?\\s*(w|w/v|v/v)?$|^dose$|^the placebo|\\bplacebo\\b|not yet established|not available|not applicable|^na$|^n/a$|^none$|^ml\\b|^mg\\b|micrograms?|concentrate|solution|solución|solucion|injectable|inyectable|injection|infusion|injektionslösung|iniettabile|comprimidos|recubiertos|pel[ií]cula|capsules?|tablets?|poudre|polvere|polvo|solvant|solvente|sodium chloride|nacl|magnesium stearate|kwikpen",
                           ignore_case = TRUE))
}

load_pip_decisions <- function(path = PIP_DECISIONS_PATH) {
  required <- c(
    "pip_procedure_number", "pip_decision_number", "ema_url",
    "decision_type_code", "decision_date", "active_substance", "condition"
  )
  if (!file.exists(path)) {
    return(tibble(!!!setNames(rep(list(character()), length(required)), required)))
  }

  df <- tryCatch(read.csv(path, stringsAsFactors = FALSE, check.names = FALSE),
                 error = function(e) NULL)
  if (is.null(df)) {
    warning("Could not read PIP decisions lookup at ", path)
    return(tibble(!!!setNames(rep(list(character()), length(required)), required)))
  }

  for (col in setdiff(required, names(df))) df[[col]] <- NA_character_
  df %>%
    mutate(
      pip_procedure_number = toupper(str_trim(as.character(pip_procedure_number))),
      pip_decision_number  = toupper(str_trim(as.character(pip_decision_number))),
      decision_type_code   = toupper(str_trim(decision_type_code))
    ) %>%
    select(all_of(required)) %>%
    distinct()
}

build_pip_decision_substance_index <- function(path = PIP_DECISIONS_PATH) {
  load_pip_decisions(path) %>%
    filter(!is.na(active_substance), nchar(str_trim(active_substance)) > 0) %>%
    mutate(
      pip_decision_label = coalesce(pip_decision_number, pip_procedure_number, ema_url),
      substance_token = lapply(active_substance, norm_pip_substance)
    ) %>%
    unnest(substance_token) %>%
    filter(!is.na(substance_token), nchar(str_trim(substance_token)) > 0) %>%
    distinct(substance_token, pip_decision_label, .keep_all = TRUE)
}

build_trial_pip_substance_index <- function(d) {
  empty <- tibble(
    `_id` = character(), register = character(), year = integer(),
    active_substance = character(), substance_token = character()
  )
  if (is.null(d) || nrow(d) == 0 || !"substance_label" %in% names(d)) return(empty)

  d %>%
    select(`_id`, register, year = analysis_year, substance_label) %>%
    filter(!is.na(substance_label), nchar(str_trim(substance_label)) > 0) %>%
    separate_rows(substance_label, sep = " / ") %>%
    mutate(active_substance = str_squish(substance_label)) %>%
    filter(is_exploratory_substance(active_substance),
           !is.na(active_substance), nchar(active_substance) > 0) %>%
    mutate(substance_token = lapply(active_substance, norm_pip_substance)) %>%
    unnest(substance_token) %>%
    filter(!is.na(substance_token), nchar(str_trim(substance_token)) > 0) %>%
    distinct(`_id`, register, year, active_substance, substance_token)
}

add_pip_analysis_cache <- function(d) {
  if (is.null(d) || nrow(d) == 0) return(d)
  trial_index <- build_trial_pip_substance_index(d)
  summary <- trial_index %>%
    group_by(`_id`) %>%
    summarise(
      pip_active_substances = paste(sort(unique(active_substance)), collapse = " / "),
      pip_substance_tokens  = paste(sort(unique(substance_token)), collapse = " / "),
      .groups = "drop"
    )

  d <- d %>%
    select(-any_of(c("pip_active_substances", "pip_substance_tokens"))) %>%
    left_join(summary, by = "_id")
  if (!"pip_active_substances" %in% names(d)) d$pip_active_substances <- NA_character_
  if (!"pip_substance_tokens" %in% names(d)) d$pip_substance_tokens <- NA_character_

  attr(d, "pip_trial_substance_index") <- trial_index
  attr(d, "pip_decision_substance_index") <- build_pip_decision_substance_index()
  d
}
