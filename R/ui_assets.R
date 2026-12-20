# The page's inline CSS and JavaScript, as constants.
#
# App layer (APP_LAYER_FILES). Moved verbatim from the ui in app.R, which
# includes them where they were (tags$style(HTML(...)), tags$script(HTML(...))).
# The strings are byte-identical to the old literals, leading whitespace
# included, so the page is unchanged. The theme's own CSS (fresh theme,
# supplement, the sidebar fix script) is in R/theme.R.

# Page colours before the theme stylesheet arrives, so the first paint is
# already the Nord Light shell (dark sidebar, light content), and the content
# hidden until the app is ready.
PRE_THEME_CSS <- "
    body,
    .content-wrapper,
    .right-side {
      background: #ECEFF4 !important;
      color: #2E3440 !important;
    }
    .skin-blue .main-header .logo,
    .main-header > .logo {
      background: #2E3440 !important;
      color: #D8DEE9 !important;
      font-weight: 700;
      font-size: 15px;
    }
    .skin-blue .main-header .navbar,
    .main-header .navbar {
      background: #ECEFF4 !important;
      color: #2E3440 !important;
    }
    body.skin-blue .main-sidebar,
    body.skin-blue .left-side,
    .skin-blue .main-sidebar,
    .skin-blue .left-side,
    body.skin-blue .sidebar,
    .skin-blue .sidebar,
    .sidebar-wrapper {
      background: #2E3440 !important;
      background-color: #2E3440 !important;
    }
    .skin-blue .sidebar-menu > li > a,
    .skin-blue .sidebar a {
      color: #D8DEE9 !important;
    }
    .skin-blue .sidebar-menu > li:hover > a,
    .skin-blue .sidebar-menu > li.active > a {
      color: #ECEFF4 !important;
      background: #3B4252 !important;
      background-color: #3B4252 !important;
      border-left-color: #88C0D0 !important;
    }
    .box {
      border-top-color: #5E81AC !important;
      background: #FFFFFF !important;
      color: #2E3440 !important;
    }
    .general-stat-split-row {
      display: flex;
      flex-wrap: wrap;
      align-items: stretch;
    }
    .general-stat-split-row > [class*='col-'] {
      display: flex;
      min-width: 0;
    }
    .general-stat-split-row .box {
      width: 100% !important;
      min-width: 0;
      overflow: hidden;
      display: flex;
      flex-direction: column;
    }
    .general-stat-split-row .box-body {
      min-width: 0;
      overflow: hidden;
      flex: 1 1 auto;
    }
    .general-stat-split-row .shiny-plot-output,
    .general-stat-split-row .html-widget,
    .general-stat-split-row .plotly,
    .general-stat-split-row .js-plotly-plot,
    .general-stat-split-row .plot-container {
      width: 100% !important;
      max-width: 100% !important;
      min-width: 0 !important;
    }
    .box.box-solid.box-primary > .box-header,
    .box.box-solid.box-info > .box-header,
    .box.box-solid.box-warning > .box-header,
    .box.box-solid.box-success > .box-header {
      background: #5E81AC !important;
      color: #FFFFFF !important;
    }
    .small-box,
    .kpi-card,
    .qs-card {
      transition: none;
    }
    html:not(.app-ready) body {
      background: #2E3440 !important;
    }
    html:not(.app-ready) .main-header,
    html:not(.app-ready) .main-sidebar,
    html:not(.app-ready) .left-side {
      visibility: hidden !important;
    }
    html:not(.app-ready) .content-wrapper,
    html:not(.app-ready) .right-side {
      background: #2E3440 !important;
    }
    html:not(.app-ready) .content-wrapper > .content > :not(#app-loading-overlay) {
      visibility: hidden !important;
    }
  "

