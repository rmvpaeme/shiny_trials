# Small UI pieces that several tabs build the same way.
#
# App layer (APP_LAYER_FILES), loaded before the modules. Needs shiny attached
# by app.R when these functions run. Sourced into globalenv like every R/ file,
# so nothing here may read a name that only app.R assigns (R/load_all.R).
#
# Each helper replaced copies that produced the same HTML; a copy that differed
# stays where it was, or the difference is an argument. The output-equivalence
# test (tests/app_outputs_equivalence.R) holds them to that.

# The centred icon, title and text a tab shows instead of its content when the
# selection does not fit (no sponsor selected, too many countries, ...).
# The compare tabs use the defaults; the sponsor portfolio is a little smaller
# (padding = 42, icon_size = 42, icon_gap = 14).
help_box <- function(icon_name, icon_color = "#3c8dbc", title, lines,
                     padding = 60, icon_size = 48, icon_gap = 16) {
  fluidRow(column(12, div(
    style = paste0("padding:", padding, "px 20px;text-align:center;"),
    tags$i(class = paste0("fa fa-", icon_name),
           style = paste0("font-size:", icon_size, "px;color:", icon_color,
                          ";margin-bottom:", icon_gap, "px;")),
    h3(title),
    tagList(lines))))
}

# One coloured KPI card (Overview, Result Reporting). `id` is the card's
# literal DOM id: the header's click handlers (CLICK_HANDLERS_JS in
# R/ui_assets.R) match the Overview cards by it, so it is not namespaced.
# `val` is shown as given; the caller formats it.
kpi_card <- function(id, val, label, ico, col) {
  tags$div(id = id, class = "kpi-card",
    style = sprintf("background:%s;border-top:none;", col),
    tags$div(class = "kpi-icon", style = "color:rgba(255,255,255,0.8);", icon(ico)),
    tags$div(class = "kpi-val",  style = "color:#fff;", val),
    tags$div(class = "kpi-lbl",  style = "color:rgba(255,255,255,0.9);", label)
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

# The empty chart a plot shows when the filters leave no rows: a grey title
# and a lighter hint below it. Most plots use the default texts; the two
# Result Reporting plots have a different (title-less) empty chart of their own.
empty_plotly <- function(title = "No data for current filters",
                         note = "Adjust the sidebar filters to see data here.") {
  plotly_empty() %>% layout(
    title = list(text = title, font = list(size = 14, color = "#888")),
    annotations = list(text = note, showarrow = FALSE, font = list(size = 12, color = "#aaa")))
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
  if (nzchar(Sys.which("pdflatex"))) return(NULL)
  tl_candidates <- c(
    path.expand("~/Library/TinyTeX/bin"),
    path.expand("~/.TinyTeX/bin"),
    "/opt/TinyTeX/bin"
  )
  for (d in tl_candidates) {
    subs <- list.files(d, full.names = TRUE)
    if (length(subs) > 0 && file.exists(file.path(subs[[1]], "pdflatex"))) {
      orig_path <- Sys.getenv("PATH")
      Sys.setenv(PATH = paste(c(subs[[1]], orig_path), collapse = ":"))
      return(orig_path)
    }
  }
  NULL
}
