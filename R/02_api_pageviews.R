# R/02_api_pageviews.R -- daily Wikipedia page views from the Wikimedia REST API
#
# What: downloads daily views of two German Wikipedia articles (no API key),
#       caches the raw JSON, builds a tidy table, draws two plots, runs checks.
# Inputs:  the Wikimedia pageviews API (or the cache in data/cache/).
# Outputs: data/cache/pageviews_{article}.json, data/raw/pageviews_ski.csv,
#          outputs/pageviews_daily.png, outputs/pageviews_monthly.png
# How to run: source("R/02_api_pageviews.R") from the project root, or
#   "C:/Program Files/R/R-4.5.2/bin/Rscript.exe" R/02_api_pageviews.R

source("R/00_setup.R")
library(httr2)
library(jsonlite)
library(dplyr)
library(ggplot2)
library(lubridate)
source("R/04_checks.R")

ARTICLES <- c("Skifahren", "Ski")
START <- "20230101"
END <- "20261130"
# Wikimedia asks every client to say who it is. Change this for your own project.
USER_AGENT <- "rdmai-course/1.0 (WU Vienna teaching repository; https://github.com/rkarpienko/rdmai_data)"

# ---- 1. download one article (or read it from the cache) --------------------
# Returns the parsed JSON as a list. Article names with spaces or umlauts
# would need URLencode(article, reserved = TRUE).
fetch_pageviews <- function(article) {
  cache_file <- paste0("data/cache/pageviews_", article, ".json")
  if (file.exists(cache_file)) {
    cat("Cache hit, no API call:", cache_file, "\n")
    return(fromJSON(cache_file))
  }
  url <- paste0("https://wikimedia.org/api/rest_v1/metrics/pageviews/per-article/",
                "de.wikipedia/all-access/user/", article, "/daily/", START, "/", END)
  cat("Calling the API:", url, "\n")
  resp <- request(url) |>
    req_user_agent(USER_AGENT) |>
    req_perform()
  writeLines(resp_body_string(resp), cache_file)   # keep the raw answer
  resp_body_json(resp, simplifyVector = TRUE)
}

# Catch network errors so the script still finishes with whatever we have.
safe_fetch <- function(article) {
  tryCatch(fetch_pageviews(article), error = function(e) {
    cat("Could not fetch", article, ":", conditionMessage(e), "\n")
    NULL
  })
}
raw_list <- lapply(ARTICLES, safe_fetch)

# ---- 2. JSON -> data.frame(article, date, views) ----------------------------
# Each answer has $items with article, timestamp ("2023010100") and views.
to_table <- function(js) {
  if (is.null(js)) return(NULL)
  data.frame(article = js$items$article,
             date = as.Date(substr(js$items$timestamp, 1, 8), format = "%Y%m%d"),
             views = js$items$views)
}
pageviews <- bind_rows(lapply(raw_list, to_table))
if (nrow(pageviews) == 0) stop("No data: the API calls failed and there is no cache yet.")
write.csv(pageviews, "data/raw/pageviews_ski.csv", row.names = FALSE)

# ---- 3. plots ---------------------------------------------------------------
p1 <- ggplot(pageviews, aes(x = date, y = views, colour = article)) + geom_line() +
  labs(title = "Daily views, de.wikipedia", x = NULL, y = "Views", colour = NULL)
ggsave("outputs/pageviews_daily.png", p1, width = 7, height = 4, dpi = 120)

monthly <- pageviews |>
  mutate(month = floor_date(date, "month")) |>
  group_by(article, month) |>
  summarise(mean_views = mean(views), .groups = "drop")
p2 <- ggplot(monthly, aes(x = month, y = mean_views, colour = article)) + geom_line() +
  labs(title = "Monthly mean of daily views (the ski season shows)",
       x = NULL, y = "Mean daily views", colour = NULL)
ggsave("outputs/pageviews_monthly.png", p2, width = 7, height = 4, dpi = 120)

# ---- checks -----------------------------------------------------------------
rows_per_article <- table(pageviews$article)
# Days without data are simply missing from the API answer: list them.
missing_days <- function(d) {
  all_days <- seq(min(d), max(d), by = "day")
  all_days[!all_days %in% d]
}
gaps <- sapply(split(pageviews$date, pageviews$article), function(d) {
  m <- missing_days(d)
  if (length(m) == 0) "no gaps" else paste(length(m), "missing days, first:", m[1])
})
check_table(
  pageviews, required = c("article", "date", "views"), dates = "date",
  rules = list(
    "rows per article (about 1430 expected)" = paste(names(rows_per_article), rows_per_article),
    "no negative views" = pageviews$views >= 0,
    "dates unique per article" = !duplicated(pageviews[, c("article", "date")]),
    "gaps" = paste(names(gaps), gaps)
  )
)
