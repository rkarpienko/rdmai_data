# R/02_api_pageviews.R: daily views of two German Wikipedia articles from the
# Wikimedia pageviews API (no key), cached, tidied, checked, drawn.
# Needs:  the internet once; afterwards the cache in data/cache/pageviews_<article>.json.
# Writes: data/raw/pageviews_ski.csv, outputs/pageviews_daily.png, outputs/pageviews_monthly.png.
# Run:    source("R/02_api_pageviews.R") from the project folder.

library(httr2)
library(jsonlite)
library(dplyr)
library(lubridate)
library(readr)
library(ggplot2)

# Wikimedia asks every client to say who it is. Change this for your own project.
user_agent <- "rdmai-course/1.0 (WU Vienna teaching repository; https://github.com/rkarpienko/rdmai_data)"

# ---- 1. collect: one call per article, the raw answer kept in the cache -------
# The URL names the project, the platform (all-access), the agent (user: no
# bots), the article, the step (daily) and the first and last day. A cache file
# that exists is read instead of asking the API again.
pageviews <- NULL
for (article in c("Skifahren", "Ski")) {
  cache_file <- paste0("data/cache/pageviews_", article, ".json")
  if (!file.exists(cache_file)) {
    url <- paste0("https://wikimedia.org/api/rest_v1/metrics/pageviews/per-article/",
                  "de.wikipedia/all-access/user/", article, "/daily/20230101/20261130")
    cat("Calling the API:", url, "\n")
    resp <- request(url) |>
      req_user_agent(user_agent) |>
      req_perform()
    writeLines(resp_body_string(resp), cache_file)
  }
  answer <- fromJSON(cache_file)          # fromJSON reads a file or a text
  pageviews <- bind_rows(pageviews, answer$items)
}

# ---- 2. look before you touch anything --------------------------------------
head(pageviews, 3)              # timestamp is text like "2023010100": year, month, day, hour
count(pageviews, article)       # about 1,430 days each

# ---- 3. tidy: three columns and a real date ---------------------------------
pageviews <- pageviews |>
  mutate(day = substr(timestamp, 1, 8),
         date = ymd(day)) |>
  select(article, date, views)

range(pageviews$date)
summary(pageviews$views)

# ---- 4. look at the gaps, then check ----------------------------------------
# A day without data is simply missing from the answer, not reported as 0. If a
# series has as many rows as days between its first and last date, it has no gaps.
per_article <- pageviews |>
  group_by(article) |>
  summarise(rows = n(), first = min(date), last = max(date),
            days = as.integer(last - first) + 1)
print(per_article)
cat("Days missing from the answers:", sum(per_article$days - per_article$rows), "\n")

stopifnot(
  "two articles" = n_distinct(pageviews$article) == 2,
  "every date parsed" = all(!is.na(pageviews$date)),
  "no negative views" = all(pageviews$views >= 0),
  "one row per article and day" = nrow(distinct(pageviews, article, date)) == nrow(pageviews),
  "at least a year per article" = all(per_article$rows >= 365)
)

# ---- 5. save ----------------------------------------------------------------
write_csv(pageviews, "data/raw/pageviews_ski.csv")

# ---- 6. two pictures --------------------------------------------------------
# The daily line is spiky; the monthly mean shows the ski season.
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

# ---- 7. one line for the log ------------------------------------------------
cat("pageviews:", nrow(pageviews), "article-days from", format(min(pageviews$date)), "to",
    format(max(pageviews$date)), "; median daily views", median(pageviews$views), "; two plots in outputs/\n")
