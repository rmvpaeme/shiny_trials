# Sponsor types: one rule for the charts, readable labels for the tables.
#
#   Rscript tests/sponsor_type.R
#
# sponsor_type holds the sponsor pipeline's ten lowercase types (industry,
# hospital, academic, cooperative_group, foundation, public_body, individual,
# network, charity, unknown) plus NA / "", and a legacy cache has title-case
# "Academic" / "Industry". The charts used to assume the two title-case values,
# so their palettes matched nothing, bars were empty and legends showed raw
# types. Checks sponsor_type_group(), sponsor_type_label() and the palettes,
# evaluated from app.R and its R/ files WITHOUT sourcing them (no data is
# loaded), and checks in the source that every sponsor-type chart goes through
# the group and every download keeps the raw value.
#
# Exit 0 = pass, 1 = fail.

failures <- character()
check <- function(cond, msg) {
  if (isTRUE(cond)) cat(sprintf("  ok     %s\n", msg))
  else { cat(sprintf("  FAIL   %s\n", msg)); failures <<- c(failures, msg) }
}

want <- c("SPONSOR_TYPE_LABELS", "SPONSOR_TYPE_GROUPS", "sponsor_type_group",
          "sponsor_type_label", "SPONSOR_TYPE_GREY", "sponsor_group_cols",
          "sponsor_type_label_cols", "THEMES")
source("tests/helpers/app_defs.R")   # app_source_files(): R/ files + app.R
exprs <- unlist(lapply(app_source_files(), function(f) as.list(parse(f, keep.source = FALSE))),
                recursive = FALSE)
app <- new.env()
for (e in exprs) {
  if (is.call(e) && (identical(e[[1]], as.name("<-")) || identical(e[[1]], as.name("="))) &&
      is.name(e[[2]]) && as.character(e[[2]]) %in% want) eval(e, app)
}
check(!length(setdiff(want, ls(app))),
      paste("definitions found in app.R / R/:", paste(setdiff(want, ls(app)), collapse = ", ")))
for (f in ls(app)) if (is.function(app[[f]])) environment(app[[f]]) <- app
grp <- app$sponsor_type_group; lab <- app$sponsor_type_label

cat("sponsor_type_group\n")
types <- c("industry", "hospital", "academic", "cooperative_group", "foundation",
           "public_body", "individual", "network", "charity", "unknown")
check(identical(grp(types), c("Industry", rep("Non-commercial", 8), "Unknown")),
      "industry -> Industry, unknown -> Unknown, the other 8 -> Non-commercial")
check(identical(grp(c(NA, "", "  ", " Unknown ")), rep("Unknown", 4)),
      "NA, blank and ' Unknown ' -> Unknown")
check(identical(grp(c("Industry", "INDUSTRY ", "Academic")),
                c("Industry", "Industry", "Non-commercial")),
      "case-insensitive and trimmed; legacy 'Academic' -> Non-commercial")
check(identical(grp(character(0)), character(0)), "empty in, empty out")
check(all(grp(c(types, NA, "", "Academic", "Industry", "weird")) %in% app$SPONSOR_TYPE_GROUPS),
      "every value lands in one of the three groups")
check(identical(grp(factor(c("industry", NA))), c("Industry", "Unknown")), "factor input works")

# plot_top_sponsors takes each sponsor's most common GROUP: 2 academic +
# 2 hospital + 3 industry trials make a Non-commercial sponsor (4 vs 3).
mode_group <- function(x) {
  tbl <- table(factor(grp(x), levels = app$SPONSOR_TYPE_GROUPS)); names(tbl)[which.max(tbl)]
}
check(identical(mode_group(c("academic", "academic", "hospital", "hospital",
                             "industry", "industry", "industry")), "Non-commercial"),
      "grouping before the mode: 2 academic + 2 hospital + 3 industry -> Non-commercial")

cat("sponsor_type_label\n")
check(identical(lab(types),
                c("Industry", "Hospital", "Academic", "Cooperative group", "Foundation",
                  "Public body", "Individual", "Network", "Charity", "Unknown")),
      "the ten pipeline types get readable labels")
