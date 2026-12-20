# ============================================================================
# Dockerfile — EU Paediatric Clinical Trials Dashboard
#
# Two-stage build:
#   Stage 1 (builder): system deps + R packages (cached layer)
#   Stage 2 (app):     copy code + launch config
#
# Usage:
#   docker build -t shiny_trials --platform linux/x86_64 .
#   docker tag  shiny_trials rmvpaeme/shiny_trials:0.2.1
#   docker push rmvpaeme/shiny_trials:0.2.1
#   docker run -p 3838:3838 -v $(pwd)/data:/app/data pediatric-trials
# ============================================================================

FROM rocker/shiny:4.4.1 AS builder

LABEL maintainer="Ruben Van Paemel"
LABEL description="EU Paediatric Clinical Trials Dashboard (EUCTR + CTIS)"

# ── System dependencies ─────────────────────────────────────────────────────
RUN apt-get update && apt-get install -y --no-install-recommends \
    libcurl4-openssl-dev \
    libssl-dev \
    libxml2-dev \
    libsqlite3-dev \
    libfontconfig1-dev \
    libfreetype6-dev \
    libpng-dev \
    libtiff5-dev \
    libjpeg-dev \
    libjq-dev \
    libharfbuzz-dev \
    libfribidi-dev \
    zlib1g-dev \
    # Node.js for ctrdata EUCTR scraping
    nodejs \
    npm \
    # Headless Chrome for ctrdata CTIS
    chromium-bsu \
    # curl for healthcheck
    curl \
    # PDF report generation
    pandoc \
    texlive-xetex \
    texlive-latex-base \
    texlive-latex-recommended \
    texlive-latex-extra \
    texlive-fonts-recommended \
    lmodern \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# Tell ctrdata / chromote where to find the browser
ENV CHROMOTE_CHROME=/usr/bin/chromium

# ── Install R packages (in dependency order for Docker cache) ───────────────

# Core infrastructure
RUN R -e 'install.packages(c( \
    "nodbi", "RSQLite", "DBI" \
  ), repos = "https://cloud.r-project.org/")'

# curation_app/export.R reads reviewer decisions out of Postgres inside the
# nightly. libpq-dev is the build dependency RPostgres needs; without it the
# install succeeds at the apt layer and fails at compile, which reads as a
# missing package much later.
RUN apt-get update && apt-get install -y --no-install-recommends libpq-dev \
  && rm -rf /var/lib/apt/lists/*
RUN R -e 'install.packages(c("RPostgres", "sodium"), repos = "https://cloud.r-project.org/")'

# Shiny + dashboard
RUN R -e 'install.packages(c( \
    "shiny", "shinydashboard", "shinycssloaders", "htmltools", "httpuv", "eulerr"  \
  ), repos = "https://cloud.r-project.org/")'

# Data wrangling
RUN R -e 'install.packages(c( \
    "dplyr", "tidyr", "stringr", "lubridate", "readr", "purrr", "rsconnect" \
  ), repos = "https://cloud.r-project.org/")'

# Visualisation
RUN R -e 'install.packages(c( \
    "ggplot2", "plotly", "DT", "eulerr", "leaflet" \
  ), repos = "https://cloud.r-project.org/")'

# Export + PDF report
RUN R -e 'install.packages(c("writexl", "rmarkdown", "scales"), repos = "https://cloud.r-project.org/")'

# ctrdata (install last — most likely to need updates)
RUN R -e 'install.packages(c("nodbi", "jqr"), repos = "https://cloud.r-project.org/")'
RUN R -e 'install.packages("ctrdata", repos = "https://cloud.r-project.org/")'

# ── Application stage ───────────────────────────────────────────────────────
FROM builder AS app

RUN mkdir -p /app/data
WORKDIR /app

# Copy application files
COPY app.R           /app/app.R
# The data and app layers app.R sources (R/load_all.R), and the field spec
# R/config.R sources; without either the app stops at startup.
COPY R/              /app/R/
COPY curation_app/R/field_spec.R /app/curation_app/R/field_spec.R
# Without it the per-million rates silently fall back to EU_CHILD_POP.
COPY config/population_by_year.csv /app/config/population_by_year.csv
COPY rmarkdown/      /app/rmarkdown/
COPY preprocessing_report/ /app/preprocessing_report/
COPY update_data.R   /app/update_data.R
COPY rebuild_cache.R /app/rebuild_cache.R

# Environment variables for DB path (overridable at runtime)
ENV DB_PATH=/app/data/pediatric_trials.sqlite
ENV DB_COLLECTION=trials
ENV CACHE_PATH=/app/data/pediatric_trials_cache.rds

# ── Wrapper script for update_data.R (reads env vars) ──────────────────────
# ── Wrapper script for update_data.R (reads env vars) ──────────────────────
RUN cat > /app/update_wrapper.R <<'REOF'
db_path <- Sys.getenv("DB_PATH", "/app/data/pediatric_trials.sqlite")
db_coll <- Sys.getenv("DB_COLLECTION", "trials")
assign("DB_PATH", db_path, envir = .GlobalEnv)
assign("DB_COLLECTION", db_coll, envir = .GlobalEnv)

source("/app/update_data.R")
REOF

# ── Startup script ─────────────────────────────────────────────────────────
RUN cat > /app/start.sh <<'EOF'
#!/bin/bash
set -e

export DB_PATH="${DB_PATH:-/app/data/pediatric_trials.sqlite}"
export DB_COLLECTION="${DB_COLLECTION:-trials}"
export CACHE_PATH="${CACHE_PATH:-/app/data/pediatric_trials_cache.rds}"

echo "============================================"
echo " EU Paediatric Clinical Trials Dashboard"
echo "============================================"
echo " DB_PATH:    ${DB_PATH}"
echo " CACHE_PATH: ${CACHE_PATH}"
echo ""

if [ -f "${DB_PATH}" ]; then
    SIZE=$(du -h "${DB_PATH}" | cut -f1)
    echo " Database found: ${SIZE}"
else
    echo " No database found."
    echo " Use the Update button in the app, or run:"
    echo "   docker exec <id> Rscript /app/update_wrapper.R"
fi

echo ""
echo " Starting Shiny on port 3838..."
echo "============================================"

exec R -e "
  Sys.setenv(
    DB_PATH       = '${DB_PATH}',
    DB_COLLECTION = '${DB_COLLECTION}',
    CACHE_PATH    = '${CACHE_PATH}'
  );
  options(shiny.port = 3838, shiny.host = '0.0.0.0');
  shiny::runApp('/app/app.R')
"
EOF
RUN chmod +x /app/start.sh

# ── Expose port and healthcheck ────────────────────────────────────────────
EXPOSE 3838

HEALTHCHECK --interval=60s --timeout=10s --start-period=30s --retries=3 \
  CMD curl -f http://localhost:3838/ || exit 1

CMD ["/app/start.sh"]
