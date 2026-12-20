# The app's look: the theme palette, the AdminLTE theme and supplement CSS,
# the stylesheet the active theme adds to the page, the sponsor-type palettes,
# the map legend, and the chart helpers built from the active theme.
#
# App layer (APP_LAYER_FILES): needs shiny, fresh and plotly attached by app.R
# when these functions run. Sourced into globalenv like every R/ file, so
# nothing here may read a name that only app.R assigns (R/load_all.R).
#
# Moved verbatim from app.R; only active_theme_ui() and chart_helpers() are new
# wrappers around code that used to sit inside server().

# R-side colour palette — used by tc() for charts, KPI cards, plot colours.
# AdminLTE shell theming is handled by the `fresh` package below.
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

# ── fresh AdminLTE themes ───────────────────────────────────────────────────
# Written once at startup into www/; served as static linked stylesheets.
# fresh compiles AdminLTE SASS variables so box headers, sidebar, body colours
# are canonical — no !important cascade battles.

.make_fresh_theme <- function(content_bg, box_bg,
                              sidebar_bg = "#2E3440", sidebar_fg = "#D8DEE9",
                              sidebar_hover = "#3B4252") {
  fresh::create_theme(
    fresh::adminlte_color(
      light_blue = "#5E81AC", aqua     = "#2E5F8A",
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

# ── Supplement CSS ──────────────────────────────────────────────────────────
# Covers elements fresh doesn't reach: DataTables, modals, links, sliders,
# sidebar selectize controls, filter chips, and the header/navbar background.
generate_supplement_css <- function(t) {
  sprintf('
  body{background:%s!important;color:%s}
  .skin-blue .main-header .logo{background:%s!important;color:%s!important;font-weight:700;font-size:15px}
  .skin-blue .main-header .logo:hover{background:%s!important}
  .skin-blue .main-header .navbar{background:%s!important}
  .skin-blue .main-header .navbar .sidebar-toggle{color:%s!important}
  .sidebar .form-control,.sidebar .selectize-input{
    background:%s!important;color:%s!important;border:1px solid %s!important}
  .sidebar .selectize-dropdown{
    background:%s!important;color:%s!important;border:1px solid %s!important}
  .sidebar .selectize-dropdown .active{background:%s!important;color:%s!important}
  .sidebar label,.sidebar .checkbox label,.sidebar .radio label{color:%s!important}
  .dataTables_wrapper{color:%s!important}
  table.dataTable{background:%s!important;color:%s!important}
  table.dataTable thead th,table.dataTable thead td,
  .dataTables_scrollHead table thead th,.dataTables_scrollHead table thead td{
    background:%s!important;color:%s!important;border-bottom:2px solid %s!important}
  table.dataTable thead tr,.dataTables_scrollHead,.dataTables_scrollHeadInner,
  .dataTables_scrollHead table thead tr{background:%s!important}
  table.dataTable thead .sorting,table.dataTable thead .sorting_asc,
  table.dataTable thead .sorting_desc,table.dataTable thead .sorting_asc_disabled,
  table.dataTable thead .sorting_desc_disabled,
  .dataTables_scrollHead table thead .sorting,
  .dataTables_scrollHead table thead .sorting_asc,
  .dataTables_scrollHead table thead .sorting_desc{background-color:%s!important;color:%s!important}
  table.dataTable tbody tr{background:%s!important}
  table.dataTable tbody tr:hover{background:%s!important}
  table.dataTable tbody td{border-top:1px solid %s!important}
  .dataTables_info,.dataTables_length,.dataTables_filter,
  .dataTables_paginate{color:%s!important}
  .dataTables_filter input,.dataTables_length select{
    background:%s!important;color:%s!important;border:1px solid %s!important}
  .paginate_button{color:%s!important}
  .paginate_button.current{background:%s!important;color:%s!important;border:1px solid %s!important}
  .dataTables_wrapper thead input,.dataTables_wrapper thead select{
    background:%s!important;color:%s!important;border:1px solid %s!important}
  .btn-warning{background:%s!important;border-color:%s!important;color:#fff!important}
  .btn-warning:hover{opacity:.85}
  .btn-info{background:%s!important;border-color:%s!important;color:#fff!important}
  .btn-info:hover{opacity:.85}
  a{color:%s}a:hover{color:%s}
  .modal-content{background:%s!important;color:%s!important;border:1px solid %s}
  .modal-header{border-bottom:1px solid %s!important}
  .modal-footer{border-top:1px solid %s!important}
  .irs--shiny .irs-bar{background:%s;border-color:%s}
  .irs--shiny .irs-handle{background:%s;border:2px solid %s}
  .irs--shiny .irs-single{background:%s;color:%s}
  .irs--shiny .irs-line{background:%s}
  .irs--shiny .irs-grid-text,.irs--shiny .irs-min,.irs--shiny .irs-max{color:%s;background:%s}
  .filter-chip-row{background:%s!important;border-top-color:%s!important;border-bottom-color:%s!important}
  .filter-chip{border-color:%s!important}
  .filter-chip-key{background:%s!important}
  .filter-chip-val{background:%s!important}
  td.ellipsis{max-width:350px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
  body.skin-blue .main-sidebar,body.skin-blue .left-side,
  .skin-blue .main-sidebar,.skin-blue .left-side,
  .main-sidebar,.left-side{background:%s!important;background-color:%s!important}
  .skin-blue .sidebar,.sidebar-wrapper{background:%s!important;background-color:%s!important}',
    t$bg0, t$fg0,
    t$bg0, t$fg2, t$bg1, t$bg0, t$fg0,
    t$bg2, t$fg0, t$bg3,
    t$bg2, t$fg0, t$bg3, t$frost2, t$fg2, t$fg0,
    t$fg0, t$bg1, t$fg0,
    t$bg2, t$fg2, t$bg3, t$bg2,
    t$bg2, t$fg2,
    t$bg1, t$bg2, t$bg3,
    t$fg0, t$bg2, t$fg0, t$bg3,
    t$fg0, t$bg1, t$fg2, t$bg2,
    t$bg2, t$fg0, t$bg3,
    t$orange, t$orange, t$frost3, t$frost3,
    t$frost1, t$frost0,
    t$bg1, t$fg0, t$bg3, t$bg2, t$bg2,
    t$frost2, t$frost2, t$frost1, t$frost3, t$frost2, t$fg2, t$bg3, t$fg0, t$bg2,
    t$bg1, t$frost2, t$bg2, t$frost3, t$frost3, t$frost2,
    t$bg0, t$bg0, t$bg0, t$bg0
  )
}

SIDEBAR_SUBMENU_CSS <- '
  .skin-blue .sidebar-menu .treeview-menu>li>a{color:#B0BAC9!important;padding-left:38px!important}
  .skin-blue .sidebar-menu .treeview-menu>li:hover>a{color:#ECEFF4!important;background:#3B4252!important}
  .skin-blue .sidebar-menu .treeview-menu>li.active>a{color:#ECEFF4!important;background:#3B4252!important;border-left:3px solid #88C0D0!important}
  .skin-blue .sidebar-menu .treeview>a>.fa-angle-left{color:#B0BAC9!important}
'
NORD_LIGHT_SUPPLEMENT <- paste0(
  generate_supplement_css(THEMES[["Nord Light"]]),
  SIDEBAR_SUBMENU_CSS,
  # Sidebar stays dark — override the light-theme colours the supplement generates
  '.sidebar .form-control,.sidebar .selectize-input{background:#3B4252!important;color:#D8DEE9!important;border:1px solid #4C566A!important}
   .sidebar .selectize-dropdown{background:#3B4252!important;color:#D8DEE9!important;border:1px solid #4C566A!important}
   .sidebar .selectize-dropdown .active{background:#434C5E!important;color:#ECEFF4!important}
   .sidebar label,.sidebar .checkbox label,.sidebar .radio label{color:#D8DEE9!important}
   .sidebar-tabset .nav-tabs>li>a{color:#D8DEE9!important}
   .sidebar-tabset .nav-tabs>li.active>a{color:#ECEFF4!important}
   .filter-badge{background:#88C0D0!important;color:#2E3440!important}
   .trial-count-n{color:#88C0D0!important}',
  # Nav cards — use dark overlay on light main panel background
  '.qs-card{background:rgba(0,0,0,0.04)!important;border:1px solid rgba(0,0,0,0.1)!important;box-shadow:0 1px 3px rgba(0,0,0,0.08)!important}
   .qs-card:hover{background:rgba(0,0,0,0.08)!important}',
  # Misc light-theme corrections
  '.bg-yellow{color:#2E3440!important}.bg-green{color:#2E3440!important}.bg-blue{color:#2E3440!important}
   .content-wrapper a:not(.btn){color:#5E81AC!important}.content-wrapper a:not(.btn):hover{color:#4C6E96!important}
   .skin-blue .main-header .navbar .dropdown>a{color:#2E3440!important}
   #nav_subtitle{color:#2E3440!important}',
  # Orientation strip divider is white in static CSS — invisible on light bg
  '.insight-divider{background:rgba(0,0,0,0.15)!important}',
  # Logo bar background must match the dark sidebar, not the light main panel
  '.skin-blue .main-header .logo{background:#2E3440!important;color:#D8DEE9!important;font-weight:700;font-size:15px}
   .skin-blue .main-header .logo:hover{background:#3B4252!important}',
  # Sidebar p/h4 text inherits body dark colour — force light
  '.sidebar p,.sidebar h4,.sidebar .tab-content p{color:#D8DEE9!important}',
  # Filter group summaries: base state inherits dark body text; open state has hardcoded #3c8dbc
  '.sidebar .filter-groups details>summary{color:#D8DEE9!important}
   .sidebar .filter-groups details[open]>summary{color:#88C0D0!important}',
  # Sidebar nav links: global a{color:#5E81AC} bleeds in — restore exact dark-Nord values
  # Full sidebar copy from dark theme — use body.skin-blue compound selector for maximum specificity
  'body.skin-blue .main-sidebar,body.skin-blue .left-side,
   .skin-blue .main-sidebar,.skin-blue .left-side,
   .main-sidebar,.left-side{background:#2E3440!important;background-color:#2E3440!important}
   body.skin-blue .sidebar,.skin-blue .sidebar,.sidebar-wrapper{background:#2E3440!important;background-color:#2E3440!important}
   .skin-blue .sidebar-menu>li>a,.skin-blue .sidebar a{color:#D8DEE9!important}
   .skin-blue .sidebar-menu>li:hover>a{color:#ECEFF4!important;background:#3B4252!important;background-color:#3B4252!important}
   .skin-blue .sidebar-menu>li.active>a{color:#ECEFF4!important;background:#3B4252!important;background-color:#3B4252!important;border-left-color:#88C0D0!important}
   .skin-blue .sidebar-menu>li.header{color:#4C566A!important;background:#2E3440!important;background-color:#2E3440!important}',
  # DataTable — match white box background; base supplement uses bg1/bg2 (too dark for light theme)
  'table.dataTable{background:#FFFFFF!important}
   table.dataTable tbody tr{background:#FFFFFF!important}
   table.dataTable tbody tr:hover{background:#F0F2F5!important}
   table.dataTable tbody td{border-top:1px solid #E5E9F0!important}
   table.dataTable thead th,table.dataTable thead td,
   .dataTables_scrollHead table thead th,.dataTables_scrollHead table thead td,
   table.dataTable thead tr,.dataTables_scrollHead,.dataTables_scrollHeadInner,
   .dataTables_scrollHead table thead tr,
   table.dataTable thead .sorting,table.dataTable thead .sorting_asc,
   table.dataTable thead .sorting_desc,table.dataTable thead .sorting_asc_disabled,
   table.dataTable thead .sorting_desc_disabled,
   .dataTables_scrollHead table thead .sorting,
   .dataTables_scrollHead table thead .sorting_asc,
   .dataTables_scrollHead table thead .sorting_desc{background:#E5E9F0!important;color:#2E3440!important}'
)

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

# ── The active theme's stylesheet ────────────────────────────────────────────
# What output$active_theme renders for the theme picked in the sidebar
# (input$theme_select): the fresh AdminLTE theme, the supplement CSS, and the
# script that pins the dark sidebar. NULL for an unknown theme.
active_theme_ui <- function(theme) {
    switch(theme,
      "Nord Light" = tagList(
        fresh::use_theme(.NORD_LIGHT_FRESH),
        tags$style(NORD_LIGHT_SUPPLEMENT),
        # JS inline-style: bypasses all CSS cascade — sidebar background is definitive
        tags$script(HTML("
          (function fixSidebar() {
            var els = document.querySelectorAll('.main-sidebar,.left-side,.skin-blue .main-sidebar');
            if (els.length === 0) { setTimeout(fixSidebar, 100); return; }
            els.forEach(function(el) {
              el.style.setProperty('background', '#2E3440', 'important');
              el.style.setProperty('background-color', '#2E3440', 'important');
            });
            window.dispatchEvent(new Event('app-theme-ready'));
          })();
        ")),
        # Button text colour: a{color:#5E81AC} bleeds into .btn text — force white
        tags$style(HTML("
          .btn-primary,.btn-success,.btn-info,.btn-warning,.btn-danger,
          .btn-primary a,.btn-success a,.btn-info a,.btn-warning a{color:#fff!important}
        "))
      ),
      NULL
    )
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
