# The canonical entity registry, and the assignment of raw strings to it.
#
# This replaces the 16,545-row alias index. The difference is not size but
# provenance: every row here records which model and prompt version produced it
# and how confident it was, so a decision can be re-derived, superseded, or
# audited. The old index recorded a `source` string and nothing else, which is
# why it could hold 16,545 rows without a single human-verified one.
#
# Two tables:
#
#   registry     one row per organisation. Minted by pass B, merged by pass D.
#   assignments  one row per raw string, pointing at an entity.
#
# Merges never delete. A merged entity keeps its row and gains `merged_into`, so
# the registry stays an append-mostly log and "why is this string labelled X?"
# is answerable by following the chain rather than guessing.
#
# HUMAN DECISIONS OUTRANK MODEL DECISIONS AND ARE NEVER OVERWRITTEN. A row with
# decided_by = "human" is pinned: re-running a pass leaves it alone. That is the
# property that makes review cumulative instead of Sisyphean.
#
# DETERMINISTIC DECISIONS OUTRANK MODEL DECISIONS TOO. decided_by = "registry"
# (substances: an exact ChEMBL/EPAR match, the identity rule, the placebo rule)
# is an external fact, not an opinion, so a model answer never replaces it and a
# registry entity never loses a merge to a model-minted one. Order:
# human > registry > model. Sponsors have no "registry" rows, so for them this
# is the human rule alone.

suppressPackageStartupMessages({
  library(dplyr)
  library(readr)
  library(tibble)
})

`%||%` <- function(a, b) if (!is.null(a)) a else b

# `legal_entity` and `parent` model the sponsor hierarchy (brand vs legal entity
# vs subsidiary). `salt_form` and `brand` are their substance counterparts:
# canonical is the INN base, so "methotrexate sodium" resolves to Methotrexate
# with salt_form = "sodium", and "Metoject" with brand = "Metoject".
#
# Both domains share one column set rather than each getting its own, because
# write_table_atomic() back-fills any column a caller does not supply (see
# below). Sponsors leave the substance columns NA and vice versa, and neither
# pipeline needs to know the other's schema.
REGISTRY_COLS <- c(
  "entity_id", "canonical", "legal_entity", "parent", "entity_type",
  "salt_form", "brand",
  "confidence", "decided_by", "decided_at_utc",
  "model_id", "prompt_version", "merged_into", "note"
)

# The raw-string column is the one genuinely domain-specific name in this file.
# Every function that touches it takes `raw_col`, defaulting to the sponsor
# name so existing callers are unaffected.
assignment_cols <- function(raw_col = "raw_sponsor") {
  c(raw_col, "entity_id", "confidence", "channel", "reason",
    "decided_by", "decided_at_utc", "model_id", "prompt_version")
}

ASSIGNMENT_COLS <- assignment_cols()

utc_now <- function() format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

# ── Empty / IO ────────────────────────────────────────────────────────────────

# Every column REGISTRY_COLS names is created here. An earlier version omitted
# legal_entity, which round-tripped fine only because write_table_atomic()
# back-fills it — leaving a fresh in-memory registry with a schema that
# disagreed with its own column contract.
registry_empty <- function() {
  tibble::tibble(
    entity_id = character(), canonical = character(), legal_entity = character(),
    parent = character(), entity_type = character(),
    salt_form = character(), brand = character(),
    confidence = numeric(), decided_by = character(),
    decided_at_utc = character(), model_id = character(),
    prompt_version = character(), merged_into = character(), note = character()
  )
}

assignments_empty <- function(raw_col = "raw_sponsor") {
  out <- tibble::tibble(
    entity_id = character(), confidence = numeric(),
    channel = character(), reason = character(), decided_by = character(),
    decided_at_utc = character(), model_id = character(), prompt_version = character()
  )
  out[[raw_col]] <- character()
  out[, assignment_cols(raw_col)]
}

registry_read <- function(path) {
  if (!file.exists(path)) return(registry_empty())
  readr::read_csv(path, show_col_types = FALSE, progress = FALSE, col_types = readr::cols(
    .default = readr::col_character(), confidence = readr::col_double()
  ))
}

assignments_read <- function(path, raw_col = "raw_sponsor") {
  if (!file.exists(path)) return(assignments_empty(raw_col))
  readr::read_csv(path, show_col_types = FALSE, progress = FALSE, col_types = readr::cols(
    .default = readr::col_character(), confidence = readr::col_double()
  ))
}

# Atomic: a half-written registry is worse than none, and these are the files
# every later pass reads.
write_table_atomic <- function(x, path, cols, sort_by) {
  missing <- setdiff(cols, names(x))
  for (m in missing) x[[m]] <- NA
  x <- x |>
    dplyr::select(dplyr::all_of(cols)) |>
    dplyr::arrange(dplyr::across(dplyr::all_of(sort_by)))
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  tmp <- paste0(path, ".tmp")
  readr::write_csv(x, tmp, na = "", eol = "\n")
  invisible(file.rename(tmp, path))
}

