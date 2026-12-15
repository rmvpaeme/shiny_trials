# Countries: the known-country list and its lookup, map coordinates, the
# population denominators (EU_CHILD_POP, and POP_BY_YEAR read from the file
# the POP_BY_YEAR_PATH environment variable names, default
# config/population_by_year.csv), and the member-state cleaner
# prepare_trial_data() uses. No Shiny.

# ══════════════════════════════════════════════════════════════════════════════
# 3. COUNTRY CLEANING
# ══════════════════════════════════════════════════════════════════════════════

KNOWN_COUNTRIES <- c(
  "Austria","Belgium","Bulgaria","Croatia","Cyprus","Czech Republic","Czechia",
  "Denmark","Estonia","Finland","France","Germany","Greece","Hungary","Ireland",
  "Italy","Latvia","Lithuania","Luxembourg","Malta","Netherlands","Poland",
  "Portugal","Romania","Slovakia","Slovenia","Spain","Sweden","Norway","Iceland",
  "Liechtenstein","Switzerland","United Kingdom","Great Britain",
  "Albania","Algeria","Argentina","Armenia","Australia","Azerbaijan","Bangladesh",
  "Belarus","Bolivia","Bosnia and Herzegovina","Brazil","Canada","Chile","China",
  "Colombia","Cuba","Dominican Republic","Ecuador","Egypt","Ethiopia","Georgia",
  "Ghana","Guatemala","India","Indonesia","Iran","Iraq","Israel","Japan","Jordan",
  "Kazakhstan","Kenya","South Korea","Kuwait","Lebanon","Malaysia","Mexico",
  "Moldova","Mongolia","Montenegro","Morocco","Mozambique","Myanmar","Nepal",
  "New Zealand","Nigeria","North Macedonia","Pakistan","Panama","Paraguay","Peru",
  "Philippines","Qatar","Russia","Russian Federation","Rwanda","Saudi Arabia",
  "Senegal","Serbia","Singapore","South Africa","Sri Lanka","Taiwan","Tanzania",
  "Thailand","Tunisia","Turkey","Türkiye","Uganda","Ukraine",
  "United Arab Emirates","United States","Uruguay","Uzbekistan","Venezuela",
  "Vietnam","Zambia","Zimbabwe")

COUNTRY_COORDS <- data.frame(
  country = c(
    "Austria","Belgium","Bulgaria","Croatia","Cyprus","Czech Republic",
    "Denmark","Estonia","Finland","France","Germany","Greece","Hungary",
    "Ireland","Italy","Latvia","Lithuania","Luxembourg","Malta","Netherlands",
    "Poland","Portugal","Romania","Slovakia","Slovenia","Spain","Sweden",
    "Norway","Iceland","Liechtenstein","Switzerland","United Kingdom",
    "Albania","Algeria","Argentina","Armenia","Australia","Azerbaijan",
    "Bangladesh","Belarus","Bolivia","Bosnia and Herzegovina","Brazil",
    "Canada","Chile","China","Colombia","Cuba","Dominican Republic",
    "Ecuador","Egypt","Ethiopia","Georgia","Ghana","Guatemala","India",
    "Indonesia","Iran","Iraq","Israel","Japan","Jordan","Kazakhstan",
    "Kenya","South Korea","Kuwait","Lebanon","Malaysia","Mexico",
    "Moldova","Mongolia","Montenegro","Morocco","Mozambique","Myanmar",
    "Nepal","New Zealand","Nigeria","North Macedonia","Pakistan","Panama",
    "Paraguay","Peru","Philippines","Qatar","Russia","Rwanda","Saudi Arabia",
    "Senegal","Serbia","Singapore","South Africa","Sri Lanka","Taiwan",
    "Tanzania","Thailand","Tunisia","Turkey","Uganda","Ukraine",
    "United Arab Emirates","United States","Uruguay","Uzbekistan","Venezuela",
    "Vietnam","Zambia","Zimbabwe"
  ),
  lat = c(
    47.52, 50.50, 42.73, 45.10, 34.92, 49.82, 56.26, 58.60, 64.96, 46.23,
    51.17, 39.07, 47.16, 53.41, 42.50, 56.88, 55.17, 49.82, 35.94, 52.13,
    51.92, 39.40, 45.94, 48.67, 46.15, 40.46, 60.13,
    60.47, 64.96, 47.14, 46.82, 54.91,
    41.15, 28.03, -38.42, 40.07, -25.27, 40.14, 23.69, 53.71, -16.29,
    43.92, -14.24, 56.13, -35.68, 35.86,  4.57, 21.52, 18.74,  -1.83,
    26.82,  9.15, 42.32,  7.95, 15.78, 20.59,  -0.79, 32.43, 33.22, 31.05,
    36.20, 30.59, 48.02,  -0.02, 35.91, 29.37, 33.86,  4.21, 23.63, 47.41,
    46.86, 42.71, 31.79, -18.67, 16.87, 28.39, -40.90,  9.08, 41.61, 30.38,
     8.54, -23.44,  -9.19, 12.88, 25.35, 61.52,  -1.94, 23.90, 14.50, 44.02,
     1.35, -28.47,  7.87, 23.70,  -6.37, 15.87, 33.89, 38.96,  1.37, 48.38,
    24.47,  37.09, -32.52, 41.38,  8.00, 14.06, -13.13, -19.02
  ),
  lng = c(
    14.55,  4.47, 25.49, 15.20, 32.91, 15.47,  9.50, 25.01, 25.75,  2.21,
    10.45, 21.82, 19.50, -8.24, 12.57, 24.60, 23.88,  6.13, 14.38,  5.29,
    19.15, -8.22, 24.97, 19.70, 14.80, -3.75, 18.64,
     8.47,-18.49,  9.55,  8.23, -3.44,
    20.17,  1.66,-63.62, 45.04,133.78, 47.58, 90.36, 27.95,-63.59,
    17.56,-51.93,-106.35,-71.54,104.20,-74.30,-79.52,-69.97,-78.18,
    30.80, 40.49, 43.36, -1.02,-90.23, 78.96,113.92, 53.69, 43.68, 34.85,
   138.25, 36.24, 66.92, 37.91,127.77, 47.48, 35.86,109.70,-102.55, 28.37,
   103.84, 19.37, -7.09, 35.53, 95.96, 84.12,172.50,  8.68, 21.75, 69.35,
   -80.78,-58.44,-75.02,122.56, 51.18,105.32, 29.87, 45.08,-14.45, 21.01,
   103.82, 25.08, 80.77,120.96, 34.89,100.99,  9.54, 35.24, 32.29, 31.17,
    53.85,-95.71,-56.17, 64.59,-66.59,108.28, 27.85, 29.15
  ),
  stringsAsFactors = FALSE
)

