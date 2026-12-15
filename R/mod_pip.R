# The PIP Analysis tab: PIP status overall and by year, the compounds with
# two or more EMA PIP decisions under the current filters, and the decisions
# linked to one selected compound.
#
# App layer (APP_LAYER_FILES). Moved verbatim from app.R; ids go through ns(),
# and the compound picker that renderUI creates through session$ns. The trial
# table is data() (was rv$data): the PIP indexes are attributes of the whole
# table, built here when an older cache lacks them.
#
# pip_ui(id)                     the tab's content, inside tabItem(tabName = "analytics_pip")
# pip_server(id, data, filt, th)
#   data  the whole trial table, a reactive (NULL when no data loaded)
#   filt  the filtered trial table, a reactive (filters_server()$filt)
#   th    the chart helpers, chart_helpers(tc) (R/theme.R)
# Defines output$plot_pip, plot_pip_year, table_pip_compound_complexity,
# pip_compound_decision_picker (input pip_compound_decision_token) and
# table_pip_compound_decisions.
pip_ui <- function(id) {
  ns <- NS(id)
  tagList(
    fluidRow(
      box(title="PIP Status",status="info",solidHeader=TRUE,width=6,height=420,
          withSpinner(plotlyOutput(ns("plot_pip"),height="360px"),type=6)),
      box(title="PIP Status by Year",status="warning",solidHeader=TRUE,width=6,height=420,
          withSpinner(plotlyOutput(ns("plot_pip_year"),height="360px"),type=6))),
    fluidRow(
      box(title="Compounds with Multiple EMA Decisions",status="info",solidHeader=TRUE,width=12,
          p(em("Substances with two or more EMA PIP decisions from the local EMA lookup. A trial cannot reliably be coupled to a single decision for these substances. Counts update with current sidebar filters."),
            style="font-size:11px;opacity:0.7;margin-bottom:8px;"),
          withSpinner(DT::dataTableOutput(ns("table_pip_compound_complexity")),type=6))),
    fluidRow(
      box(title="Linked EMA Decisions for Selected Compound",status="primary",solidHeader=TRUE,width=12,
          uiOutput(ns("pip_compound_decision_picker")),
          p(em("Use this to inspect why a compound-level waiver label can be unsafe. A compound such as dexamethasone can have several EMA PIP decisions covering different indications, combinations, decision types, and years."),
            style="font-size:11px;opacity:0.7;margin-bottom:8px;"),
          withSpinner(DT::dataTableOutput(ns("table_pip_compound_decisions")),type=6)))
  )
}