registry_write    <- function(x, path) write_table_atomic(x, path, REGISTRY_COLS, "entity_id")
assignments_write <- function(x, path, raw_col = "raw_sponsor") {
  write_table_atomic(x, path, assignment_cols(raw_col), raw_col)
}

# ── Protected rows ────────────────────────────────────────────────────────────
# Rows no model pass may replace. Every pass that writes model assignments goes
# through assignments_protect(), so the rule lives in one place.

PROTECTED_DECIDERS <- c("human", "registry")

# Merge `new` (model rows) into `cur`: a new row replaces an unprotected row for
# the same raw string, never a protected one. The protected rows a pass tried to
# replace are counted and reported, not dropped in silence: an import whose work
# list was frozen before A_resolve placed a string is exactly that case.
assignments_protect <- function(cur, new, raw_col = "raw_sponsor", verbose = TRUE,
                                label = "assignments") {
  prot <- cur |> dplyr::filter(decided_by %in% PROTECTED_DECIDERS)
  hit  <- new[[raw_col]] %in% prot[[raw_col]]
  if (verbose && any(hit)) {
    by <- table(prot$decided_by[match(new[[raw_col]][hit], prot[[raw_col]])])
    message(sprintf("  %s: kept %d protected row(s) a model answer tried to replace (%s)",
                    label, sum(hit), paste(names(by), by, sep = " ", collapse = ", ")))
  }
  new  <- new[!hit, , drop = FALSE]
  keep <- cur |> dplyr::filter(!decided_by %in% PROTECTED_DECIDERS,
                               !.data[[raw_col]] %in% new[[raw_col]])
  out <- dplyr::bind_rows(prot, keep, new)
  attr(out, "skipped_protected") <- sum(hit)
  out
}

# ── Minting ───────────────────────────────────────────────────────────────────
# Sequential IDs, never reused. A content hash of the canonical was the
# alternative and is worse: consolidation edits canonicals, and an ID that moves
# when its label is corrected cannot anchor an assignment.

next_entity_id <- function(reg) {
  if (!nrow(reg)) return("ent_000001")
  n <- suppressWarnings(max(as.integer(sub("^ent_", "", reg$entity_id)), na.rm = TRUE))
  if (!is.finite(n)) n <- 0L
  sprintf("ent_%06d", n + 1L)
}

registry_add <- function(reg, canonical, legal_entity = NA_character_, parent = NA_character_,
                         entity_type = NA_character_, salt_form = NA_character_,
                         brand = NA_character_, confidence = NA_real_,
                         decided_by = "model", model_id = NA_character_,
                         prompt_version = NA_character_, note = NA_character_) {
  # IDs are allocated in one shot. The obvious loop — call next_entity_id(),
  # bind_rows the new entity, repeat — is O(n^2) in tibble allocations. It was
  # fine while only B_mint called this, a few thousand entities in block-sized
  # chunks, but A_resolve mints the whole 17,272-entry ChEMBL vocabulary in a
  # single call and the loop did not finish in two minutes. Sequential numbering
  # makes the batch form exactly equivalent.
  start <- if (!nrow(reg)) {
    0L
  } else {
    n <- suppressWarnings(max(as.integer(sub("^ent_", "", reg$entity_id)), na.rm = TRUE))
    if (!is.finite(n)) 0L else n
  }
  ids <- sprintf("ent_%06d", start + seq_along(canonical))
  new <- tibble::tibble(
    entity_id = ids, canonical = canonical, legal_entity = legal_entity,
    parent = parent, entity_type = entity_type,
    salt_form = salt_form, brand = brand,
    confidence = confidence, decided_by = decided_by,
    decided_at_utc = utc_now(), model_id = model_id,
    prompt_version = prompt_version, merged_into = NA_character_, note = note
  )
  list(registry = dplyr::bind_rows(reg, new), entity_ids = ids)
}

# ── Materialising from mint output ────────────────────────────────────────────
# Pass B writes clusters, not a registry. This turns them into one, and it is
# deliberately re-runnable: minting more blocks and calling this again extends
# the registry rather than rebuilding it.
#
# Two entities minted with the SAME canonical in different blocks are collapsed
# here. That happens routinely — a sponsor with more than max_block variants
# spills into a second block, and both blocks name it identically. Merging on an
# exact canonical match is safe; anything subtler is pass D's job.

