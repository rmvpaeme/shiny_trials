# Build config/population_by_year.csv from a Eurostat demo_pjan extract.
#
#   Rscript helper_scripts/build_population_by_year.R <demo_pjan.csv> [out.csv]
#
# Input: the SDMX-CSV download of demo_pjan (population on 1 January), sex = T,
# ages TOTAL and single years Y_LT1, Y1 ... Y17. The reanalysis keeps one at
# manuscript/reanalysis/data/demo_pjan.csv.
#
# Output, populations in THOUSANDS (the unit of EU_CHILD_POP in R/countries.R):
#   country, year, child_pop (ages 0-17), total_pop
# Country names match the dashboard's Member_state spelling.
suppressPackageStartupMessages({ library(dplyr); library(readr) })
args <- commandArgs(trailingOnly = TRUE)
if (!length(args)) stop("usage: build_population_by_year.R <demo_pjan.csv> [out.csv]")
out <- if (length(args) >= 2) args[2] else "config/population_by_year.csv"

GEO <- c(AT = "Austria", BE = "Belgium", BG = "Bulgaria", HR = "Croatia", CY = "Cyprus",
         CZ = "Czech Republic", DK = "Denmark", EE = "Estonia", FI = "Finland", FR = "France",
         DE = "Germany", EL = "Greece", HU = "Hungary", IE = "Ireland", IT = "Italy",
         LV = "Latvia", LT = "Lithuania", LU = "Luxembourg", MT = "Malta", NL = "Netherlands",
         PL = "Poland", PT = "Portugal", RO = "Romania", SK = "Slovakia", SI = "Slovenia",
         ES = "Spain", SE = "Sweden", NO = "Norway", IS = "Iceland", LI = "Liechtenstein",
         CH = "Switzerland", UK = "United Kingdom")
child_ages <- c("Y_LT1", paste0("Y", 1:17))

p <- read_csv(args[1], col_types = cols(.default = col_character())) %>%  # sex "T" would read as TRUE
  filter(sex == "T", geo %in% names(GEO)) %>%
  transmute(country = unname(GEO[geo]), year = as.integer(TIME_PERIOD), age, v = as.numeric(OBS_VALUE))
res <- p %>% group_by(country, year) %>%
  summarise(n_child_ages = sum(age %in% child_ages & !is.na(v)),
            child_pop = sum(v[age %in% child_ages], na.rm = TRUE) / 1000,
            total_pop = sum(v[age == "TOTAL"], na.rm = TRUE) / 1000, .groups = "drop") %>%
  # A year with missing single ages would undercount children: leave it NA.
  mutate(child_pop = if_else(n_child_ages == length(child_ages), round(child_pop, 1), NA_real_),
         total_pop = if_else(total_pop > 0, round(total_pop, 1), NA_real_)) %>%
  select(country, year, child_pop, total_pop) %>%
  arrange(country, year)
write_csv(res, out)
message(sprintf("Wrote %d country-years (%d countries, %d-%d) to %s",
                nrow(res), n_distinct(res$country), min(res$year), max(res$year), out))
