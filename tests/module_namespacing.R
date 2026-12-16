# Every input and output id in a dashboard module is namespaced.
#
#   Rscript tests/module_namespacing.R
#
# Needs no data and loads no app: it parses R/mod_*.R.
#
# A module's ids must go through ns() (in <tab>_ui) or session$ns (for ids
# created inside renderUI or a DT callback in <tab>_server). An id that misses
# it still renders, and its output or input simply never connects: the plot
# stays blank, the slider does nothing, the row click opens nothing. The
# output-equivalence test notices some of those, not all (an input that is
# never set in a fixture looks the same either way), so this checks the source:
#
#   - every call of an input/output constructor (plotlyOutput, sliderInput,
#     downloadButton, selectizeInput, tabBox(id = ), ...) in R/mod_*.R gets its
#     id from ns(...) or session$ns(...), never a string literal or a bare name;
#   - a JavaScript string that calls Shiny.setInputValue / Shiny.onInputChange
#     with a literal id uses one of the four root inputs the header JS owns
#     (vb_click, nav_to_tab, preset_click, tabs); any other id must be built
#     with the namespace;
#   - conditionalPanel() in a module passes ns = ns, so its input.<id>
#     condition reads the module's input;
#   - app.R passes the same id to each module's <tab>_ui() and <tab>_server().
#
# Section 3 plants each kind of violation in a scratch file and checks that
# this test reports it, so a checker that silently matches nothing fails too.
#
# Exit 0 = pass, 1 = fail.

failures <- character()
check <- function(cond, msg) {
  if (isTRUE(cond)) cat(sprintf("  ok    %s\n", msg))
  else { cat(sprintf("  FAIL  %s\n", msg)); failures <<- c(failures, msg) }
}

ROOT_INPUTS <- c("vb_click", "nav_to_tab", "preset_click", "tabs")

# Constructors and the argument that carries their id (first positional
# argument when not named).
ID_ARG <- c(
  plotlyOutput = "outputId", dataTableOutput = "outputId", DTOutput = "outputId",
  uiOutput = "outputId", htmlOutput = "outputId", textOutput = "outputId",
  verbatimTextOutput = "outputId", plotOutput = "outputId", tableOutput = "outputId",
  leafletOutput = "outputId", imageOutput = "outputId",
  downloadButton = "outputId", downloadLink = "outputId",
  sliderInput = "inputId", selectInput = "inputId", selectizeInput = "inputId",
  radioButtons = "inputId", checkboxInput = "inputId", checkboxGroupInput = "inputId",
  textInput = "inputId", textAreaInput = "inputId", numericInput = "inputId",
  passwordInput = "inputId", dateInput = "inputId", dateRangeInput = "inputId",
  fileInput = "inputId", actionButton = "inputId", actionLink = "inputId",
  varSelectInput = "inputId",
  # A tabset's id is an input (the selected tab); without one it is not.
  tabBox = "id", tabsetPanel = "id", navbarPage = "id", navlistPanel = "id"
)

fun_name <- function(e) {
  f <- e[[1]]
  if (is.name(f)) return(as.character(f))
  # pkg::fun and pkg:::fun
  if (is.call(f) && as.character(f[[1]]) %in% c("::", ":::")) return(as.character(f[[3]]))
  NA_character_
}
id_expr <- function(e, arg) {
  a <- as.list(e)[-1]
  nm <- names(a) %||% rep("", length(a))
  if (arg %in% nm) return(list(found = TRUE, value = a[[which(nm == arg)[1]]]))
  # tabBox()/tabsetPanel() take tabs positionally: their id is named or absent.
  if (arg == "id") return(list(found = FALSE))
  pos <- which(!nzchar(nm))
  if (length(pos)) list(found = TRUE, value = a[[pos[1]]]) else list(found = FALSE)
}
`%||%` <- function(a, b) if (is.null(a)) b else a
is_ns_call <- function(x) {
  if (!is.call(x)) return(FALSE)
  f <- x[[1]]
  identical(f, as.name("ns")) ||
    (is.call(f) && identical(f[[1]], as.name("$")) && identical(f[[3]], as.name("ns")))
}

