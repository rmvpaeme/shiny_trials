# The chart theme no longer swallows the caller's axis settings.
#
#   Rscript tests/plt_layout.R
#
# plt_layout() (then in app.R's server, now chart_helpers() in R/theme.R) passed the theme's xaxis/yaxis/legend to
# plotly::layout() together with the caller's; plotly keeps the first of two
# same-named arguments, so every axis title, dtick, tickformat, range and
# legend position given by a chart was silently dropped. plt_layout_args()
# now merges the caller's lists over the theme's. Evaluated from R/theme.R
# (tests/helpers/app_defs.R) without sourcing the app.
#
# Exit 0 = pass, 1 = fail.

suppressPackageStartupMessages(library(plotly))
source("tests/helpers/app_defs.R")

failures <- character()
check <- function(cond, msg) {
  if (isTRUE(cond)) cat(sprintf("  ok     %s\n", msg))
  else { cat(sprintf("  FAIL   %s\n", msg)); failures <<- c(failures, msg) }
}

app <- app_defs(c("THEMES", "plt_layout_args"))
t <- app$THEMES[["Nord Light"]]
a <- app$plt_layout_args(t, list(
  barmode = "stack",
  xaxis = list(title = "Trial Phase", dtick = 1, tickfont = list(size = 11)),
  yaxis = list(title = "Number of Trials", range = c(0, 105)),
  legend = list(orientation = "v", y = -0.3)))

check(identical(a$xaxis$title, "Trial Phase") && identical(a$xaxis$dtick, 1),
      "the caller's x-axis title and dtick survive")
check(identical(a$yaxis$title, "Number of Trials") && identical(a$yaxis$range, c(0, 105)),
      "the caller's y-axis title and range survive")
check(identical(a$xaxis$gridcolor, t$chart_grid) && identical(a$yaxis$titlefont$color, t$chart_fg),
      "the theme's axis styling is kept")
check(identical(a$xaxis$tickfont, list(color = t$chart_fg, size = 11)),
      "nested lists merge: theme tick colour plus the caller's tick size")
check(identical(a$legend$orientation, "v") && identical(a$legend$y, -0.3) &&
        identical(a$legend$font$color, t$chart_fg),
      "legend: caller's position (not the default) plus theme font colour")
check(identical(a$barmode, "stack") && identical(a$paper_bgcolor, t$chart_bg),
      "other arguments pass through next to the theme's")
check(sum(names(a) == "xaxis") == 1 && sum(names(a) == "legend") == 1,
      "each layout argument is passed once")
b <- app$plt_layout_args(t, list(font = list(size = 9), paper_bgcolor = "red"))
check(identical(b$font, list(color = t$chart_fg, size = 9)) && identical(b$paper_bgcolor, "red"),
      "a caller's font merges and a caller's scalar replaces the theme's")
none <- app$plt_layout_args(t, list())
check(identical(names(none)[1:2], c("paper_bgcolor", "plot_bgcolor")),
      "no caller arguments: the theme alone")
check(identical(none$legend$orientation, "h") && identical(none$legend$y, -0.2),
      "default legend: horizontal, below the chart (y = -0.2)")

# End to end through plotly: the built figure carries the caller's title.
p <- do.call(plotly::layout, c(list(plot_ly(x = 1:3, y = 1:3, type = "bar")), a))
lay <- plotly_build(p)$x$layout
check(identical(lay$xaxis$title, "Trial Phase") && identical(lay$yaxis$range, c(0, 105)) &&
        identical(lay$xaxis$gridcolor, t$chart_grid),
      "plotly_build(): the figure has the caller's titles and range and the theme's grid")

cat("\n")
if (length(failures)) { cat(sprintf("%d check(s) FAILED\n", length(failures))); quit(status = 1) }
cat("All checks passed.\n")