# KPI cards, quick-start cards, the insight strip, and the preset and
# example-question buttons (in the header's <head>).
KPI_PRESET_CSS <- "
                          .kpi-card {
                            padding: 14px 16px 12px;
                            border-radius: 6px;
                            border-top: 3px solid;
                            cursor: pointer;
                            box-shadow: 0 2px 10px rgba(0,0,0,0.3);
                            transition: box-shadow 0.15s, transform 0.12s;
                          }
                          .kpi-card:hover { box-shadow: 0 6px 18px rgba(0,0,0,0.4); transform: translateY(-2px); }
                          .kpi-icon { font-size: 20px; margin-bottom: 6px; }
                          .kpi-val  { font-size: 28px; font-weight: 700; line-height: 1; margin-bottom: 4px; }
                          .kpi-lbl  { font-size: 12px; font-weight: 600; opacity: 0.85; text-transform: uppercase; letter-spacing: 0.6px; }
                          @media (max-width: 1199px) {
                            #nav_subtitle { display: none !important; }
                          }
                          @media (max-width: 767px) {
                            #testing_banner_li { display: none !important; }
                            #overview-kpi_strip .col-sm-3,
                            #compliance-kpi_strip_compliance .col-sm-3 { width: 50% !important; float: left !important; padding: 0 5px 10px !important; }
                            .kpi-card { padding: 8px 10px 7px; }
                            .kpi-icon { font-size: 14px; margin-bottom: 3px; }
                            .kpi-val  { font-size: 20px; }
                            .kpi-lbl  { font-size: 10px; letter-spacing: 0.3px; }
                            .skin-blue .main-header .logo, .main-header > .logo {
                              width: 100% !important; float: none !important;
                            }
                            .skin-blue .main-header .navbar, .main-header .navbar {
                              position: absolute !important; top: 0 !important; right: 0 !important;
                              float: none !important; width: auto !important;
                              min-height: 0 !important; background: transparent !important; margin: 0 !important;
                            }
                            .skin-blue .main-header .navbar .sidebar-toggle {
                              height: 50px !important; padding: 15px !important; color: inherit !important;
                            }
                          }
                          .qs-card {
                            cursor: pointer;
                            padding: 18px 12px;
                            border-radius: 6px;
                            border: 1px solid rgba(0,0,0,0.2);
                            background: rgba(0,0,0,0.12);
                            text-align: center;
                            box-shadow: 0 1px 4px rgba(0,0,0,0.15);
                            transition: box-shadow 0.15s, transform 0.15s, background 0.15s;
                            height: 100%;
                          }
                          .qs-card:hover {
                            background: rgba(0,0,0,0.22);
                            box-shadow: 0 6px 20px rgba(0,0,0,0.3);
                            transform: translateY(-3px);
                          }
                          .qs-icon { font-size: 22px; margin-bottom: 8px; opacity: 0.85; }
                          .qs-card strong { display: block; font-size: 13px; font-weight: 600; margin-bottom: 4px; letter-spacing: 0.2px; }
                          .qs-card p { font-size: 12px; opacity: 0.6; margin: 0; line-height: 1.4; }
                          .qs-grid {
                            display: grid;
                            grid-template-columns: repeat(auto-fill, minmax(150px, 1fr));
                            gap: 12px;
                            margin-bottom: 14px;
                          }
                          .insight-strip {
                            display: flex;
                            align-items: stretch;
                            padding: 14px 4px;
                            margin-bottom: 10px;
                          }
                          .insight-stat {
                            flex: 1;
                            display: flex;
                            align-items: baseline;
                            gap: 8px;
                          }
                          .insight-val { font-size: 26px; font-weight: 700; line-height: 1; }
                          .insight-lbl { font-size: 12px; opacity: 0.65; }
                          .insight-divider {
                            width: 1px;
                            height: 32px;
                            background: rgba(255,255,255,0.1);
                            margin: 0 24px;
                          }
                          .preset-btn {
                            display: inline-block;
                            margin: 0 6px 4px 0;
                            padding: 5px 14px;
                            border-radius: 20px;
                            font-size: 12px;
                            cursor: pointer;
                            border: 1px solid;
                            background: transparent;
                            transition: opacity 0.15s;
                          }
                          .preset-btn:hover { opacity: 0.7; }
                          .example-q-btn {
                            display: block;
                            width: 100%;
                            text-align: left;
                            padding: 10px 14px;
                            margin: 0 0 8px 0;
                            border-radius: 8px;
                            font-size: 13px;

                            cursor: pointer;
                            border: 1px solid;
                            background: transparent;
                            transition: background 0.15s, opacity 0.15s;
                            line-height: 1.4;
                          }
                          .example-q-btn:hover { opacity: 0.8; background: rgba(128,128,128,0.08); }
                          .example-q-hint {
                            display: block;
                            font-size: 11px;
                            font-style: normal;
                            opacity: 0.6;
                            margin-top: 3px;
                          }
                          .preset-section-label {
                            font-size: 11px;
                            opacity: 0.6;
                            text-transform: uppercase;
                            letter-spacing: 0.6px;
                            margin-bottom: 8px;
                          }

                        "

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

# The loading overlay, shown in pure CSS before Shiny and the theme load.
LOADING_OVERLAY_CSS <- "
                        #app-loading-overlay {
                          position: fixed; top: 0; left: 0;
                          width: 100%; height: 100%;
                          z-index: 99999;
                          background: #2E3440;
                          display: flex;
                          flex-direction: column;
                          align-items: center;
                          justify-content: center;
                          transition: opacity 0.5s ease;
                          font-family: 'Source Sans Pro', 'Helvetica Neue', Arial, sans-serif;
                        }
                        #app-loading-overlay.fade-out { opacity: 0; pointer-events: none; }
                        .loading-title {
                          font-size: 20px; font-weight: 700;
                          color: #D8DEE9; margin-bottom: 6px; letter-spacing: 0.3px;
                        }
                        .loading-sub {
                          font-size: 13px; color: #81A1C1; margin-bottom: 36px;
                        }
                        .loading-spinner {
                          width: 36px; height: 36px;
                          border: 3px solid #4C566A;
                          border-top-color: #5E81AC;
                          border-radius: 50%;
                          animation: spin-loader 0.75s linear infinite;
                        }
                        @keyframes spin-loader { to { transform: rotate(360deg); } }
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

