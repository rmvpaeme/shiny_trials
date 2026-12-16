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
