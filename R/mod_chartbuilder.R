# The Chart Builder tab: a chart of the filtered trials by any X axis, with
# an optional grouping, a chart type, a cap on the categories shown and (for
# countries) a per-million normalisation; a summary table and statistics.
#
# App layer (APP_LAYER_FILES). Moved verbatim from app.R; ids go through ns().
# The conditionalPanel around the "Max categories shown" slider gets ns = ns,
# so its input.explore_group / input.explore_x condition reads the module's
# inputs; the per-million checkbox, created inside renderUI, uses session$ns.
# The trial table is data() (was rv$data), the age group the age_group
# argument (was input$age_group_filter). The population tables come from
# R/countries.R, population_lookup() and effective_population() from R/derive.R.
#
# The observer that updates the explore_x / explore_group menus from the data
# used to be the second half of the sidebar's choices observer in
# filters_server() (R/sidebar.R); it is moved here unchanged. It depends on
# data() only, so it runs once, at startup, as it did there. The browser now
# receives those two updates after the sidebar's other startup updates instead
# of right after its six choice updates; each input still gets the same
# messages in the same order (tests/app_update_messages.R).
#
# chartbuilder_ui(id, trials)    the tab's content, inside tabItem(tabName = "chartbuilder")
#   trials  the trial table at startup (app.R's trials_data), for the menus'
#           initial choices
# chartbuilder_server(id, data, filt, age_group, th)
#   data       the trial table, a reactive (NULL when no data is loaded)
#   filt       the filtered trial table, a reactive (filters_server()$filt)
#   age_group  the sidebar's age group, a reactive (filters_server()$age_group)
#   th         the chart helpers, chart_helpers(tc) (R/theme.R)
# Defines output$explore_note, explore_per_million_ui, plot_explore,
# table_explore and stats_explore. Returns list(explore_data, chart_type): the
# chart's aggregated data and the chart type, both reactives, which the PDF
# report reads (reports_server() in R/reports.R) only when it is downloaded.
chartbuilder_ui <- function(id, trials) {
  ns <- NS(id)
  trials_data <- trials
  tagList(
    fluidRow(
      box(title="Chart Builder", status="primary", solidHeader=TRUE, width=12,
          p(em("Build a custom chart. Select an X axis, chart type, and optional grouping variable."),
            style="font-size:12px;opacity:0.75;margin-bottom:10px;"),
          fluidRow(
            column(3,
                   selectInput(ns("explore_x"),"X axis:",
                               choices=chart_dimension_choices(trials_data),
                               selected="analysis_year")),
            column(3,
                   selectInput(ns("explore_group"),"Group by (optional):",
                               choices=chart_dimension_choices(trials_data, include_none=TRUE),
                               selected="None")),
            column(3,
                   selectInput(ns("explore_chart_type"),"Chart type:",
                               choices=c(
                                 "Bar (stacked)"="bar_stacked",
                                 "Bar (grouped)"="bar_grouped",
                                 "Bar (100% stacked)"="bar_pct",
                                 "Line"="line"),
                               selected="bar_stacked")),
            column(3,
                   conditionalPanel(
                     condition="input.explore_group !== 'None' || input.explore_x === 'substance_label'", ns = ns,
                     sliderInput(ns("explore_top_n"),"Max categories shown:",
                                 min=3, max=20, value=8, step=1)))
          ),
          uiOutput(ns("explore_note")),
          uiOutput(ns("explore_per_million_ui")),
          withSpinner(plotlyOutput(ns("plot_explore"), height="450px"), type=6))
    ),
    fluidRow(
      box(title="Summary Table", status="info", solidHeader=TRUE, width=8,
          withSpinner(DT::dataTableOutput(ns("table_explore")), type=6)),
      box(title="Statistics", status="warning", solidHeader=TRUE, width=4,
          withSpinner(DT::dataTableOutput(ns("stats_explore")), type=6))
    )
  )
}

