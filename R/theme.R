# The app's look: the theme palette, the AdminLTE theme compiled by fresh, the
# sponsor-type palettes, the map legend, and the chart helpers built from the
# theme. The page's stylesheet (APP_CSS) is in R/ui_assets.R and takes its
# colours from THEMES too.
#
# App layer (APP_LAYER_FILES): needs shiny, fresh and plotly attached by app.R
# when these functions run. Sourced into globalenv like every R/ file, so
# nothing here may read a name that only app.R assigns (R/load_all.R).

# The one theme (Nord Light): the colours of the charts, the KPI cards and,
# through the --nord-* custom properties of APP_CSS, the page.
THEMES <- list(
  `Nord Light` = list(
    bg0="#ECEFF4",bg1="#E5E9F0",bg2="#D8DEE9",bg3="#C4CEDE",
    fg0="#2E3440",fg1="#3B4252",fg2="#434C5E",
    frost0="#8FBCBB",frost1="#88C0D0",frost2="#81A1C1",frost3="#5E81AC",
    red="#BF616A",orange="#D08770",yellow="#EBCB8B",
    green="#A3BE8C",purple="#B48EAD",
    s_ongoing="#A3BE8C",s_completed="#EBCB8B",s_withdrawn="#D08770",s_other="#BF616A",
    r_euctr="#5E81AC",r_ctis="#88C0D0",
    chart_bg="#FFFFFF",chart_fg="#2E3440",chart_grid="#E5E9F0",
    spinner="#81A1C1")
)

# Sponsor-type colours (see sponsor_type_group() / sponsor_type_label()).
# Groups: three clearly distinct colours, Unknown a neutral grey. `values`
# adds a grey for any value outside the palette so plotly never runs short.
SPONSOR_TYPE_GREY <- "#A3A8B0"
sponsor_group_cols <- function(t, values = NULL) {
  pal <- c("Industry" = t$orange, "Non-commercial" = t$frost3, "Unknown" = SPONSOR_TYPE_GREY)
  extra <- setdiff(unique(as.character(values[!is.na(values)])), names(pal))
  c(pal, setNames(rep(SPONSOR_TYPE_GREY, length(extra)), extra))
}
# The ten pipeline types, keyed by sponsor_type_label().
sponsor_type_label_cols <- function(t, values = NULL) {
  pal <- c("Industry" = t$orange, "Hospital" = t$frost3, "Academic" = t$frost1,
           "Cooperative group" = t$green, "Foundation" = t$purple,
           "Public body" = t$yellow, "Individual" = t$red, "Network" = t$frost0,
           "Charity" = "#7B6A94", "Unknown" = SPONSOR_TYPE_GREY)
  extra <- setdiff(unique(as.character(values[!is.na(values)])), names(pal))
  c(pal, setNames(rep(SPONSOR_TYPE_GREY, length(extra)), extra))
}

# ── fresh AdminLTE theme ─────────────────────────────────────────────────────
# fresh compiles AdminLTE's SASS variables once at startup, so box headers,
# buttons, the sidebar and the page background start out in the Nord palette;
# app.R puts it in <head> before APP_CSS.

.make_fresh_theme <- function(content_bg, box_bg,
                              sidebar_bg = "#2E3440", sidebar_fg = "#D8DEE9",
                              sidebar_hover = "#3B4252") {
  fresh::create_theme(
    fresh::adminlte_color(
      light_blue = "#5E81AC", aqua     = "#5E81AC",
      green      = "#A3BE8C", yellow   = "#5E81AC",
      red        = "#BF616A", orange   = "#D08770",
      purple     = "#B48EAD", navy     = "#2E3440",
      black      = "#2E3440", gray_lte = "#4C566A"
    ),
    fresh::adminlte_sidebar(
      width                    = "300px",
      dark_bg                  = sidebar_bg,
      dark_color               = sidebar_fg,
      dark_hover_bg            = sidebar_hover,
      dark_hover_color         = "#ECEFF4",
      dark_submenu_bg          = sidebar_hover,
      dark_submenu_color       = sidebar_fg,
      dark_submenu_hover_color = "#ECEFF4"
    ),
    fresh::adminlte_global(
      content_bg  = content_bg,
      box_bg      = box_bg,
      info_box_bg = box_bg
    ),
    output_file = NULL
  )
}

.NORD_LIGHT_FRESH <- .make_fresh_theme("#ECEFF4", "#FFFFFF")

# Map legend as ranges ("0 – 500", "500 – 1,000", ...) with the colour the
# circle palette gives each range's midpoint. leaflet's continuous legend
# right-aligns its labels using widths measured in the page font before the
# legend gets its own font, so longer labels slid over the tick marks and
# read as "-1,000".
map_legend_bins <- function(values, pal, n = 5) {
  v <- values[is.finite(values)]
  fmt <- function(x) vapply(x, function(y) format(y, big.mark = ",", scientific = FALSE, trim = TRUE), "")
  if (!length(v)) return(list(colors = character(), labels = character()))
  if (length(unique(v)) == 1) return(list(colors = pal(v[1]), labels = fmt(v[1])))
  br <- pretty(range(v), n = n)
  lo <- head(br, -1); hi <- tail(br, -1)
  mid <- pmin(pmax((lo + hi) / 2, min(v)), max(v))
  list(colors = pal(mid), labels = paste(fmt(lo), "–", fmt(hi)))
}

