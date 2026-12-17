# ThorPoints

An interactive web app, built with R and Shiny, that puts **Allied bombing in the Second World War** next to **economic and social conditions today** for every small region in Europe.

Click a region on the map to see:

- **WWII bombing (THOR data):** how many mission records targeted it, how many tons of bombs were dropped, when the first and last raids happened, which air forces flew them and what was targeted. The individual target points also appear on the map.
- **Today (Eurostat data):** GDP per person, population, population density, 10-year population change, median age, old-age dependency and jobs per resident. Each figure is shown next to the country median and the region's percentile within Europe.
- **A comparison chart** that plots every region by a WWII measure against a modern measure, with the region you selected highlighted.

## Key terms

| Term | Meaning |
|---|---|
| **NUTS 3** | The EU's smallest standard statistical regions, such as a German *Kreis* or a French *département*. This app uses the 2024 boundaries, which cover 1,345 regions. |
| **THOR** | *Theater History of Operations Reports*, a US Department of Defense database of WWII air missions. Each row is one mission record with a target location. |
| **PPS** | *Purchasing Power Standard*: euros adjusted so that one unit buys the same amount in every country. |
| **Percentile** | The share of regions with a lower value. For example, 80% means the region is higher than 80 out of every 100 regions. |
| **Rank correlation** | A measure from −1 to +1 of whether regions that rank high on one measure also rank high on the other. 0 means there's no pattern. It does **not** prove cause and effect. |

## Data sources

- `data-raw/THOR_WWII_DATA_CLEAN.csv.gz`: the THOR WWII dataset (cleaned version, compressed).
- NUTS 3 boundaries: [Eurostat GISCO](https://ec.europa.eu/eurostat/web/gisco), `NUTS_RG_10M_2024_4326_LEVL_3`.
- Indicators from the [Eurostat API](https://ec.europa.eu/eurostat/web/main/data/web-services): `nama_10r_3gdp`, `demo_r_pjanaggr3`, `demo_r_d3dens`, `nama_10r_3empers` and `demo_r_pjanind3`. For each region the app uses the latest year with data.

## Project layout

```
app.R                      the Shiny app (map, region panel, chart, table)
data-raw/prepare_data.R    downloads and combines all the data
data-raw/THOR_...csv.gz    the THOR source data
data/regions.rds           prepared data: one row per region (made by the script)
data/missions.rds          prepared data: THOR records matched to regions
data-raw/export_static.R   exports the data for the static web version
site/                      the static web version (no R needed to view it)
```

## Running it on your own computer

1. Install [R](https://cran.r-project.org/) and, optionally, [RStudio](https://posit.co/download/rstudio-desktop/).
2. Install the R packages once:
   ```r
   install.packages(c("shiny", "bslib", "sf", "dplyr", "leaflet", "plotly", "DT"))
   ```
3. Open `app.R` in RStudio and click **Run App**, or run this from the project folder:
   ```r
   shiny::runApp(".")
   ```

The prepared data is already in `data/`, so step 3 works without an internet connection, apart from the background map tiles. Those come from OpenStreetMap and don't need an API key. To refresh the Eurostat figures, run `Rscript data-raw/prepare_data.R`.

## Putting it online (shinyapps.io)

The file `.github/workflows/deploy-shinyapps.yml` tells GitHub to publish the app to [shinyapps.io](https://www.shinyapps.io) every time `main` changes. It does nothing until these one-time settings are added:

1. Create a free account at shinyapps.io. The account name you choose becomes part of the web address: `https://ACCOUNT.shinyapps.io/ThorPoints/`.
2. On shinyapps.io, open **Account → Tokens**, click **Add Token**, then **Show** and **Show secret**. You'll need the token and the secret.
3. On GitHub, open this repository's **Settings → Secrets and variables → Actions**:
   - On the **Variables** tab, add `SHINYAPPS_ACCOUNT` with your account name.
   - On the **Secrets** tab, add `SHINYAPPS_TOKEN` and `SHINYAPPS_SECRET`.
4. Open the **Actions** tab, choose **Deploy to shinyapps.io**, then **Run workflow**. The first run takes about 10–15 minutes.

Anyone with the link can open an app on the free shinyapps.io plan, and the plan includes 25 hours of active use per month.

## Static web version (`site/`)

`site/` contains a version of the app that needs no R server. It's a single web page (`site/index.html`) that reads prepared data files from `site/data/`. It can be hosted anywhere that serves plain files, such as GitHub Pages, Netlify, Cloudflare Pages or a Claude artifact.

- To rebuild its data after changing `data/`, run `Rscript data-raw/export_static.R`.
- `.github/workflows/pages.yml` publishes `site/` to GitHub Pages whenever something in `site/` changes on `main`. GitHub Pages needs a public repository, or a paid GitHub plan for a private one, and **Settings → Pages → Source** set to **GitHub Actions**. The site is then at `https://jneudorf17.github.io/ThorPoints/`.
- To try it on your own computer, run `python3 -m http.server` inside `site/` and open http://localhost:8000.

## Things to keep in mind

- Of the 169,543 THOR records that have target coordinates, 113,049 fall inside a European NUTS 3 region. Most of the rest are in the Pacific, Asia or Africa. The United Kingdom isn't covered because the 2024 NUTS map no longer includes it.
- THOR coordinates are sometimes approximate or wrong. For example, some records list a target in one place but have coordinates in another. A region's totals are only as accurate as those coordinates.
- "Mission records" counts THOR rows. One raid can appear as several rows, for example one per bomber group.
- Some regions are missing a few Eurostat figures. These show as "no data" in the app and grey on the map.