chartbuilder_server <- function(id, data, filt, age_group, th) {
  moduleServer(id, function(input, output, session) {
    tc         <- th$tc
    plt_layout <- th$plt_layout

    # The axis menus' choices from the data (moved from filters_server()).
    observe({
      req(data())
      x_choices <- chart_dimension_choices(data())
      grp_choices <- chart_dimension_choices(data(), include_none = TRUE)
      cur_x <- isolate(input$explore_x); cur_grp <- isolate(input$explore_group)
      updateSelectInput(session, "explore_x",
                        choices = x_choices,
                        selected = if (isTruthy(cur_x) && cur_x %in% unname(x_choices))
                          cur_x else "analysis_year")
      updateSelectInput(session, "explore_group",
                        choices = grp_choices,
                        selected = if (isTruthy(cur_grp) && cur_grp %in% unname(grp_choices))
                          cur_grp else "None")
    })

      EXPLORE_MULTI_COLS <- c("MEDDRA_organ_class", "MEDDRA_term", "Member_state", "substance_label")
      EXPLORE_TOP_N_X_COLS <- c("substance_label")
      EXPLORE_LABELS <- c("None" = "None", CHART_DIMENSION_LABELS, OPTIONAL_CHART_DIMENSIONS)

      prepare_explore_base <- function(df) {
        if (!"analysis_register" %in% names(df)) df$analysis_register <- df$register
        if (!"has_results" %in% names(df)) df$has_results <- NA
        if (!"n_countries" %in% names(df)) df$n_countries <- NA_real_
        if (!"participants_planned" %in% names(df)) df$participants_planned <- NA_real_
        if (!"trial_duration_days" %in% names(df)) df$trial_duration_days <- NA_real_
        if (!"decision_date_spread_days" %in% names(df)) df$decision_date_spread_days <- NA_real_
        if (!"sponsor_type" %in% names(df)) df$sponsor_type <- NA_character_

        df %>%
          mutate(
            analysis_register = coalesce(analysis_register, register),
            # Readable labels for the ten pipeline types ("Cooperative group");
            # missing becomes "Unknown".
            sponsor_type = sponsor_type_label(sponsor_type),
            has_results_label = case_when(
              has_results == TRUE ~ "Results reported",
              has_results == FALSE ~ "No results reported",
              TRUE ~ "Unknown"
            ),
            n_countries_bin = case_when(
              is.na(n_countries) ~ NA_character_,
              n_countries <= 1 ~ "1",
              n_countries == 2 ~ "2",
              n_countries >= 3 & n_countries <= 5 ~ "3-5",
              n_countries >= 6 & n_countries <= 9 ~ "6-9",
              n_countries >= 10 ~ "10+",
              TRUE ~ NA_character_
            ),
            n_countries_bin = factor(n_countries_bin, levels = c("1", "2", "3-5", "6-9", "10+")),
            participants_n_bin = case_when(
              is.na(participants_planned) | !is.finite(participants_planned) | participants_planned <= 0 ~ NA_character_,
              participants_planned < 10 ~ "1-9",
              participants_planned < 100 ~ "10-99",
              participants_planned < 1000 ~ "100-999",
              participants_planned < 10000 ~ "1,000-9,999",
              TRUE ~ "10,000+"
            ),
            participants_n_bin = factor(participants_n_bin,
              levels = c("1-9", "10-99", "100-999", "1,000-9,999", "10,000+")),
            trial_duration_days_bin = case_when(
              is.na(trial_duration_days) | !is.finite(trial_duration_days) ~ NA_character_,
              trial_duration_days < 183 ~ "<6 months",
              trial_duration_days < 365 ~ "6-12 months",
              trial_duration_days < 730 ~ "1-2 years",
              trial_duration_days < 1095 ~ "2-3 years",
              TRUE ~ "3+ years"
            ),
            trial_duration_days_bin = factor(trial_duration_days_bin,
              levels = c("<6 months", "6-12 months", "1-2 years", "2-3 years", "3+ years")),
            decision_date_spread_days_bin = case_when(
              is.na(decision_date_spread_days) | !is.finite(decision_date_spread_days) ~ NA_character_,
              decision_date_spread_days == 0 ~ "0 days",
              decision_date_spread_days <= 7 ~ "1-7 days",
              decision_date_spread_days <= 30 ~ "8-30 days",
              decision_date_spread_days <= 90 ~ "31-90 days",
              TRUE ~ ">90 days"
            ),
            decision_date_spread_days_bin = factor(decision_date_spread_days_bin,
              levels = c("0 days", "1-7 days", "8-30 days", "31-90 days", ">90 days"))
          )
      }

      # Aggregated x_var × group counts (for bar / line charts)
      explore_data <- reactive({
        req(data())
        x_var <- input$explore_x
        grp   <- input$explore_group
        req(x_var)

        # Handle multi-value columns for both x and group axes
        df <- prepare_explore_base(filt())
        req(x_var %in% names(df))
        if (grp != "None") req(grp %in% names(df))

        if (x_var %in% EXPLORE_MULTI_COLS) {
          df <- df %>%
            filter(!is.na(.data[[x_var]]), nzchar(as.character(.data[[x_var]]))) %>%
            separate_rows(all_of(x_var), sep = " / ") %>%
            mutate(across(all_of(x_var), str_trim)) %>%
            filter(nzchar(.data[[x_var]]))
        } else {
          df <- df %>% filter(!is.na(.data[[x_var]]), nzchar(as.character(.data[[x_var]])))
        }

        if (x_var %in% EXPLORE_TOP_N_X_COLS) {
          top_x_n <- max(3L, min(20L, as.integer(input$explore_top_n %||% 8L)))
          top_x <- df %>%
            count(.data[[x_var]], name = "n_total") %>%
            arrange(desc(n_total)) %>%
            head(top_x_n) %>%
            pull(.data[[x_var]])
          df <- df %>% filter(.data[[x_var]] %in% top_x)
        }

        if (grp == "None") {
          d <- df %>% count(x_val = .data[[x_var]], name = "n")
          return(list(data = d, x_var = x_var, grp = "None"))
        }

        if (grp %in% EXPLORE_MULTI_COLS) {
          df <- df %>%
            filter(!is.na(.data[[grp]]), nzchar(as.character(.data[[grp]]))) %>%
            separate_rows(all_of(grp), sep = " / ") %>%
            mutate(across(all_of(grp), str_trim)) %>%
            filter(nzchar(.data[[grp]]))
        } else {
          df <- df %>% filter(!is.na(.data[[grp]]), nzchar(as.character(.data[[grp]])))
        }

        top_groups <- df %>%
          count(.data[[grp]], name = "n_total") %>%
          arrange(desc(n_total)) %>%
          head(max(3L, min(20L, as.integer(input$explore_top_n %||% 8L)))) %>%
          pull(.data[[grp]])

        d <- df %>%
          filter(.data[[grp]] %in% top_groups) %>%
          count(x_val = .data[[x_var]], grp_val = .data[[grp]], name = "n")

        list(data = d, x_var = x_var, grp = grp)
      })

      output$explore_note <- renderUI({
        x_var <- input$explore_x
        grp   <- input$explore_group
        notes <- character(0)
        if (isTruthy(x_var) && x_var %in% EXPLORE_MULTI_COLS)
          notes <- c(notes, paste0(unname(EXPLORE_LABELS[x_var]), " (X axis): trials can match multiple categories; counts may exceed total trials."))
        if (isTruthy(grp) && grp %in% EXPLORE_MULTI_COLS && grp != x_var)
          notes <- c(notes, paste0(unname(EXPLORE_LABELS[grp]), " (group): trials can match multiple categories; counts may exceed total trials."))
        if (isTruthy(x_var) && x_var %in% EXPLORE_TOP_N_X_COLS)
          notes <- c(notes, paste0(unname(EXPLORE_LABELS[x_var]), " (X axis): only the top selected categories are shown."))
        if (length(notes) == 0) return(NULL)
        div(style="font-size:11px;opacity:0.7;margin-bottom:8px;",
            lapply(notes, function(n) p(style="margin:2px 0;", icon("info-circle"), " ", n)))
      })

      output$explore_per_million_ui <- renderUI({
        x_var <- input$explore_x
        grp   <- input$explore_group
        if (!isTruthy(x_var)) return(NULL)
        if (x_var == "Member_state" || (isTruthy(grp) && grp == "Member_state")) {
          pop <- explore_population_metric()
          div(style="margin-bottom:8px;",
            # Re-rendered whenever the axes or age group change: keep the
            # current tick instead of resetting it.
            checkboxInput(session$ns("explore_per_million"),
              pop$checkbox_label,
              value = isTRUE(isolate(input$explore_per_million))))
        }
      })

      explore_population_metric <- reactive({
        age_group <- if (is.null(age_group())) "< 18 years" else age_group()
        if (age_group == "≥ 18 years") {
          list(
            pop_col = "adult_pop",
            checkbox_label = "Normalise by adult population (per million adults 18+)",
            y_label = "Trials per million adults (18+)",
            table_label = "Trials / M adults"
          )
        } else if (age_group == "All") {
          list(
            pop_col = "total_pop",
            checkbox_label = "Normalise by total population (per million people)",
            y_label = "Trials per million total population",
            table_label = "Trials / M population"
          )
        } else {
          list(
            pop_col = "child_pop",
            checkbox_label = "Normalise by child population (per million children 0-17)",
            y_label = "Trials per million children (0-17)",
            table_label = "Trials / M children"
          )
        }
      })

      # Per-million for an aggregated count (flaw 14). When the other axis is the
      # year, each cell uses that year's population. Otherwise each country uses
      # the population that reproduces "sum over its filtered trials of 1000 /
      # population(country, trial year)" — see effective_population().
      normalise_explore_country <- function(d, key_col, pop_col, year_col = NULL) {
        if (!is.null(year_col) && year_col %in% names(d)) {
          pop <- population_lookup(d[[key_col]], d[[year_col]], pop_col, POP_BY_YEAR, EU_CHILD_POP)
        } else {
          base <- filt() %>%
            filter(!is.na(Member_state)) %>%
            separate_rows(Member_state, sep = " / ") %>%
            mutate(Member_state = str_trim(Member_state)) %>%
            distinct(Member_state, `_id`, .keep_all = TRUE)
          eff <- effective_population(base$Member_state, base$analysis_year, pop_col,
                                      POP_BY_YEAR, EU_CHILD_POP)
          pop <- eff$pop[match(d[[key_col]], eff$country)]
        }
        d %>% mutate(n = ifelse(!is.na(pop) & pop > 0, round(n / (pop / 1000), 1), NA_real_))
      }

      output$plot_explore <- renderPlotly({
        t          <- tc()
        chart_type <- input$explore_chart_type
        ed         <- explore_data()
        d          <- ed$data
        x_var      <- ed$x_var
        grp        <- ed$grp
        validate(need(nrow(d) > 0, "No data available for this selection."))

        x_lbl  <- unname(EXPLORE_LABELS[x_var])
        x_tick  <- if (x_var == "analysis_year") list(dtick = 1, tickformat = "d") else list()
        y_lbl  <- if (chart_type == "bar_pct") "Percentage of Trials (%)" else "Number of Trials"

        if (isTRUE(input$explore_per_million) && chart_type != "bar_pct") {
          pop <- explore_population_metric()
          if (grp == "Member_state") {
            d <- normalise_explore_country(d, "grp_val", pop$pop_col,
                                           year_col = if (x_var == "analysis_year") "x_val" else NULL)
            y_lbl <- pop$y_label
          } else if (x_var == "Member_state") {
            d <- normalise_explore_country(d, "x_val", pop$pop_col)
            y_lbl <- pop$y_label
          }
        }

        if (grp == "None") {
          p <- if (chart_type == "line") {
            plot_ly(d, x = ~x_val, y = ~n, type = "scatter", mode = "lines+markers",
                    line   = list(color = t$frost1, width = 2),
                    marker = list(color = t$frost1, size = 7),
                    hovertemplate = "%{x}<br>%{y} trials<extra></extra>")
          } else {
            plot_ly(d, x = ~x_val, y = ~n, type = "bar",
                    marker = list(color = t$frost1),
                    hovertemplate = "%{x}<br>%{y} trials<extra></extra>")
          }
          return(p %>% plt_layout(
            xaxis = c(list(title = x_lbl), x_tick),
            yaxis = list(title = y_lbl, rangemode = "tozero")))
        }

        groups <- sort(unique(d$grp_val))
        pal    <- if (grp == "sponsor_type") sponsor_type_label_cols(t, groups)[as.character(groups)] else setNames(
          colorRampPalette(c(t$frost1, t$frost3, t$orange, t$green, t$purple, t$red, t$yellow))(length(groups)),
          groups)

        if (chart_type == "line") {
          p <- plot_ly()
          for (g in groups) {
            sub <- d %>% filter(grp_val == g)
            p   <- p %>% add_lines(
              data = sub, x = ~x_val, y = ~n, name = g,
              line = list(color = pal[[g]], width = 2),
              hovertemplate = paste0(g, " | %{x}<br>%{y} trials<extra></extra>"))
          }
        } else {
          barmode <- if (chart_type == "bar_grouped") "group" else "stack"
          barnorm  <- if (chart_type == "bar_pct")    "percent" else ""
          p <- plot_ly(d, x = ~x_val, y = ~n, color = ~grp_val,
                       colors = pal, type = "bar",
                       hovertemplate = "%{fullData.name} | %{x}<br>%{y:.1f}<extra></extra>") %>%
            layout(barmode = barmode, barnorm = barnorm)
        }

        p %>% plt_layout(
          xaxis  = c(list(title = x_lbl), x_tick),
          yaxis  = list(title = y_lbl, rangemode = "tozero"),
          legend = list(orientation = "h", y = -0.25))
      })

      output$table_explore <- DT::renderDataTable({
        ed    <- explore_data()
        d     <- ed$data
        x_var <- ed$x_var
        grp   <- ed$grp
        validate(need(nrow(d) > 0, "No data available."))

        x_lbl     <- unname(EXPLORE_LABELS[x_var])
        count_lbl <- "Trial Count"

        if (isTRUE(input$explore_per_million)) {
          pop <- explore_population_metric()
          if (grp == "Member_state") {
            d <- normalise_explore_country(d, "grp_val", pop$pop_col,
                                           year_col = if (x_var == "analysis_year") "x_val" else NULL)
            count_lbl <- pop$table_label
          } else if (x_var == "Member_state") {
            d <- normalise_explore_country(d, "x_val", pop$pop_col)
            count_lbl <- pop$table_label
          }
        }

        grand_total <- sum(d$n, na.rm = TRUE)

        if (grp == "None") {
          d %>% arrange(x_val) %>%
            mutate(`% of Total`   = round(n / grand_total * 100, 1),
                   `Cumulative %` = round(cumsum(replace(n, is.na(n), 0)) / grand_total * 100, 1)) %>%
            rename(!!x_lbl := x_val, !!count_lbl := n) %>%
            datatable(rownames = FALSE, class = "compact stripe hover",
                      options = list(pageLength = 20, dom = "ftp", scrollX = TRUE))
        } else {
          grp_label <- unname(EXPLORE_LABELS[grp])
          d %>%
            arrange(x_val, grp_val) %>%
            mutate(`% of Total` = round(n / grand_total * 100, 1)) %>%
            rename(!!x_lbl := x_val, !!grp_label := grp_val, !!count_lbl := n) %>%
            datatable(rownames = FALSE, class = "compact stripe hover",
                      options = list(pageLength = 20, dom = "ftp", scrollX = TRUE))
        }
      })

      output$stats_explore <- DT::renderDataTable({
        ed    <- explore_data()
        d     <- ed$data
        grp   <- ed$grp
        validate(need(nrow(d) > 0, "No data available."))

        if (grp == "None") {
          stats <- data.frame(
            Statistic = c("Total", "Mean", "Median", "SD", "Min", "Max"),
            Value     = c(
              sum(d$n),
              round(mean(d$n), 1),
              round(median(d$n), 1),
              round(sd(d$n), 1),
              min(d$n),
              max(d$n)
            ), stringsAsFactors = FALSE)
        } else {
          grand_total <- sum(d$n)
          stats <- d %>%
            group_by(grp_val) %>%
            summarise(
              Total    = sum(n),
              `% Total` = round(sum(n) / grand_total * 100, 1),
              Mean     = round(mean(n), 1),
              Median   = round(median(n), 1),
              SD       = round(sd(n), 1),
              Min      = min(n),
              Max      = max(n),
              .groups  = "drop") %>%
            arrange(desc(Total))
          grp_label <- unname(EXPLORE_LABELS[grp])
          stats <- stats %>% rename(!!grp_label := grp_val)
        }

        datatable(stats, rownames = FALSE, class = "compact stripe hover",
                  options = list(pageLength = 20, dom = "t", scrollX = TRUE))
      })

    list(explore_data = explore_data, chart_type = reactive(input$explore_chart_type))
  })
}