registry_from_clusters <- function(clusters, reg = registry_empty(),
                                   assignments = assignments_empty(raw_col),
                                   raw_col = "raw_sponsor") {
  # Tolerate a cache written by an earlier prompt version that lacks newer
  # columns. Bumping PROMPT_VERSION invalidates cache KEYS but the old CSV is
  # still read, and a missing column here would abort the run rather than
  # degrade — losing a batch that has already been paid for.
  for (col in c("legal_entity", "parent", "entity_type", "salt_form", "brand",
                "reason", "model_id", "prompt_version", "confidence")) {
    if (!col %in% names(clusters)) clusters[[col]] <- NA
  }

  cl <- clusters |>
    dplyr::filter(!is.na(canonical), nzchar(canonical), !is.na(.data[[raw_col]]))
  if (!nrow(cl)) return(list(registry = reg, assignments = assignments))

  # One row per (block, cluster, canonical). Grouping by (block, cluster) alone
  # and taking first(canonical) would silently DROP an entity if a cluster ever
  # carried two canonicals — B_mint cannot produce that shape, but losing an
  # organisation without a trace is the wrong way to find out it did.
  dupes <- cl |>
    dplyr::distinct(block_id, cluster_no, canonical) |>
    dplyr::count(block_id, cluster_no, name = "n_canon") |>
    dplyr::filter(n_canon > 1L)
  if (nrow(dupes)) {
    warning(sprintf(
      "%d cluster(s) carry more than one canonical; each becomes its own entity rather than being dropped: %s",
      nrow(dupes), paste(head(dupes$block_id, 5), collapse = ", ")), call. = FALSE)
  }

  minted <- cl |>
    dplyr::group_by(block_id, cluster_no, canonical) |>
    dplyr::summarise(
      legal_entity   = dplyr::first(legal_entity),
      parent         = dplyr::first(parent),
      entity_type    = dplyr::first(entity_type),
      salt_form      = dplyr::first(salt_form),
      brand          = dplyr::first(brand),
      confidence     = suppressWarnings(as.numeric(dplyr::first(confidence))),
      model_id       = dplyr::first(model_id),
      prompt_version = dplyr::first(prompt_version),
      .groups        = "drop"
    )

  # Canonical -> TERMINAL entity, over EVERY registry row rather than only live
  # ones, with live rows winning ties.
  #
  # Keying on live rows alone resurrects consolidation. A canonical whose entity
  # was merged away is not "known", so it is minted again as a fresh live entity
  # and its raw strings are re-pointed at the duplicate. Measured on the real
  # 7,238-row registry, ONE re-materialisation added 284 entities — exactly the
  # merged set — and re-pointed 527 assignments, undoing every
  # `D_consolidate --apply`. Nothing errored, and nothing in the output looked
  # wrong: the registry simply grew back.
  #
  # This matters far beyond the obvious case, because `C_assign.R` re-materialises
  # the WHOLE mint cache on every invocation, so the damage lands on any re-run —
  # by hand or unattended. Idempotent materialisation is the precondition for
  # running this pipeline on a schedule. tests/sponsor_v2_idempotence.R pins it.
  term <- tibble::tibble(
    canonical = reg$canonical,
    entity_id = resolve_entity(reg, reg$entity_id),
    is_live   = is.na(reg$merged_into)
  ) |>
    dplyr::filter(!is.na(canonical), nzchar(canonical), !is.na(entity_id)) |>
    dplyr::arrange(dplyr::desc(is_live)) |>
    dplyr::distinct(canonical, .keep_all = TRUE)
  known <- setNames(term$entity_id, term$canonical)

  fresh <- minted |> dplyr::filter(!canonical %in% names(known))
  # Distinct canonical, best confidence wins the attributes.
  fresh1 <- fresh |>
    dplyr::arrange(canonical, dplyr::desc(dplyr::coalesce(confidence, 0))) |>
    dplyr::distinct(canonical, .keep_all = TRUE)

  if (nrow(fresh1)) {
    added <- registry_add(
      reg, canonical = fresh1$canonical, legal_entity = fresh1$legal_entity,
      parent = fresh1$parent,
      entity_type = fresh1$entity_type, salt_form = fresh1$salt_form,
      brand = fresh1$brand, confidence = fresh1$confidence,
      decided_by = "model", model_id = fresh1$model_id,
      prompt_version = fresh1$prompt_version
    )
    reg <- added$registry
    known <- c(known, setNames(added$entity_ids, fresh1$canonical))
  }

  new_assign <- cl |>
    dplyr::transmute(
      !!raw_col      := .data[[raw_col]],
      entity_id      = unname(known[canonical]),
      confidence     = suppressWarnings(as.numeric(confidence)),
      channel        = "mint",
      reason         = reason,
      decided_by     = "model",
      decided_at_utc = utc_now(),
      model_id, prompt_version
    ) |>
    dplyr::filter(!is.na(entity_id)) |>
    dplyr::distinct(.data[[raw_col]], .keep_all = TRUE)

  # Human and registry (deterministic) assignments are never overwritten.
  list(registry = reg,
       assignments = assignments_protect(assignments, new_assign, raw_col,
                                         label = "materialise"))
}

# ── Merge resolution ──────────────────────────────────────────────────────────
# merged_into can chain (A -> B -> C) if consolidation runs more than once.
# Resolving to the terminal entity is what every consumer actually wants, and
# doing it in one place stops each caller inventing a different half-correct
# version. Cycles are broken rather than hung on: a bad merge should degrade,
# not spin.

resolve_entity <- function(reg, ids) {
  map <- setNames(reg$merged_into, reg$entity_id)
  vapply(ids, function(id) {
    seen <- character()
    cur <- id
    while (!is.na(cur) && cur %in% names(map) && !is.na(map[[cur]])) {
      if (cur %in% seen) break            # cycle
      seen <- c(seen, cur)
      cur <- map[[cur]]
    }
    cur %||% NA_character_
  }, character(1), USE.NAMES = FALSE)
}

