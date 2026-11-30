# HPC backend for the normalisation passes: export a work list, run it on the
# UGent HPC (Qwen via llama.cpp, see HPC/README.md), import the answers.
#
# THE SAME SHAPE AS THE BATCHES API. Every pass already builds `items` (a key
# and a user turn per request) plus an llm_spec (system prompt, schema), and
# parses each answer with its own parse_* function into its own cache CSV. The
# HPC path keeps all of that:
#
#   --hpc-export=<tag>   items -> HPC/jobs/<tag>/{job.json, requests.jsonl, items.rds}
#   (on the HPC)         every request is answered LLM_HPC_RUNS times (default 5)
#                        -> HPC/jobs/<tag>/results/run*.jsonl
#   --hpc-import=<tag>   per request: the pass's consensus function turns the 5
#                        answers into ONE synthetic answer, which goes through the
#                        pass's UNCHANGED parse_* function into the same cache CSV.
#
# So every validator (index bounds, member coverage, union-find, apply guards)
# still runs on what is imported, and every output file keeps its columns.
#
# THE WORK LIST IS FROZEN AT EXPORT. items.rds holds the exact items that were
# sent — candidate slates, block members, group order. Import parses against
# THAT, never against a work list rebuilt from today's registry: candidates are
# retrieved from a registry that grows, and index 3 on Monday's slate is not
# index 3 on Friday's. Rebuilding would silently attach answers to the wrong
# entities.
#
# Model id. Part of every cache key, so Qwen decisions never collide with the
# Claude decisions already cached; the "newest prompt version wins" and skip
# logic in each pass need no change.

suppressPackageStartupMessages({
  library(dplyr); library(tibble); library(purrr); library(jsonlite)
})

`%||%` <- function(a, b) if (!is.null(a)) a else b

LLM_HPC_MODEL_ID  <- Sys.getenv("LLM_HPC_MODEL_ID", "qwen3.8-flash-next-iq4nl-x5")
LLM_HPC_RUNS      <- as.integer(Sys.getenv("LLM_HPC_RUNS", "5"))
LLM_HPC_MIN_VOTES <- as.integer(Sys.getenv("LLM_HPC_MIN_VOTES", "3"))

# claude = the Anthropic API (sync/batch), hpc = export/import only.
llm_backend <- function(default = "claude") {
  b <- tolower(Sys.getenv("LLM_BACKEND", default))
  if (!b %in% c("claude", "hpc")) {
    stop("LLM_BACKEND must be 'claude' or 'hpc', not '", b, "'", call. = FALSE)
  }
  b
}

llm_hpc_dir <- function() {
  root <- get0("project_root", envir = globalenv(), ifnotfound = getwd())
  Sys.getenv("LLM_HPC_DIR", unset = file.path(root, "HPC"))
}

llm_hpc_job_dir <- function(tag) {
  if (is.na(tag) || !grepl("^[A-Za-z0-9][A-Za-z0-9._-]*$", tag)) {
    stop("HPC tag must be letters, digits, '.', '_' or '-': ", tag, call. = FALSE)
  }
  file.path(llm_hpc_dir(), "jobs", tag)
}

# --hpc-export=<tag> / --hpc-import=<tag> from a script's trailing args.
llm_hpc_flags <- function(args = commandArgs(trailingOnly = TRUE)) {
  val <- function(flag) {
    hit <- args[startsWith(args, paste0(flag, "="))]
    if (length(hit)) sub(paste0("^", flag, "="), "", hit[[1L]]) else NA_character_
  }
  f <- list(export = val("--hpc-export"), import = val("--hpc-import"))
  if (!is.na(f$export) && !is.na(f$import)) {
    stop("--hpc-export and --hpc-import are separate steps; pass one.", call. = FALSE)
  }
  f$any <- !is.na(f$export) || !is.na(f$import)
  f
}

content_text <- function(content) {
  if (is.character(content)) return(paste(content, collapse = "\n"))
  paste(vapply(content, function(b) b$text %||% "", character(1)), collapse = "\n")
}