pip_server <- function(id, data, filt, th) {
  moduleServer(id, function(input, output, session) {
    tc                <- th$tc
    provisional_shape <- th$provisional_shape
    provisional_note  <- th$provisional_note
    plt_layout        <- th$plt_layout
    register_cols     <- th$register_cols

    pip_decision_substance_index <- reactive({
      req(data())
      idx <- attr(data(), "pip_decision_substance_index")
      if (is.null(idx)) build_pip_decision_substance_index() else idx
    })

    pip_trial_substance_index <- reactive({
      req(data())
      idx <- attr(data(), "pip_trial_substance_index")
      if (is.null(idx)) build_trial_pip_substance_index(data()) else idx
    })

    pip_complex_compounds <- reactive({
      decision_counts <- pip_decision_substance_index() %>%
        count(substance_token, name = "EMA decisions for substance") %>%
        filter(`EMA decisions for substance` >= 2)

      if (nrow(decision_counts) == 0) {
        return(tibble(
          active_substance = character(),
          substance_token = character(),
          Trials = integer(),
          Registers = character(),
          `EMA decisions for substance` = integer(),
          `First trial year` = integer(),
          `Latest trial year` = integer()
        ))
      }

      filtered_meta <- filt() %>% select(`_id`, register, year = analysis_year)
      trial_tokens <- pip_trial_substance_index() %>%
        semi_join(filtered_meta, by = "_id") %>%
        select(`_id`, active_substance, substance_token) %>%
        left_join(filtered_meta, by = "_id")

      trial_tokens %>%
        inner_join(decision_counts %>% select(substance_token), by = "substance_token") %>%
        group_by(active_substance, substance_token) %>%
        summarise(
          Trials = n_distinct(`_id`),
          Registers = paste(sort(unique(register)), collapse = " / "),
          `First trial year`  = suppressWarnings(min(year, na.rm = TRUE)),
          `Latest trial year` = suppressWarnings(max(year, na.rm = TRUE)),
          .groups = "drop"
        ) %>%
        left_join(decision_counts, by = "substance_token") %>%
        mutate(
          `First trial year`  = if_else(is.infinite(`First trial year`),  NA_integer_, `First trial year`),
          `Latest trial year` = if_else(is.infinite(`Latest trial year`), NA_integer_, `Latest trial year`)
        ) %>%
        arrange(desc(Trials), desc(`EMA decisions for substance`), active_substance)
    })



    output$plot_pip <- renderPlotly({
      df <- filt() %>% count(has_PIP, register) %>% filter(!is.na(has_PIP)) %>%
        mutate(pip_desc = case_when(
          has_PIP == "Yes"     ~ "Trial is part of a Paediatric Investigation Plan (PIP)",
          has_PIP == "No"      ~ "Trial is not part of a PIP",
          has_PIP == "Unknown" ~ "PIP status not recorded in register",
          TRUE ~ has_PIP
        ))
      if (nrow(df) == 0) return(plotly_empty() %>% layout(
        title = list(text = "No data for current filters", font = list(size = 14, color = "#888")),
        annotations = list(text = "Adjust the sidebar filters to see data here.",
                           showarrow = FALSE, font = list(size = 12, color = "#aaa"))))
      plot_ly(df, x = ~has_PIP, y = ~n, color = ~register, colors = register_cols(),
              type = "bar",
              customdata = ~pip_desc,
              hovertemplate = "<b>%{x}</b><br>%{customdata}<br>Trials: %{y}<extra>%{fullData.name}</extra>") %>%
        plt_layout(barmode = "group", legend = list(orientation = "h", y = -0.2),
                   xaxis = list(title = "PIP status"),
                   yaxis = list(title = "Trials"))
    })





    output$table_pip_compound_complexity <- DT::renderDataTable({
      df <- pip_complex_compounds() %>%
        select(-substance_token) %>%
        slice_head(n = 25) %>%
        rename(`Active substance / product label` = active_substance)
      datatable(df, rownames = FALSE, class = "compact stripe hover",
                options = list(pageLength = 10, dom = "tip", scrollX = TRUE))
    })

    output$pip_compound_decision_picker <- renderUI({
      choices <- pip_complex_compounds() %>%
        filter(`EMA decisions for substance` > 0) %>%
        arrange(desc(Trials), desc(`EMA decisions for substance`), active_substance) %>%
        transmute(label = paste0(active_substance, " (", `EMA decisions for substance`, " EMA decisions)"),
                  value = substance_token)
      if (nrow(choices) == 0) return(tags$p("No ambiguous compound matches for current filters."))
      selectizeInput(session$ns("pip_compound_decision_token"), "Compound:",
                     choices = setNames(choices$value, choices$label),
                     selected = choices$value[[1]],
                     multiple = FALSE,
                     options = list(placeholder = "Select a compound"))
    })

    output$table_pip_compound_decisions <- DT::renderDataTable({
      req(input$pip_compound_decision_token)
      df <- pip_decision_substance_index() %>%
        filter(substance_token == input$pip_compound_decision_token) %>%
        transmute(
          `EMA page` = if_else(!is.na(ema_url) & nchar(ema_url) > 0,
                               paste0('<a href="', ema_url, '" target="_blank">EMA page</a>'),
                               NA_character_),
          `Procedure number` = pip_procedure_number,
          `Decision number` = pip_decision_number,
          `Decision type` = decision_type_code,
          `Decision date` = decision_date,
          `Active substance` = active_substance,
          Condition = condition
        ) %>%
        distinct() %>%
        arrange(desc(`Decision date`), `Decision number`)
      datatable(df, rownames = FALSE, escape = FALSE, class = "compact stripe hover",
                options = list(pageLength = 10, dom = "tip", scrollX = TRUE))
    })

    output$plot_pip_year <- renderPlotly({
      df <- filt() %>%
        mutate(year = analysis_year) %>%
        filter(!is.na(year), !is.na(has_PIP)) %>%
        count(year, has_PIP) %>%
        group_by(year) %>%
        mutate(pct = round(100 * n / sum(n), 1)) %>%
        ungroup() %>%
        mutate(
          pip_desc = case_when(
            has_PIP == "Yes"     ~ "Part of a PIP",
            has_PIP == "No"      ~ "Not part of a PIP",
            has_PIP == "Unknown" ~ "PIP status not recorded",
            TRUE ~ has_PIP
          ),
          hover_txt = paste0(pip_desc, " — ", pct, "% of that year's trials")
        )
      validate(need(nrow(df) > 0, "No data."))
      pal <- c("Yes" = tc()$frost1, "No" = tc()$orange, "Unknown" = tc()$bg3)
      plot_ly(df, x = ~year, y = ~n, color = ~has_PIP, colors = pal, type = "bar",
              customdata = ~hover_txt,
              hovertemplate = "<b>%{x} — %{fullData.name}</b><br>%{customdata}<br>Trials: %{y}<extra></extra>") %>%
        plt_layout(barmode = "stack",
                   xaxis = list(title = "Year of first registration"),
                   yaxis = list(title = "Number of Trials"),
                   legend = list(orientation = "h", y = -0.2),
                   shapes = list(provisional_shape()), annotations = list(provisional_note()))
    })
  })
}