# Population denominators in thousands.
# EU/EEA: Eurostat demo_pjan 2023. All others: UN WPP 2022 (0-14 + 3/5 of 15-19).
# Liechtenstein: no Eurostat 0-17 series -> NA (grey on map in per-million mode).
# Total population: Worldometer 2026, based on latest UN Population Division estimates.
EU_CHILD_POP <- data.frame(
  country = c(
    # EU-27
    "Austria","Belgium","Bulgaria","Croatia","Cyprus",
    "Czech Republic","Denmark","Estonia","Finland","France",
    "Germany","Greece","Hungary","Ireland","Italy",
    "Latvia","Lithuania","Luxembourg","Malta","Netherlands",
    "Poland","Portugal","Romania","Slovakia","Slovenia",
    "Spain","Sweden",
    # EEA / associated
    "Norway","Iceland","Liechtenstein","Switzerland","United Kingdom",
    # Rest of world (alphabetical)
    "Albania","Algeria","Argentina","Armenia","Australia","Azerbaijan",
    "Bangladesh","Belarus","Bolivia","Bosnia and Herzegovina","Brazil",
    "Canada","Chile","China","Colombia","Cuba","Dominican Republic",
    "Ecuador","Egypt","Ethiopia","Georgia","Ghana","Guatemala",
    "India","Indonesia","Iran","Iraq","Israel","Japan","Jordan",
    "Kazakhstan","Kenya","South Korea","Kuwait","Lebanon","Malaysia",
    "Mexico","Moldova","Mongolia","Montenegro","Morocco","Mozambique",
    "Myanmar","Nepal","New Zealand","Nigeria","North Macedonia",
    "Pakistan","Panama","Paraguay","Peru","Philippines","Qatar",
    "Russia","Rwanda","Saudi Arabia","Senegal","Serbia","Singapore",
    "South Africa","Sri Lanka","Taiwan","Tanzania","Thailand",
    "Tunisia","Turkey","Uganda","Ukraine","United Arab Emirates",
    "United States","Uruguay","Uzbekistan","Venezuela","Vietnam",
    "Zambia","Zimbabwe"
  ),
  child_pop = c(
    # EU-27 (Eurostat 2023, thousands)
    1530, 2404,  986,  694,  181,
    1907, 1179,  240, 1064,14088,
   14984, 1706, 1789, 1211, 9468,
     326,  484,  130,   94, 3369,
    6777, 1676, 3398, 1005,  360,
    7908, 2082,
    # EEA / associated
    1069,   79,   NA, 1572,13400,
    # Rest of world (UN WPP 2022, thousands, 0-17)
     530,12000,11500,  450, 5800, 2100,   # Albania..Azerbaijan
   47000, 1800, 3900,  500,58000,         # Bangladesh..Brazil
    7400, 3700,240000,13000, 2000, 3200,  # Canada..Dominican Republic
    4700,34000,50000,  850,11000, 6700,   # Ecuador..Guatemala
  451000,68000,20000,22000, 2700,17500, 3400,  # India..Jordan
    6500,23000, 7500, 1000, 1400, 8100,  # Kazakhstan..Malaysia
   40000,  640,  900,  120,11000,16000,  # Mexico..Mozambique
   14000, 9000, 1100,97000,  390,        # Myanmar..North Macedonia
  100000, 1100, 2300, 9500,33000,  500,  # Pakistan..Qatar
   32000, 7100, 9000, 7700, 1400,  900,  # Russia..Singapore
   20000, 4100, 3400,30000,11000,        # South Africa..Thailand
    3100,22000,24000, 6200, 1900,        # Tunisia..UAE
   74000,  900,11000, 9000,22000,        # United States..Vietnam
    9200, 7500                           # Zambia, Zimbabwe
  ),
  total_pop = c(
    # EU-27
     9107, 11775,  6668,  3822,  1382,
    10528,  6024,  1331,  5622, 66746,
    83644,  9897,  9586,  5357, 58926,
     1836,  2797,   687,   549, 18449,
    37843, 10395, 18801,  5451,  2115,
    47851, 10701,
    # EEA / associated
     5653,   402,    40,  9008, 69932,
    # Rest of world (Worldometer 2026, thousands)
     2751, 48028, 46004,  2931, 27227, 10455,
   177818,  8937, 12749,  3114,213563,
    40468, 19946,1412914, 53936, 10893, 11610,
    18445,120101,138902,  3805, 35698, 18968,
  1476626,287887, 93168, 48007,  9648,122428, 11590,
    21084, 58636, 51600,  5103,  5897, 36385,
   132998,  2961,  3557,   626, 38762, 36640,
    55185, 29629,  5287,242432,  1804,
   259300,  4626,  7095, 34922,117724,  3174,
   143394, 14890, 35166, 19367,  6642,  5906,
    65453, 23348, 23011, 72564, 71560,
    12415, 87926, 52761, 39536, 11575,
   349035,  3383, 37724, 28634,102177,
    22522, 17274
  ),
  stringsAsFactors = FALSE
)
EU_CHILD_POP$adult_pop <- with(EU_CHILD_POP, ifelse(
  !is.na(child_pop) & !is.na(total_pop) & total_pop > child_pop,
  total_pop - child_pop,
  NA_real_
))

