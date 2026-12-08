# Consensus over repeated answers to one request (see hpc.R).
#
# A local model is sampled, not greedy, so the same request answered five times
# can disagree. Each pass's answer has a different shape, so each gets its own
# vote; all of them follow the same rules:
#
#   - `answers` is a list of length n_runs. NULL is a run that failed, timed out,
#     was cut off, or returned something malformed. It is a NO-VOTE: the
#     denominator stays n_runs, so 3 agreeing out of 3 valid is still 3/5.
#   - An answer is accepted when at least min_votes runs agree and no other
#     answer has as many votes. Otherwise the pass's SAFE answer is used
#     (abstain / leave apart / echo), which is what each prompt already tells the
#     model to do when unsure.
#   - confidence = mean model confidence of the agreeing runs x (votes / n_runs).
#     A 3/5 answer therefore lands at or below 0.6, under route_for_review()'s
#     0.75, so a split decision reaches a human by the existing route. Sponsor
#     MINT rows are the exception (2026-12-08): with k >= 3 they route on the
#     model confidence (stored / (k/5)) instead; see SPONSOR_MINT_ROUTING in
#     registry.R for the measurement.
#   - The result is ONE synthetic answer in the pass's own JSON shape, so the
#     pass's parse_* function and its validators run unchanged.
#
# Every function returns list(ok, value | error, agreement), where agreement is
# the number of runs behind the answer (for the import summary).
# consensus_clusters() also returns `members`: one row per string with its
# winning name's votes, so the import can report agreement per string.

`%||%` <- function(a, b) if (!is.null(a)) a else b

.num1 <- function(x) {
  v <- suppressWarnings(as.numeric(unlist(x)))
  if (length(v) != 1L) NA_real_ else v
}
.chr1 <- function(x) {
  if (is.null(x)) return(NA_character_)
  v <- unlist(x)
  if (length(v) != 1L || is.na(v)) return(NA_character_)
  v <- as.character(v)
  if (!nzchar(trimws(v))) NA_character_ else v
}
.mean_or_na <- function(x) {
  x <- x[!is.na(x)]
  if (!length(x)) NA_real_ else mean(x)
}
# Most frequent value; ties go to the value seen FIRST (lower run number), so the
# result is deterministic. NA values do not vote.
.mode_first <- function(x) {
  x <- x[!is.na(x)]
  if (!length(x)) return(NA)
  u <- unique(x)
  n <- vapply(u, function(v) sum(x == v), integer(1))
  u[[which.max(n)]]
}
.tally <- function(x) {
  tab <- sort(table(x), decreasing = TRUE)
  paste(sprintf("%s x%d", names(tab), as.integer(tab)), collapse = ", ")
}
.no_votes <- function(n_runs) {
  list(ok = FALSE, error = sprintf("no usable answer in %d runs", n_runs), agreement = 0L)
}

# ── Spelling across runs ──────────────────────────────────────────────────────
# Five samples of one name rarely agree byte for byte: "Universitätsklinikum
# Köln" / "Universitatsklinikum Koln", "BNT162b2" / "BNT-162b2", "Hoffmann-La
# Roche" / "Hoffmann La Roche". Counting those as different answers would split
# a 5/5 decision into five 1/5 ones and throw away a unanimous result. Two
# layers make them one vote; the most frequent EXACT spelling among the votes is
# what gets written.
#
#   1. fold_name(): case, accents, punctuation and spacing. Exact and safe.
#      Domains add their own fold on top (sponsor_fold_key() also drops legal
#      suffixes, see registry.R).
#   2. .merge_close_keys(): folded keys within a small edit distance of a more
#      voted key join it — a dropped letter, a doubled one, "sulphate"/"sulfate".
#      NEVER across different digits ("BNT162b1" vs "BNT162b2", "AZD1222" vs
#      "AZD7442", "insulin aspart 30" vs "70") and never on short names, where one
#      letter is a different drug.
#
# Layer 2 only decides which answers count as the same VOTE inside one request.
# It never merges registry entities; that stays with D_consolidate and its guards.

fold_name <- function(x) {
  x <- stringi::stri_trans_general(as.character(x), "Latin-ASCII")
  gsub("[^a-z0-9]", "", tolower(x))
}
# Back-compatible name for the default.
fold_basic <- fold_name

