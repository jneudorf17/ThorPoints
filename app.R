# ---------------------------------------------------------------------------
# ThorPoints - an interactive map comparing WWII Allied bombing (THOR data)
# with modern economic and social indicators for every NUTS 3 region.
#
# Start it from the project folder with:
#   Rscript -e 'shiny::runApp(".")'
# (or open this file in RStudio and press "Run App").
#
# The app reads data/regions.rds and data/missions.rds, which are built by
# data-raw/prepare_data.R.
# ---------------------------------------------------------------------------

suppressPackageStartupMessages({
  library(shiny)
  library(bslib)
  library(sf)
  library(dplyr)
  library(leaflet)
  library(plotly)
  library(DT)
})

regions  <- readRDS("data/regions.rds")
missions <- readRDS("data/missions.rds")
regions_df <- st_drop_geometry(regions)

# ---- Variables the user can pick --------------------------------------------
# `log = TRUE` means values are very uneven (a few huge, many small), so the
# map colours and scatter plot use a logarithmic scale to keep detail visible.
thor_vars <- list(
  thor_tons            = list(label = "Bomb tonnage dropped (tons)", log = TRUE, digits = 0),
  thor_missions        = list(label = "Mission records", log = TRUE, digits = 0),
  thor_tons_per_100km2 = list(label = "Tons per 100 km\u00b2", log = TRUE, digits = 1),
  thor_missions_per_100km2 = list(label = "Mission records per 100 km\u00b2", log = TRUE, digits = 2)
)
modern_vars <- list(
  gdp_pps_hab        = list(label = "GDP per person (PPS)", log = FALSE, digits = 0,
                            note = "Purchasing power standard: euros adjusted for local prices"),
  gdp_eur_hab        = list(label = "GDP per person (\u20ac)", log = FALSE, digits = 0, note = ""),
  population         = list(label = "Population", log = TRUE, digits = 0, note = ""),
  pop_density        = list(label = "Population density (people per km\u00b2)", log = TRUE, digits = 1, note = ""),
  pop_change_10y     = list(label = "Population change over 10 years (%)", log = FALSE, digits = 1, note = ""),
  median_age         = list(label = "Median age (years)", log = FALSE, digits = 1, note = ""),
  old_age_dependency = list(label = "Old-age dependency ratio (%)", log = FALSE, digits = 1,
                            note = "People aged 65+ per 100 people aged 15-64"),
  jobs_per_100_residents = list(label = "Jobs per 100 residents", log = FALSE, digits = 1,
                                note = "Jobs located in the region divided by people living there")
)
all_vars <- c(thor_vars, modern_vars)
choices  <- function(v) setNames(names(v), vapply(v, `[[`, "", "label"))

fmt <- function(x, digits = 0) {
  ifelse(is.na(x), "no data", formatC(x, format = "f", digits = digits, big.mark = ","))
}

# Percentile: the share of regions with a lower value (0 = lowest, 100 = highest)
pct_rank <- function(values, x) {
  v <- values[!is.na(values)]
  if (is.na(x) || length(v) == 0) return(NA)
  round(100 * mean(v < x))
}

# ---- User interface ---------------------------------------------------------
ui <- page_sidebar(
  title = "ThorPoints \u2014 WWII Allied bombing and today's European regions",
  theme = bs_theme(version = 5, bootswatch = "flatly"),
  sidebar = sidebar(
    width = 320,
    selectInput("map_var", "Colour the map by",
                choices = list("WWII bombing (THOR)" = choices(thor_vars),
                               "Today (Eurostat)" = choices(modern_vars)),
                selected = "thor_tons"),
    hr(),
    strong("Compare"),
    selectInput("x_var", "WWII measure (horizontal axis)",
                choices = choices(thor_vars), selected = "thor_tons_per_100km2"),
    selectInput("y_var", "Modern measure (vertical axis)",
                choices = choices(modern_vars), selected = "gdp_pps_hab"),
    checkboxInput("only_bombed", "Only include regions with recorded missions", TRUE),
    hr(),
    helpText("Click any region on the map to see its details. ",
             "Bombing records are placed in regions using the target ",
             "coordinates in THOR. Modern figures are the latest year ",
             "Eurostat has for each region.")
  ),
  layout_columns(
    col_widths = c(7, 5),
    card(full_screen = TRUE,
         card_header("Map of NUTS 3 regions"),
         leafletOutput("map", height = 560)),
    card(full_screen = TRUE,
         card_header(textOutput("region_title", inline = TRUE)),
         uiOutput("region_details"))
  ),
  layout_columns(
    col_widths = c(6, 6),
    card(full_screen = TRUE,
         card_header("WWII bombing vs. today, across all regions"),
         plotlyOutput("scatter", height = 400),
         uiOutput("correlation_text")),
    card(full_screen = TRUE,
         card_header("Mission records in the selected region"),
         DTOutput("mission_table"))
  )
)

