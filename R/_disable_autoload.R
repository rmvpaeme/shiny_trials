# Its presence stops Shiny from sourcing R/*.R by itself.
#
# Shiny (>= 1.5) loads every file in an app's R/ directory, alphabetically and
# before app.R, unless this file exists. That would run R/ files before app.R
# has attached its packages, and load them a second time when app.R sources
# them. The dashboard loads R/ explicitly, in order, through R/load_all.R.
#
# It must be bundled with the app (manifest.json); tests/manifest_lists_sources.R
# checks that it is. Its content is never run.
