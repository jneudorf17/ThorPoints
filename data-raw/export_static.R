# ---------------------------------------------------------------------------
# ThorPoints - export data for the static web version (site/)
#
# Run after data-raw/prepare_data.R, from the project folder:
#   Rscript data-raw/export_static.R
#
# Writes:
#   site/data/regions.json    NUTS 3 shapes with all region figures
#   site/data/countries.json  country outlines for the background map
#   site/data/missions/XX.csv    THOR mission records, one file per country
# ---------------------------------------------------------------------------

suppressPackageStartupMessages({
  library(sf)
  library(dplyr)
})

out <- "site/data"
dir.create(file.path(out, "missions"), recursive = TRUE, showWarnings = FALSE)
unlink(list.files(file.path(out, "missions"), full.names = TRUE))

regions  <- readRDS("data/regions.rds")
missions <- readRDS("data/missions.rds")

# ---- Regions ----------------------------------------------------------------
# Round numbers so the file stays small; dates become plain text.
r <- regions
r$thor_first_date <- format(r$thor_first_date)
r$thor_last_date  <- format(r$thor_last_date)
d0 <- st_drop_geometry(r)
num_cols <- names(d0)[vapply(d0, is.double, TRUE)]
for (v in num_cols) r[[v]] <- signif(r[[v]], 5)

# Simplify the shapes a little (500 m tolerance) to make the file lighter.
r <- st_transform(r, 3035) |>
  st_simplify(preserveTopology = TRUE, dTolerance = 500) |>
  st_transform(4326)

st_write(r, file.path(out, "regions.json"), driver = "GeoJSON", delete_dsn = TRUE, quiet = TRUE,
         layer_options = c("COORDINATE_PRECISION=4", "RFC7946=YES"))

# ---- Country outlines (for context around the regions) ----------------------
countries <- st_read(paste0(
  "https://gisco-services.ec.europa.eu/distribution/v2/countries/geojson/",
  "CNTR_RG_20M_2024_4326.geojson"), quiet = TRUE) |>
  select(id = CNTR_ID, name = NAME_ENGL)
sf_use_s2(FALSE)
countries <- suppressWarnings(suppressMessages(
  st_crop(countries, xmin = -30, ymin = 25, xmax = 50, ymax = 72)))
countries <- countries[!st_is_empty(countries), ]
st_write(countries, file.path(out, "countries.json"), driver = "GeoJSON", delete_dsn = TRUE,
         quiet = TRUE, layer_options = c("COORDINATE_PRECISION=3", "RFC7946=YES"))

# ---- Missions, split by country so the page loads only what it needs --------
m <- missions |>
  transmute(
    nuts_id,
    date     = format(date),
    place    = target_place,
    type     = target_type,
    force    = country_flying,
    aircraft = aircraft,
    tons     = round(tons, 1),
    lat      = round(lat, 4),
    lon      = round(lon, 4)
  ) |>
  arrange(nuts_id, date)
m$country <- substr(m$nuts_id, 1, 2)

for (cc in unique(m$country)) {
  write.csv(m[m$country == cc, setdiff(names(m), "country")],
            file.path(out, "missions", paste0(cc, ".csv")),
            row.names = FALSE, na = "", fileEncoding = "UTF-8")
}

message("Exported ", nrow(r), " regions, ", nrow(countries), " countries and ",
        nrow(m), " mission records in ", length(unique(m$country)), " files.")
