# Archived deploy scripts

`nightly_deploy.sh` and `nightly_deploy_docker.sh` deployed the dashboard to
shinyapps.io with `rsconnect::deployApp('deploy/')`. They were archived on
2026-12-17 and are kept for reference only.

Do not run them. They copy `app.R`, the report templates and the caches into
`deploy/` and nothing else, so the app they deploy cannot start: it also needs
`R/`, `curation_app/R/field_spec.R`, `config/population_by_year.csv` and the
label files in `data/`. Their paths also still assume they sit in
`nightly_update/`.

The dashboard is deployed by `../nightly_deploy_posit.sh`, which publishes to
the `deploy` branch; Posit Connect Cloud deploys from that branch.
