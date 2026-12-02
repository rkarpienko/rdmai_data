# R/01_local_reviews.R -- read and tidy the local review sample
#
# What: reads data/raw/reviews_sample.csv with explicit column types, adds a
#       few derived columns, reshapes the 48 weekly vote columns to long form,
#       writes clean files, draws four plots and runs checks.
# Inputs:  data/raw/reviews_sample.csv
# Outputs: data/clean/reviews.csv, data/clean/votes_long.csv,
#          outputs/reviews_rating_bar.png, outputs/reviews_length_hist.png,
#          outputs/reviews_per_month.png, outputs/reviews_votes_by_week.png
# How to run: source("R/01_local_reviews.R") from the project root, or
#   "C:/Program Files/R/R-4.5.2/bin/Rscript.exe" R/01_local_reviews.R

source("R/00_setup.R")
library(readr)
library(dplyr)
library(tidyr)
library(ggplot2)
library(lubridate)
source("R/04_checks.R")

# ---- 1. read with explicit column types -------------------------------------
# Columns we do not name here are read as integer (the 48 vote columns).
col_spec <- cols(
  .default = col_integer(),
  Review_ID = col_character(), Item_ID = col_character(),
  Base_item_ID = col_character(), Reviewer_ID = col_character(),
  Title = col_character(), Content = col_character(),
  Review_date = col_character(),      # "5/25/2011", parsed below with mdy()
  Real_name = col_logical(), Verified_purchase = col_logical(),
  Rating = col_integer()
)
raw <- read_csv("data/raw/reviews_sample.csv", col_types = col_spec)

# ---- 2. derived columns -----------------------------------------------------
reviews <- raw |>
  mutate(
    date = mdy(Review_date),                        # month/day/year -> Date
    review_length = nchar(Content),                 # characters in the text
    review_month = floor_date(date, "month"),       # first day of the month
    rating = factor(Rating, levels = 1:5, ordered = TRUE)
  )

# ---- 3. weekly votes: wide (48 columns) -> long (one row per review x week) --
# Column names look like Total_votes_week7 or Helpful_votes_week7.
votes_long <- raw |>
  select(Review_ID, starts_with("Total_votes_week"), starts_with("Helpful_votes_week")) |>
  pivot_longer(-Review_ID,
               names_to = c(".value", "week"),
               names_pattern = "(Total|Helpful)_votes_week([0-9]+)") |>
  rename(total_votes = Total, helpful_votes = Helpful) |>
  mutate(week = as.integer(week)) |>
  arrange(Review_ID, week)

# ---- 4. write clean files ---------------------------------------------------
reviews_clean <- reviews |>
  select(-starts_with("Total_votes_week"), -starts_with("Helpful_votes_week"))
write_csv(reviews_clean, "data/clean/reviews.csv")
write_csv(votes_long, "data/clean/votes_long.csv")

# ---- 5. plots ---------------------------------------------------------------
p1 <- ggplot(reviews, aes(x = rating)) + geom_bar() +
  labs(title = "Reviews per star rating", x = "Rating", y = "Reviews")
ggsave("outputs/reviews_rating_bar.png", p1, width = 7, height = 4, dpi = 120)

p2 <- ggplot(reviews, aes(x = review_length)) + geom_histogram(bins = 40) +
  labs(title = "Review length", x = "Characters", y = "Reviews")
ggsave("outputs/reviews_length_hist.png", p2, width = 7, height = 4, dpi = 120)

p3 <- reviews |> count(review_month) |>
  ggplot(aes(x = review_month, y = n)) + geom_col() +
  labs(title = "Reviews per month", x = "Month", y = "Reviews")
ggsave("outputs/reviews_per_month.png", p3, width = 7, height = 4, dpi = 120)

# Mean cumulative votes by week, total and helpful as two lines.
# Note: the mean falls over the weeks although votes only accumulate. Early
# weeks are NA for many reviews, so each week averages a different set of
# reviews. Try it again with reviews that have all 24 weeks.
votes_by_week <- votes_long |>
  group_by(week) |>
  summarise(total = mean(total_votes, na.rm = TRUE),
            helpful = mean(helpful_votes, na.rm = TRUE), .groups = "drop") |>
  pivot_longer(c(total, helpful), names_to = "type", values_to = "mean_votes")
p4 <- ggplot(votes_by_week, aes(x = week, y = mean_votes, colour = type)) + geom_line() +
  labs(title = "Mean cumulative votes by week", x = "Week", y = "Mean votes", colour = NULL)
ggsave("outputs/reviews_votes_by_week.png", p4, width = 7, height = 4, dpi = 120)

# ---- 6. short summary -------------------------------------------------------
cat("\nReviews per rating:\n")
print(table(reviews$rating))
cat("Share verified purchase:", round(mean(reviews$Verified_purchase), 3), "\n")
cat("Median review length:", median(reviews$review_length), "characters\n\n")

# ---- checks -----------------------------------------------------------------
# Early weeks contain NA (no vote count observed yet); the rules ignore NA.
check_table(
  reviews, expect_rows = 1000, id = "Review_ID",
  ranges = list(Rating = c(1, 5)), dates = "date",
  rules = list(
    "votes_long has 24000 rows" = nrow(votes_long) == 24000,
    "helpful never above total" = votes_long$helpful_votes <= votes_long$total_votes,
    "no negative votes" = votes_long$total_votes >= 0 & votes_long$helpful_votes >= 0
  )
)
