# kobo/kobo_download.R: pull the submissions through the KoboToolbox API, tidy
# them to one row per answer, join the asking prices, and compare what the
# respondents call fair with what the sellers ask. Run from the project root:
#   source("kobo/kobo_download.R")
# Run it again whenever more people have answered.
#
# Needs KOBO_TOKEN in .Renviron and kobo/kobo_asset_uid.txt from kobo_upload.R.
# API: GET https://kf.kobotoolbox.org/api/v2/assets/{uid}/data/?format=json
library(httr2)
library(jsonlite)
library(dplyr)
library(readr)
library(ggplot2)

KOBO  <- "https://kf.kobotoolbox.org"
token <- Sys.getenv("KOBO_TOKEN")
if (token == "") stop("Set KOBO_TOKEN in .Renviron and restart R.")
auth <- function(req) req_headers(req, Authorization = paste("Token", token))
uid  <- readLines("kobo/kobo_asset_uid.txt", warn = FALSE)[1]

# 1. one GET: every submission as JSON ------------------------------------------
d <- request(paste0(KOBO, "/api/v2/assets/", uid, "/data/")) |> auth() |>
  req_url_query(format = "json", limit = 10000) |>
  req_perform() |> resp_body_json()
cat("submissions on the server:", d$count, "\n")
write_json(d$results, "data/cache/kobo_submissions.json", auto_unbox = TRUE, pretty = TRUE)

# 2. flatten: the ten slider answers of a submission sit under "g<block>/b<block>_i<k>"
`%||%` <- function(a, b) if (is.null(a)) b else a
one <- function(r) {
  keys <- grep("(^|/)b[1-5]_i[0-9]+$", names(r), value = TRUE)   # with or without the group prefix
  if (!length(keys)) return(NULL)
  data.frame(submission = r$`_id`, submitted = substr(r$`_submission_time`, 1, 19),
             code = r$code %||% NA_character_, experience = r$experience %||% NA_character_,
             name = sub("^.*/", "", keys), estimate = suppressWarnings(as.numeric(unlist(r[keys]))),
             stringsAsFactors = FALSE)
}
est <- bind_rows(lapply(d$results, one))
if (nrow(est) == 0) stop("No answers yet. Run again in a minute.", call. = FALSE)
est <- filter(est, !is.na(estimate))
items <- read_csv("kobo/items.csv", show_col_types = FALSE)
est <- left_join(est, items, by = "name")
write_csv(est, "outputs/kobo_estimates_long.csv")
cat("answers:", nrow(est), "from", n_distinct(est$submission), "respondents\n\n")

# 3. the respondents against eBay ---------------------------------------------------
by_item <- est |>
  group_by(name, category, title, price) |>
  summarise(n = n(), median_estimate = median(estimate), .groups = "drop") |>
  mutate(ratio = round(median_estimate / price, 2)) |>
  arrange(ratio)
print(select(by_item, category, title = title, asking = price, estimate = median_estimate, n, ratio) |>
        mutate(title = substr(title, 1, 45)), n = 50)

p <- ggplot(by_item, aes(price, median_estimate, colour = category)) +
  geom_point(size = 2) + geom_abline(linetype = "dashed") +
  scale_x_log10() + scale_y_log10() +
  labs(title = "Fair price according to the respondents, against the asking price on eBay",
       x = "Asking price (EUR, log)", y = "Median estimate (EUR, log)", colour = NULL)
ggsave("outputs/kobo_fair_price_vs_asking.png", p, width = 7, height = 4, dpi = 120)

cat("\nby skiing experience (ratio of estimate to asking price):\n")
est |> group_by(experience) |>
  summarise(respondents = n_distinct(submission), answers = n(),
            median_ratio = round(median(estimate / price), 2), .groups = "drop") |>
  print()
cat("\nfiles: outputs/kobo_estimates_long.csv, outputs/kobo_fair_price_vs_asking.png,",
    "data/cache/kobo_submissions.json\n")