registry_live <- function(reg) reg |> dplyr::filter(is.na(merged_into))

# Apply pass D's decisions. `merges` is tibble(loser_id, winner_id, reason).
# A merge involving a human-pinned entity is refused rather than applied
# silently — the point of pinning is that a later automated pass cannot undo it.
registry_apply_merges <- function(reg, assignments, merges, model_id = NA_character_,
                                  prompt_version = NA_character_) {
  if (!nrow(merges)) return(list(registry = reg, assignments = assignments, applied = 0L, refused = 0L))

  pinned <- reg$entity_id[reg$decided_by %in% "human"]
  blocked <- merges$loser_id %in% pinned
  if (any(blocked)) {
    message(sprintf("  refusing %d merge(s) of human-decided entities", sum(blocked)))
  }
  # A deterministic (registry) entity never loses to a model-minted one: that
  # would relabel every string ChEMBL/EPAR placed with a name a model chose.
  # Registry -> registry (salt rollup) and registry -> human stay allowed.
  dec <- setNames(reg$decided_by, reg$entity_id)
  win_dec <- unname(dec[resolve_entity(reg, merges$winner_id)])
  det <- !blocked & unname(dec[merges$loser_id]) %in% "registry" &
    !win_dec %in% c("registry", "human")
  if (any(det)) {
    message(sprintf("  refusing %d merge(s) of a registry entity into a model entity", sum(det)))
  }
  blocked <- blocked | det
  m <- merges[!blocked, , drop = FALSE]
  m <- m[m$loser_id != m$winner_id, , drop = FALSE]
  if (!nrow(m)) return(list(registry = reg, assignments = assignments, applied = 0L,
                            refused = sum(blocked)))

  reg2 <- reg |>
    dplyr::left_join(m |> dplyr::select(loser_id, winner_id, merge_reason = reason),
                     by = c("entity_id" = "loser_id")) |>
    dplyr::mutate(
      merged_into = dplyr::coalesce(merged_into, winner_id),
      note = dplyr::coalesce(note, merge_reason)
    ) |>
    dplyr::select(-winner_id, -merge_reason)

  # Re-point assignments at the terminal entity, but never a human-decided one.
  moved <- resolve_entity(reg2, assignments$entity_id)
  keep_human <- assignments$decided_by %in% "human"
  assignments2 <- assignments |>
    dplyr::mutate(entity_id = ifelse(keep_human, entity_id, moved))

  list(registry = reg2, assignments = assignments2, applied = nrow(m), refused = sum(blocked))
}

# ── Rename (a new name for the SAME organisation) ─────────────────────────────
# Renaming a canonical in place breaks idempotent materialisation: the mint
# cache still holds the old name, registry_from_clusters() finds no row with
# it, and the next run mints a duplicate entity. So a rename is a merge: the
# new name becomes the live row (a merged-away row that already carries it is
# revived, otherwise a new row is added with the old row's attributes) and the
# old row is merged into it. The old name keeps resolving, through the chain.
# renames: entity_id (live), canonical (new name), note. Human-decided
# entities are refused; a new name already live on ANOTHER entity is a merge
# question, not a rename, and is refused too. "Already live" ignores accents,
# case, spaces and punctuation (name_accent_key): 'Universita degli Studi di
# Torino' next to 'Università degli Studi di Torino' is one organisation twice.
name_accent_key <- function(x) {
  tolower(gsub("[^A-Za-z0-9]", "", stringi::stri_trans_general(dplyr::coalesce(x, ""), "Latin-ASCII")))
}
registry_rename <- function(reg, assignments, renames) {
  out <- list(registry = reg, assignments = assignments, renamed = 0L,
              refused = dplyr::mutate(renames[0, , drop = FALSE], why = character()))
  if (!nrow(renames)) return(out)
  if (!"note" %in% names(renames)) renames$note <- NA_character_
  refused <- list()
  for (i in seq_len(nrow(renames))) {
    e <- renames$entity_id[[i]]; nm <- renames$canonical[[i]]
    row <- match(e, reg$entity_id)
    why <- if (is.na(row) || !is.na(reg$merged_into[[row]])) "not a live entity"
      else if (reg$decided_by[[row]] %in% "human") "human-decided"
      else if (identical(reg$canonical[[row]], nm)) "same name"
      else NA_character_
    same <- which(reg$canonical %in% nm)
    near <- which(name_accent_key(reg$canonical) == name_accent_key(nm))
    if (is.na(why) && length(near) && any(resolve_entity(reg, reg$entity_id[near]) != e))
      why <- "name belongs to another entity"
    if (!is.na(why)) { refused[[length(refused) + 1L]] <- dplyr::mutate(renames[i, ], why = why); next }
    if (length(same)) {
      x <- same[[1L]]
      for (col in c("legal_entity", "parent", "entity_type"))
        if (is.na(reg[[col]][[x]])) reg[[col]][[x]] <- reg[[col]][[row]]
      reg$merged_into[[x]] <- NA_character_
      reg$note[[x]] <- dplyr::coalesce(renames$note[[i]], reg$note[[x]])
      new_id <- reg$entity_id[[x]]
    } else {
      added <- registry_add(reg, canonical = nm, legal_entity = reg$legal_entity[[row]],
                            parent = reg$parent[[row]], entity_type = reg$entity_type[[row]],
                            salt_form = reg$salt_form[[row]], brand = reg$brand[[row]],
                            confidence = suppressWarnings(as.numeric(reg$confidence[[row]])),
                            decided_by = reg$decided_by[[row]], model_id = reg$model_id[[row]],
                            prompt_version = reg$prompt_version[[row]], note = renames$note[[i]])
      reg <- added$registry; new_id <- added$entity_ids
    }
    reg$merged_into[[row]] <- new_id
    reg$note[[row]] <- dplyr::coalesce(reg$note[[row]], paste0("renamed to ", nm))
    out$renamed <- out$renamed + 1L
  }
  keep_human <- assignments$decided_by %in% "human"
  moved <- resolve_entity(reg, assignments$entity_id)
  assignments$entity_id <- ifelse(keep_human, assignments$entity_id, moved)
  out$registry <- reg; out$assignments <- assignments
  out$refused <- if (length(refused)) dplyr::bind_rows(refused) else
    dplyr::mutate(renames[0, , drop = FALSE], why = character())
  out
}

