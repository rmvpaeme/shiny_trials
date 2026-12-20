# The page's stylesheet and inline JavaScript, as constants.
#
# App layer (APP_LAYER_FILES), loaded after R/theme.R. app.R puts the fresh
# AdminLTE theme (R/theme.R) in <head> first and APP_CSS after it, so APP_CSS
# wins wherever the two set the same property at equal specificity.
#
# APP_CSS is the dashboard's ONE stylesheet. Its colours are CSS custom
# properties (--nord-*) written from THEMES[["Nord Light"]], so the page and the
# charts share one palette; the rules below the tokens are static. !important
# is used only where AdminLTE's skin-blue rules or a widget's inline style
# would otherwise win. The #id selectors name ids that exist in the UI
# (tests/module_namespacing.R checks that).

# :root { --nord-<name>: <colour>; ... } for every colour of the theme, plus
# the dark sidebar's own shades (Nord Polar Night).
app_css_tokens <- function(t) {
  cols <- t[vapply(t, function(v) is.character(v) && grepl("^#", v), logical(1))]
  side <- c(side_bg = "#2E3440", side_hover = "#3B4252", side_input = "#3B4252",
            side_active = "#434C5E", side_border = "#4C566A", side_fg = "#D8DEE9",
            side_fg_hi = "#ECEFF4", side_fg_dim = "#B0BAC9", muted = "#4C566A")
  all <- c(unlist(cols), side)
  paste0(":root{", paste0("--nord-", gsub("_", "-", names(all)), ":", all, ";", collapse = ""), "}\n")
}

