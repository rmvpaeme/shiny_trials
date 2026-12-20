# The Sponsors tab: the top sponsors (with their most common sponsor-type
# group), the portfolio of a single selected sponsor over time (swimlane and
# therapeutic-area bubbles), the time from submission to decision by register
# and by sponsor type, and the spread of member-state decisions in CTIS
# multinational trials.
#
# App layer (APP_LAYER_FILES). Moved verbatim from app.R; ids go through ns().
# Ids created inside renderUI use session$ns: the top-sponsors plot, the
# portfolio tabBox (sponsors-sponsor_portfolio_tabs) and its two plots. The
# sponsor selection is the sponsor_sel argument (was input$sponsor_filter),
# the open tab the active_tab argument (was input$tabs).
#
# sponsors_ui(id)                      the tab's content, inside tabItem(tabName = "analytics_sponsors")
# sponsors_server(id, filt, sponsor_sel, active_tab, th)
#   filt         the filtered trial table, a reactive (filters_server()$filt)
#   sponsor_sel  the sidebar's sponsor selection, a reactive (filters_server()$sponsor_sel)
#   active_tab   the open tab's tabName, a reactive (input$tabs of the root session)
#   th           the chart helpers, chart_helpers(tc) (R/theme.R)
# Defines output$plot_decision_time, plot_decision_time_sponsor,
# plot_ctis_date_spread, plot_top_sponsors_ui, plot_top_sponsors,
# sponsor_portfolio_ui, plot_sponsor_swimlane and plot_sponsor_bubble_area;
# input top_n_sponsor.
sponsors_ui <- function(id) {
  ns <- NS(id)
  tagList(
    fluidRow(
      dash_box("Top Sponsors / Companies",
        sliderInput(ns("top_n_sponsor"), "Number shown", min = 5, max = 50, value = 20, step = 1),
        uiOutput(ns("plot_top_sponsors_ui")))),
    uiOutput(ns("sponsor_portfolio_ui")),
    fluidRow(
      dash_box("Time from Submission to Decision",
        plot_out(ns("plot_decision_time")))),
    fluidRow(class = "box-row-equal",
      dash_box("Days to Decision by Sponsor Type", width = 6,
        plot_out(ns("plot_decision_time_sponsor"), 360)),
      dash_box("Spread of Member State Decisions in CTIS Multinational Trials", width = 6,
        intro = "Days between the first and the last member state decision of a CTIS trial, by the number of member states.",
        plot_out(ns("plot_ctis_date_spread"), 360)))
  )
}