# Every problem found in one file, as text.
scan_file <- function(path) {
  problems <- character()
  exprs <- tryCatch(parse(path, keep.source = TRUE), error = function(e) e)
  if (inherits(exprs, "error")) return(sprintf("%s does not parse: %s", path, conditionMessage(exprs)))
  walk <- function(e, line) {
    if (!is.call(e)) {
      if (is.character(e) && length(e) == 1) js(e, line)
      return(invisible())
    }
    fn <- fun_name(e)
    if (!is.na(fn) && fn %in% names(ID_ARG)) {
      got <- id_expr(e, ID_ARG[[fn]])
      if (got$found && !is_ns_call(got$value))
        problems <<- c(problems, sprintf("%s:%s: %s() id %s is not wrapped in ns()/session$ns()",
                                         basename(path), line, fn, paste(deparse(got$value), collapse = "")))
    }
    if (identical(fn, "conditionalPanel")) {
      nm <- names(as.list(e)) %||% character()
      if (!"ns" %in% nm)
        problems <<- c(problems, sprintf("%s:%s: conditionalPanel() without ns = ns", basename(path), line))
    }
    # An empty argument (x[, 1]) is the missing symbol, which cannot sit in
    # a variable; index into the list instead.
    args <- as.list(e)[-1]
    for (i in seq_along(args)) if (!identical(args[[i]], quote(expr = ))) walk(args[[i]], line)
  }
  js <- function(s, line) {
    m <- regmatches(s, gregexpr("Shiny\\.(setInputValue|onInputChange)\\(\\s*(['\"])([^'\"]*)\\2", s, perl = TRUE))[[1]]
    for (call in m) {
      id <- sub("^.*\\(\\s*['\"]([^'\"]*)['\"]$", "\\1", call)
      if (!id %in% ROOT_INPUTS)
        problems <<- c(problems, sprintf("%s:%s: JavaScript sets input '%s' by a literal, un-namespaced id",
                                         basename(path), line, id))
    }
  }
  # Problems are reported at the first line of the top-level definition
  # (<tab>_ui or <tab>_server) they are in.
  srcs <- attr(exprs, "srcref")
  for (i in seq_along(exprs)) walk(exprs[[i]], if (is.null(srcs)) NA else srcs[[i]][1])
  problems
}

files <- sort(Sys.glob("R/mod_*.R"))

cat("1. the modules namespace their ids\n")
check(length(files) > 0, sprintf("found %d module file(s) in R/: %s", length(files),
                                 paste(basename(files), collapse = ", ")))
layer <- new.env()
sys.source("R/load_all.R", envir = layer)
check(all(files %in% layer$APP_LAYER_FILES),
      sprintf("every R/mod_*.R file is in APP_LAYER_FILES%s",
              if (!all(files %in% layer$APP_LAYER_FILES))
                paste0(" (missing: ", paste(setdiff(files, layer$APP_LAYER_FILES), collapse = ", "), ")") else ""))
for (f in files) {
  p <- scan_file(f)
  if (length(p)) cat(paste0("          ", p, "\n"), sep = "")
  # Each file defines its <tab>_ui and <tab>_server, and the server is a module.
  tab <- sub("^mod_(.*)\\.R$", "\\1", basename(f))
  src <- paste(readLines(f, warn = FALSE), collapse = "\n")
  check(!length(p), sprintf("%s: every input/output id goes through the namespace", basename(f)))
  check(grepl(sprintf("\\b%s_ui\\s*<-\\s*function\\s*\\(\\s*id\\b", tab), src) &&
          grepl(sprintf("\\b%s_server\\s*<-\\s*function\\s*\\(\\s*id\\b", tab), src) &&
          grepl("moduleServer\\(\\s*id\\s*,", src),
        sprintf("%s: defines %s_ui(id) and %s_server(id, ...) with moduleServer()", basename(f), tab, tab))
}

