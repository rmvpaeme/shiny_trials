# Shared by B2_adjudicate.R (which writes decisions) and C_assign.R (which
# applies them before the registry is built). See B2_adjudicate.R for the why.
#
# Needs: dplyr, registry.R (sponsor_fold_key), consensus.R (.merge_close_keys).

ADJ_FILE <- "B2_adjudicate.csv"

sponsor_adjudicate_path <- function(v2_dir) file.path(v2_dir, ADJ_FILE)

# Mint strings whose name vote was below min_votes or tied, from the HPC mint's
# run votes (B_mint_votes.csv). Only the newest mint prompt version counts, as in
# C_assign, and only votes from the request that produced the cluster row
# (same cache_key), so a re-mint never inherits stale votes.
#
# Votes are counted the way consensus_clusters() counts them: by fold key
# (case, accents, punctuation, trailing legal suffixes), with near-spellings
# joined. Returns one row per disputed string:
#   cache_key, block_id, raw_sponsor, cluster_no, mint_canonical, entity_type,
#   legal_entity, parent, mint_model_id, mint_prompt_version, top_votes, tied,
#   names (list: tibble(name, votes), most votes first), pattern
sponsor_disputed <- function(clusters, votes, n_runs = LLM_HPC_RUNS,
                             min_votes = LLM_HPC_MIN_VOTES) {
  empty <- tibble::tibble(cache_key = character(), block_id = character(),
                          raw_sponsor = character(), cluster_no = integer(),
                          mint_canonical = character(), top_votes = integer(),
                          tied = logical(), names = list(), pattern = character())
  if (is.null(clusters) || !nrow(clusters) || is.null(votes) || !nrow(votes)) return(empty)
  cl <- clusters |> dplyr::filter(!is.na(canonical), !is.na(raw_sponsor))
  if ("prompt_version" %in% names(cl) && nrow(cl)) {
    newest <- max(stats::na.omit(cl$prompt_version))
    cl <- cl |> dplyr::filter(prompt_version == newest)
  }
  v <- votes |>
    dplyr::mutate(run = as.integer(run)) |>
    dplyr::filter(!is.na(name), nzchar(name)) |>
    dplyr::semi_join(cl, by = c("cache_key", "raw_sponsor"))
  if (!nrow(v)) return(empty)

  per <- v |>
    dplyr::group_by(cache_key, raw_sponsor) |>
    dplyr::group_modify(function(d, k) {
      d$key <- .merge_close_keys(sponsor_fold_key(d$name))
      tab <- d |>
        dplyr::group_by(key) |>
        dplyr::summarise(votes = dplyr::n_distinct(run), first_run = min(run),
                         # most frequent exact spelling among the votes for this key
                         name = names(sort(table(name), decreasing = TRUE))[[1L]],
                         .groups = "drop") |>
        dplyr::arrange(dplyr::desc(votes), first_run)
      top <- tab$votes[[1L]]
      # The run -> key pattern: strings the runs named identically share it, so
      # they are one question for the adjudicator.
      pat <- paste(sprintf("%d:%s", d$run, d$key)[order(d$run)], collapse = "|")
      tibble::tibble(top_votes = as.integer(top),
                     tied = sum(tab$votes == top) > 1L,
                     names = list(tab |> dplyr::select(name, votes)),
                     pattern = pat)
    }) |>
    dplyr::ungroup() |>
    dplyr::filter(top_votes < min_votes | tied)
  if (!nrow(per)) return(empty)

  keep <- intersect(c("cache_key", "block_id", "raw_sponsor", "cluster_no", "canonical",
                      "entity_type", "legal_entity", "parent", "model_id", "prompt_version"),
                    names(cl))
  per |>
    dplyr::inner_join(cl |> dplyr::select(dplyr::all_of(keep)) |>
                        dplyr::distinct(cache_key, raw_sponsor, .keep_all = TRUE),
                      by = c("cache_key", "raw_sponsor")) |>
    dplyr::rename(mint_canonical = canonical,
                  mint_model_id = dplyr::any_of("model_id"),
                  mint_prompt_version = dplyr::any_of("prompt_version"))
}