sponsors_server <- function(id, filt, sponsor_sel, active_tab, th) {
  moduleServer(id, function(input, output, session) {
    tc               <- th$tc
    plt_layout       <- th$plt_layout
    register_cols    <- th$register_cols
    plot_status_cols <- th$plot_status_cols
    plot_phase_cols  <- th$plot_phase_cols

      output$plot_decision_time <- renderPlotly({
        base <- filt() %>%
          filter(!is.na(days_to_decision), is.finite(days_to_decision),
                 days_to_decision >= 0, days_to_decision < 3650)
        if (nrow(base) == 0) return(empty_plotly("No decision dates for the current filters."))
        df <- bind_rows(base, mutate(base, register = "All")) %>%
          mutate(register = factor(register, levels = c("EUCTR", "CTIS", "All")),
                 log_days = log10(pmax(days_to_decision, 1)))
        t <- tc()
        pal <- c(register_cols(), All = t$purple)
        tick_vals <- c(1, 10, 30, 100, 365, 1000, 3650)
        plot_ly(df, x = ~register, y = ~log_days, color = ~register,
                colors = pal, type = "violin",
                box = list(visible = TRUE),
                meanline = list(visible = TRUE),
                points = "outliers",
                hoveron = "violins+boxes+points") %>%
          plt_layout(
            xaxis = list(title = "Register"),
            yaxis = list(title = "Days (log scale)",
                         tickvals = log10(tick_vals), ticktext = as.character(tick_vals)),
            showlegend = FALSE)
      })

      output$plot_decision_time_sponsor <- renderPlotly({
        base <- filt() %>%
          filter(!is.na(days_to_decision), is.finite(days_to_decision),
                 days_to_decision >= 0, days_to_decision < 3650) %>%
          mutate(log_days = log10(pmax(days_to_decision, 1)),
                 sponsor_type = factor(sponsor_type_group(sponsor_type), levels = SPONSOR_TYPE_GROUPS))
        if (nrow(base) == 0) return(empty_plotly("No decision dates for the current filters."))
        tick_vals <- c(1, 10, 30, 100, 365, 1000, 3650)
        plot_ly(base, x = ~sponsor_type, y = ~log_days,
                color = ~register, colors = register_cols(),
                type = "box",
                boxpoints = "outliers") %>%
          plt_layout(
            boxmode = "group",
            xaxis = list(title = "Sponsor type"),
            yaxis = list(title = "Days (log scale)",
                         tickvals = log10(tick_vals), ticktext = as.character(tick_vals)))
      })

      output$plot_ctis_date_spread <- renderPlotly({
        df <- filt() %>%
          filter(register == "CTIS", n_countries > 1,
                 !is.na(decision_date_spread_days), is.finite(decision_date_spread_days)) %>%
          mutate(country_group = factor(
            case_when(
              n_countries == 2 ~ "2",
              n_countries == 3 ~ "3",
              n_countries == 4 ~ "4",
              n_countries >= 5 ~ "5+"),
            levels = c("2", "3", "4", "5+")))
        if (nrow(df) == 0) return(empty_plotly("No multinational CTIS trials for the current filters.",
                                               "Check that CTIS is among the selected registers."))
        tick_vals <- c(1, 10, 100, 1000)
        df <- df %>% mutate(log_days = log10(pmax(decision_date_spread_days, 1)))
        plot_ly(df, x = ~country_group, y = ~log_days,
                type = "violin", color = I(tc()$frost3),
                box = list(visible = TRUE),
                meanline = list(visible = TRUE),
                points = "outliers",
                hoveron = "violins+boxes+points") %>%
          plt_layout(
            showlegend = FALSE,
            xaxis = list(title = "Number of member states in the trial"),
            yaxis = list(title = "Days (log scale)",
                         tickvals = log10(tick_vals), ticktext = as.character(tick_vals)))
      })

      output$plot_top_sponsors_ui <- renderUI({
        plot_out(session$ns("plot_top_sponsors"), bar_height(input$top_n_sponsor))
      })

      output$plot_top_sponsors <- renderPlotly({
        df <- sponsor_long(filt()) %>% filter(!is.na(sponsor_label))
        if (nrow(df) == 0) return(empty_plotly("No sponsor data for the current filters."))
        t <- tc()
        sp <- df %>%
          group_by(sponsor_label) %>%
          summarise(
            n = n(),
            # Grouped first, so 2 academic + 2 hospital + 3 industry trials make a
            # Non-commercial sponsor (4 vs 3). Ties go to the first group in
            # SPONSOR_TYPE_GROUPS order.
            sponsor_type = {
              tbl <- table(factor(sponsor_type_group(sponsor_type), levels = SPONSOR_TYPE_GROUPS))
              names(tbl)[which.max(tbl)]
            },
            .groups = "drop"
          ) %>%
          arrange(desc(n)) %>%
          slice_head(n = input$top_n_sponsor %||% 20L) %>%
          mutate(sponsor_label = factor(sponsor_label, levels = rev(sponsor_label)))
        sp$sponsor_type <- factor(sp$sponsor_type, levels = intersect(SPONSOR_TYPE_GROUPS, sp$sponsor_type))
        pal <- sponsor_group_cols(t)
        plot_ly(sp, x = ~n, y = ~sponsor_label, color = ~sponsor_type, colors = pal,
                type = "bar", orientation = "h",
                hovertemplate = "<b>%{y}</b><br>%{x} trials<extra>%{fullData.name}</extra>") %>%
          plt_layout(
            xaxis = list(title = "Number of trials"),
            yaxis = list(title = "", automargin = TRUE, tickfont = list(size = 11)))
      })

      output$sponsor_portfolio_ui <- renderUI({
        n <- length(sponsor_sel())
        # help_box() (R/ui_helpers.R), the compact size: the tab has other content.
        portfolio_help <- function(...) help_box(..., size = "compact")

        if (n == 0) return(portfolio_help("building", title = "Sponsor Portfolio Over Time", lines = tagList(
          p("Select one sponsor in the sidebar to inspect its trial-level portfolio over time."),
          p(class = "help-box-aside", "The portfolio view shows trial swimlanes and therapeutic-area bubbles."))))

        if (n > 1) return(portfolio_help("building", warn = TRUE,
          title = "Sponsor Portfolio Over Time", lines = tagList(
            p(paste0(n, " sponsors are currently selected.")),
            p("Narrow the ", tags$b("Sponsor / company"), " filter to one sponsor to show its trial-level portfolio."))))

        tagList(
          fluidRow(column(12,
            div(class = "tab-header",
              h3(icon("stream"), " Sponsor Portfolio Over Time \u2014 ", sponsor_sel()[[1]])),
            p(class = "tab-summary",
              "Each view keeps the current sidebar filters and shows individual trials for the selected sponsor.")
          )),
          fluidRow(
            tabBox(id = session$ns("sponsor_portfolio_tabs"), width = 12,
              tabPanel("Swimlane",
                plot_out(session$ns("plot_sponsor_swimlane"), 480)),
              tabPanel("Therapeutic Bubbles",
                plot_out(session$ns("plot_sponsor_bubble_area")))
            )
          )
        )
      })

      sponsor_portfolio_data <- reactive({
        req(active_tab() == "analytics_sponsors")
        req(length(sponsor_sel()) == 1)
        d <- sponsor_long(filt()) %>%
          filter(!is.na(sponsor_label), sponsor_label %in% sponsor_sel())

        empty_chr <- rep(NA_character_, nrow(d))
        unknown_chr <- rep("Unknown", nrow(d))
        get_chr <- function(nm) {
          if (nm %in% names(d)) as.character(d[[nm]]) else empty_chr
        }
        get_date <- function(nm) {
          if (nm %in% names(d)) as.Date(d[[nm]]) else as.Date(rep(NA_character_, nrow(d)))
        }

        trial_id <- dplyr::coalesce(
          get_chr("CT_number"),
          get_chr("canonical_trial_id"),
          get_chr("trial_base_id"),
          get_chr("_id")
        )
        title <- dplyr::coalesce(get_chr("Full_title"), trial_id)
        submission <- get_date("first_registration_date")
        member_state <- get_chr("Member_state")
        country_count <- vapply(member_state, function(x) {
          if (is.na(x) || !nzchar(str_trim(x))) return(NA_integer_)
          parts <- unique(str_trim(unlist(strsplit(x, " / ", fixed = TRUE))))
          length(parts[nzchar(parts)])
        }, integer(1))

        tibble(
          `_id` = get_chr("_id"),
          trial_id = trial_id,
          trial_title = title,
          trial_label = if_else(
            !is.na(trial_id) & nzchar(str_trim(trial_id)),
            trial_id,
            str_trunc(title, 42)
          ),
          register = dplyr::coalesce(get_chr("analysis_register"), get_chr("register"), unknown_chr),
          status = dplyr::coalesce(get_chr("status"), unknown_chr),
          phase = dplyr::coalesce(get_chr("phase"), unknown_chr),
          therapeutic_area = dplyr::coalesce(get_chr("MEDDRA_organ_class"), unknown_chr),
          condition = dplyr::coalesce(get_chr("MEDDRA_term"), unknown_chr),
          substance = dplyr::coalesce(get_chr("substance_label"), unknown_chr),
          pip = dplyr::coalesce(get_chr("has_PIP"), unknown_chr),
          countries = member_state,
          country_count = country_count,
          submission_date = submission,
          start_date = get_date("start_date"),
          decision_date = get_date("decision_date")
        ) %>%
          mutate(
            event_date = submission_date,
            hover = paste0(
              "<b>", htmltools::htmlEscape(str_trunc(trial_title, 120)), "</b><br>",
              "Trial: ", htmltools::htmlEscape(trial_label), "<br>",
              "Register: ", htmltools::htmlEscape(register), "<br>",
              "Status: ", htmltools::htmlEscape(status), "<br>",
              "Phase: ", htmltools::htmlEscape(phase), "<br>",
              "Area: ", htmltools::htmlEscape(therapeutic_area), "<br>",
              "Condition: ", htmltools::htmlEscape(condition), "<br>",
              "Substance: ", htmltools::htmlEscape(substance), "<br>",
              "Countries: ", htmltools::htmlEscape(dplyr::coalesce(countries, unknown_chr)), "<br>",
              "PIP: ", htmltools::htmlEscape(pip)
            )
          )
      })

      output$plot_sponsor_swimlane <- renderPlotly({
        req(active_tab() == "analytics_sponsors")
        req(length(sponsor_sel()) == 1)
        df <- sponsor_portfolio_data() %>%
          mutate(
            span_start = dplyr::coalesce(start_date, submission_date),
            span_end = case_when(
              status == "Completed" & !is.na(decision_date) ~ decision_date,
              status %in% c("Ongoing", "Active", "Recruiting") ~ Sys.Date(),
              !is.na(decision_date) ~ decision_date,
              TRUE ~ as.Date(NA)
            ),
            span_end = if_else(!is.na(span_start) & !is.na(span_end) & span_end < span_start, span_start, span_end),
            duration_days = as.numeric(span_end - span_start),
            trial_axis = str_trunc(trial_label, 36),
            swim_hover = paste0(
              hover, "<br>",
              "Start: ", if_else(is.na(span_start), "Unknown", as.character(span_start)), "<br>",
              "End: ", if_else(is.na(span_end), "Unknown", as.character(span_end)), "<br>",
              "Duration: ", if_else(is.na(duration_days), "Unknown", paste0(round(duration_days), " days"))
            )
          ) %>%
          filter(!is.na(span_start), !is.na(span_end)) %>%
          arrange(desc(span_start))
        validate(need(nrow(df) > 0, "No start and end dates for this sponsor under the current filters."))

        pal <- plot_status_cols(df$status)
        df$trial_axis <- factor(df$trial_axis, levels = rev(unique(df$trial_axis)))
        plot_ly(df) %>%
          add_segments(x = ~span_start, xend = ~span_end,
                       y = ~trial_axis, yend = ~trial_axis,
                       color = ~status, colors = pal,
                       line = list(width = 7),
                       text = ~swim_hover, hoverinfo = "text") %>%
          add_markers(x = ~span_start, y = ~trial_axis,
                      color = ~status, colors = pal,
                      marker = list(size = 7),
                      text = ~swim_hover, hoverinfo = "text",
                      showlegend = FALSE) %>%
          plt_layout(
            xaxis = list(title = "Trial timeline"),
            yaxis = list(title = "", automargin = TRUE, tickfont = list(size = 9)))
      })

      output$plot_sponsor_bubble_area <- renderPlotly({
        req(active_tab() == "analytics_sponsors")
        req(length(sponsor_sel()) == 1)
        df <- sponsor_portfolio_data() %>%
          filter(!is.na(event_date)) %>%
          mutate(
            country_count = if_else(is.na(country_count) | country_count < 1L, 1L, country_count)
          ) %>%
          separate_rows(therapeutic_area, sep = " / ") %>%
          separate_rows(phase, sep = " / ") %>%
          mutate(
            therapeutic_area = str_squish(therapeutic_area),
            phase = str_squish(phase)
          ) %>%
          filter(!is.na(therapeutic_area), nzchar(therapeutic_area))
        validate(need(nrow(df) > 0, "No therapeutic areas with dates for this sponsor under the current filters."))

        phase_pal <- plot_phase_cols(df$phase)
        plot_ly(df,
                x = ~event_date, y = ~therapeutic_area,
                color = ~phase, colors = phase_pal,
                size = ~country_count, sizes = c(14, 44),
                type = "scatter", mode = "markers",
                marker = list(opacity = 0.78, line = list(width = 0.7, color = tc()$chart_bg)),
                text = ~paste0(hover, "<br>Member States: ", country_count),
                hoverinfo = "text") %>%
          plt_layout(
            xaxis = list(title = "Submission date"),
            yaxis = list(title = "", automargin = TRUE),
            legend = list(y = -0.25))
      })
  })
}