check(identical(lab(c(NA, "", "Academic", "INDUSTRY", " public_body ")),
                c("Unknown", "Unknown", "Academic", "Industry", "Public body")),
      "NA / '' -> Unknown; case-insensitive and trimmed")
check(identical(lab(c("ngo", "some_new_type")), c("Ngo", "Some new type")),
      "an unrecognised value passes through, capitalised")

cat("palettes\n")
t <- app$THEMES[["Nord Light"]]
gp <- app$sponsor_group_cols(t)
check(identical(names(gp), app$SPONSOR_TYPE_GROUPS) && !anyDuplicated(toupper(gp)),
      "group palette: three distinct colours named like the groups")
check(identical(unname(gp["Unknown"]), app$SPONSOR_TYPE_GREY), "Unknown is the neutral grey")
lp <- app$sponsor_type_label_cols(t)
check(setequal(names(lp), lab(types)) && !anyDuplicated(toupper(lp)) && !any(is.na(lp)),
      "label palette: ten distinct colours, one per label")
check(all(c("Industry", "Non-commercial", "Unknown", "Odd") %in% names(app$sponsor_group_cols(t, "Odd"))),
      "a value outside the palette still gets a colour")

# ── the source ────────────────────────────────────────────────────────────────
# app.R and the R/ files it loads: the tabs' outputs move into R/mod_*.R.
cat("app.R and R/ source\n")
srcs <- lapply(app_source_files(), readLines, warn = FALSE)
src <- unlist(srcs)
# The output's definition, up to the next output in the same file.
block <- function(id) {
  hits <- character()
  for (s in srcs) {
    i <- grep(sprintf("^\\s*output\\$%s\\s*<-", id), s)
    if (!length(i)) next
    if (length(i) > 1) return(NA_character_)
    nxt <- grep("^\\s*output\\$[A-Za-z0-9_]+\\s*<-", s)
    end <- min(c(nxt[nxt > i], length(s) + 1)) - 1
    hits <- c(hits, paste(s[i:end], collapse = "\n"))
  }
  if (length(hits) != 1) NA_character_ else hits
}
for (id in c("plot_phase_sponsor", "plot_completion_sponsor", "plot_decision_time_sponsor",
             "plot_cc_sponsor_type", "plot_results_by_sponsor", "plot_top_sponsors")) {
  b <- block(id)
  # Two of them colour by register / result status and put the group on x.
  colours_by_type <- !id %in% c("plot_decision_time_sponsor", "plot_results_by_sponsor")
  check(!is.na(b) && grepl("sponsor_type_group(sponsor_type)", b, fixed = TRUE) &&
          (!colours_by_type || grepl("sponsor_group_cols(", b, fixed = TRUE)),
        sprintf("%s groups sponsor_type%s", id, if (colours_by_type) " and uses the group palette" else ""))
  check(!is.na(b) && !grepl("!is.na(sponsor_type)", b, fixed = TRUE) &&
          !grepl("\"?Academic\"?\\s*=", b) && !grepl("t$fg)", b, fixed = TRUE),
        sprintf("%s keeps missing types (as Unknown) and has no title-case palette", id))
}
for (id in c("dl_csv", "dl_excel", "dl_results_posted", "dl_overdue_list")) {
  b <- block(id)
  check(!is.na(b) && !grepl("sponsor_type_(label|group)", b),
        sprintf("download %s keeps the raw sponsor_type", id))
}
for (id in c("trials_table", "table_results_posted", "table_overdue")) {
  b <- block(id)
  check(!is.na(b) && grepl("sponsor_type_label(sponsor_type)", b, fixed = TRUE),
        sprintf("table %s shows readable sponsor-type labels", id))
}
kpi <- block("kpi_strip_compliance")
check(!is.na(kpi) && grepl("sponsor_type_group(df$sponsor_type)", kpi, fixed = TRUE),
      "compliance KPI cards use sponsor_type_group()")
check(!any(grepl("Academic vs Industry", src, fixed = TRUE)), "no UI text says 'Academic vs Industry'")

cat("\n")
if (length(failures)) { cat(sprintf("%d check(s) FAILED\n", length(failures))); quit(status = 1) }
cat("All checks passed.\n")
