# The dashboard's startup load, called once by app.R. rebuild_cache.R calls
# load_trial_data() directly instead and does not build the alias tables.

# ══════════════════════════════════════════════════════════════════════════════
# STARTUP LOAD — the trial table, the review queue and the two alias tables
# ══════════════════════════════════════════════════════════════════════════════
#
# Everything the app reads once per process, returned as one list instead of
# assigned as globals: a function sourced from R/ lives in globalenv and cannot
# see what app.R assigns at its top level (see R/load_all.R), so whoever needs
# these values gets them passed in. The messages, their order and the
# tryCatch fallbacks are the ones the startup load has always had.
load_app_state <- function() {
  trials_data <- tryCatch(load_trial_data(),
                          error = function(e) { message("Data load error: ", e$message); NULL })

  # Sponsors the pipeline was not confident about. NULL when the queue is absent,
  # so every consumer must tolerate that. These are proposals awaiting a human,
  # not decisions: nothing here changes a displayed label until it is curated and
  # lands in the review ledger, at which point attach_sponsor_labels() picks it up.
  sponsor_review_queue <- load_sponsor_review_queue()
  if (!is.null(sponsor_review_queue)) {
    message(sprintf("Sponsor review queue: %d row(s) awaiting curation",
                    nrow(sponsor_review_queue)))
  }

  substance_aliases <- tryCatch(build_substance_alias_lookup(),
                                error = function(e) {
                                  message("Substance alias build failed: ", e$message)
                                  build_alias_lookup(NULL, NULL)
                                })
  sponsor_aliases <- tryCatch(build_sponsor_alias_lookup(trials_data),
                              error = function(e) {
                                message("Sponsor alias build failed: ", e$message)
                                build_alias_lookup(NULL, NULL)
                              })
  message(sprintf("Search aliases: %d substance label(s), %d sponsor label(s)",
                  nrow(substance_aliases), nrow(sponsor_aliases)))

  list(trials_data = trials_data, sponsor_review_queue = sponsor_review_queue,
       substance_aliases = substance_aliases, sponsor_aliases = sponsor_aliases)
}
