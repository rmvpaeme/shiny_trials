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
      box(title="Trials by Country",status="primary",solidHeader=TRUE,width=12,height=460,
          p(em("Counts split multinational trials across all listed EU member states and update with the sidebar filters."),
            style="font-size:11px;opacity:0.7;margin-bottom:6px;"),
          withSpinner(plotlyOutput(ns("plot_country"),height="390px"),type=6))),
    fluidRow(
      box(title="Country Co-occurrence in Multinational Trials",status="primary",solidHeader=TRUE,width=12,
          p(em("Heatmap shows how often pairs of countries appear together in the same multinational trial. Darker cells indicate more frequent collaboration. Only trials with ≥2 countries are included."),
            style="font-size:11px;opacity:0.7;margin-bottom:6px;"),
          withSpinner(plotlyOutput(ns("plot_country_cooccur"),height="550px"),type=6)))
  )
}

geography_server <- function(id, filt, th) {
  moduleServer(id, function(input, output, session) {
    tc         <- th$tc
    plt_layout <- th$plt_layout

    output$plot_country <- renderPlotly({
      df<-filt()%>%filter(!is.na(Member_state))%>%
        separate_rows(Member_state,sep=" / |, ")%>%
        mutate(Member_state=str_trim(Member_state))%>%filter(Member_state!="")%>%
        count(Member_state,sort=TRUE)%>%head(30)
      if(nrow(df)==0) return(plotly_empty()%>%layout(title=list(text="No data for current filters",font=list(size=14,color="#888")),annotations=list(text="Adjust the sidebar filters to see data here.",showarrow=FALSE,font=list(size=12,color="#aaa"))))
      plot_ly(df,x=~reorder(Member_state,-n),y=~n,type="bar",marker=list(color=tc()$frost1))%>%
        plt_layout(margin=list(b=120),xaxis=list(tickangle=-45,tickfont=list(color=tc()$chart_fg)))
    })

    output$plot_country_cooccur <- renderPlotly({
      t <- tc()
      multi <- filt() %>%
        filter(!is.na(Member_state)) %>%
        mutate(countries = strsplit(Member_state, " / |, ")) %>%
        filter(lengths(countries) >= 2) %>%
        select(`_id`, countries)

      if (nrow(multi) == 0) {
        return(plotly_empty() %>% layout(
          title = list(text = "No multinational trials for current filters", font = list(size = 14, color = "#888")),
          annotations = list(text = "Adjust the sidebar filters to see country co-occurrence data.", showarrow = FALSE, font = list(size = 12, color = "#aaa"))
        ))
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
        hovertemplate = "%{y} + %{x}: %{z} trials<extra></extra>"
      ) %>% plt_layout(
        margin = list(l = 120, b = 120),
        xaxis = list(tickangle = -45, tickfont = list(size = 10, color = t$chart_fg)),
        yaxis = list(tickfont = list(size = 10, color = t$chart_fg))
      )
    })
  })
}