# ---- Server: what happens when the user interacts ----------------------------
server <- function(input, output, session) {

  selected <- reactiveVal(NULL)   # NUTS id of the clicked region

  palette_for <- function(var) {
    info <- all_vars[[var]]
    vals <- regions_df[[var]]
    if (info$log) {
      f <- function(x) log10(x + 1)
      pal <- colorNumeric("YlOrRd", domain = f(vals), na.color = "#d9d9d9")
      list(fill = pal(f(vals)), pal = pal, values = f(vals),
           transform = function(x) 10^x - 1)
    } else {
      pal <- colorNumeric("viridis", domain = vals, na.color = "#d9d9d9")
      list(fill = pal(vals), pal = pal, values = vals, transform = identity)
    }
  }

  output$map <- renderLeaflet({
    leaflet(options = leafletOptions(preferCanvas = TRUE)) |>
      # OpenStreetMap tiles: free to use with attribution, no API key needed
      addTiles() |>
      setView(lng = 10, lat = 50, zoom = 4)
  })

  # Redraw region colours whenever the chosen variable changes
  observe({
    var  <- input$map_var
    info <- all_vars[[var]]
    p    <- palette_for(var)
    labels <- sprintf("<b>%s</b> (%s)<br/>%s: %s",
                      regions$name, regions$nuts_id, info$label,
                      fmt(regions[[var]], info$digits)) |>
      lapply(htmltools::HTML)

    leafletProxy("map") |>
      clearGroup("regions") |>
      clearControls() |>
      addPolygons(data = regions, group = "regions", layerId = ~nuts_id,
                  fillColor = p$fill, fillOpacity = 0.75,
                  color = "white", weight = 0.4, label = labels,
                  highlightOptions = highlightOptions(weight = 2, color = "#333",
                                                      bringToFront = TRUE)) |>
      addLegend("bottomright", pal = p$pal, values = p$values, title = info$label,
                labFormat = labelFormat(transform = p$transform, digits = 0),
                opacity = 0.8)
  })

  observeEvent(input$map_shape_click, {
    id <- input$map_shape_click$id
    if (!is.null(id) && id %in% regions$nuts_id) selected(id)
  })

  # Outline the selected region and show its mission target points
  observe({
    id <- selected()
    proxy <- leafletProxy("map") |> clearGroup("selection")
    req(id)
    shape <- regions[regions$nuts_id == id, ]
    pts   <- missions[missions$nuts_id == id, ]
    proxy <- proxy |>
      addPolylines(data = shape, group = "selection", color = "#000", weight = 3)
    if (nrow(pts) > 0) {
      proxy |>
        addCircleMarkers(data = pts, lng = ~lon, lat = ~lat, group = "selection",
                         radius = ~pmin(2 + sqrt(coalesce(tons, 0)) / 3, 10),
                         color = "#b30000", weight = 1, fillOpacity = 0.5,
                         label = ~sprintf("%s \u2013 %s (%s tons)", format(date),
                                          target_place, fmt(tons, 1)))
    }
  })

  output$region_title <- renderText({
    id <- selected()
    if (is.null(id)) return("Click a region")
    r <- regions_df[regions_df$nuts_id == id, ]
    sprintf("%s (%s, %s)", r$name, r$nuts_id, r$country)
  })

  output$region_details <- renderUI({
    id <- selected()
    if (is.null(id)) {
      return(p("Select a region on the map to see its WWII bombing record ",
               "next to its economic and social indicators today."))
    }
    r <- regions_df[regions_df$nuts_id == id, ]
    same_country <- regions_df[regions_df$country == r$country, ]

    # WWII section
    m <- missions[missions$nuts_id == id, ]
    wwii <- if (nrow(m) == 0) {
      p(em("No THOR mission records have target coordinates in this region."))
    } else {
      top <- function(x, title_case = TRUE) {
        x <- x[!is.na(x) & x != ""]
        if (length(x) == 0) return("not recorded")
        t <- sort(table(x), decreasing = TRUE)[1:min(3, length(unique(x)))]
        nm <- if (title_case) tools::toTitleCase(tolower(names(t))) else names(t)
        paste(sprintf("%s (%d)", nm, t), collapse = ", ")
      }
      tags$ul(
        tags$li(sprintf("%s mission records, %s tons of bombs",
                        fmt(r$thor_missions), fmt(r$thor_tons))),
        tags$li(sprintf("First and last raid: %s to %s",
                        format(r$thor_first_date, "%d %b %Y"),
                        format(r$thor_last_date, "%d %b %Y"))),
        tags$li(sprintf("Tons per 100 km\u00b2: %s (higher than %s%% of all regions)",
                        fmt(r$thor_tons_per_100km2, 1),
                        pct_rank(regions_df$thor_tons_per_100km2, r$thor_tons_per_100km2))),
        tags$li("Air forces: ", top(m$country_flying, title_case = FALSE)),
        tags$li("Main target types: ", top(m$target_type))
      )
    }

    # Modern indicators table
    rows <- lapply(names(modern_vars), function(v) {
      info <- modern_vars[[v]]
      yr <- r[[paste0(v, "_year")]]
      tags$tr(
        tags$td(info$label,
                if (nzchar(info$note)) tags$small(class = "text-muted d-block", info$note)),
        tags$td(fmt(r[[v]], info$digits),
                if (!is.null(yr) && !is.na(yr)) tags$small(class = "text-muted", sprintf(" (%d)", yr))),
        tags$td(fmt(median(same_country[[v]], na.rm = TRUE), info$digits)),
        tags$td(ifelse(is.na(pct_rank(regions_df[[v]], r[[v]])), "\u2013",
                       paste0(pct_rank(regions_df[[v]], r[[v]]), "%")))
      )
    })

    tagList(
      h6("WWII Allied bombing (THOR)"),
      wwii,
      h6("Today (Eurostat)"),
      tags$table(class = "table table-sm",
                 tags$thead(tags$tr(tags$th("Indicator"), tags$th("This region"),
                                    tags$th(paste("Country median")),
                                    tags$th("Percentile in Europe"))),
                 tags$tbody(rows)),
      tags$small(class = "text-muted",
                 "Percentile: the share of all European NUTS 3 regions with a lower value. ",
                 "For example, 80% means this region is higher than 80 out of every 100 regions.")
    )
  })

  scatter_data <- reactive({
    d <- regions_df[, c("nuts_id", "name", "country", input$x_var, input$y_var)]
    names(d)[4:5] <- c("x", "y")
    d <- d[!is.na(d$x) & !is.na(d$y), ]
    if (input$only_bombed) d <- d[d$x > 0, ]
    d
  })

  output$scatter <- renderPlotly({
    d <- scatter_data()
    xi <- thor_vars[[input$x_var]]
    yi <- modern_vars[[input$y_var]]
    d$sel <- !is.null(selected()) & d$nuts_id %in% selected()
    plot_ly(d, x = ~x, y = ~y, type = "scatter", mode = "markers",
            text = ~sprintf("%s (%s)", name, nuts_id), hoverinfo = "text+x+y",
            marker = list(size = ifelse(d$sel, 14, 6),
                          color = ifelse(d$sel, "#b30000", "rgba(31,119,180,0.45)"),
                          line = list(width = ifelse(d$sel, 2, 0), color = "#000"))) |>
      layout(xaxis = list(title = xi$label, type = if (xi$log) "log" else "linear"),
             yaxis = list(title = yi$label, type = if (yi$log) "log" else "linear"),
             showlegend = FALSE)
  })

  output$correlation_text <- renderUI({
    d <- scatter_data()
    if (nrow(d) < 5) return(NULL)
    rho <- suppressWarnings(cor(d$x, d$y, method = "spearman"))
    strength <- cut(abs(rho), c(-Inf, 0.1, 0.3, 0.5, Inf),
                    labels = c("almost no", "a weak", "a moderate", "a strong"))
    direction <- if (rho >= 0) "positive" else "negative"
    p(class = "small text-muted",
      sprintf("Across %d regions there is %s %s relationship (rank correlation = %.2f). ",
              nrow(d), strength, direction, rho),
      "The rank correlation runs from \u22121 to +1. For example, +0.30 means regions ",
      "ranked higher on WWII bombing tend to rank somewhat higher on the modern measure too. ",
      "A correlation does not show that the bombing caused the difference.")
  })

  output$mission_table <- renderDT({
    id <- selected()
    m <- if (is.null(id)) missions[0, ] else missions[missions$nuts_id == id, ]
    m |>
      arrange(date) |>
      transmute(Date = date, Place = target_place, `Target type` = target_type,
                `Air force` = country_flying, Aircraft = aircraft, Tons = round(tons, 1)) |>
      datatable(rownames = FALSE, options = list(pageLength = 8, scrollX = TRUE,
                                                 language = list(emptyTable = "Click a region on the map")))
  })
}

shinyApp(ui, server)