.digits <- function(k) gsub("[^0-9]", "", k)

# keys: folded keys, one per vote. Returns keys with near-variants replaced by
# the most voted variant.
# names (optional, one per key): the spelled answers behind the keys. When given,
# two keys whose names differ in a SHORT word (3 characters or fewer) never join:
# "serotype 19A"/"19F", "Haemagglutinin from A"/"from B", "serogroup Y"/"C" are
# one letter apart but different antigens. The folded key has lost the word
# boundaries, so the words are read from the names. Substance passes use it;
# sponsors keep the original rule.
.short_word_clash <- function(a, b) {
  w <- function(x) {
    t <- strsplit(tolower(stringi::stri_trans_general(x, "Latin-ASCII")), "[^a-z0-9]+")[[1L]]
    t[nzchar(t)]
  }
  ta <- w(a); tb <- w(b)
  d <- c(setdiff(ta, tb), setdiff(tb, ta))
  any(nchar(d) <= 3L)
}
.merge_close_keys <- function(keys, max_rel = 0.12, min_len = 8L, names = NULL) {
  u <- unique(keys[!is.na(keys)])
  if (length(u) < 2L) return(keys)
  rep_name <- if (is.null(names)) NULL else
    setNames(as.character(names)[match(u, keys)], u)
  n <- vapply(u, function(k) sum(keys == k, na.rm = TRUE), integer(1))
  u <- u[order(-n, match(u, keys))]           # most votes first, then first seen
  target <- setNames(u, u)
  for (i in seq_along(u)[-1L]) {
    ki <- u[[i]]
    if (nchar(ki) < min_len) next
    for (j in seq_len(i - 1L)) {
      kj <- u[[j]]
      if (target[[kj]] != kj) next              # only join a surviving key
      if (nchar(kj) < min_len || .digits(ki) != .digits(kj)) next
      if (!is.null(rep_name) && .short_word_clash(rep_name[[ki]], rep_name[[kj]])) next
      d <- utils::adist(ki, kj)[1L, 1L]
      if (d <= max(1L, floor(max_rel * max(nchar(ki), nchar(kj))))) {
        target[[ki]] <- kj
        break
      }
    }
  }
  out <- unname(target[keys])
  out[is.na(keys)] <- NA_character_
  out
}

# ── Pick from a list (sponsor C_assign, substance B_assign) ───────────────────
# chosen_index: >0 a candidate, 0 none of them, -1 not a substance (substances).
# No majority -> 0, the answer both prompts call the safe one.

#
# confidence = "model" (default): mean self-rated confidence of the agreeing
#   runs x votes / n_runs, as described at the top of this file.
# confidence = "agreement" (B2_adjudicate, user decision 2026-12-03): agreeing
#   runs / runs that gave a usable answer. The model's self-rating is not
#   calibrated, and a run that failed or was cut off is a technical loss, not a
#   vote against, so neither lowers it. min_votes agreeing runs are still
#   required, so 5/5 = 1, 4 agree + 1 cut off = 1, 4 agree + 1 other = 0.8,
#   3 agree + 2 other = 0.6.
consensus_choice <- function(answers, item, n_runs = LLM_HPC_RUNS,
                             min_votes = LLM_HPC_MIN_VOTES, lo = 0L,
                             confidence = c("model", "agreement")) {
  confidence <- match.arg(confidence)
  n_cands <- if ("cands" %in% names(item)) nrow(item$cands[[1L]]) else Inf
  v <- lapply(answers, function(a) {
    if (is.null(a)) return(NULL)
    i <- suppressWarnings(as.integer(unlist(a$chosen_index)))
    if (length(i) != 1L || is.na(i) || i < lo || i > n_cands) return(NULL)
    list(i = i, conf = .num1(a$confidence), reason = .chr1(a$reason))
  })
  v <- Filter(Negate(is.null), v)
  if (!length(v)) return(.no_votes(n_runs))

  idx  <- vapply(v, function(x) x$i, integer(1))
  tab  <- sort(table(idx), decreasing = TRUE)
  top  <- as.integer(tab[[1L]])
  tied <- sum(tab == top) > 1L

  if (top >= min_votes && !tied) {
    chosen <- as.integer(names(tab)[[1L]])
    agree  <- v[idx == chosen]
    if (confidence == "agreement") {
      conf <- top / length(v)
      tag <- sprintf("[%d/%d answered%s]", top, length(v),
                     if (length(v) < n_runs) sprintf(", %d no answer", n_runs - length(v)) else "")
    } else {
      conf <- .mean_or_na(vapply(agree, function(x) x$conf, numeric(1))) * top / n_runs
      if (is.na(conf)) conf <- top / n_runs
      tag <- sprintf("[%d/%d]", top, n_runs)
    }
    return(list(ok = TRUE, agreement = top, value = list(
      chosen_index = chosen,
      confidence   = round(conf, 3),
      reason       = paste(tag, agree[[1L]]$reason %|NA|% "")
    )))
  }
  list(ok = TRUE, agreement = 0L, value = list(
    chosen_index = 0L,
    confidence   = 0,
    reason       = sprintf("[no consensus over %d runs: %s] abstained", n_runs, .tally(idx))
  ))
}

