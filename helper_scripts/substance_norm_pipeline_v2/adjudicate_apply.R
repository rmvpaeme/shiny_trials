# Shared by C2_adjudicate.R (which writes decisions) and C_mint.R --materialise
# (which applies them before the snap and the registry build). The substance
# counterpart of sponsor_norm_pipeline/adjudicate_apply.R; see C2_adjudicate.R
# for the why.
#
# Needs: dplyr, registry.R, consensus.R (.merge_close_keys, fold_name).

SU_ADJ_FILE <- "C2_adjudicate.csv"

substance_adjudicate_path <- function(v2_dir) file.path(v2_dir, SU_ADJ_FILE)

.newest_version <- function(cl) {
  if (!"prompt_version" %in% names(cl) || !nrow(cl)) return(cl)
  newest <- max(stats::na.omit(cl$prompt_version))
  cl |> dplyr::filter(prompt_version == newest)
}

# Mint strings whose name vote was below min_votes or tied (C_mint_votes.csv),
# newest mint prompt version only, votes from the same request only. Votes are
# counted as consensus_clusters() counts them (fold_name + near-spellings).
# One row per disputed string:
#   cache_key, block_id, raw_substance, cluster_no, mint_canonical,
#   substance_type, mint_model_id, mint_prompt_version, top_votes, tied,
#   names (list: tibble(name, votes)), pattern
substance_disputed <- function(clusters, votes, n_runs = LLM_HPC_RUNS,
                               min_votes = LLM_HPC_MIN_VOTES) {
  empty <- tibble::tibble(cache_key = character(), block_id = character(),
                          raw_substance = character(), cluster_no = character(),
                          mint_canonical = character(), top_votes = integer(),
                          tied = logical(), names = list(), pattern = character())
  if (is.null(clusters) || !nrow(clusters) || is.null(votes) || !nrow(votes)) return(empty)
  cl <- clusters |> dplyr::filter(!is.na(canonical), !is.na(raw_substance),
                                  !substance_type %in% "not_a_substance") |>
    .newest_version()
  v <- votes |>
    dplyr::mutate(run = as.integer(run)) |>
    dplyr::filter(!is.na(name), nzchar(name)) |>
    dplyr::semi_join(cl, by = c("cache_key", "raw_substance"))
  if (!nrow(v)) return(empty)
  per <- v |>
    dplyr::group_by(cache_key, raw_substance) |>
    dplyr::group_modify(function(d, k) {
      d$key <- .merge_close_keys(fold_name(d$name), names = d$name)
      tab <- d |>
        dplyr::group_by(key) |>
        dplyr::summarise(votes = dplyr::n_distinct(run), first_run = min(run),
                         name = names(sort(table(name), decreasing = TRUE))[[1L]],
                         .groups = "drop") |>
        dplyr::arrange(dplyr::desc(votes), first_run)
      top <- tab$votes[[1L]]
      tibble::tibble(top_votes = as.integer(top), tied = sum(tab$votes == top) > 1L,
                     names = list(tab |> dplyr::select(name, votes)),
                     pattern = paste(sprintf("%d:%s", d$run, d$key)[order(d$run)], collapse = "|"))
    }) |>
    dplyr::ungroup() |>
    dplyr::filter(top_votes < min_votes | tied)
  if (!nrow(per)) return(empty)
  keep <- intersect(c("cache_key", "block_id", "raw_substance", "cluster_no", "canonical",
                      "substance_type", "model_id", "prompt_version"), names(cl))
  per |>
    dplyr::inner_join(cl |> dplyr::select(dplyr::all_of(keep)) |>
                        dplyr::distinct(cache_key, raw_substance, .keep_all = TRUE),
                      by = c("cache_key", "raw_substance")) |>
    dplyr::rename(mint_canonical = canonical,
                  mint_model_id = dplyr::any_of("model_id"),
                  mint_prompt_version = dplyr::any_of("prompt_version"))
}

