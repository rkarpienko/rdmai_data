# R/01_local_reviews.R: read the review sample with the right types, check it,
# reshape the weekly vote columns, draw four pictures.
# Needs:  data/raw/reviews_sample.csv and codebook/reviews.md (read it first).
# Writes: data/clean/reviews.csv, data/clean/votes_long.csv, four PNG files in outputs/.
# Run:    source("R/01_local_reviews.R") from the project folder.

library(readr)
library(dplyr)
library(tidyr)
library(lubridate)
library(ggplot2)

# ---- 1. read with explicit column types -------------------------------------
# The codebook says: ids are text, the date is month/day/year, two flags are
# logical, the rating is a whole number, everything else (48 vote columns) is a count.
reviews <- read_csv("data/raw/reviews_sample.csv", col_types = cols(
  .default = col_integer(),
  Review_ID = col_character(), Item_ID = col_character(), Base_item_ID = col_character(),
  Reviewer_ID = col_character(), Title = col_character(), Content = col_character(),
  Review_date = col_date(format = "%m/%d/%Y"),
  Real_name = col_logical(), Verified_purchase = col_logical(),
  Rating = col_integer()
))

# ---- 2. look before you touch anything --------------------------------------
problems(reviews)          # every value that did not parse; should be empty
nrow(reviews)              # 1,000 reviews
n_distinct(reviews$Review_ID)   # every review once
range(reviews$Review_date)      # the sample period
table(reviews$Rating)           # the stars: half the reviews are a 5
colSums(is.na(reviews))[1:12]   # missing values in the first twelve columns

# ---- 3. a few derived columns -----------------------------------------------
reviews <- reviews |>
  mutate(review_length = nchar(Content),
         review_month = floor_date(Review_date, "month"),
         rating = factor(Rating, levels = 1:5, ordered = TRUE))

# ---- 4. wide to long: 48 vote columns become one row per review and week -----
# Column names look like Total_votes_week7 and Helpful_votes_week7.
votes_long <- reviews |>
  select(Review_ID, starts_with("Total_votes_week"), starts_with("Helpful_votes_week")) |>
  pivot_longer(-Review_ID,
               names_to = c(".value", "week"),
               names_pattern = "(Total|Helpful)_votes_week([0-9]+)") |>
  rename(total_votes = Total, helpful_votes = Helpful) |>
  mutate(week = as.integer(week))

nrow(votes_long)                 # 1,000 reviews times 24 weeks = 24,000
sum(votes_long$helpful_votes > votes_long$total_votes, na.rm = TRUE)   # 27 rows break the rule

# ---- 5. checks --------------------------------------------------------------
# What must be true. If one line is wrong, R stops here and names it.
stopifnot(
  "1,000 reviews" = nrow(reviews) == 1000,
  "Review_ID unique" = n_distinct(reviews$Review_ID) == 1000,
  "no parse problems" = nrow(problems(reviews)) == 0,
  "rating between 1 and 5" = all(reviews$Rating %in% 1:5),
  "every date parsed" = all(!is.na(reviews$Review_date)),
  "24,000 review-weeks" = nrow(votes_long) == 24000,
  "no negative votes" = all(votes_long$total_votes >= 0, na.rm = TRUE)
)
# Helpful votes above total votes: 27 rows in the raw file. We keep them and
# say so in the codebook; a check that fails on real data is a finding, not a bug.
cat("Rows with helpful > total:", sum(votes_long$helpful_votes > votes_long$total_votes, na.rm = TRUE), "\n")

# ---- 6. save the clean tables -----------------------------------------------
reviews_clean <- select(reviews, -starts_with("Total_votes_week"), -starts_with("Helpful_votes_week"))
write_csv(reviews_clean, "data/clean/reviews.csv")
write_csv(votes_long, "data/clean/votes_long.csv")

# ---- 7. four pictures -------------------------------------------------------
# A bar outside 1 to 5, a spike at one length, a gap in the months, or a line
# that falls: each one means a column is not what the codebook says.
p1 <- ggplot(reviews, aes(x = rating)) + geom_bar() +
  labs(title = "Reviews per star rating", x = "Rating", y = "Reviews")
ggsave("outputs/reviews_rating_bar.png", p1, width = 7, height = 4, dpi = 120)

p2 <- ggplot(reviews, aes(x = review_length)) + geom_histogram(bins = 40) +
  labs(title = "Review length", x = "Characters", y = "Reviews")
ggsave("outputs/reviews_length_hist.png", p2, width = 7, height = 4, dpi = 120)

per_month <- count(reviews, review_month)
p3 <- ggplot(per_month, aes(x = review_month, y = n)) + geom_col() +
  labs(title = "Reviews per month", x = "Month", y = "Reviews")
ggsave("outputs/reviews_per_month.png", p3, width = 7, height = 4, dpi = 120)

# Cumulative counts should only rise. The mean falls here because early weeks
# are missing for many reviews, so every week averages a different set.
votes_by_week <- votes_long |>
  group_by(week) |>
  summarise(total = mean(total_votes, na.rm = TRUE), helpful = mean(helpful_votes, na.rm = TRUE)) |>
  pivot_longer(c(total, helpful), names_to = "type", values_to = "mean_votes")
p4 <- ggplot(votes_by_week, aes(x = week, y = mean_votes, colour = type)) + geom_line() +
  labs(title = "Mean cumulative votes by week", x = "Week", y = "Mean votes", colour = NULL)
ggsave("outputs/reviews_votes_by_week.png", p4, width = 7, height = 4, dpi = 120)

# ---- 8. one line for the log ------------------------------------------------
cat("reviews:", nrow(reviews), "rows, verified purchase", round(mean(reviews$Verified_purchase), 2),
    ", median length", median(reviews$review_length), "characters; four plots in outputs/\n")