# ── Chart helpers ────────────────────────────────────────────────────────────

# Theme styling plus the caller's layout. plotly::layout() keeps the FIRST
# of two arguments with the same name, so passing the theme's xaxis/yaxis/
# legend next to the caller's silently dropped every caller axis title,
# dtick, tickformat, range and legend position. The caller's lists are now
# merged over the theme's (utils::modifyList, recursive) and any other
# caller argument replaces the theme's.
plt_layout_args <- function(t, args) {
  axis <- list(gridcolor=t$chart_grid,zerolinecolor=t$chart_grid,
               tickfont=list(color=t$chart_fg),titlefont=list(color=t$chart_fg))
  # Every chart's legend sits below it, horizontally, unless the chart says
  # otherwise (a caller's legend list is merged over this one).
  theme <- list(paper_bgcolor=t$chart_bg,plot_bgcolor=t$chart_bg,
                font=list(color=t$chart_fg),
                xaxis=axis, yaxis=axis,
                legend=list(font=list(color=t$chart_fg), orientation="h", y=-0.2))
  for (nm in intersect(names(theme), names(args)))
    if (is.list(args[[nm]])) args[[nm]] <- utils::modifyList(theme[[nm]], args[[nm]])
  c(theme[setdiff(names(theme), names(args))], args)
}

# The per-theme plot helpers, built from the theme reactive `tc` (a reactive
# returning one entry of THEMES). server() calls this once; a module receives
# the whole list as its `th` argument.
#   th$tc()                   the active theme's colours
#   th$plt_layout(p, ...)     plotly::layout() with the theme, plus the mode bar
#   th$plt_layout_args(t, a)  the merged layout arguments (pure)
#   th$provisional_shape(), th$provisional_note()   the shaded last two years
#   th$status_cols(), th$register_cols()             reactives: named palettes
#   th$plot_status_cols(v), th$plot_phase_cols(v)    palettes covering values v
chart_helpers <- function(tc) {
  # The last two registration years are still filling in: countries join a
  # trial after its first registration (median 1.1 months, 90th percentile 9
  # months for Belgium) and the registers publish only after a decision.
  # Year charts shade them so a dip there is not read as a trend (flaw 10).
  provisional_shape <- function() {
    y <- as.integer(format(Sys.Date(), "%Y"))
    list(type = "rect", xref = "x", yref = "paper", x0 = y - 1.5, x1 = y + 0.5,
         y0 = 0, y1 = 1, fillcolor = "rgba(128,128,128,0.13)",
         line = list(width = 0), layer = "below")
  }
  provisional_note <- function() {
    list(x = as.integer(format(Sys.Date(), "%Y")) - 0.5, y = 1, xref = "x", yref = "paper",
         # Inside the shaded band: above the plot it ran into the mode bar
         # once the legends moved below the charts.
         text = "provisional", showarrow = FALSE, yanchor = "top",
         font = list(size = 10, color = tc()$chart_fg))
  }

  plt_layout <- function(p, ...) {
    p <- do.call(plotly::layout, c(list(p), plt_layout_args(tc(), list(...))))
    p %>%
      config(displayModeBar=TRUE, displaylogo=FALSE, responsive=TRUE,
             modeBarButtonsToRemove=list("lasso2d","select2d","autoScale2d",
               "zoom2d","pan2d","resetScale2d","hoverClosestCartesian",
               "hoverCompareCartesian","toggleSpikelines"))
  }
  
  status_cols <- reactive(c(
    "Ongoing" = tc()$s_ongoing,
    "Completed" = tc()$s_completed,
    "Withdrawn" = tc()$s_withdrawn,
    "Not Authorised" = tc()$s_other,
    "Administrative" = tc()$bg3,
    "Unknown" = tc()$s_other
  ))
  register_cols <- reactive(c("EUCTR"=tc()$r_euctr,"CTIS"=tc()$r_ctis))

  plot_status_cols <- function(values = NULL) {
    pal <- status_cols()
    vals <- unique(as.character(values))
    missing <- setdiff(vals[!is.na(vals)], names(pal))
    if (length(missing)) pal <- c(pal, setNames(rep(tc()$fg0, length(missing)), missing))
    pal
  }

  plot_phase_cols <- function(values = NULL) {
    t <- tc()
    pal <- c("Phase I" = t$frost1, "Phase II" = t$green,
             "Phase III" = t$orange, "Phase IV" = t$purple,
             "Unknown" = t$bg3)
    vals <- unique(as.character(values))
    missing <- setdiff(vals[!is.na(vals)], names(pal))
    if (length(missing)) pal <- c(pal, setNames(rep(t$bg3, length(missing)), missing))
    pal
  }

  list(tc = tc,
       provisional_shape = provisional_shape, provisional_note = provisional_note,
       plt_layout_args = plt_layout_args, plt_layout = plt_layout,
       status_cols = status_cols, register_cols = register_cols,
       plot_status_cols = plot_status_cols, plot_phase_cols = plot_phase_cols)
}