# ── Merge overrides (read at D_consolidate --apply) ───────────────────────────
# A person's verdict on a merge the model PROPOSED. Keyed on canonical names
# (folded), not entity ids, because ids change between rebuilds.
#   action = veto    the proposal is dropped, whatever its confidence
#   action = accept  the proposal passes the confidence gate and the mis-index
#                    guard; it never creates a merge the model did not propose
# winner_canonical "*" vetoes the loser going into ANY winner (a bare generic
# name such as "Centre Hospitalier Régional Universitaire").
MERGE_OVERRIDE_COLS <- c("loser_canonical", "winner_canonical", "action", "note")

merge_overrides_read <- function(path) {
  if (is.null(path) || !file.exists(path)) {
    return(tibble::tibble(loser_canonical = character(), winner_canonical = character(),
                          action = character(), note = character()))
  }
  ov <- readr::read_csv(path, show_col_types = FALSE, progress = FALSE,
                        col_types = readr::cols(.default = "c"))
  bad <- setdiff(MERGE_OVERRIDE_COLS[1:3], names(ov))
  if (length(bad)) stop(path, " lacks column(s): ", paste(bad, collapse = ", "), call. = FALSE)
  ov$action <- tolower(trimws(ov$action))
  if (any(!ov$action %in% c("veto", "accept")))
    stop(path, ": action must be 'veto' or 'accept'", call. = FALSE)
  ov
}

# merges: proposals with loser_canonical, winner_canonical, confidence.
# Returns the merges to apply, with .override = "accept" / NA (veto rows gone,
# unforced rows below min_confidence gone). Attribute "vetoed" holds the rows
# an override removed, "unused" the override rows that matched no proposal.
merge_overrides_apply <- function(merges, overrides, min_confidence = 0.8) {
  k <- function(x) sponsor_fold_key(dplyr::coalesce(x, ""))
  conf <- suppressWarnings(as.numeric(merges$confidence))
  ov <- overrides
  pair <- paste(k(ov$loser_canonical), k(ov$winner_canonical), sep = "\r")
  any_w <- ov$winner_canonical %in% "*"
  m_pair <- paste(k(merges$loser_canonical), k(merges$winner_canonical), sep = "\r")
  m_loser <- k(merges$loser_canonical)
  hit <- function(act) {
    p <- pair[ov$action == act & !any_w]; l <- k(ov$loser_canonical[ov$action == act & any_w])
    m_pair %in% p | m_loser %in% l
  }
  veto <- hit("veto"); acc <- hit("accept") & !veto
  used <- vapply(seq_len(nrow(ov)), function(i)
    if (any_w[i]) any(m_loser == k(ov$loser_canonical[i])) else any(m_pair == pair[i]), logical(1))
  merges$.override <- ifelse(acc, "accept", NA_character_)
  keep <- !veto & (acc | (!is.na(conf) & conf >= min_confidence))
  out <- merges[keep, , drop = FALSE]
  attr(out, "vetoed") <- merges[veto, , drop = FALSE]
  attr(out, "unused") <- ov[!used, , drop = FALSE]
  out
}

# ── Surface forms for indexing ────────────────────────────────────────────────
# The retrieval vocabulary is the canonicals PLUS every raw string already
# assigned to one. Indexing only canonicals would mean a new variant is compared
# against an idealised name it may share little with; indexing the observed
# variants is what lets "AKH Wien" pull in the entity someone already reached
# through "Allgemeines Krankenhaus Wien".