APP_CSS_BODY <- "
/* ── Before the app is ready: dark page, content hidden behind the overlay ── */
html:not(.app-ready) body{background:var(--nord-side-bg)!important}
html:not(.app-ready) .main-header,html:not(.app-ready) .main-sidebar,
html:not(.app-ready) .left-side{visibility:hidden!important}
html:not(.app-ready) .content-wrapper,html:not(.app-ready) .right-side{background:var(--nord-side-bg)!important}
html:not(.app-ready) .content-wrapper>.content>:not(#app-loading-overlay){visibility:hidden!important}

/* ── Shell: page, header, links ── */
body,.content-wrapper,.right-side{background:var(--nord-bg0);color:var(--nord-fg0)}
.skin-blue .main-header .logo{background:var(--nord-side-bg);color:var(--nord-side-fg);font-weight:700;font-size:15px}
.skin-blue .main-header .logo:hover{background:var(--nord-side-hover)}
.skin-blue .main-header .navbar{background:var(--nord-bg0)}
.skin-blue .main-header .navbar .sidebar-toggle,
.skin-blue .main-header .navbar .dropdown>a{color:var(--nord-fg0)}
.skin-blue .main-header .navbar .sidebar-toggle:hover{background:var(--nord-bg1);color:var(--nord-fg0)}
#nav_subtitle{cursor:default;pointer-events:none;font-size:13px;opacity:0.65;padding:15px 20px;color:var(--nord-fg0)}
.testing-banner{display:flex;align-items:center;gap:6px;font-size:12px;font-weight:600;white-space:nowrap;
  color:#8A5A00;background:#FBF1D6;border:1px solid var(--nord-yellow);border-radius:4px;padding:6px 10px;margin:9px 0}
.testing-banner a{color:#8A5A00;text-decoration:underline;margin-left:2px}
a{color:var(--nord-frost3)}
a:hover,a:focus{color:#4C6E96}

/* ── Sidebar: menu ── */
.skin-blue .main-sidebar,.skin-blue .left-side,.skin-blue .sidebar{background:var(--nord-side-bg)}
.skin-blue .sidebar a,.skin-blue .sidebar-menu>li>a{color:var(--nord-side-fg)}
.skin-blue .sidebar-menu>li:hover>a,.skin-blue .sidebar-menu>li.active>a,
.skin-blue .sidebar-menu>li.menu-open>a{color:var(--nord-side-fg-hi);background:var(--nord-side-hover);border-left-color:var(--nord-frost1)}
.skin-blue .sidebar-menu>li>.treeview-menu{background:var(--nord-side-hover)}
.skin-blue .sidebar-menu .treeview-menu>li>a{color:var(--nord-side-fg-dim);padding-left:38px}
.skin-blue .sidebar-menu .treeview-menu>li:hover>a,
.skin-blue .sidebar-menu .treeview-menu>li.active>a{color:var(--nord-side-fg-hi);background:var(--nord-side-active)}
.skin-blue .sidebar-menu .treeview-menu>li.active>a{border-left:3px solid var(--nord-frost1)}
.skin-blue .sidebar-menu>li.header{color:var(--nord-muted);background:var(--nord-side-bg)}
.sidebar p,.sidebar h4,.sidebar label{color:var(--nord-side-fg)}

/* ── Sidebar: report button, trial count, tabset ── */
.sidebar-report{padding:10px 14px 6px}
.sidebar-report .btn{font-size:13px;font-weight:600;padding:9px 12px;white-space:normal}
/* downloadButton() always adds btn-default; the report button stays blue */
.sidebar .sidebar-report .btn-primary{background:var(--nord-frost3);border-color:var(--nord-frost3);color:#fff}
.sidebar .sidebar-report .btn-primary:hover,.sidebar .sidebar-report .btn-primary:focus{
  background:#4C6E96;border-color:#4C6E96;color:#fff}
.sidebar-report-caption{font-size:10px;opacity:0.6;margin:4px 0 0;text-align:center}
.trial-count-bar{padding:6px 15px;display:flex;align-items:baseline;gap:2px;border-top:1px solid rgba(128,128,128,0.2)}
.trial-count-n{font-size:18px;font-weight:700;line-height:1;color:var(--nord-frost1)}
.trial-count-sep{font-size:13px;opacity:0.4}
.trial-count-tot{font-size:13px;opacity:0.5}
.trial-count-lbl{font-size:11px;opacity:0.5;margin-left:2px}
.trial-count-note{padding:0 15px 6px;font-size:11px;line-height:1.35;opacity:0.75}
.trial-count-note a{text-decoration:underline;cursor:pointer}
.sidebar-tabset{margin-top:8px}
.sidebar-tabset .nav-tabs{border-bottom:1px solid rgba(255,255,255,0.15);display:flex}
.sidebar-tabset .nav-tabs>li{flex:1;text-align:center}
.sidebar-tabset .nav-tabs>li>a{color:var(--nord-side-fg)!important;border-radius:0;border:none!important;padding:8px 0;
  font-size:12px;font-weight:600;letter-spacing:0.3px;opacity:0.6;background:transparent!important}
.sidebar-tabset .nav-tabs>li>a:hover{opacity:0.9;background:rgba(255,255,255,0.05)!important}
.sidebar-tabset .nav-tabs>li.active>a,.sidebar-tabset .nav-tabs>li.active>a:focus,
.sidebar-tabset .nav-tabs>li.active>a:hover{opacity:1;color:var(--nord-side-fg-hi)!important;
  border-bottom:2px solid var(--nord-frost1)!important;background:transparent!important}
.sidebar-tabset .tab-content{overflow-y:visible}
.sidebar-tabset .tab-pane{padding-top:6px}

/* ── Sidebar: inputs on the dark background ── */
.sidebar .form-control,.sidebar .selectize-input,.sidebar .selectize-input.full,
.sidebar .input-daterange .input-group-addon{background:var(--nord-side-input);color:var(--nord-side-fg);
  border:1px solid var(--nord-side-border);box-shadow:none}
.sidebar .selectize-input input{color:var(--nord-side-fg)}
.sidebar .selectize-dropdown{background:var(--nord-side-input);color:var(--nord-side-fg);border:1px solid var(--nord-side-border)}
.sidebar .selectize-dropdown .active{background:var(--nord-side-active);color:var(--nord-side-fg-hi)}
.sidebar .input-daterange .input-group-addon{color:var(--nord-side-fg-dim)}
.sidebar .btn-default{background:var(--nord-side-input);color:var(--nord-side-fg);border-color:var(--nord-side-border)}
.sidebar .btn-default:hover,.sidebar .btn-default:focus{background:var(--nord-side-active);color:var(--nord-side-fg-hi)}
.sidebar .btn-primary,.sidebar .btn-primary:hover{color:#fff}
.sidebar .btn .fa,.sidebar .btn .fas{margin-right:5px}
/* shinydashboard gives sidebar action buttons margin:6px 5px 6px 15px */
section.sidebar .shiny-bound-input.action-button.mono-btn{display:block;width:100%;margin:4px 0 6px;
  text-align:left;font-size:12px;border-radius:4px;transition:all 0.15s}
.sidebar .mono-btn.active{background:var(--nord-frost3);color:#fff;border-color:var(--nord-frost3)}

/* ── Sidebar: collapsible filter groups ── */
.filter-groups details{border-bottom:1px solid rgba(128,128,128,0.2)}
.filter-groups details>summary{display:flex;align-items:center;gap:8px;list-style:none;cursor:pointer;
  padding:8px 12px;font-size:12px;font-weight:600;letter-spacing:0.3px;color:var(--nord-side-fg);opacity:0.8;user-select:none}
.filter-groups details>summary::-webkit-details-marker{display:none}
.filter-groups details>summary::before{content:'';flex:none;width:6px;height:6px;margin:0 2px;
  border-right:1.5px solid currentColor;border-bottom:1.5px solid currentColor;transform:rotate(-45deg);transition:transform 0.15s}
.filter-groups details[open]>summary::before{transform:rotate(45deg)}
.filter-groups details>summary:hover{opacity:1}
.filter-groups details[open]>summary{opacity:1;color:var(--nord-frost1)}
.filter-group-title{flex:1}
.filter-groups details>:not(summary){padding:0 12px}
.filter-hint{font-size:11px;line-height:1.4;opacity:0.7;margin:-8px 0 10px}
.filter-badge{display:inline-block;min-width:18px;height:18px;line-height:18px;border-radius:9px;padding:0 5px;
  background:var(--nord-frost1);color:var(--nord-side-bg);font-size:10px;font-weight:700;text-align:center;pointer-events:none}

/* ── Sidebar: Tools tab ── */
.tools-pane{padding:10px 12px}
.tools-heading{font-size:11px;font-weight:700;margin:0 0 6px}
.tools-pane hr{margin:8px 0;border-color:rgba(255,255,255,0.12)}
.sidebar-tool-btn{display:block;width:100%!important;font-size:12px;padding:6px 12px;line-height:1.5;
  box-sizing:border-box;text-align:center;margin-bottom:6px}
.data-info{font-size:11px;opacity:0.75}

/* ── Active-filter chips (above the tab content) ── */
.filter-chip-row{display:flex;align-items:center;flex-wrap:wrap;gap:6px;min-height:36px;padding:8px 15px;margin-bottom:18px;
  background:var(--nord-bg1);border-top:2px solid var(--nord-frost2);border-bottom:1px solid var(--nord-bg2)}
.filter-chip-label{font-size:11px;opacity:0.7;margin-right:6px}
.filter-chip{display:inline-flex;align-items:center;border-radius:12px;overflow:hidden;font-size:11.5px;margin:2px 0;
  border:1px solid var(--nord-frost3)}
.filter-chip-key{background:var(--nord-frost3);color:rgba(255,255,255,0.9);padding:3px 7px;font-weight:600;letter-spacing:0.2px}
.filter-chip-val{background:var(--nord-frost2);color:#fff;padding:3px 10px 3px 7px}
.status-default-chip{display:inline-flex;align-items:center;border-radius:12px;font-size:11.5px;margin:2px 0;
  border:1px dashed rgba(128,128,128,0.7);padding:2px 9px;color:inherit;opacity:0.85}
.status-default-chip b{font-weight:600;margin-right:5px}
.reset-filters-btn{margin-left:8px;font-size:11px;padding:2px 8px}

/* ── Boxes ── */
.box{background:#fff;color:var(--nord-fg0);border-top-color:var(--nord-frost3)}
.box.box-solid.box-primary{border-color:var(--nord-frost3)}
.box.box-solid.box-primary>.box-header{background:var(--nord-frost3);color:#fff}
.box-intro{font-size:12px;font-style:italic;opacity:0.7;margin:0 0 8px}
.box-row-equal{display:flex;flex-wrap:wrap;align-items:stretch}
.box-row-equal>[class*='col-']{display:flex;min-width:0}
.box-row-equal .box{width:100%;min-width:0;overflow:hidden;display:flex;flex-direction:column}
.box-row-equal .box-body{min-width:0;overflow:hidden;flex:1 1 auto}
.box-row-equal .html-widget,.box-row-equal .plotly,.box-row-equal .js-plotly-plot,
.box-row-equal .plot-container{width:100%!important;max-width:100%!important;min-width:0!important}
.dash-download{margin:0 6px 8px 0}
.analytics-section-header{padding:6px 0 4px;margin:10px 0 14px;border-bottom:2px solid var(--nord-frost3);
  color:var(--nord-frost3);font-size:14px;font-weight:700;letter-spacing:0.2px}
.tab-header{display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:nowrap}
.tab-header h3{margin:0}
.tab-header-control{flex-shrink:0}
.tab-header-control .radio-inline{color:var(--nord-fg0)}
.tab-summary{font-size:12px;font-style:italic;opacity:0.7;margin:4px 0 8px}
.help-box{padding:60px 20px;text-align:center}
.help-box-icon{font-size:48px;margin-bottom:16px}
.help-box p.help-box-aside{color:var(--nord-muted);font-style:italic}
.help-box-compact{padding:42px 20px}
.help-box-compact .help-box-icon{font-size:42px;margin-bottom:14px}

/* ── Controls in the content area ── */
.irs--shiny .irs-bar{background:var(--nord-frost3);border-color:var(--nord-frost3)}
.irs--shiny .irs-handle{background:#fff;border:2px solid var(--nord-frost3)}
.irs--shiny .irs-single,.irs--shiny .irs-from,.irs--shiny .irs-to{background:var(--nord-frost3);color:#fff}
.irs--shiny .irs-line{background:var(--nord-bg2);border-color:var(--nord-bg2)}
.irs--shiny .irs-grid-text,.irs--shiny .irs-min,.irs--shiny .irs-max{color:var(--nord-fg2);background:transparent}
.modal-content{background:#fff;color:var(--nord-fg0);border:1px solid var(--nord-bg3)}
.modal-header{border-bottom:1px solid var(--nord-bg2)}
.modal-footer{border-top:1px solid var(--nord-bg2)}

/* ── Tables (DT) ── */
.dataTables_wrapper,.dataTables_info,.dataTables_length,.dataTables_filter,.dataTables_paginate{color:var(--nord-fg0)!important}
table.dataTable,table.dataTable tbody tr{background:#fff!important;color:var(--nord-fg0)}
table.dataTable.stripe tbody tr.odd,table.dataTable.display tbody tr.odd{background:#F7F8FA!important}
table.dataTable.hover tbody tr:hover,table.dataTable tbody tr:hover{background:#EEF1F5!important}
table.dataTable tbody td{border-top:1px solid var(--nord-bg1)}
table.dataTable thead th,table.dataTable thead td,
.dataTables_scrollHead,.dataTables_scrollHeadInner,.dataTables_scrollHead table thead th{
  background:var(--nord-bg1)!important;color:var(--nord-fg0);border-bottom:2px solid var(--nord-bg3)!important}
.dataTables_filter input,.dataTables_length select,.dataTables_wrapper thead input,.dataTables_wrapper thead select{
  background:#fff;color:var(--nord-fg0);border:1px solid var(--nord-bg3);border-radius:3px}
.dataTables_wrapper .dataTables_paginate .paginate_button{color:var(--nord-fg0)!important}
.dataTables_wrapper .dataTables_paginate .paginate_button.current,
.dataTables_wrapper .dataTables_paginate .paginate_button.current:hover{
  background:var(--nord-bg1)!important;color:var(--nord-fg0)!important;border:1px solid var(--nord-bg3)!important}

/* ── KPI cards ── */
.kpi-row{margin:0 -6px 4px}
.kpi-row>[class*='col-']{padding:0 6px}
.kpi-row-spaced{margin-bottom:16px}
.kpi-card{padding:14px 16px 12px;border-radius:6px;cursor:pointer;color:#fff;
  box-shadow:0 2px 10px rgba(0,0,0,0.3);transition:box-shadow 0.15s,transform 0.12s}
.kpi-card:hover{box-shadow:0 6px 18px rgba(0,0,0,0.4);transform:translateY(-2px)}
.kpi-icon{font-size:20px;margin-bottom:6px;color:rgba(255,255,255,0.8)}
.kpi-val{font-size:28px;font-weight:700;line-height:1;margin-bottom:4px;color:#fff}
.kpi-lbl{font-size:12px;font-weight:600;text-transform:uppercase;letter-spacing:0.6px;color:rgba(255,255,255,0.9)}
.kpi-hint{font-size:11px;opacity:0.55;text-align:right;margin:2px 0 14px;color:var(--nord-fg1)}

/* ── Overview: quick-start cards and example questions ── */
.qs-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:12px;margin-bottom:14px}
.qs-card{cursor:pointer;padding:18px 12px;border-radius:6px;text-align:center;height:100%;
  background:rgba(0,0,0,0.04);border:1px solid rgba(0,0,0,0.1);box-shadow:0 1px 3px rgba(0,0,0,0.08);
  transition:box-shadow 0.15s,transform 0.15s,background 0.15s}
.qs-card:hover{background:rgba(0,0,0,0.08);box-shadow:0 6px 20px rgba(0,0,0,0.15);transform:translateY(-3px)}
.qs-icon{font-size:22px;margin-bottom:8px;opacity:0.85}
.qs-card strong{display:block;font-size:13px;font-weight:600;margin-bottom:4px;letter-spacing:0.2px}
.qs-card p{font-size:12px;opacity:0.6;margin:0;line-height:1.4}
.example-q-panel{background:var(--nord-bg1);border-radius:8px;padding:14px 16px;margin-bottom:14px}
.preset-section-label{font-size:11px;opacity:0.6;text-transform:uppercase;letter-spacing:0.6px;margin-bottom:8px;color:var(--nord-fg1)}
.preset-btn{display:inline-block;margin:0 6px 4px 0;padding:5px 14px;border-radius:20px;font-size:12px;cursor:pointer;
  border:1px solid;background:transparent;transition:opacity 0.15s}
.preset-btn:hover{opacity:0.7}
.example-q-btn{display:block;width:100%;text-align:left;padding:10px 14px;margin:0 0 8px;border-radius:8px;font-size:13px;
  line-height:1.4;color:var(--nord-fg0);border-color:var(--nord-frost2);transition:background 0.15s,opacity 0.15s}
.example-q-btn:hover{opacity:0.8;background:rgba(128,128,128,0.08)}
.example-q-hint{display:block;font-size:11px;font-style:normal;opacity:0.6;margin-top:3px}
.no-data-banner{padding:40px;text-align:center}

/* ── Trial-detail modal and About tables ── */
.trial-table{font-size:12px;margin-bottom:14px}
.trial-table-last{margin-bottom:0}
.trial-ct{margin-bottom:12px}
.status-table{width:100%;border-collapse:collapse;font-size:13px}
.status-table th{background:var(--nord-frost3);color:#fff;padding:8px 12px;text-align:left}
.status-table td{padding:8px 12px;color:var(--nord-fg0);border-bottom:1px solid var(--nord-bg2);vertical-align:top}
.status-table tr:last-child td{border-bottom:none}
.status-table td.status-name{font-weight:700;white-space:nowrap}
.status-swatch{display:inline-block;width:10px;height:10px;border-radius:2px;margin-right:7px}
.status-defs{font-size:13px;column-count:2;column-gap:30px}
.status-defs dd{margin-bottom:6px}
.about-footer{opacity:0.5;font-style:italic}
.pipeline-report{margin:0 0 12px}
.pipeline-report>.btn{margin:0 6px 8px 0}
.pipeline-report-sections{display:flex;flex-wrap:wrap;align-items:center;gap:6px}
.pipeline-report-label{font-size:12px;opacity:0.7;margin-right:2px}
.content-wrapper a.pipeline-report-chip{display:inline-block;padding:2px 10px;border-radius:12px;font-size:12px;
  background:var(--nord-bg1);border:1px solid var(--nord-bg2);color:var(--nord-frost3);text-decoration:none}
.content-wrapper a.pipeline-report-chip:hover{background:var(--nord-bg2);color:var(--nord-fg0)}
.content-wrapper .pipeline-report .btn-primary,.content-wrapper .pipeline-report .btn-primary:hover{color:#fff}

/* ── Loading overlay (pure CSS, before Shiny and the theme load) ── */
#app-loading-overlay{position:fixed;top:0;left:0;width:100%;height:100%;z-index:99999;background:var(--nord-side-bg);
  display:flex;flex-direction:column;align-items:center;justify-content:center;transition:opacity 0.5s ease;
  font-family:'Source Sans Pro','Helvetica Neue',Arial,sans-serif}
#app-loading-overlay.fade-out{opacity:0;pointer-events:none}
.loading-title{font-size:20px;font-weight:700;color:var(--nord-side-fg);margin-bottom:6px;letter-spacing:0.3px}
.loading-sub{font-size:13px;color:var(--nord-frost2);margin-bottom:36px}
.loading-spinner{width:36px;height:36px;border:3px solid var(--nord-muted);border-top-color:var(--nord-frost3);
  border-radius:50%;animation:spin-loader 0.75s linear infinite}
@keyframes spin-loader{to{transform:rotate(360deg)}}

/* ── Small screens ── */
@media (max-width:1199px){#nav_subtitle{display:none!important}}
@media (max-width:767px){
  #testing_banner_li{display:none!important}
  #overview-kpi_strip .col-sm-3,#compliance-kpi_strip_compliance .col-sm-3{width:50%!important;float:left!important;padding:0 5px 10px!important}
  .kpi-card{padding:8px 10px 7px}
  .kpi-icon{font-size:14px;margin-bottom:3px}
  .kpi-val{font-size:20px}
  .kpi-lbl{font-size:10px;letter-spacing:0.3px}
  .skin-blue .main-header .logo{width:100%!important;float:none!important}
  .skin-blue .main-header .navbar{position:absolute!important;top:0!important;right:0!important;float:none!important;
    width:auto!important;min-height:0!important;background:transparent!important;margin:0!important}
  .skin-blue .main-header .navbar .sidebar-toggle{height:50px!important;padding:15px!important;color:inherit!important}
}
"

APP_CSS <- paste0(app_css_tokens(THEMES[["Nord Light"]]), APP_CSS_BODY)

# The header's click handlers: KPI cards -> input$vb_click, quick-start
# cards (.qs-card) -> input$nav_to_tab, preset and example-question buttons
# (.preset-btn) -> input$preset_click. The KPI card ids are literal here, so
# the cards keep those DOM ids.
CLICK_HANDLERS_JS <- "
                          $(document).on('click', '#kpi_total',     function() { Shiny.setInputValue('vb_click', '__reset__', {priority:'event'}); });
                          $(document).on('click', '#kpi_ongoing',   function() { Shiny.setInputValue('vb_click', 'Ongoing',   {priority:'event'}); });
                          $(document).on('click', '#kpi_completed', function() { Shiny.setInputValue('vb_click', 'Completed', {priority:'event'}); });
                          $(document).on('click', '#kpi_pip',       function() { Shiny.setInputValue('vb_click', '__pip__',   {priority:'event'}); });
                          $(document).on('click', '.qs-card', function() {
                            Shiny.setInputValue('nav_to_tab', $(this).data('tab'), {priority: 'event'});
                          });
                          $(document).on('click', '.preset-btn', function() {
                            Shiny.setInputValue('preset_click', $(this).data('preset'), {priority: 'event'});
                          });
                        "

# Password managers (Bitwarden, 1Password, LastPass) offer to fill the
# dashboard's search and filter boxes as if they were login fields. Each input
# is marked with the attributes those tools honour. selectize builds its text
# boxes after the page loads, and modules render more inputs later, so a
# MutationObserver marks those as they appear.
PASSWORD_MANAGER_IGNORE_JS <- "
  (function() {
    function mark(root) {
      if (!root.querySelectorAll) return;
      var els = root.matches && root.matches('input, textarea, select, form') ? [root] : [];
      els = els.concat(Array.prototype.slice.call(root.querySelectorAll('input, textarea, select, form')));
      els.forEach(function(el) {
        if (el.hasAttribute('data-bwignore')) return;
        el.setAttribute('data-bwignore', 'true');
        el.setAttribute('data-1p-ignore', 'true');
        el.setAttribute('data-lpignore', 'true');
        el.setAttribute('data-form-type', 'other');
        if (el.tagName !== 'FORM') el.setAttribute('autocomplete', 'off');
      });
    }
    document.addEventListener('DOMContentLoaded', function() {
      mark(document);
      new MutationObserver(function(muts) {
        muts.forEach(function(m) { m.addedNodes.forEach(function(n) { if (n.nodeType === 1) mark(n); }); });
      }).observe(document.body, { childList: true, subtree: true });
    });
  })();
"

# Hides the loading overlay after the first render cycle is idle (at least
# 0.9 s after it appeared), or after 4 s at the latest.
LOADING_OVERLAY_JS <- "
                        (function() {
                          var shownAt = Date.now();
                          var hidden = false;

                          function hideLoadingOverlay() {
                            if (hidden) return;
                            var ov = document.getElementById('app-loading-overlay');
                            if (!ov) return;

                            hidden = true;
                            document.documentElement.classList.add('app-ready');
                            ov.classList.add('fade-out');
                            setTimeout(function() {
                              ov.style.display = 'none';
                            }, 520);
                          }

                          function hideAfterInitialRender() {
                            var minVisibleMs = 900;
                            var remaining = Math.max(0, minVisibleMs - (Date.now() - shownAt));
                            setTimeout(hideLoadingOverlay, remaining);
                          }

                          $(document).one('shiny:idle', hideAfterInitialRender);
                          setTimeout(hideLoadingOverlay, 4000);
                        })();
                      "