# Active-filter chips, the trial count bar, the sidebar tabset, the
# collapsible filter groups, the tool buttons and the filter count badges.
FILTER_SIDEBAR_CSS <- "
                        @media (max-width: 768px) {
                          .small-box { min-width: calc(50% - 20px); max-width: calc(50% - 20px); }
                        }
                        @media (max-width: 480px) {
                          .small-box { min-width: 100%; max-width: 100%; }
                        }
                        .analytics-section-header { padding: 6px 0 4px; border-bottom: 2px solid #3c8dbc; margin: 10px 0 14px; color: #3c8dbc; font-size:14px; font-weight:700; letter-spacing:.2px; }
                        .filter-chip-row { padding: 8px 15px; background: #eaf2fb; border-top: 2px solid #3c8dbc; border-bottom: 1px solid #c8dff0; margin-bottom: 18px; min-height: 36px; display:flex; align-items:center; flex-wrap:wrap; gap:6px; }
                        .filter-chip { display:inline-flex; align-items:center; border-radius:12px; overflow:hidden; font-size:11.5px; margin:2px 0; gap:0; border: 1px solid #2d7aaa; }
                        .filter-chip-key { background:#2d7aaa; color:rgba(255,255,255,0.85); padding:3px 7px; font-weight:600; letter-spacing:0.2px; }
                        .filter-chip-val { background:#3c8dbc; color:#fff; padding:3px 10px 3px 7px; }
                        /* ── Trial count bar ── */
                        .trial-count-bar { padding: 6px 15px; display:flex; align-items:baseline; gap:2px; border-top: 1px solid rgba(128,128,128,0.2); }
                        .trial-count-n { font-size:18px; font-weight:700; color:#3c8dbc; line-height:1; }
                        .trial-count-sep { font-size:13px; opacity:0.4; }
                        .trial-count-tot { font-size:13px; opacity:0.5; }
                        .trial-count-lbl { font-size:11px; opacity:0.5; margin-left:2px; }
                        .trial-count-note { padding: 0 15px 6px; font-size:11px; line-height:1.35; opacity:0.75; }
                        .trial-count-note a { text-decoration:underline; cursor:pointer; }
                        /* Default-state chip: own class names so the theme overrides on .filter-chip* do not restyle it */
                        .status-default-chip { display:inline-flex; align-items:center; border-radius:12px; font-size:11.5px; margin:2px 0; border:1px dashed rgba(128,128,128,0.7); padding:2px 9px; color:inherit; opacity:0.85; }
                        .status-default-chip b { font-weight:600; margin-right:5px; }
                        /* ── Sidebar tabset ── */
                        .sidebar-tabset { margin-top: 8px; }
                        .sidebar-tabset .nav-tabs { border-bottom: 1px solid rgba(255,255,255,0.15); display: flex; }
                        .sidebar-tabset .nav-tabs > li { flex: 1; text-align: center; }
                        .sidebar-tabset .nav-tabs > li > a { color: inherit !important; border-radius: 0; border: none !important; padding: 8px 0; font-size: 12px; font-weight: 600; letter-spacing: 0.3px; opacity: 0.6; background: transparent !important; }
                        .sidebar-tabset .nav-tabs > li.active > a, .sidebar-tabset .nav-tabs > li.active > a:focus, .sidebar-tabset .nav-tabs > li.active > a:hover { opacity: 1; border-bottom: 2px solid #3c8dbc !important; background: transparent !important; color: #3c8dbc !important; }
                        .sidebar-tabset .nav-tabs > li > a:hover { opacity: 0.9; background: rgba(255,255,255,0.05) !important; }
                        .sidebar-tabset .tab-content { overflow-y: visible; }
                        .sidebar-tabset .tab-pane { padding-top: 6px; }
                        /* ── Collapsible filter groups ── */
                        .filter-groups details { border-bottom: 1px solid rgba(128,128,128,0.2); }
                        .filter-groups details summary { cursor: pointer; padding: 8px 12px; font-size: 12px; font-weight: 600; letter-spacing: 0.3px; opacity: 0.75; user-select: none; }
                        .filter-groups details summary:hover { opacity: 1; }
                        .filter-groups details > :not(summary) { padding: 0 12px; }
                        .filter-groups details[open] > summary { opacity: 1; color: #3c8dbc; }
                        .filter-groups > .shiny-input-container { padding: 0 12px; }
                        .age-group-hint { font-size:11px; opacity:0.7; margin:-8px 12px 8px; line-height:1.4; padding-bottom:8px; border-bottom:1px solid rgba(128,128,128,0.2); }
                        /* ── Compact tool buttons ── */
                        .sidebar-tool-btn { width: 100%; padding: 4px 6px; font-size: 11px; }
                        /* ── Save / Load buttons ── */
                        .sidebar-tool-btn { display:block; width:100% !important; font-size:12px !important; padding:6px 12px !important; line-height:1.5 !important; box-sizing:border-box; text-align:center; margin-bottom:6px; }
                        /* ── Filter group count badges ── */
                        .filter-badge { display:inline-block; min-width:18px; height:18px; line-height:18px; border-radius:9px; background:#3c8dbc; color:#fff; font-size:10px; font-weight:700; text-align:center; padding:0 5px; pointer-events:none; }
                      "