registry_surface_forms <- function(reg, assignments, raw_col = "raw_sponsor") {
  live <- registry_live(reg)
  from_canonical <- live |> dplyr::transmute(entity_id, label = canonical)
  from_assigned <- assignments |>
    dplyr::filter(!is.na(entity_id)) |>
    dplyr::transmute(entity_id = resolve_entity(reg, entity_id),
                     label = .data[[raw_col]]) |>
    dplyr::filter(entity_id %in% live$entity_id)
  dplyr::bind_rows(from_canonical, from_assigned) |>
    dplyr::filter(!is.na(label), nzchar(trimws(label))) |>
    dplyr::distinct(entity_id, label)
}

# ── Confidence routing ────────────────────────────────────────────────────────
# Only low-confidence rows reach the reviewer. The n_trials clause is the one
# that matters in practice: a wrong label on a 200-trial sponsor is visible on
# the dashboard's first screen, while the same error on a 1-trial string is not
# worth a person's attention.

#
# MINT RULE (opt-in, `mint_rule`; sponsor only, 2026-12-08). A consensus mint
# row stores model confidence x (k / 5), so every 3/5 row lands at <= 0.6 and
# goes to review, whatever the model said. Measured against the reference labels
# on the Qwen head mint (agreement of the string's grouping, ~5,400 strings),
# once k >= 3 the MODEL confidence predicts quality and k barely does:
#
#   model conf    3/5    4/5    5/5
#   > 0.95        94%    96%    96%
#   0.90-0.95     80%    75%    88%
#   < 0.90        71%    29%    68%
#
# So for a mint row whose reason starts "[k/5]" with k >= 3, "low confidence"
# means model confidence (stored / (k/5)) below `min_model`, or below
# `min_model_unanimous` when k = 5. Every other row (2/5 winners, adjudicated
# rows, assign rows, the substance pipeline) keeps the stored-confidence rule,
# and the high-impact clause still reads the stored confidence, so a 3/5 or 4/5
# row on a 20+ trial sponsor is still checked. Rows the rule sends get their own
# reason, "low model confidence", so the curation stats (metrics_by_reason) can
# show whether this band is right.
SPONSOR_MINT_ROUTING <- list(channel = "mint", min_model = 0.95, min_model_unanimous = 0.90)

mint_rule_low <- function(channel, reason, confidence, rule) {
  out <- rep(NA, length(confidence))
  if (is.null(rule)) return(out)
  head <- regmatches(reason, regexpr("^\\[[0-9]/5\\]", reason))
  k <- rep(NA_integer_, length(confidence))
  k[grepl("^\\[[0-9]/5\\]", reason)] <- as.integer(substr(head, 2L, 2L))
  applies <- !is.na(k) & k >= 3L & channel %in% rule$channel & !is.na(confidence)
  model <- round(confidence / (k / 5), 3)   # stored values are rounded; 0.57 / 0.6 is 0.95
  cutoff <- ifelse(k == 5L, rule$min_model_unanimous, rule$min_model)
  out[applies] <- model[applies] < cutoff[applies]
  out
}

route_for_review <- function(assignments, impact = NULL,
                             min_confidence = 0.75,
                             high_impact_trials = 20L,
                             high_impact_confidence = 0.90,
                             raw_col = "raw_sponsor",
                             mint_rule = NULL) {
  a <- assignments
  if (!is.null(impact)) {
    a <- dplyr::left_join(a, impact, by = raw_col)
  } else {
    a$n_trials <- NA_integer_
  }
  if (!"channel" %in% names(a)) a$channel <- NA_character_
  if (!"reason" %in% names(a))  a$reason  <- NA_character_
  a$.mint_low <- mint_rule_low(a$channel, dplyr::coalesce(a$reason, ""), a$confidence, mint_rule)
  a |>
    dplyr::filter(!decided_by %in% "human") |>
    dplyr::mutate(review_reason = dplyr::case_when(
      is.na(entity_id)                                   ~ "unassigned",
      is.na(confidence)                                  ~ "no confidence recorded",
      .mint_low %in% TRUE                                ~ "low model confidence",
      is.na(.mint_low) & confidence < min_confidence     ~ "low confidence",
      !is.na(n_trials) & n_trials >= high_impact_trials &
        confidence < high_impact_confidence              ~ "high impact, middling confidence",
      TRUE                                               ~ NA_character_
    )) |>
    dplyr::select(-".mint_low") |>
    dplyr::filter(!is.na(review_reason)) |>
    dplyr::arrange(dplyr::desc(dplyr::coalesce(n_trials, 0L)), confidence)
}

# ── Emit ──────────────────────────────────────────────────────────────────────
# Resolves assignments through any merge chain and joins the canonical, which is
# the shape data/trial_sponsor_labels.csv needs.
#
# `cols` maps output name -> registry column, so each domain names its own
# emitted columns. The default is the sponsor shape E_emit.R already expects;
# substances pass c(substance_clean = "canonical", substance_salt = "salt_form",
# substance_type = "entity_type").
registry_resolve_labels <- function(reg, assignments,
                                    cols = c(sponsor_clean  = "canonical",
                                             sponsor_parent = "parent",
                                             sponsor_type   = "entity_type")) {
  live <- registry_live(reg)
  missing <- setdiff(unname(cols), names(live))
  for (m in missing) live[[m]] <- NA_character_
  assignments |>
    dplyr::mutate(entity_id = resolve_entity(reg, entity_id)) |>
    dplyr::left_join(
      live |> dplyr::select(entity_id, dplyr::all_of(cols)),
      by = "entity_id"
    )
}

