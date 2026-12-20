# Small UI pieces that several tabs build the same way.
#
# App layer (APP_LAYER_FILES), loaded before the modules. Needs shiny attached
# by app.R when these functions run. Sourced into globalenv like every R/ file,
# so nothing here may read a name that only app.R assigns (R/load_all.R).
#
# Every tab builds its boxes, outputs, empty states and downloads with these,
# so the tabs look and behave the same.

# The centred icon, title and text a tab shows instead of its content when the
# selection does not fit (no sponsor selected, too many countries, ...).
# size = "compact" is the smaller version the sponsor portfolio uses inside a
# tab that has other content; warn = TRUE colours the icon as a warning.
help_box <- function(icon_name, title, lines, size = c("normal", "compact"), warn = FALSE) {
  size <- match.arg(size)
  t <- THEMES[["Nord Light"]]
  fluidRow(column(12, div(
    class = paste("help-box", if (size == "compact") "help-box-compact"),
    tags$i(class = paste0("fa fa-", icon_name, " help-box-icon"),
           style = paste0("color:", if (warn) t$orange else t$frost3, ";")),
    h3(title),
    tagList(lines))))
}

# A dashboard box: every box has the same solid header (the status colour is
# not used to mean anything), and an optional one-line intro above the content.
dash_box <- function(title, ..., width = 12, intro = NULL) {
  box(title = title, status = "primary", solidHeader = TRUE, width = width,
      if (!is.null(intro)) p(class = "box-intro", intro),
      ...)
}

# Outputs with the dashboard's spinner (type 6, the theme's spinner colour).
# The first argument is the output id, named outputId like the constructors they
# wrap, so tests/module_namespacing.R checks that it goes through ns().
plot_out <- function(outputId, height = 420) {
  withSpinner(plotlyOutput(outputId, height = if (is.numeric(height)) paste0(height, "px") else height),
              type = 6, color = THEMES[["Nord Light"]]$spinner)
}
table_out <- function(outputId, ...) {
  withSpinner(DT::dataTableOutput(outputId, ...), type = 6, color = THEMES[["Nord Light"]]$spinner)
}
map_out <- function(outputId, height = 520) {
  withSpinner(leafletOutput(outputId, height = if (is.numeric(height)) paste0(height, "px") else height),
              type = 6, color = THEMES[["Nord Light"]]$spinner)
}

# A download button inside a tab.
download_btn <- function(outputId, label) {
  downloadButton(outputId, label, class = "btn-sm btn-default dash-download")
}

# The heading that separates groups of boxes within a tab.
section_header <- function(icon_name, text) {
  tags$div(class = "analytics-section-header", icon(icon_name), " ", text)
}

# Height (px) of a horizontal bar chart with n bars, so labels never crowd.
bar_height <- function(n) {
  n <- as.integer(n %||% 20L)
  max(300L, n * 22L + 60L)
}

# One coloured KPI card (Overview, Result Reporting). `id` is the card's
# literal DOM id: the header's click handlers (CLICK_HANDLERS_JS in
# R/ui_assets.R) match the Overview cards by it, so it is not namespaced.
# `val` is shown as given; the caller formats it.
kpi_card <- function(id, val, label, ico, col) {
  tags$div(id = id, class = "kpi-card", style = sprintf("background:%s;", col),
    tags$div(class = "kpi-icon", icon(ico)),
    tags$div(class = "kpi-val",  val),
    tags$div(class = "kpi-lbl",  label)
  )
}

# The trial number as a link to its register page, for tables shown with
# escape = FALSE: EUCTR links to the trial in the protocol's country
# (the last 2-3 capitals of `_id`), CTIS to the first number of
# "CT number / transition number". Any other register keeps the plain number.
# Called inside mutate() with the table's columns:
#   mutate(`CT Number` = ct_link_html(register, CT_number, `_id`))
# Downloads use the raw CT_number, never this.
ct_link_html <- function(register, ct_number, id) {
  case_when(
    register == "EUCTR" ~ paste0(
      '<a href="https://www.clinicaltrialsregister.eu/ctr-search/trial/',
      ct_number, "/", str_extract(id, "[A-Z]{2,3}$"),
      '" target="_blank">', ct_number, '</a>'),
    register == "CTIS" ~ { ct1 <- str_trim(str_split_fixed(ct_number, " / ", 2)[, 1]);
      paste0('<a href="https://euclinicaltrials.eu/ctis-public/view/', ct1,
             '" target="_blank">', ct1, '</a>') },
    TRUE ~ ct_number)
}

# The empty chart a plot shows when the filters leave no rows: a muted title
# and a lighter hint below it, in the theme's text colours.
empty_plotly <- function(title = "No data for the current filters.",
                         note = "Adjust the sidebar filters to see data here.") {
  t <- THEMES[["Nord Light"]]
  plotly_empty() %>% layout(
    paper_bgcolor = t$chart_bg, plot_bgcolor = t$chart_bg,
    title = list(text = title, font = list(size = 14, color = alpha_col(t$fg2, 0.75))),
    annotations = list(text = note, showarrow = FALSE, font = list(size = 12, color = alpha_col(t$fg2, 0.55)))) %>%
    config(displayModeBar = FALSE)
}

# A theme colour with transparency, as CSS/plotly "rgba(r,g,b,a)".
alpha_col <- function(hex, alpha) {
  v <- grDevices::col2rgb(hex)[, 1]
  sprintf("rgba(%d,%d,%d,%s)", v[1], v[2], v[3], format(alpha))
}

# DT::datatable() with the dashboard's table look: no row names, compact
# striped rows. Everything else (options, escape, selection, filter) is passed
# through as given, so each table still states its own.
dt_compact <- function(data, ...) {
  datatable(data, rownames = FALSE, class = "compact stripe hover", ...)
}

# Put a TinyTeX pdflatex on PATH when none is there (TinyTeX on macOS is not
# on the system PATH; on shinyapps.io / Docker the system texlive puts
# pdflatex in /usr/bin and this does nothing). Returns the PATH to restore, or
# NULL when PATH was not changed. The caller restores it when its own work is
# done, which a helper's on.exit() cannot do:
#   orig_path <- find_pdflatex()
#   if (!is.null(orig_path)) on.exit(Sys.setenv(PATH = orig_path), add = TRUE)
find_pdflatex <- function() {
  if (nzchar(Sys.which("xelatex")) && nzchar(Sys.which("pdflatex"))) return(NULL)
  tl_candidates <- c(
    path.expand("~/Library/TinyTeX/bin"),
    path.expand("~/.TinyTeX/bin"),
    "/opt/TinyTeX/bin",
    "/Library/TeX/texbin"
  )
  for (d in tl_candidates) {
    if (file.exists(file.path(d, "xelatex")) || file.exists(file.path(d, "pdflatex"))) {
      orig_path <- Sys.getenv("PATH")
      Sys.setenv(PATH = paste(c(d, orig_path), collapse = ":"))
      return(orig_path)
    }
    subs <- list.files(d, full.names = TRUE)
    if (length(subs) > 0 && (file.exists(file.path(subs[[1]], "xelatex")) ||
                             file.exists(file.path(subs[[1]], "pdflatex")))) {
      orig_path <- Sys.getenv("PATH")
      Sys.setenv(PATH = paste(c(subs[[1]], orig_path), collapse = ":"))
      return(orig_path)
    }
  }
  NULL
}