# ── Export ────────────────────────────────────────────────────────────────────

llm_hpc_export <- function(spec, items, tag, pass, context = list(),
                           runs = LLM_HPC_RUNS) {
  stopifnot(inherits(spec, "llm_spec"), all(c("key", "content") %in% names(items)))
  if (!nrow(items)) stop("Nothing to export.", call. = FALSE)
  if (anyDuplicated(items$key)) {
    stop("duplicate custom_id in export: ",
         paste(head(unique(items$key[duplicated(items$key)]), 5), collapse = ", "),
         call. = FALSE)
  }
  dir <- llm_hpc_job_dir(tag)
  if (file.exists(file.path(dir, "requests.jsonl"))) {
    stop("HPC job '", tag, "' already exists at ", dir,
         "\n  A tag names one frozen work list. Pick a new tag, or delete the folder.",
         call. = FALSE)
  }
  dir.create(file.path(dir, "results"), recursive = TRUE, showWarnings = FALSE)

  # The system prompt and schema are constant per pass, so they are written
  # ONCE. Repeating them per line would make a 30k-request file ~150 MB.
  job <- list(
    tag = tag, pass = pass, model_id = spec$model,
    prompt_version = spec$prompt_version,
    system = spec$system_prompt, schema = spec$schema,
    max_tokens = spec$max_tokens, runs = as.integer(runs),
    n_requests = nrow(items), created_utc = utc_now()
  )
  writeLines(jsonlite::toJSON(job, auto_unbox = TRUE, null = "null", pretty = TRUE),
             file.path(dir, "job.json"), useBytes = TRUE)

  lines <- vapply(seq_len(nrow(items)), function(i) {
    as.character(jsonlite::toJSON(
      list(custom_id = items$key[[i]], user = content_text(items$content[[i]])),
      auto_unbox = TRUE))
  }, character(1))
  con <- file(file.path(dir, "requests.jsonl"), open = "w", encoding = "UTF-8")
  writeLines(lines, con, useBytes = TRUE)
  close(con)

  saveRDS(list(tag = tag, pass = pass, spec = spec, items = items,
               context = context, created_utc = job$created_utc,
               args = commandArgs(trailingOnly = TRUE)),
          file.path(dir, "items.rds"))

  message(sprintf("exported %d request(s) for %s to %s", nrow(items), pass, dir))
  message(sprintf("  model %s, %d runs each, schema sha %s",
                  spec$model, runs, substr(llm_schema_sha(spec), 1L, 12L)))
  message("  next:  HPC/push_and_submit.sh ", tag)
  message("  then:  HPC/fetch_results.sh ", tag, "   and re-run this script with --hpc-import=", tag)
  invisible(dir)
}

# ── Import ────────────────────────────────────────────────────────────────────

llm_hpc_job <- function(tag, pass) {
  p <- file.path(llm_hpc_job_dir(tag), "items.rds")
  if (!file.exists(p)) stop("No HPC export '", tag, "' at ", p, call. = FALSE)
  job <- readRDS(p)
  if (!identical(job$pass, pass)) {
    stop(sprintf("HPC job '%s' was exported by pass %s, not %s.", tag, job$pass, pass),
         call. = FALSE)
  }
  job
}