`%|NA|%` <- function(a, b) if (is.null(a) || is.na(a)) b else a

# ── Name the clusters in a block (sponsor B_mint, substance C_mint) ───────────
# Runs may partition a block differently and number their clusters differently,
# so votes are cast PER MEMBER on the canonical name (folded, so spelling
# variants of one name are one vote). Members are then grouped by their winning
# name. This is the same move registry_from_clusters() makes when it collapses
# identical canonicals into one entity.
#
# A member whose name has fewer than min_votes still gets the plurality name —
# an assignment a reviewer can correct beats an unlabelled trial — but it is put
# in its own cluster with its own low confidence, so route_for_review() sends it
# to a human and it cannot drag down a confident cluster beside it.

# A run that does not partition the block exactly (a member index repeated,
# missing or out of range) is SALVAGED when the defects are few: its other
# members still vote, a repeated member casts no vote from that run, and a
# missing one simply has none. Measured on Qwen (2026-12-01): 8 of 100 runs on
# 26-40-member blocks had exactly one such slip, and discarding them whole cost
# every member of the block a vote. Votes are cast per member anyway, so one
# member's slip says nothing about the others. Many defects suggest a shifted
# or garbled list, whose numbers cannot be trusted at all: such a run is still
# discarded whole (more than max(2, 10% of the block) bad indices).
.max_defects <- function(n) max(2L, ceiling(0.1 * n))