cat("\n2. app.R gives each module's UI and server the same id\n")
# A module's ns() prefixes its UI ids with the id app.R's ui passes to
# <tab>_ui(), and its session with the id server passes to <tab>_server(). If
# the two differ, every output of that tab stays empty; testServer never sees
# the UI, so the output test cannot notice. The compare module is used twice.
app_src <- paste(readLines("app.R", warn = FALSE), collapse = "\n")
calls <- function(kind) {
  m <- regmatches(app_src, gregexpr(sprintf("\\b([a-z_]+)_%s\\(\\s*\"([a-z_]+)\"", kind), app_src, perl = TRUE))[[1]]
  sort(sub(sprintf("^([a-z_]+)_%s\\(\\s*\"([a-z_]+)\"$", kind), "\\1 \\2", m))
}
ui_calls <- calls("ui"); server_calls <- calls("server")
check(length(ui_calls) > 0 && identical(ui_calls, server_calls),
      sprintf("the %d <tab>_ui(\"id\") calls in app.R match its <tab>_server(\"id\") calls%s", length(ui_calls),
              if (!identical(ui_calls, server_calls))
                paste0(" (ui only: ", paste(setdiff(ui_calls, server_calls), collapse = ", "),
                       "; server only: ", paste(setdiff(server_calls, ui_calls), collapse = ", "), ")") else ""))
used <- unique(sub(" .*$", "", server_calls))
tabs <- sub("^mod_(.*)\\.R$", "\\1", basename(files))
check(setequal(used, tabs), sprintf("every R/mod_*.R module is used by app.R and every module app.R uses has a file (%s)",
                                    paste(sort(used), collapse = ", ")))
check(!anyDuplicated(sub("^[a-z_]+ ", "", server_calls)), "no two module instances share an id")

cat("\n3. the checker catches planted violations\n")
planted <- tempfile("mod_planted_", fileext = ".R")
writeLines(c(
  'planted_ui <- function(id) {',
  '  ns <- NS(id)',
  '  tagList(plotlyOutput("bare_plot"),',
  '          DT::dataTableOutput(outputId = "bare_table"),',
  '          sliderInput(ns("ok_slider"), "ok", 1, 2, 1),',
  '          conditionalPanel("input.x == 1", p("x")),',
  '          conditionalPanel("input.x == 1", p("x"), ns = ns))',
  '}',
  'planted_server <- function(id) moduleServer(id, function(input, output, session) {',
  '  output$u <- renderUI(selectizeInput("bare_select", "x", choices = 1))',
  '  output$v <- renderUI(selectizeInput(session$ns("ok_select"), "x", choices = 1))',
  '  output$w <- renderUI(tabBox(id = "bare_tabs", tabPanel("a")))',
  '  js1 <- "Shiny.setInputValue(\'row_click\', 1)"',
  '  js2 <- "Shiny.setInputValue(\'nav_to_tab\', \'map\', {priority: \'event\'})"',
  '  js3 <- paste0("Shiny.setInputValue(\'", session$ns("ok_click"), "\', 1)")',
  '})'), planted)
pp <- scan_file(planted)
for (want in c("plotlyOutput() id \"bare_plot\"", "dataTableOutput() id \"bare_table\"",
               "selectizeInput() id \"bare_select\"", "tabBox() id \"bare_tabs\"",
               "conditionalPanel() without ns = ns", "input 'row_click'"))
  check(any(grepl(want, pp, fixed = TRUE)), sprintf("reports %s", want))
check(length(pp) == 6, sprintf("reports exactly the 6 planted violations, not the namespaced ids or the root input (%d reported)", length(pp)))
unlink(planted)

cat("\n")
if (length(failures)) { cat(sprintf("%d check(s) FAILED\n", length(failures))); quit(status = 1) }
cat("All checks passed.\n")