# One row per (custom_id, run). A run file may hold more than one line for a
# pair after a resumed job; a successful line wins over a failed one, and the
# later line wins among equals.
llm_hpc_read_runs <- function(tag) {
  dir <- file.path(llm_hpc_job_dir(tag), "results")
  files <- list.files(dir, pattern = "^run.*\\.jsonl$", full.names = TRUE)
  empty <- tibble(custom_id = character(), run = integer(), ok = logical(),
                  content = character(), finish_reason = character(),
                  error = character(), seq = integer())
  if (!length(files)) return(empty)
  lines <- unlist(lapply(files, function(f) readLines(f, warn = FALSE, encoding = "UTF-8")))
  lines <- lines[nzchar(trimws(lines))]
  if (!length(lines)) return(empty)
  recs <- lapply(lines, function(l) tryCatch(jsonlite::fromJSON(l, simplifyVector = FALSE),
                                             error = function(e) NULL))
  recs <- Filter(Negate(is.null), recs)
  chr <- function(x) if (is.null(x)) NA_character_ else as.character(x)
  out <- tibble(
    custom_id     = vapply(recs, function(r) chr(r$custom_id), character(1)),
    run           = vapply(recs, function(r) as.integer(r$run %||% NA_integer_), integer(1)),
    ok            = vapply(recs, function(r) isTRUE(r$ok), logical(1)),
    content       = vapply(recs, function(r) chr(r$content), character(1)),
    finish_reason = vapply(recs, function(r) chr(r$finish_reason), character(1)),
    error         = vapply(recs, function(r) chr(r$error), character(1)),
    seq           = seq_along(recs)
  )
  out |>
    filter(!is.na(custom_id), !is.na(run)) |>
    arrange(custom_id, run, ok, seq) |>
    group_by(custom_id, run) |> slice_tail(n = 1L) |> ungroup()
}

# A run's answer, parsed, or NULL. A response cut off at max_tokens is not an
# answer even when it happens to parse.
hpc_answer <- function(row) {
  if (!isTRUE(row$ok) || is.na(row$content)) return(NULL)
  if (identical(row$finish_reason, "length")) return(NULL)
  txt <- sub("^\\s*```(json)?\\s*", "", sub("\\s*```\\s*$", "", row$content))
  tryCatch(jsonlite::fromJSON(txt, simplifyVector = FALSE), error = function(e) NULL)
}

# consensus(answers, item) -> list(ok, value | error, agreement)
# parse(outcome, item, batch_id) -> rows for the pass's cache
llm_hpc_import <- function(job, consensus, parse, items = job$items,
                           runs = LLM_HPC_RUNS) {
  res <- llm_hpc_read_runs(job$tag)
  if (!nrow(res)) {
    stop("No results for HPC job '", job$tag, "' — run HPC/fetch_results.sh ",
         job$tag, " first.", call. = FALSE)
  }
  stray <- setdiff(unique(res$custom_id), items$key)
  if (length(stray) == length(unique(res$custom_id))) {
    stop("None of the results match the exported work list of '", job$tag, "'.",
         call. = FALSE)
  }
  if (length(stray)) message(sprintf("  %d result id(s) not in the work list, ignored", length(stray)))

  by_key <- split(res, res$custom_id)
  batch_id <- paste0("hpc:", job$tag)
  agreement <- integer()
  n_incomplete <- 0L

  rows <- purrr::map_dfr(seq_len(nrow(items)), function(i) {
    item <- items[i, , drop = FALSE]
    r <- by_key[[item$key[[1L]]]]
    # A request is imported only once EVERY run has a line, ok or not. Fewer
    # would shrink the denominator, and 2 of 2 is not the same claim as 2 of 5.
    if (is.null(r) || !all(seq_len(runs) %in% r$run)) {
      n_incomplete <<- n_incomplete + 1L
      return(NULL)
    }
    answers <- lapply(seq_len(runs), function(k) {
      rk <- r[r$run == k, , drop = FALSE]
      if (!nrow(rk)) NULL else hpc_answer(rk[1L, ])
    })
    out <- consensus(answers, item)
    agreement <<- c(agreement, as.integer(out$agreement %||% 0L))
    parse(out, item, batch_id)
  })

  message(sprintf("HPC job %s: %d of %d request(s) imported%s", job$tag,
                  length(agreement), nrow(items),
                  if (n_incomplete) sprintf(", %d incomplete (not every run answered) — skipped, re-import after the job finishes", n_incomplete) else ""))
  if (length(agreement)) {
    tab <- table(factor(agreement, levels = rev(0:runs)))
    message("  agreement of the winning answer (runs agreeing : requests):")
    for (k in names(tab)) if (tab[[k]]) message(sprintf("    %s/%d : %d", k, runs, tab[[k]]))
  }
  rows
}