consensus_clusters <- function(answers, item, n_members, attrs,
                               type_field = "entity_type", fold = fold_basic,
                               n_runs = LLM_HPC_RUNS, min_votes = LLM_HPC_MIN_VOTES,
                               short_words = FALSE) {
  n <- as.integer(n_members)
  salvaged <- 0L
  long <- purrr::imap_dfr(answers, function(a, r) {
    cl <- a$clusters
    if (is.null(cl) || !length(cl)) return(NULL)
    idx <- lapply(cl, function(c1) suppressWarnings(as.integer(unlist(c1$member_indices))))
    all_idx <- unlist(idx)
    if (!length(all_idx) || anyNA(all_idx)) return(NULL)
    tab <- table(all_idx)
    repeated <- as.integer(names(tab)[tab > 1L])
    out_of_range <- unique(all_idx[all_idx < 1L | all_idx > n])
    missing <- setdiff(seq_len(n), all_idx)
    defects <- length(repeated) + length(out_of_range) + length(missing)
    if (defects > .max_defects(n)) return(NULL)
    if (defects > 0L) salvaged <<- salvaged + 1L
    drop <- c(repeated, out_of_range)
    purrr::map2_dfr(cl, idx, function(c1, ix) {
      ix <- ix[!ix %in% drop]
      if (!length(ix)) return(NULL)
      canon <- .chr1(c1$canonical)
      row <- tibble::tibble(run = as.integer(r), member = ix, canonical = canon,
                            conf = .num1(c1$confidence), reason = .chr1(c1$reason))
      for (f in c(attrs, type_field)) row[[f]] <- .chr1(c1[[f]])
      row
    })
  })
  if (!nrow(long)) return(.no_votes(n_runs))
  long <- long |> dplyr::filter(!is.na(canonical))
  if (!nrow(long)) return(.no_votes(n_runs))
  long$key <- .merge_close_keys(fold(long$canonical),
                                names = if (short_words) long$canonical else NULL)

  # Winning name per member.
  per_member <- long |>
    dplyr::group_by(member, key) |>
    dplyr::summarise(votes = dplyr::n(), first_run = min(run), .groups = "drop") |>
    dplyr::arrange(member, dplyr::desc(votes), first_run) |>
    dplyr::group_by(member) |>
    dplyr::mutate(tied = sum(votes == max(votes)) > 1L) |>
    dplyr::slice(1L) |>
    dplyr::ungroup() |>
    dplyr::mutate(strong = votes >= min_votes & !tied)

  # A member no valid run named at all (every run dropped its canonical) has no
  # name to take; the request is incomplete and is reported as a failure.
  if (!setequal(per_member$member, seq_len(n))) {
    return(list(ok = FALSE, agreement = 0L,
                error = sprintf("consensus named %d of %d members", nrow(per_member), n)))
  }

  # Member-level confidence: the runs that gave this member its winning name.
  agree <- long |> dplyr::semi_join(per_member, by = c("member", "key"))
  mconf <- agree |>
    dplyr::group_by(member) |>
    dplyr::summarise(conf = .mean_or_na(conf), .groups = "drop") |>
    dplyr::left_join(per_member |> dplyr::select(member, votes, strong), by = "member") |>
    dplyr::mutate(conf = ifelse(is.na(conf), 1, conf) * votes / n_runs)

  groups <- per_member |>
    dplyr::left_join(mconf |> dplyr::select(member, conf), by = "member") |>
    dplyr::group_by(key, strong) |>
    dplyr::summarise(members = list(sort(member)), votes = min(votes),
                     conf = min(conf), .groups = "drop") |>
    dplyr::arrange(purrr::map_int(members, min))

  clusters <- purrr::pmap(groups, function(key, strong, members, votes, conf) {
    rows <- agree[agree$key == key & agree$member %in% members, , drop = FALSE]
    # Spelling: the most frequent exact form among the votes for this name.
    out <- list(canonical = .mode_first(rows$canonical))
    for (f in c(attrs, type_field)) {
      m <- .mode_first(rows[[f]])
      out[[f]] <- if (is.na(m)) NA_character_ else m
    }
    out$member_indices <- as.list(as.integer(members))
    out$confidence <- round(conf, 3)
    out$reason <- sprintf("[%d/%d] %s", votes, n_runs,
                          .mode_first(rows$reason) %|NA|% "")
    out
  })
  # Per-string record for the import summary and disputed.csv (hpc.R): the
  # request-level `agreement` is the WEAKEST string of the block, so one
  # disputed string in a 40-string block makes the whole block look disputed.
  names_by_run <- long |>
    dplyr::arrange(member, run) |>
    dplyr::group_by(member) |>
    dplyr::summarise(names = paste(sprintf("%d:%s", run, canonical), collapse = " | "),
                     .groups = "drop")
  winner <- agree |>
    dplyr::group_by(member) |>
    dplyr::summarise(winner = .mode_first(canonical), .groups = "drop")
  members <- per_member |>
    dplyr::select(member, votes, tied, strong) |>
    dplyr::left_join(winner, by = "member") |>
    dplyr::left_join(names_by_run, by = "member")
  # Every run's name per member, for re-counting by ENTITY after the registry
  # is consolidated (rescore_by_entity(), registry.R).
  run_votes <- long |> dplyr::select(member, run, name = canonical, confidence = conf)

  list(ok = TRUE, agreement = min(per_member$votes),
       value = list(clusters = clusters), members = members,
       run_votes = run_votes, salvaged = salvaged)
}

# ── Partition a group into duplicate families (both D_consolidate passes) ─────
# Runs vote on PAIRS: two entries are the same organisation/substance in a run
# when that run's merge_into puts them in one family. A pair is kept when at
# least min_votes runs agree; families are rebuilt from the kept pairs, and the
# survivor is the entry most often pointed at.
#
# Single-linkage would let A=B (3 votes) and B=C (3 votes) merge A with C even if
# only one run ever put those two together. A merge is the most expensive error
# in the pipeline, so every loser must have min_votes DIRECTLY with its winner;
# a member reached only transitively stands alone.

