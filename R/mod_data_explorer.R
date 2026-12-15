# The Data Explorer tab: the filtered trials as a searchable table, its CSV and
# Excel downloads, and the trial-detail modal on a row click.
#
# App layer (APP_LAYER_FILES). Moved verbatim from app.R; ids go through ns().
# DT reports the row selection on the module's own input
# (data_explorer-trials_table_rows_selected), read here as
# input$trials_table_rows_selected. The req(rv$data) guard of trials_table is
# dropped: filt() already requires the data (filters_server()). The downloads
# keep their file names and write filt() as it is (raw sponsor_type).
#
# data_explorer_ui(id)           the tab's content, inside tabItem(tabName = "data")
# data_explorer_server(id, filt)
#   filt  the filtered trial table, a reactive (filters_server()$filt)
# Defines output$trials_table, dl_csv and dl_excel, and the observer that opens
# trial_detail_modal() (R/trial_modal.R) for the selected row.
data_explorer_ui <- function(id) {
  ns <- NS(id)
  tagList(
    fluidRow(box(title="Filtered Trial Data",width=12,status="primary",solidHeader=TRUE,
                 downloadButton(ns("dl_csv"),"CSV",class="btn-sm btn-success"),
                 downloadButton(ns("dl_excel"),"Excel",class="btn-sm btn-info"),br(),br(),
                 withSpinner(DT::dataTableOutput(ns("trials_table")),type=6)))
  )
}

data_explorer_server <- function(id, filt) {
  moduleServer(id, function(input, output, session) {
    output$trials_table <- DT::renderDataTable({
      df<-filt()%>%
        mutate(sponsor_type=sponsor_type_label(sponsor_type),
               `CT Number`=case_when(
          register=="EUCTR"~paste0('<a href="https://www.clinicaltrialsregister.eu/ctr-search/trial/',CT_number,'/',str_extract(`_id`,"[A-Z]{2,3}$"),'" target="_blank">',CT_number,'</a>'),
          register=="CTIS" ~{ct1=str_trim(str_split_fixed(CT_number," / ",2)[,1]);paste0('<a href="https://euclinicaltrials.eu/ctis-public/view/',ct1,'" target="_blank">',ct1,'</a>')},
          TRUE~CT_number))%>%
        select(CT_number,trial_identifiers,transition_eudract_number,register,
               Full_title,DIMP_product_name,DIMP_inn_name,MEDDRA_term,
               MEDDRA_organ_class,Member_state,n_countries,status_raw,has_PIP,
               phase,participants_planned,sponsor_label,sponsor_type,
                 first_registration_date,start_date,decision_date,`CT Number`)%>%
        select(-CT_number)%>%
        rename(Identifiers=trial_identifiers, `Transition EudraCT`=transition_eudract_number,
               Register=register,Title=Full_title,
               Product=DIMP_product_name,INN=DIMP_inn_name,Condition=MEDDRA_term,
               `Organ Class`=MEDDRA_organ_class,Country=Member_state,
               `# Countries`=n_countries,Status=status_raw,PIP=has_PIP,
               Phase=phase,Participants=participants_planned,
               `Sponsor Name`=sponsor_label,`Sponsor Type`=sponsor_type,
               `First Registered`=first_registration_date,Started=start_date,
               `Decision Date`=decision_date)%>%
        relocate(`CT Number`)
      datatable(df,filter="top",rownames=FALSE,class="compact stripe hover",escape=FALSE,
                selection=list(mode="single",target="row"),
                options=list(pageLength=20,scrollX=TRUE,dom="lBfrtip",
                             order=list(list(12,"desc")),
                             columnDefs=list(list(width="350px",targets=2))))
    })

    output$dl_csv<-downloadHandler(filename=function()paste0("eu_trials_",Sys.Date(),".csv"),
                                   content=function(f)readr::write_csv(filt(),f))
    output$dl_excel<-downloadHandler(filename=function()paste0("eu_trials_",Sys.Date(),".xlsx"),
                                     content=function(f)writexl::write_xlsx(filt(),f))

    # ── Trial detail modal ────────────────────────────────────────────────────
    observeEvent(input$trials_table_rows_selected, {
      idx <- input$trials_table_rows_selected
      req(length(idx) == 1)
      showModal(trial_detail_modal(filt()[idx, ]))
    })
  })
}