# Minted clusters that are NOT disputed but whose name is still new after the
# snap, and that a registry/human entity resembles: either the snap found the
# name ambiguous, or retrieval on the name or a member string scores at least
# min_score against a registry/human entity. These are the synonyms the
# deterministic snap could not settle ("Paracalcitol", a brand missing from the
# alias table). One row per (cache_key, cluster_no), with its strings.
substance_suspects <- function(clusters, disputed, ix, ri, min_score = 0.5,
                               max_strings = 15L, max_refs = 8L) {
  cl <- clusters |> dplyr::filter(!is.na(canonical), !is.na(raw_substance),
                                  !substance_type %in% "not_a_substance") |>
    .newest_version() |>
    dplyr::anti_join(disputed |> dplyr::select(cache_key, raw_substance),
                     by = c("cache_key", "raw_substance"))
  if (!nrow(cl)) return(tibble::tibble())
  sn <- snap_names(unique(cl$canonical), ix)
  new_names <- sn |> dplyr::filter(is.na(entity_id), !rule %in% "combo")
  cl <- cl |> dplyr::semi_join(new_names, by = c("canonical" = "name"))
  if (!nrow(cl)) return(tibble::tibble())
  groups <- cl |>
    dplyr::group_by(cache_key, block_id, cluster_no, mint_canonical = canonical) |>
    dplyr::summarise(strings = list(unique(raw_substance)),
                     substance_type = dplyr::first(substance_type),
                     mint_prompt_version = dplyr::first(prompt_version), .groups = "drop")
  amb <- stats::setNames(new_names$ambiguous, new_names$name)
  groups$refs <- lapply(seq_len(nrow(groups)), function(i) {
    q <- c(groups$mint_canonical[[i]], head(groups$strings[[i]], max_strings))
    hits <- dplyr::bind_rows(lapply(q, function(x) substance_candidates(x, ri, k = 5L)))
    hits <- hits |> dplyr::filter(decided_by %in% c("registry", "human"))
    a <- amb[[groups$mint_canonical[[i]]]]
    if (!is.null(a) && !is.na(a)) {
      ids <- strsplit(a, ";", fixed = TRUE)[[1L]]
      hits <- dplyr::bind_rows(
        tibble::tibble(entity_id = ids, label = unname(ix$canon_name[ids]),
                       matched = NA_character_, salt_form = NA_character_,
                       decided_by = "registry", score = 1, channel = "snap_ambiguous"),
        hits)
    }
    if (!nrow(hits)) return(hits)
    hits |> dplyr::arrange(dplyr::desc(score)) |> dplyr::distinct(entity_id, .keep_all = TRUE) |>
      dplyr::filter(score >= min_score) |> head(max_refs)
  })
  groups |> dplyr::filter(purrr::map_int(refs, nrow) > 0L)
}

# Decisions that name a canonical (chosen_index > 0), newest prompt version.
substance_adjudicate_read <- function(path) {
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

# Two names that both carry digits and carry different ones are different
# compounds (BNT162b1 / BNT162b2, AZD1222 / AZD7442). A code -> INN choice
# (BNT162b2 -> Tozinameran) is fine: the INN carries no digits.
substance_digit_clash <- function(a, b) {
  da <- gsub("[^0-9]", "", tolower(a)); db <- gsub("[^0-9]", "", tolower(b))
  nzchar(da) & nzchar(db) & da != db
}

# Rewrites the mint rows the adjudicator decided, BEFORE snap_to_registry() /
# registry_from_clusters(). A decision applies only to the exact mint answer it
# was asked about (same mint cache_key and string). Each decided string moves to
# cluster number 1000 + n within its block (one per chosen name).
substance_adjudicate_apply <- function(clusters, adj, verbose = TRUE) {
  if (is.null(adj) || !nrow(adj) || !nrow(clusters)) return(clusters)
  a <- adj |>
    dplyr::distinct(mint_cache_key, raw_substance, .keep_all = TRUE) |>
    dplyr::transmute(cache_key = mint_cache_key, raw_substance,
                     .canon = canonical, .conf = suppressWarnings(as.numeric(confidence)),
                     .reason = reason)
  out <- clusters |> dplyr::left_join(a, by = c("cache_key", "raw_substance"))
  hit <- !is.na(out$.canon)
  clash <- hit & substance_digit_clash(out$canonical, out$.canon)
  if (any(clash) && verbose) {
    message(sprintf("adjudication: refused %d choice(s) whose code digits differ from the minted name", sum(clash)))
  }
  hit <- hit & !clash
  if (!any(hit)) return(clusters)
  changed <- sum(hit & out$canonical != out$.canon, na.rm = TRUE)
  out$canonical[hit]  <- out$.canon[hit]
  out$confidence[hit] <- out$.conf[hit]
  out$reason[hit]     <- paste0("[adjudicated] ", dplyr::coalesce(out$.reason[hit], ""))
  nums <- out[hit, c("block_id", "canonical")] |>
    dplyr::distinct() |>
    dplyr::group_by(block_id) |>
    dplyr::mutate(.no = 1000L + dplyr::row_number()) |>
    dplyr::ungroup()
  out$cluster_no[hit] <- nums$.no[match(paste(out$block_id[hit], out$canonical[hit]),
                                        paste(nums$block_id, nums$canonical))]
  if (verbose) message(sprintf("adjudication: %d string(s) decided, %d renamed", sum(hit), changed))
  out |> dplyr::select(-dplyr::starts_with("."))
}