# Union-find over undirected edges; returns the smallest member of each node's
# component as its family label.
.uf <- function(n, a, b) {
  parent <- seq_len(n)
  find <- function(i) { while (parent[i] != i) i <- parent[i]; i }
  for (k in seq_along(a)) {
    ra <- find(a[[k]]); rb <- find(b[[k]])
    if (ra != rb) parent[max(ra, rb)] <- min(ra, rb)
  }
  vapply(seq_len(n), find, integer(1))
}
# Families of one merge_into answer: i and merge_into[i] are one family.
.families <- function(tgt) .uf(length(tgt), seq_along(tgt), tgt)

consensus_merge <- function(answers, item, n_entries,
                            n_runs = LLM_HPC_RUNS, min_votes = LLM_HPC_MIN_VOTES) {
  n <- as.integer(n_entries)
  v <- lapply(answers, function(a) {
    if (is.null(a)) return(NULL)
    mi <- suppressWarnings(as.integer(unlist(a$merge_into)))
    if (length(mi) != n || anyNA(mi) || any(mi < 1L | mi > n)) return(NULL)
    cf <- suppressWarnings(as.numeric(unlist(a$confidence)))
    if (length(cf) == 1L) cf <- rep(cf, n)
    if (length(cf) != n) cf <- rep(NA_real_, n)
    list(mi = mi, cf = cf, fam = .families(mi), reason = .chr1(a$reason))
  })
  v <- Filter(Negate(is.null), v)
  if (!length(v)) return(.no_votes(n_runs))

  co <- matrix(0L, n, n)       # runs putting i and j in one family
  pointed <- integer(n)        # times an entry was chosen as a family's target
  for (x in v) {
    co <- co + outer(x$fam, x$fam, "==")
    for (i in seq_len(n)) if (x$mi[[i]] != i) pointed[x$mi[[i]]] <- pointed[x$mi[[i]]] + 1L
  }

  keep <- co >= min_votes
  diag(keep) <- FALSE
  # Candidate families from kept pairs, then each must pass the direct test.
  e <- which(keep & upper.tri(keep), arr.ind = TRUE)
  fam <- .uf(n, e[, 1L], e[, 2L])

  merge_into <- seq_len(n)
  conf <- rep(NA_real_, n)
  for (f in unique(fam)) {
    ix <- which(fam == f)
    if (length(ix) < 2L) next
    win <- ix[order(-pointed[ix], ix)][[1L]]
    for (i in setdiff(ix, win)) {
      if (co[i, win] < min_votes) next           # transitive only: stands alone
      merge_into[[i]] <- win
      runs_i <- Filter(function(x) x$fam[[i]] == x$fam[[win]], v)
      conf[[i]] <- .mean_or_na(vapply(runs_i, function(x) x$cf[[i]], numeric(1))) *
                   co[i, win] / n_runs
    }
  }
  # Entries left standing alone: how many runs left them alone.
  for (i in which(merge_into == seq_len(n))) {
    alone <- Filter(function(x) sum(x$fam == x$fam[[i]]) == 1L, v)
    conf[[i]] <- if (length(alone)) {
      .mean_or_na(vapply(alone, function(x) x$cf[[i]], numeric(1))) * length(alone) / n_runs
    } else 0
  }
  conf[is.na(conf)] <- 0
  n_merged <- sum(merge_into != seq_len(n))
  list(ok = TRUE, agreement = length(v), value = list(
    merge_into = as.list(as.integer(merge_into)),
    confidence = as.list(round(conf, 3)),
    reason = sprintf("[%d/%d valid runs, pairs kept at >=%d votes; %d merge(s)] %s",
                     length(v), n_runs, min_votes, n_merged,
                     v[[1L]]$reason %|NA|% "")
  ))
}

# ── Free text with a safe default (sponsor D_consolidate --translate) ─────────
# No majority -> echo the input with confidence 0, which the prompt itself names
# as the expected answer when unsure and which D's 0.6 floor ignores.

