# The map legend shows ranges, not tick marks that read as minus signs.
#
#   Rscript tests/map_legend.R
#
# leaflet's continuous legend right-aligns its labels with widths measured
# in the page font before the legend gets its own (wider) font, so on the
# dashboard "1,000" slid over its tick mark and read "-1,000". The map now
# draws a binned legend from map_legend_bins() (R/theme.R), evaluated without
# sourcing the app; the addLegend() call is checked in the source (R/mod_map.R).
#
# Exit 0 = pass, 1 = fail.

suppressPackageStartupMessages(library(leaflet))
source("tests/helpers/app_defs.R")

failures <- character()
check <- function(cond, msg) {
  if (isTRUE(cond)) cat(sprintf("  ok     %s\n", msg))
  else { cat(sprintf("  FAIL   %s\n", msg)); failures <<- c(failures, msg) }
}

app <- app_defs("map_legend_bins")
vals <- c(1, 85, 120, 289, 792, 1258, 2002, 2358)
pal <- colorNumeric(c("#A3BE8C", "#EBCB8B", "#D08770", "#BF616A"), domain = vals)
leg <- app$map_legend_bins(vals, pal)
check(identical(leg$labels, c("0 – 500", "500 – 1,000", "1,000 – 1,500",
                              "1,500 – 2,000", "2,000 – 2,500")),
      sprintf("trial counts: ranges with thousands separators (%s)", paste(leg$labels, collapse = " | ")))
check(!any(grepl("^-|\\s-\\d", leg$labels)), "no label starts with or contains a minus sign")
check(length(leg$colors) == length(leg$labels) && !anyNA(leg$colors) && all(grepl("^#", leg$colors)),
      "one palette colour per range, none NA (midpoints kept inside the domain)")

rates <- c(0.4, 2.15, 7.8, 12.3)
leg2 <- app$map_legend_bins(rates, colorNumeric("viridis", rates))
check(length(leg2$labels) >= 2 && all(grepl("^[0-9.,]+ – [0-9.,]+$", leg2$labels)),
      sprintf("per-million rates: decimal ranges (%s)", paste(leg2$labels, collapse = " | ")))
one <- app$map_legend_bins(c(5, 5), colorNumeric("viridis", c(4, 6)))
check(identical(one$labels, "5") && length(one$colors) == 1, "a single value: one entry")
check(identical(app$map_legend_bins(numeric(0), pal)$labels, character(0)), "no values: empty legend")

# The map moved into R/mod_map.R: search app.R and the R/ files it loads.
src <- paste(unlist(lapply(app_source_files(), readLines, warn = FALSE)), collapse = "\n")
check(grepl("colors = leg$colors, labels = leg$labels", src, fixed = TRUE),
      "the map's addLegend() uses the binned colours and labels")

cat("\n")
if (length(failures)) { cat(sprintf("%d check(s) FAILED\n", length(failures))); quit(status = 1) }
cat("All checks passed.\n")