# ── Sponsor fold key and re-join ──────────────────────────────────────────────
# registry_from_clusters() collapses minted canonicals only on an EXACT match.
# Claude spelled a brand the same way almost every time; a sampled local model
# does not ("Novartis" / "Novartis AG" / "Novartis Pharma AG" across batches),
# and every variant would become its own entity until a D_consolidate run.
#
# The fold drops case, accents, punctuation, spacing and TRAILING legal-form
# tokens, which the mint prompt already says never belong in a canonical. Two
# tokens are deliberately NOT dropped: "kgaa" and "co"/"company". Merck KGaA and
# Merck & Co. are the one pair the prompts single out as different companies,
# and both would otherwise fold to "merck".
SPONSOR_LEGAL_TOKENS <- c(
  "ltd", "limited", "inc", "incorporated", "corp", "corporation", "llc", "llp",
  "lp", "plc", "gmbh", "mbh", "ggmbh", "ag", "kg", "se", "sa", "sas", "sarl",
  "spa", "srl", "sl", "slu", "bv", "nv", "ab", "oy", "oyj", "as", "asa", "aps",
  "pte", "pty", "aor", "ev", "sp", "zoo", "doo", "kft", "rt", "sro", "ehf"
)

sponsor_fold_key <- function(x) {
  x <- stringi::stri_trans_general(as.character(x), "Latin-ASCII")
  x <- tolower(gsub(".", "", x, fixed = TRUE))     # "S.p.A." -> "spa"
  vapply(strsplit(gsub("[^a-z0-9]+", " ", x), " +"), function(w) {
    w <- w[nzchar(w)]
    while (length(w) > 1L && w[[length(w)]] %in% SPONSOR_LEGAL_TOKENS) {
      w <- w[-length(w)]
    }
    paste(w, collapse = "")
  }, character(1), USE.NAMES = FALSE)
}

# Rewrites minted canonicals BEFORE registry_from_clusters():
#   1. a canonical whose fold key matches exactly ONE live entity takes that
#      entity's canonical (so it joins it);
#   2. canonicals new to the registry that share a fold key with each other take
#      the spelling used by the most rows, so one batch mints ONE entity.
# A key matching several live entities is ambiguous and left alone — that is a
# question for D_consolidate, not for a string rule.
sponsor_rejoin_canonicals <- function(clusters, reg, verbose = TRUE) {
  if (!nrow(clusters)) return(clusters)
  ok <- !is.na(clusters$canonical) & nzchar(clusters$canonical)
  k  <- rep(NA_character_, nrow(clusters))
  k[ok] <- sponsor_fold_key(clusters$canonical[ok])

  live <- registry_live(reg)
  live <- live[!is.na(live$canonical) & nzchar(live$canonical), , drop = FALSE]
  # A canonical the registry already holds in ANY row — live, or merged away by
  # D_consolidate — is left exactly as it is: registry_from_clusters() follows
  # its merge chain to the right survivor. Re-joining it by spelling could pick
  # a different live entity and silently re-point its strings.
  known <- reg$canonical[!is.na(reg$canonical)]
  resolved <- clusters$canonical
  if (nrow(live)) {
    lk <- sponsor_fold_key(live$canonical)
    n_per <- table(lk)
    uniq <- names(n_per)[n_per == 1L]
    by_key <- stats::setNames(live$canonical, lk)[uniq]
    hit <- ok & !(clusters$canonical %in% known) & k %in% uniq
    resolved[hit] <- unname(by_key[k[hit]])
  }
  fresh <- ok & !(resolved %in% known)
  if (any(fresh)) {
    f <- tibble::tibble(i = which(fresh), key = k[fresh], canonical = resolved[fresh])
    pick <- f |>
      dplyr::count(key, canonical) |>
      dplyr::arrange(key, dplyr::desc(n), canonical) |>
      dplyr::distinct(key, .keep_all = TRUE)
    resolved[f$i] <- pick$canonical[match(f$key, pick$key)]
  }

  changed <- which(ok & resolved != clusters$canonical)
  if (verbose && length(changed)) {
    message(sprintf("re-joined %d minted canonical row(s) by fold key:", length(changed)))
    ex <- unique(tibble::tibble(from = clusters$canonical[changed], to = resolved[changed]))
    for (i in seq_len(min(8L, nrow(ex)))) {
      message(sprintf("    %-38s -> %s", ex$from[[i]], ex$to[[i]]))
    }
  }
  clusters$canonical <- resolved
  clusters
}