# Year-specific EU/EEA populations (Eurostat demo_pjan, 1 January, thousands):
# rates use the population of each trial's own registration year, falling back
# to EU_CHILD_POP above for countries not in the table (flaw 14). Rebuild with
# helper_scripts/build_population_by_year.R.
POP_BY_YEAR <- tryCatch(
  read.csv(Sys.getenv("POP_BY_YEAR_PATH", unset = "config/population_by_year.csv"),
           stringsAsFactors = FALSE),
  error = function(e) {
    message("Population by year not found — per-million rates use the static snapshot: ", e$message)
    data.frame(country = character(), year = integer(), child_pop = numeric(), total_pop = numeric())
  })

COUNTRY_LOOKUP <- setNames(KNOWN_COUNTRIES, tolower(KNOWN_COUNTRIES))
COUNTRY_LOOKUP[c("uk","u.k.","great britain")] <- "United Kingdom"
COUNTRY_LOOKUP[c("us","usa","u.s.a.","united states of america")] <- "United States"
COUNTRY_LOOKUP["czechia"] <- "Czech Republic"
COUNTRY_LOOKUP[c("republic of korea","korea")] <- "South Korea"
COUNTRY_LOOKUP["russian federation"] <- "Russia"
COUNTRY_LOOKUP["türkiye"] <- "Turkey"

clean_member_state <- function(x) {
  sapply(x, function(val) {
    if (is.na(val) || val == "") return(NA_character_)
    parts <- unlist(str_split(val, " / |, "))
    parts <- str_trim(parts)
    parts <- parts[parts != "" & !is.na(parts)]
    if (length(parts) == 0) return(NA_character_)
    parts <- str_replace(parts, "^([A-Za-z][A-Za-z .]+?)\\s*-\\s+.*$", "\\1")
    parts <- str_trim(parts)
    is_junk <- str_detect(parts, "^\\d+$") | str_detect(parts, "^\\d+\\.\\d+$") |
      str_detect(parts, "\\d{4}-\\d{2}-\\d{2}") | str_detect(parts, "T\\d{2}:") |
      str_detect(parts, "^[0-9a-f]{8}-") | (nchar(parts) <= 1)
    parts <- parts[!is_junk]
    if (length(parts) == 0) return(NA_character_)
    resolved <- vapply(parts, function(p) {
      pl <- tolower(p)
      if (pl %in% names(COUNTRY_LOOKUP)) return(COUNTRY_LOOKUP[[pl]])
      for (cn in names(COUNTRY_LOOKUP))
        if (str_starts(pl, fixed(cn))) return(COUNTRY_LOOKUP[[cn]])
      NA_character_
    }, character(1), USE.NAMES = FALSE)
    resolved <- sort(unique(resolved[!is.na(resolved)]))
    if (length(resolved) == 0) NA_character_ else paste(resolved, collapse = " / ")
  }, USE.NAMES = FALSE)
}