# Decisions that name a canonical (chosen_index > 0), newest adjudication prompt
# version only. NULL when there is no file.
sponsor_adjudicate_read <- function(path) {
  if (!file.exists(path)) return(NULL)
  a <- readr::read_csv(path, show_col_types = FALSE, progress = FALSE,
                       col_types = readr::cols(.default = "c"))
  if (!nrow(a)) return(NULL)
  newest <- max(stats::na.omit(a$prompt_version))
  a |>
    dplyr::filter(prompt_version == newest,
                  suppressWarnings(as.integer(chosen_index)) > 0L,
                  !is.na(canonical), nzchar(canonical))
}

# Rewrites the mint cluster rows the adjudicator decided, BEFORE
# sponsor_rejoin_canonicals() / registry_from_clusters(). A decision applies
# only to the exact mint answer it was asked about (same mint cache_key and
# string), so a re-mint of the block silently retires it.
#
# Each decided string moves to its own cluster number (1000 + n within the
# block, one per chosen name), so a weak mint cluster whose strings were decided
# differently never carries two canonicals.
sponsor_adjudicate_apply <- function(clusters, adj, verbose = TRUE) {
  if (is.null(adj) || !nrow(adj) || !nrow(clusters)) return(clusters)
  a <- adj |>
    dplyr::distinct(mint_cache_key, raw_sponsor, .keep_all = TRUE) |>
    dplyr::transmute(cache_key = mint_cache_key, raw_sponsor,
                     .canon = canonical, .conf = suppressWarnings(as.numeric(confidence)),
                     .reason = reason, .type = entity_type, .parent = parent)
  out <- clusters |> dplyr::left_join(a, by = c("cache_key", "raw_sponsor"))
  hit <- !is.na(out$.canon)
  if (!any(hit)) return(clusters)
  changed <- sum(hit & out$canonical != out$.canon, na.rm = TRUE)
  out$canonical[hit]  <- out$.canon[hit]
  out$confidence[hit] <- out$.conf[hit]
  out$reason[hit]     <- paste0("[adjudicated] ", dplyr::coalesce(out$.reason[hit], ""))
  if ("entity_type" %in% names(out)) {
    out$entity_type[hit] <- dplyr::coalesce(out$.type[hit], out$entity_type[hit])
  }
  if ("parent" %in% names(out)) {
    out$parent[hit] <- dplyr::coalesce(out$.parent[hit], out$parent[hit])
  }
  nums <- out[hit, c("block_id", "canonical")] |>
    dplyr::distinct() |>
    dplyr::group_by(block_id) |>
    dplyr::mutate(.no = 1000L + dplyr::row_number()) |>
    dplyr::ungroup()
  out$cluster_no[hit] <- nums$.no[match(paste(out$block_id[hit], out$canonical[hit]),
                                        paste(nums$block_id, nums$canonical))]
  if (verbose) {
    message(sprintf("adjudication: %d disputed string(s) decided, %d renamed",
                    sum(hit), changed))
  }
  out |> dplyr::select(-dplyr::starts_with("."))
}

# Which adjudication groups are already decided. A group is decided when its
# own cache key has an answer, or when every one of its strings has an answer
# for the SAME mint answer (mint_cache_key). The candidate list is part of the
# key and grows with the registry (a round-2 mint adds names), so the key alone
# would re-ask every earlier group and leave two answers per string for
# sponsor_adjudicate_apply() to pick from. A re-mint changes mint_cache_key, so
# it is still asked again. chosen_index 0 counts as an answer.
sponsor_adjudicate_decided <- function(keys, mint_cache_keys, strings, cache) {
  if (is.null(cache) || !nrow(cache)) return(rep(FALSE, length(keys)))
  ans <- cache[!is.na(cache$chosen_index) & nzchar(cache$chosen_index), , drop = FALSE]
  done_key <- unique(ans$cache_key)
  done_str <- paste(ans$mint_cache_key, ans$raw_sponsor, sep = "\r")
  by_string <- vapply(seq_along(keys), function(i)
    length(strings[[i]]) > 0L && all(paste(mint_cache_keys[[i]], strings[[i]], sep = "\r") %in% done_str),
    logical(1))
  keys %in% done_key | by_string
}
