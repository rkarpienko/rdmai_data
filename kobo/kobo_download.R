# kobo/kobo_download.R: pull every submission of the survey through the KoboToolbox
# API, tidy to one row per answer, join the asking prices, compare fair with asked.
# Needs:  KOBO_TOKEN in .Renviron, kobo/kobo_asset_uid.txt from kobo_upload.R, kobo/items.csv.
# Writes: data/cache/kobo_submissions.json (the raw answer; personal data stays here),
#         outputs/kobo_estimates_long.csv, outputs/kobo_fair_price_vs_asking.png.
# Run:    source("kobo/kobo_download.R") from the project folder, again whenever
#         more people have answered.

library(httr2)
library(jsonlite)
library(dplyr)
library(tidyr)
library(stringr)
library(readr)
library(ggplot2)

kobo  <- "https://kf.kobotoolbox.org"
token <- Sys.getenv("KOBO_TOKEN")
if (token == "") stop("Set KOBO_TOKEN in .Renviron and restart R.")
uid <- readLines("kobo/kobo_asset_uid.txt", warn = FALSE)[1]

# ---- 1. collect: one GET, every submission as JSON ---------------------------
# The answer has count and results; results is one object per submission. With
# flatten = TRUE, the group prefix stays in the column name: g1/b1_i1.
resp <- request(paste0(kobo, "/api/v2/assets/", uid, "/data/")) |>
  req_headers(Authorization = paste("Token", token)) |>
  req_url_query(format = "json", limit = 10000) |>
  req_perform()
writeLines(resp_body_string(resp), "data/cache/kobo_submissions.json", useBytes = TRUE)
answers <- fromJSON(resp_body_string(resp), flatten = TRUE)$results
if (NROW(answers) == 0) stop("No answers yet. Run again in a minute.")

# ---- 2. look before you touch anything --------------------------------------
nrow(answers)                                   # one row per submission
names(answers)                                  # slider answers are g<block>/b<block>_i<k>
table(answers$experience)
head(answers$`_submission_time`, 3)

# ---- 3. tidy: one row per answer ---------------------------------------------
# Each respondent saw one block of ten sliders, so forty of the fifty slider
# columns are empty for them: wide to long, drop the empty ones, strip the group
# prefix from the question name, and join the item behind each question.
estimates <- answers |>
  select(submission = `_id`, submitted = `_submission_time`, code, experience, matches("b[1-5]_i[0-9]+$")) |>
  pivot_longer(matches("b[1-5]_i[0-9]+$"), names_to = "name", values_to = "estimate") |>
  mutate(name = str_remove(name, "^.*/"), estimate = as.numeric(estimate), submitted = substr(submitted, 1, 19)) |>
  filter(!is.na(estimate))
items <- read_csv("kobo/items.csv", show_col_types = FALSE)
estimates <- left_join(estimates, items, by = "name")

nrow(estimates)                                 # answers
n_distinct(estimates$submission)                # respondents
count(estimates, submission)                    # ten per respondent

# ---- 4. checks --------------------------------------------------------------
stopifnot(
  "every answer belongs to a known item" = all(!is.na(estimates$price)),
  "at most ten answers per respondent" = all(count(estimates, submission)$n <= 10),
  "estimates are not negative" = all(estimates$estimate >= 0)
)

# ---- 5. save ----------------------------------------------------------------
write_csv(estimates, "outputs/kobo_estimates_long.csv")

# ---- 6. the respondents against eBay: one line per item, then a picture -----
# ratio below 1: the respondents find the asking price too high.
by_item <- estimates |>
  group_by(name, category, title, price) |>
  summarise(n = n(), median_estimate = median(estimate), .groups = "drop") |>
  mutate(ratio = round(median_estimate / price, 2), title = substr(title, 1, 45)) |>
  arrange(ratio)
print(select(by_item, category, title, asking = price, estimate = median_estimate, n, ratio), n = 50)

p <- ggplot(by_item, aes(x = price, y = median_estimate, colour = category)) +
  geom_point(size = 2) + geom_abline(linetype = "dashed") +
  scale_x_log10() + scale_y_log10() +
  labs(title = "Fair price according to the respondents, against the asking price on eBay",
       x = "Asking price (EUR, log)", y = "Median estimate (EUR, log)", colour = NULL)
ggsave("outputs/kobo_fair_price_vs_asking.png", p, width = 7, height = 4, dpi = 120)

# ---- 7. split by skiing experience ------------------------------------------
by_experience <- estimates |>
  group_by(experience) |>
  summarise(respondents = n_distinct(submission), answers = n(),
            median_ratio = round(median(estimate / price), 2), .groups = "drop")
print(by_experience)

# ---- 8. one line for the log ------------------------------------------------
cat("kobo:", nrow(answers), "submissions,", nrow(estimates), "answers from", n_distinct(estimates$submission),
    "respondents; outputs/kobo_estimates_long.csv, outputs/kobo_fair_price_vs_asking.png, data/cache/kobo_submissions.json\n")
