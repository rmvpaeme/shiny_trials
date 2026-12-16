# The Map tab: the filtered trials per country on a leaflet map (total trials,
# or trials per million of the population that matches the age group), and,
# zoomed in to level 5 or more, the filtered trials in the current map view.
#
# App layer (APP_LAYER_FILES). Moved verbatim from app.R; ids go through ns().
# The metric picker and the trial table are created inside renderUI, so their
# ids are built with session$ns (map-map_metric, map-map_trials_table).
# leaflet reports the view on the module's own inputs (map-eu_map_zoom,
# map-eu_map_bounds), read here as input$eu_map_zoom / input$eu_map_bounds.
# The age group is the age_group argument (was input$age_group_filter). The
# population tables (POP_BY_YEAR, EU_CHILD_POP) and COUNTRY_COORDS come from
# R/countries.R, map_legend_bins() from R/theme.R.
#
# map_ui(id)                           the tab's content, inside tabItem(tabName = "map")
# map_server(id, filt, age_group, th)
#   filt       the filtered trial table, a reactive (filters_server()$filt)
#   age_group  the sidebar's age group, a reactive (filters_server()$age_group)
#   th         the chart helpers, chart_helpers(tc) (R/theme.R)
# Defines output$map_metric_ui, eu_map, map_table_ui and map_trials_table.
map_ui <- function(id) {
  ns <- NS(id)
  tagList(
    fluidRow(
      box(title="Filtered Trials by Country", status="primary", solidHeader=TRUE, width=12,
          p(em("Circle size and colour reflect the currently filtered trial set. All sidebar filters apply before country counts are calculated. Zoom in to level 5+ to see the filtered trial list below the map."),
            style="font-size:11px;opacity:0.7;margin-bottom:6px;"),
          div(style="margin-bottom:8px;",
            uiOutput(ns("map_metric_ui"))),
          withSpinner(leafletOutput(ns("eu_map"), height="520px"), type=6))
    ),
    uiOutput(ns("map_table_ui"))
  )
}

