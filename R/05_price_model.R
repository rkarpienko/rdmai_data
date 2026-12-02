# R/05_price_model.R -- template for the exercise "predict the price of used ski gear"
#
# What: loads the listings, builds a few features from the title, fits a
#       baseline, a linear model and a random forest, and reports the error.
#       This is a starting point, not a solution: improve the features, the
#       models or the evaluation, then run check.R.
# Inputs:  data/raw/ski_listings.csv if it exists, else
#          data/raw/ski_listings_synthetic.csv
# Outputs: outputs/predictions.csv (item_id, price, predicted_price for the
#          test rows), outputs/price_residuals.png
# How to run: source("R/05_price_model.R") from the project root, or
#   "C:/Program Files/R/R-4.5.2/bin/Rscript.exe" R/05_price_model.R

source("R/00_setup.R")
library(readr)
library(dplyr)
library(stringr)
library(ggplot2)
library(ranger)
source("R/04_checks.R")

# ---- 1. load the listings ---------------------------------------------------
listings_file <- if (file.exists("data/raw/ski_listings.csv")) {
  "data/raw/ski_listings.csv"
} else {
  "data/raw/ski_listings_synthetic.csv"
}
cat("Using", listings_file, "\n")
listings <- read_csv(listings_file, col_types = cols(
  .default = col_character(), price = col_double(), shipping_cost = col_double(),
  free_shipping = col_logical(), image_count = col_integer(),
  listing_date = col_date(), model_year = col_integer()))

# ---- 2. features (one comment per line, extend as you like) -----------------
BRANDS <- c("Atomic", "Head", "Rossignol", "Salomon", "Fischer", "Völkl",
            "Blizzard", "Elan", "Nordica", "K2", "Dynastar", "Stöckli")
brand_pattern <- regex(paste(BRANDS, collapse = "|"), ignore_case = TRUE)

# Condition: eBay gives a numeric conditionId plus a name in the language of the
# marketplace ("Gebraucht", "Neu mit Karton"); the synthetic file gives English
# names. Both are mapped to five ordered groups so the models see one scale.
CONDITION_LEVELS <- c("used_acceptable", "used", "used_excellent", "new_other", "new")
condition_from_id <- function(id) {
  id <- suppressWarnings(as.integer(id))
  case_when(id == 1000 ~ "new", id %in% c(1500, 1750) ~ "new_other",
            id %in% c(2500, 2750, 2990, 4000) ~ "used_excellent",
            id %in% c(3000, 5000) ~ "used", id %in% c(3010, 6000) ~ "used_acceptable",
            TRUE ~ NA_character_)
}
condition_from_name <- function(x) {
  case_when(x == "NEW" ~ "new", x == "LIKE_NEW" ~ "new_other",
            x == "USED_EXCELLENT" ~ "used_excellent", x == "USED_GOOD" ~ "used",
            x == "USED_ACCEPTABLE" ~ "used_acceptable", TRUE ~ NA_character_)
}
if (!"condition_id" %in% names(listings)) listings$condition_id <- NA_character_

d <- listings |>
  mutate(
    brand = str_to_title(str_extract(title, brand_pattern)),            # first brand word in the title
    brand = ifelse(is.na(brand), "Other", brand),                       # no brand found -> "Other"
    length_cm = as.numeric(str_match(title, "([0-9]{2,3}) ?cm")[, 2]),  # "161 cm" or "161cm"
    kids = str_detect(title, regex("Kinder|Junior", ignore_case = TRUE)),  # children's gear
    year_in_title = as.integer(str_extract(title, "\\b20(1[0-9]|2[0-6])\\b")),  # 2010..2026
    model_year = coalesce(model_year, year_in_title),                   # column first, else title
    days_listed = as.numeric(as.Date("2026-12-01") - listing_date),     # age of the listing
    condition = coalesce(condition_from_id(condition_id), condition_from_name(condition), "used"),  # unknown -> "used"
    condition = factor(condition, levels = CONDITION_LEVELS, ordered = TRUE),
    category = factor(category),
    seller_type = factor(coalesce(seller_type, "UNKNOWN")),              # a few listings carry no seller type
    length_missing = is.na(length_cm)                                   # flag before imputing
  ) |>
  group_by(category) |>
  mutate(length_cm = coalesce(length_cm, median(length_cm, na.rm = TRUE))) |>  # category median
  ungroup() |>
  mutate(length_cm = coalesce(length_cm, median(length_cm, na.rm = TRUE)))     # overall median

# Rare brands go to "Other": a level that appears only in the test rows would
# make predict() fail, and a model cannot learn a price from three listings.
rare_brands <- names(which(table(d$brand) < 15))
d$brand <- factor(ifelse(d$brand %in% rare_brands, "Other", d$brand))

# ---- 3. train/test split ----------------------------------------------------
set.seed(2026)
train_rows <- sample(nrow(d), size = round(0.8 * nrow(d)))
train <- d[train_rows, ]
test <- d[-train_rows, ]

# ---- 4. models --------------------------------------------------------------
# Baseline: every item costs the median training price.
pred_baseline <- rep(median(train$price), nrow(test))

# Model 1: linear model on log(price); exp() brings predictions back to euros.
m_lm <- lm(log(price) ~ category + condition + seller_type + brand + length_cm +
             kids + free_shipping + image_count + days_listed, data = train)
pred_lm <- exp(predict(m_lm, newdata = test))

# Model 2: random forest on the same features.
m_rf <- ranger(price ~ category + condition + seller_type + brand + length_cm +
                 kids + free_shipping + image_count + days_listed,
               data = train, num.trees = 500, seed = 2026)
pred_rf <- predict(m_rf, data = test)$predictions

# ---- 5. evaluation: mean absolute error in euros on the test set -----------
mae <- function(actual, predicted) mean(abs(actual - predicted))
results <- data.frame(
  model = c("baseline (median)", "lm (log price)", "ranger"),
  mae_eur = round(c(mae(test$price, pred_baseline), mae(test$price, pred_lm),
                    mae(test$price, pred_rf)), 1))
print(results)

best <- results$model[which.min(results$mae_eur)]
cat("\nBetter model:", best, "\n")
test$predicted_price <- round(if (best == "ranger") pred_rf else pred_lm, 2)

cat("\nTen worst absolute errors:\n")
test |>
  mutate(abs_error = round(abs(price - predicted_price))) |>
  arrange(desc(abs_error)) |>
  select(title, price, predicted_price, abs_error) |>
  head(10) |>
  as.data.frame() |>
  print()

# ---- 6. outputs -------------------------------------------------------------
write_csv(select(test, item_id, price, predicted_price), "outputs/predictions.csv")
p <- ggplot(test, aes(x = price, y = predicted_price)) +
  geom_point(alpha = 0.5) + geom_abline(linetype = "dashed") +
  scale_x_log10() + scale_y_log10() +
  labs(title = paste("Predicted vs actual price,", best), x = "Actual (EUR)", y = "Predicted (EUR)")
ggsave("outputs/price_residuals.png", p, width = 7, height = 4, dpi = 120)

# ---- checks -----------------------------------------------------------------
check_table(
  test, expect_rows = nrow(d) - length(train_rows),
  ranges = list(predicted_price = c(0.2 * min(d$price), 5 * max(d$price))),
  rules = list("no NA predictions" = !is.na(test$predicted_price),
               "all predictions positive" = test$predicted_price > 0)
)
