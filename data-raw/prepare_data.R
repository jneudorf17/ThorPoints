# ---------------------------------------------------------------------------
# ThorPoints - data preparation
#
# Run this once (from the project folder) to build the files the app uses:
#   Rscript data-raw/prepare_data.R
#
# It does four things:
#   1. Downloads the NUTS 3 region boundaries (2024 version) from Eurostat GISCO.
#   2. Downloads modern economic and social indicators from the Eurostat API.
#   3. Reads the THOR WWII bombing data and finds which NUTS 3 region each
#      target point falls inside.
#   4. Saves two files into data/:
#        regions.rds  - one row per NUTS 3 region (map shape + all numbers)
#        missions.rds - one row per THOR mission record inside a region
# ---------------------------------------------------------------------------

suppressPackageStartupMessages({
  library(sf)
  library(dplyr)
})

dir.create("data", showWarnings = FALSE)
options(timeout = 600)

# ---- 1. NUTS 3 boundaries ---------------------------------------------------
nuts_url <- paste0(
  "https://gisco-services.ec.europa.eu/distribution/v2/nuts/geojson/",
  "NUTS_RG_10M_2024_4326_LEVL_3.geojson"
)
message("Downloading NUTS 3 boundaries ...")
nuts <- st_read(nuts_url, quiet = TRUE) |>
  select(nuts_id = NUTS_ID, country = CNTR_CODE, name = NAME_LATN)

# Area in square kilometres (using an equal-area projection for Europe)
nuts$area_km2 <- as.numeric(st_area(st_transform(nuts, 3035))) / 1e6

# ---- 2. Eurostat indicators -------------------------------------------------
# Each call asks the Eurostat SDMX API for one data series in CSV form.
eurostat <- function(dataset, key, start = 2014) {
  url <- sprintf(
    paste0("https://ec.europa.eu/eurostat/api/dissemination/sdmx/2.1/data/",
           "%s/%s?format=SDMX-CSV&startPeriod=%s"),
    dataset, key, start
  )
  message("Downloading ", dataset, " ", key, " ...")
  d <- read.csv(url, stringsAsFactors = FALSE)
  d <- d[!is.na(d$OBS_VALUE), ]
  d$TIME_PERIOD <- as.integer(d$TIME_PERIOD)
  d
}

# Keep the most recent year that has a value, separately for each region.
latest <- function(d, value_name) {
  d |>
    group_by(geo) |>
    slice_max(TIME_PERIOD, n = 1, with_ties = FALSE) |>
    ungroup() |>
    transmute(nuts_id = geo,
              !!value_name := OBS_VALUE,
              !!paste0(value_name, "_year") := TIME_PERIOD)
}

gdp_pps <- eurostat("nama_10r_3gdp", "A.PPS_EU27_2020_HAB.") |> latest("gdp_pps_hab")
gdp_eur <- eurostat("nama_10r_3gdp", "A.EUR_HAB.")          |> latest("gdp_eur_hab")
dens    <- eurostat("demo_r_d3dens", "A.PER_KM2.")          |> latest("pop_density")
emp     <- eurostat("nama_10r_3empers", "A.THS.EMP.TOTAL.") |> latest("employment_ths")
pop_all <- eurostat("demo_r_pjanaggr3", "A.NR.T.TOTAL.")
pop     <- pop_all |> latest("population")
ind     <- eurostat("demo_r_pjanind3", "A.MEDAGEPOP+OLDDEP1..")
med_age <- ind |> filter(indic_de == "MEDAGEPOP") |> latest("median_age")
old_dep <- ind |> filter(indic_de == "OLDDEP1")   |> latest("old_age_dependency")

# Population change over roughly ten years (latest year vs ten years earlier)
pop_change <- pop_all |>
  group_by(geo) |>
  filter(any(TIME_PERIOD == max(TIME_PERIOD) - 10)) |>
  summarise(pop_change_10y = 100 * (OBS_VALUE[TIME_PERIOD == max(TIME_PERIOD)] /
                                    OBS_VALUE[TIME_PERIOD == max(TIME_PERIOD) - 10] - 1),
            .groups = "drop") |>
  rename(nuts_id = geo)

# ---- 3. THOR mission data ---------------------------------------------------
message("Reading THOR data ...")
thor <- read.csv(gzfile("data-raw/THOR_WWII_DATA_CLEAN.csv.gz"),
                 stringsAsFactors = FALSE, encoding = "latin1")

missions <- thor |>
  transmute(
    wwii_id        = WWII_ID,
    date           = as.Date(MSNDATE, format = "%m/%d/%Y"),
    theater        = THEATER,
    country_flying = ifelse(COUNTRY_FLYING_MISSION == "", "Unknown",
                            COUNTRY_FLYING_MISSION),
    target_country = TGT_COUNTRY,
    target_place   = TGT_LOCATION,
    target_type    = TGT_TYPE,
    target_industry = TGT_INDUSTRY,
    aircraft       = AIRCRAFT_NAME,
    aircraft_attacking = suppressWarnings(as.numeric(AC_ATTACKING)),
    tons           = suppressWarnings(as.numeric(TOTAL_TONS)),
    lat            = suppressWarnings(as.numeric(LATITUDE)),
    lon            = suppressWarnings(as.numeric(LONGITUDE))
  ) |>
  filter(!is.na(lat), !is.na(lon))

# Turn the coordinates into map points and find the region each one is in.
pts <- st_as_sf(missions, coords = c("lon", "lat"), crs = 4326, remove = FALSE)
pts <- st_join(st_transform(pts, 3035),
               st_transform(select(nuts, nuts_id), 3035),
               join = st_within, left = FALSE)
missions_in <- st_drop_geometry(pts)
message(nrow(missions_in), " of ", nrow(missions),
        " THOR records with coordinates fall inside a NUTS 3 region.")

thor_summary <- missions_in |>
  group_by(nuts_id) |>
  summarise(
    thor_missions   = n(),
    thor_tons       = sum(tons, na.rm = TRUE),
    thor_aircraft   = sum(aircraft_attacking, na.rm = TRUE),
    thor_first_date = min(date, na.rm = TRUE),
    thor_last_date  = max(date, na.rm = TRUE),
    .groups = "drop"
  )

# ---- 4. Combine and save ----------------------------------------------------
regions <- nuts |>
  left_join(thor_summary, by = "nuts_id") |>
  mutate(
    thor_missions = coalesce(thor_missions, 0L),
    thor_tons     = coalesce(thor_tons, 0),
    thor_aircraft = coalesce(thor_aircraft, 0),
    thor_tons_per_100km2     = 100 * thor_tons / area_km2,
    thor_missions_per_100km2 = 100 * thor_missions / area_km2
  ) |>
  left_join(gdp_pps, by = "nuts_id") |>
  left_join(gdp_eur, by = "nuts_id") |>
  left_join(pop, by = "nuts_id") |>
  left_join(dens, by = "nuts_id") |>
  left_join(emp, by = "nuts_id") |>
  left_join(med_age, by = "nuts_id") |>
  left_join(old_dep, by = "nuts_id") |>
  left_join(pop_change, by = "nuts_id") |>
  mutate(jobs_per_100_residents = ifelse(population > 0,
                                         100 * employment_ths * 1000 / population,
                                         NA))

saveRDS(regions, "data/regions.rds")
saveRDS(missions_in, "data/missions.rds", compress = "xz")
message("Saved data/regions.rds (", nrow(regions), " regions) and ",
        "data/missions.rds (", nrow(missions_in), " mission records).")