map_server <- function(id, filt, age_group, th) {
  moduleServer(id, function(input, output, session) {
    tc <- th$tc

      eu_map_trials <- reactive({
        df <- filt()
        df %>%
          filter(!is.na(Member_state)) %>%
          separate_rows(Member_state, sep = " / ") %>%
          mutate(Member_state = str_trim(Member_state)) %>%
          filter(Member_state != "")
      })

      eu_country_counts <- reactive({
        # Each trial counts 1000 / population(country, its registration year), so
        # a multi-year rate scales every year by that year's population (flaw 14).
        per_trial <- eu_map_trials() %>%
          distinct(Member_state, `_id`, .keep_all = TRUE) %>%
          select(Member_state, `_id`, analysis_year)
        pm <- function(col) {
          p <- population_lookup(per_trial$Member_state, per_trial$analysis_year, col,
                                 POP_BY_YEAR, EU_CHILD_POP)
          ifelse(!is.na(p) & p > 0, 1000 / p, NA_real_)
        }
        per_trial %>%
          mutate(w_child = pm("child_pop"), w_adult = pm("adult_pop"), w_total = pm("total_pop")) %>%
          group_by(Member_state) %>%
          summarise(
            n_trials = n_distinct(`_id`),
            trials_per_million_children = if (all(is.na(w_child))) NA_real_ else round(sum(w_child, na.rm = TRUE), 1),
            trials_per_million_adults   = if (all(is.na(w_adult))) NA_real_ else round(sum(w_adult, na.rm = TRUE), 1),
            trials_per_million_total    = if (all(is.na(w_total))) NA_real_ else round(sum(w_total, na.rm = TRUE), 1),
            .groups = "drop") %>%
          left_join(COUNTRY_COORDS, by = c("Member_state" = "country")) %>%
          filter(!is.na(lat))
      })

      map_metric_choices <- reactive({
        age_group <- if (is.null(age_group())) "< 18 years" else age_group()
        normalised_choice <- if (age_group == "≥ 18 years") {
          c("Per million adults (18+)" = "trials_per_million_adults")
        } else if (age_group == "All") {
          c("Per million total population" = "trials_per_million_total")
        } else {
          c("Per million children (0-17)" = "trials_per_million_children")
        }
        c("Total trials" = "n_trials", normalised_choice)
      })

      output$map_metric_ui <- renderUI({
        choices <- map_metric_choices()
        selected <- if (!is.null(input$map_metric) && input$map_metric %in% unname(choices)) {
          input$map_metric
        } else {
          "n_trials"
        }
        tagList(
          radioButtons(session$ns("map_metric"), NULL, choices = choices, selected = selected, inline = TRUE),
          tags$p(style = "font-size:10px;opacity:0.65;margin-top:-4px;",
                 "Per-million rates divide each trial by its country's population in the trial's registration year (Eurostat, EU/EEA); other countries use a single recent estimate."))
      })

      output$eu_map <- renderLeaflet({
        cc     <- eu_country_counts()
        t      <- tc()
        metric <- if (is.null(input$map_metric)) "n_trials" else input$map_metric
        if (!metric %in% c("n_trials", "trials_per_million_children", "trials_per_million_adults", "trials_per_million_total"))
          metric <- "n_trials"

        metric_label <- switch(metric,
          trials_per_million_children = "per million children (0-17)",
          trials_per_million_adults   = "per million adults (18+)",
          trials_per_million_total    = "per million total population",
          "trial(s)"
        )
        legend_title <- switch(metric,
          trials_per_million_children = "Trials / M children",
          trials_per_million_adults   = "Trials / M adults",
          trials_per_million_total    = "Trials / M population",
          "Trials"
        )

        cc_ok <- cc %>% filter(!is.na(.data[[metric]]))
        cc_na <- cc %>% filter( is.na(.data[[metric]]))

        cc_ok$display_val <- cc_ok[[metric]]
        cc_ok$popup_html  <- if (metric == "n_trials") {
          paste0("<b>", cc_ok$Member_state, "</b><br/>", cc_ok$n_trials, " trial(s)")
        } else {
          paste0("<b>", cc_ok$Member_state, "</b><br/>",
                 cc_ok$display_val, " ", metric_label, "<br/>",
                 "(", cc_ok$n_trials, " trial(s))")
        }

        pal <- colorNumeric(
          c(t$green, t$yellow, t$orange, t$red),
          domain   = cc_ok$display_val,
          na.color = "grey"
        )

        leg <- map_legend_bins(cc_ok$display_val, pal)

        m <- leaflet(options = leafletOptions(minZoom = 2)) %>%
          addProviderTiles("Esri.WorldTopoMap") %>%
          setView(lng = 15, lat = 52, zoom = 4)

        if (nrow(cc_ok) > 0) {
          m <- m %>%
            addCircleMarkers(
              data        = cc_ok,
              lat = ~lat, lng = ~lng,
              radius      = ~pmin(8 + log1p(display_val) * 4, 35),
              color = "white", weight = 1,
              fillColor   = ~pal(display_val),
              fillOpacity = 0.85,
              label       = ~as.character(display_val),
              labelOptions = labelOptions(
                noHide = TRUE, textOnly = TRUE, direction = "center",
                style  = list("font-weight" = "bold", "color" = "white", "font-size" = "11px")),
              popup = ~popup_html
            ) %>%
            addLegend(
              position = "bottomright",
              colors = leg$colors, labels = leg$labels,
              title = legend_title, opacity = 0.85
            )
        }

        if (metric != "n_trials" && nrow(cc_na) > 0) {
          cc_na$display_val <- cc_na$n_trials
          cc_na$popup_html  <- paste0("<b>", cc_na$Member_state, "</b><br/>",
                                      cc_na$n_trials, " trial(s)<br/>",
                                      "<i>Population data unavailable</i>")
          m <- m %>%
            addCircleMarkers(
              data        = cc_na,
              lat = ~lat, lng = ~lng,
              radius      = ~pmin(8 + log1p(display_val) * 4, 35),
              color = "white", weight = 1,
              fillColor   = "grey", fillOpacity = 0.65,
              label       = ~as.character(display_val),
              labelOptions = labelOptions(
                noHide = TRUE, textOnly = TRUE, direction = "center",
                style  = list("font-weight" = "bold", "color" = "white", "font-size" = "11px")),
              popup = ~popup_html
            )
        }

        m
      })

      output$map_table_ui <- renderUI({
        zoom <- input$eu_map_zoom
        if (!is.null(zoom) && zoom >= 5) {
          fluidRow(
            box(title = "Filtered Trials in Current Map View", status = "info",
                solidHeader = TRUE, width = 12,
                withSpinner(DT::dataTableOutput(session$ns("map_trials_table")), type = 6))
          )
        }
      })

      output$map_trials_table <- DT::renderDataTable({
        req(input$eu_map_bounds, input$eu_map_zoom)
        req(input$eu_map_zoom >= 5)
        bounds <- input$eu_map_bounds
        visible_ids <- eu_map_trials() %>%
          left_join(COUNTRY_COORDS, by = c("Member_state" = "country")) %>%
          filter(!is.na(lat),
                 lat >= bounds$south & lat <= bounds$north,
                 lng >= bounds$west & lng <= bounds$east) %>%
          pull(`_id`) %>% unique()
        validate(need(length(visible_ids) > 0, "No filtered trials in the current map view."))
        metric <- if (is.null(input$map_metric)) "n_trials" else input$map_metric
        if (!metric %in% c("n_trials", "trials_per_million_children", "trials_per_million_adults", "trials_per_million_total"))
          metric <- "n_trials"
        metric_col <- switch(metric,
          trials_per_million_children = "Per M children",
          trials_per_million_adults   = "Per M adults",
          trials_per_million_total    = "Per M population",
          "Map metric"
        )
        cc_lookup <- eu_country_counts() %>%
          mutate(map_metric_value = .data[[metric]]) %>%
          select(Member_state, n_trials, map_metric_value)
        filt() %>%
          filter(`_id` %in% visible_ids) %>%
          arrange(desc(first_registration_date)) %>%
          mutate(
            `CT Number` = case_when(
              register == "EUCTR" ~ paste0(
                '<a href="https://www.clinicaltrialsregister.eu/ctr-search/trial/',
                CT_number, "/", str_extract(`_id`, "[A-Z]{2,3}$"),
                '" target="_blank">', CT_number, "</a>"),
              register == "CTIS"  ~ { ct1 <- str_trim(str_split_fixed(CT_number, " / ", 2)[, 1]);
                                      paste0('<a href="https://euclinicaltrials.eu/ctis-public/view/',
                                             ct1, '" target="_blank">', ct1, '</a>') },
              TRUE ~ CT_number),
            primary_country = str_trim(str_split_fixed(Member_state, " / ", 2)[, 1])
          ) %>%
          left_join(cc_lookup, by = c("primary_country" = "Member_state")) %>%
          select(`CT Number`, register, Full_title, Member_state,
                 n_trials, map_metric_value,
                 MEDDRA_term, status_raw, first_registration_date) %>%
          rename(Register = register, Title = Full_title, Country = Member_state,
                 `N (country)` = n_trials, `:=`(!!metric_col, map_metric_value),
                 Condition = MEDDRA_term, Status = status_raw, `First Registered` = first_registration_date) %>%
          datatable(rownames = FALSE, class = "compact stripe hover", escape = FALSE,
                    options = list(pageLength = 15, scrollX = TRUE, dom = "lBfrtip",
                                   order = list(list(8, "desc")),
                                   columnDefs = list(list(width = "350px", targets = 2))))
      })
  })
}
