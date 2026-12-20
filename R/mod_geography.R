# The Geography tab: trials per member state, and how often pairs of countries
# share a multinational trial (heatmap of the 25 most frequent countries).
#
# App layer (APP_LAYER_FILES). Moved verbatim from app.R; ids go through ns().
#
# geography_ui(id)               the tab's content, inside tabItem(tabName = "analytics_geography")
# geography_server(id, filt, th)
#   filt  the filtered trial table, a reactive (filters_server()$filt)
#   th    the chart helpers, chart_helpers(tc) (R/theme.R)
# Defines output$plot_country and output$plot_country_cooccur.
geography_ui <- function(id) {
  ns <- NS(id)
  tagList(
    fluidRow(
      dash_box("Trials by Country",
        intro = "The 30 countries with the most filtered trials. A multinational trial counts for every EU member state it lists.",
        plot_out(ns("plot_country")))),
    fluidRow(
      dash_box("Country Co-occurrence in Multinational Trials",
        intro = "How often two of the 25 most frequent countries appear together in the same multinational trial (2 or more countries). Darker cells mean more shared trials.",
        plot_out(ns("plot_country_cooccur"), 550)))
  )
}

geography_server <- function(id, filt, th) {
  moduleServer(id, function(input, output, session) {
    tc         <- th$tc
    plt_layout <- th$plt_layout

    output$plot_country <- renderPlotly({
      df <- filt() %>%
        filter(!is.na(Member_state)) %>%
        separate_rows(Member_state, sep = " / |, ") %>%
        mutate(Member_state = str_trim(Member_state)) %>%
        filter(Member_state != "") %>%
        count(Member_state, sort = TRUE) %>%
        head(30)
      if (nrow(df) == 0) return(empty_plotly("No country data for the current filters."))
      plot_ly(df, x = ~reorder(Member_state, -n), y = ~n, type = "bar",
              marker = list(color = tc()$frost1),
              hovertemplate = "<b>%{x}</b><br>%{y} trials<extra></extra>") %>%
        plt_layout(xaxis = list(title = "", tickangle = -45),
                   yaxis = list(title = "Number of trials"))
    })

    output$plot_country_cooccur <- renderPlotly({
      t <- tc()
      multi <- filt() %>%
        filter(!is.na(Member_state)) %>%
        mutate(countries = strsplit(Member_state, " / |, ")) %>%
        filter(lengths(countries) >= 2) %>%
        select(`_id`, countries)

      if (nrow(multi) == 0) {
        return(empty_plotly("No multinational trials for the current filters."))
      }

      pairs <- multi %>%
        rowwise() %>%
        mutate(countries = list(unique(str_trim(countries[nchar(str_trim(countries)) > 0])))) %>%
        filter(length(countries) >= 2) %>%
        mutate(pairs = list(as.data.frame(t(combn(sort(countries), 2)), stringsAsFactors = FALSE))) %>%
        ungroup() %>%
        select(pairs) %>%
        unnest(pairs) %>%
        rename(a = V1, b = V2) %>%
        count(a, b, name = "n")

      top_countries <- filt() %>%
        filter(!is.na(Member_state)) %>%
        separate_rows(Member_state, sep = " / |, ") %>%
        mutate(Member_state = str_trim(Member_state)) %>%
        filter(Member_state != "") %>%
        count(Member_state, sort = TRUE) %>%
        head(25) %>%
        pull(Member_state)

      pairs <- pairs %>% filter(a %in% top_countries, b %in% top_countries)

      # Build symmetric matrix
      all_countries <- sort(unique(c(pairs$a, pairs$b)))
      mat <- matrix(0L, nrow = length(all_countries), ncol = length(all_countries),
                    dimnames = list(all_countries, all_countries))
      for (i in seq_len(nrow(pairs))) {
        mat[pairs$a[i], pairs$b[i]] <- pairs$n[i]
        mat[pairs$b[i], pairs$a[i]] <- pairs$n[i]
      }

      # Sort by total co-occurrence (most connected first)
      row_order <- order(rowSums(mat), decreasing = TRUE)
      mat <- mat[row_order, row_order]

      plot_ly(
        z = mat,
        x = colnames(mat),
        y = rownames(mat),
        type = "heatmap",
        colorscale = list(c(0, t$chart_bg), c(0.15, t$frost0), c(1, t$frost3)),
        hovertemplate = "<b>%{y} + %{x}</b><br>%{z} trials<extra></extra>"
      ) %>% plt_layout(
        xaxis = list(title = "", tickangle = -45, tickfont = list(size = 10)),
        yaxis = list(title = "", tickfont = list(size = 10))
      )
    })
  })
}