# ── Re-count mint votes by ENTITY ─────────────────────────────────────────────
# The HPC mint vote (consensus_clusters) counts NAMES: five runs answering
# "GSK", "GSK", "GlaxoSmithKline", "GlaxoSmithKline", "GSK plc" are a 3/5 split
# at best, so the string gets a low confidence and lands in the review queue.
# Measured on the first 20 sponsor blocks: 21.5% of strings, almost all of them
# disagreements about a NAME for one organisation (GSK / GlaxoSmithKline, MSD /
# Merck Sharp & Dohme, UZ Leuven / University Hospitals Leuven), not about
# WHICH organisation.
#
# Once the registry knows those names are one entity (exact canonical, a merge
# by D_consolidate, or the same unique fold key), the runs agree. This re-counts
# each mint-assigned string's run votes (B_mint_votes.csv / C_mint_votes.csv,
# written at HPC import) by the entity each name resolves to, and RAISES the
# assignment's confidence when:
#   - the votes are from the same model and prompt version as the assignment;
#   - at least min_votes runs resolve to one entity, with no tie;
#   - that entity is the one the string is assigned to (resolved through merges).
# Confidence = mean confidence of those runs x votes / n_runs, the consensus
# formula. It never lowers a confidence, never touches a human decision, and
# never changes which entity a string is assigned to.
rescore_by_entity <- function(asg, reg, votes, raw_col = "raw_sponsor",
                              fold = function(x) gsub("[^a-z0-9]", "", tolower(
                                stringi::stri_trans_general(as.character(x), "Latin-ASCII"))),
                              n_runs = as.integer(Sys.getenv("LLM_HPC_RUNS", "5")),
                              min_votes = as.integer(Sys.getenv("LLM_HPC_MIN_VOTES", "3"))) {
  none <- list(assignments = asg, raised = 0L, considered = 0L)
  if (is.null(votes) || !nrow(votes) || !nrow(asg)) return(none)
  votes <- votes |>
    dplyr::mutate(run = as.integer(run), confidence = suppressWarnings(as.numeric(confidence))) |>
    dplyr::filter(!is.na(name), nzchar(name))

  # name -> terminal entity: exact canonical over every row (live wins), else
  # a fold key held by exactly one live entity.
  term <- tibble::tibble(canonical = reg$canonical,
                         entity_id = resolve_entity(reg, reg$entity_id),
                         is_live = is.na(reg$merged_into)) |>
    dplyr::filter(!is.na(canonical), nzchar(canonical), !is.na(entity_id)) |>
    dplyr::arrange(dplyr::desc(is_live)) |>
    dplyr::distinct(canonical, .keep_all = TRUE)
  exact <- stats::setNames(term$entity_id, term$canonical)
  live <- registry_live(reg)
  live <- live[!is.na(live$canonical) & nzchar(live$canonical), , drop = FALSE]
  lk <- fold(live$canonical)
  n_per <- table(lk)
  by_fold <- stats::setNames(live$entity_id, lk)[names(n_per)[n_per == 1L]]
  votes$ent <- unname(exact[votes$name])
  miss <- is.na(votes$ent)
  votes$ent[miss] <- unname(by_fold[fold(votes$name[miss])])
  still <- is.na(votes$ent)
  votes$ent[still] <- paste0("unmapped:", fold(votes$name[still]))

  a <- asg |>
    dplyr::mutate(.row = dplyr::row_number()) |>
    dplyr::filter(channel %in% "mint", !decided_by %in% "human", !is.na(entity_id))
  if (!nrow(a)) return(none)
  a$cur <- resolve_entity(reg, a$entity_id)
  v <- votes |>
    dplyr::inner_join(a |> dplyr::select(dplyr::all_of(raw_col), model_id, prompt_version, .row, cur),
                      by = c(raw_col, "model_id", "prompt_version"))
  if (!nrow(v)) return(none)
  tally <- v |>
    dplyr::distinct(.row, run, ent, .keep_all = TRUE) |>
    dplyr::group_by(.row, cur, ent) |>
    dplyr::summarise(n = dplyr::n_distinct(run), conf = mean(confidence, na.rm = TRUE), .groups = "drop") |>
    dplyr::group_by(.row) |>
    dplyr::arrange(dplyr::desc(n), .by_group = TRUE) |>
    dplyr::mutate(tied = sum(n == max(n)) > 1L) |>
    dplyr::slice(1L) |>
    dplyr::ungroup() |>
    dplyr::filter(!tied, n >= min_votes, ent == cur) |>
    dplyr::mutate(new_conf = round(ifelse(is.nan(conf) | is.na(conf), 1, conf) * n / n_runs, 3))
  old <- suppressWarnings(as.numeric(asg$confidence[tally$.row]))
  up <- is.na(old) | tally$new_conf > old
  rows <- tally$.row[up]
  if (length(rows)) {
    asg$confidence[rows] <- tally$new_conf[up]
    asg$reason[rows] <- paste0(sprintf("[entity %d/%d] ", tally$n[up], n_runs),
                               dplyr::coalesce(as.character(asg$reason[rows]), ""))
  }
  list(assignments = asg, raised = length(rows), considered = dplyr::n_distinct(v$.row))
}