consensus_text <- function(answers, item, field, fallback, fold = fold_basic,
                           n_runs = LLM_HPC_RUNS, min_votes = LLM_HPC_MIN_VOTES) {
  v <- lapply(answers, function(a) {
    if (is.null(a)) return(NULL)
    s <- .chr1(a[[field]])
    if (is.na(s)) return(NULL)
    list(s = s, key = fold(s), conf = .num1(a$confidence))
  })
  v <- Filter(Negate(is.null), v)
  if (!length(v)) return(.no_votes(n_runs))
  keys <- .merge_close_keys(vapply(v, function(x) x$key, character(1)))
  tab  <- sort(table(keys), decreasing = TRUE)
  top  <- as.integer(tab[[1L]])
  if (top >= min_votes && sum(tab == top) == 1L) {
    k <- names(tab)[[1L]]
    agree <- v[keys == k]
    conf <- .mean_or_na(vapply(agree, function(x) x$conf, numeric(1))) * top / n_runs
    val <- list(.mode_first(vapply(agree, function(x) x$s, character(1))),
                if (is.na(conf)) top / n_runs else round(conf, 3))
    names(val) <- c(field, "confidence")
    return(list(ok = TRUE, agreement = top, value = val))
  }
  val <- list(fallback, 0)
  names(val) <- c(field, "confidence")
  list(ok = TRUE, agreement = 0L, value = val)
}

# ── Split a string naming several sponsors (sponsor S_split) ──────────────────
# Each run returns `parts`, verbatim pieces of the string, one per organisation.
# A run whose parts are not all pieces of the string is malformed: no vote.
# Runs vote on the SET of parts (folded, order ignored); one part means "not
# joint". No majority -> one part, the whole string, which is exactly what the
# pipeline did before splitting existed, so the safe answer changes nothing.

# TRUE when every part is a non-empty piece of `raw` once both are folded.
split_parts_valid <- function(raw, parts) {
  parts <- as.character(unlist(parts))
  if (!length(parts) || anyNA(parts)) return(FALSE)
  fr <- fold_name(raw)
  fp <- fold_name(parts)
  all(nzchar(fp)) && all(vapply(fp, function(p) grepl(p, fr, fixed = TRUE), logical(1)))
}

# Parts trimmed, folded duplicates dropped, input order kept. A single part is
# normalised to the whole string, so "not joint" is one answer however phrased.
split_parts_clean <- function(raw, parts) {
  parts <- trimws(as.character(unlist(parts)))
  parts <- parts[nzchar(parts)]
  parts <- parts[!duplicated(fold_name(parts))]
  if (length(parts) <= 1L) raw else parts
}

consensus_split <- function(answers, item, raw = item$raw_sponsor[[1L]],
                            n_runs = LLM_HPC_RUNS, min_votes = LLM_HPC_MIN_VOTES) {
  v <- lapply(answers, function(a) {
    if (is.null(a) || !split_parts_valid(raw, a$parts)) return(NULL)
    p <- split_parts_clean(raw, a$parts)
    list(parts = p, key = paste(sort(fold_name(p)), collapse = " || "),
         conf = .num1(a$confidence), reason = .chr1(a$reason))
  })
  v <- Filter(Negate(is.null), v)
  if (!length(v)) return(.no_votes(n_runs))
  keys <- vapply(v, function(x) x$key, character(1))
  tab  <- sort(table(keys), decreasing = TRUE)
  top  <- as.integer(tab[[1L]])
  if (top >= min_votes && sum(tab == top) == 1L) {
    agree <- v[keys == names(tab)[[1L]]]
    conf  <- .mean_or_na(vapply(agree, function(x) x$conf, numeric(1))) * top / n_runs
    return(list(ok = TRUE, agreement = top, value = list(
      parts      = as.list(agree[[1L]]$parts),
      confidence = if (is.na(conf)) top / n_runs else round(conf, 3),
      reason     = sprintf("[%d/%d] %s", top, n_runs, agree[[1L]]$reason %|NA|% ""))))
  }
  n_of <- vapply(v, function(x) length(x$parts), integer(1))
  list(ok = TRUE, agreement = 0L, value = list(
    parts      = list(raw),
    confidence = 0,
    reason     = sprintf("[no consensus over %d runs: %s] kept whole", n_runs,
                         .tally(ifelse(n_of > 1L, paste0(n_of, " parts"), "whole")))))
}
