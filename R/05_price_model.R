# R/05_price_model.R: the template for the exercise "predict the price of used
# ski gear": read the listings, build features from the title and the fields,
# fit a baseline, a linear model and a random forest, report the error in euros,
# save the predictions. Extend it (features, models, evaluation), then run check.R.
# Needs:  data/raw/ski_listings.csv (or the synthetic stand-in) and codebook/ski_listings.md.
# Writes: outputs/predictions.csv (item_id, price, predicted_price of the test rows),
#         outputs/price_residuals.png.
# Run:    source("R/05_price_model.R") from the project folder.

library(readr)
library(dplyr)
library(stringr)
library(forcats)
library(ggplot2)
library(ranger)

# ---- 1. read the listings ---------------------------------------------------
# The real snapshot when it exists, otherwise the invented file of the same shape.
# The codebook says: ids and codes are text, the price is a number, the listing
# date is a date; condition_id is read as a number so the codes compare easily.
listings_file <- "data/raw/ski_listings.csv"
if (!file.exists(listings_file)) listings_file <- "data/raw/ski_listings_synthetic.csv"
cat("Reading", listings_file, "\n")
listings <- read_csv(listings_file, col_types = cols(
  .default = col_character(), price = col_double(), shipping_cost = col_double(),
  condition_id = col_integer(), free_shipping = col_logical(), image_count = col_integer(),
  listing_date = col_date(), model_year = col_integer()
))
if (!"condition_id" %in% names(listings)) listings$condition_id <- NA_integer_   # the synthetic file has no code

# ---- 2. look before you touch anything --------------------------------------
nrow(listings)                                   # 1,997 listings in the snapshot
n_distinct(listings$item_id)                     # every listing once
summary(listings$price)                          # 5 to 1,805 euros, median 70: skewed
table(listings$category)                         # more than half are skis
table(listings$condition_id, useNA = "always")   # the eBay codes; 34 empty
range(listings$listing_date)                     # some listings are years old
colSums(is.na(listings))[c("price", "seller_type", "listing_date", "model_year")]

# ---- 3. features from the title and the fields, one line each ---------------
brand_pattern <- regex("Atomic|Head|Rossignol|Salomon|Fischer|Völkl|Blizzard|Elan|Nordica|K2|Dynastar|Stöckli",
                       ignore_case = TRUE)
listings <- listings |>
  mutate(
    brand = str_to_title(str_extract(title, brand_pattern)),            # first brand word in the title
    brand = coalesce(brand, "Other"),                                   # no brand word: Other
    length_cm = parse_number(str_extract(title, "[0-9]{2,3} ?cm")),     # "161 cm" or "161cm" in the title
    length_missing = is.na(length_cm),                                  # remember the gap before it is filled
    kids = str_detect(title, regex("Kinder|Junior", ignore_case = TRUE)),     # children's gear is cheaper
    year_in_title = as.integer(str_extract(title, "\\b20[12][0-9]\\b")),      # a model year written in the title
    model_year = coalesce(model_year, year_in_title),                   # the column first, else the title
    days_listed = as.numeric(as.Date("2026-12-01") - listing_date),     # age of the listing at the snapshot
    condition = case_when(condition_id == 1000 ~ "new",                 # the eBay codes in five groups
                          condition_id %in% c(1500, 1750) ~ "new_other",
                          condition_id %in% c(2500, 2750, 2990, 4000) ~ "used_excellent",
                          condition_id %in% c(3000, 5000) ~ "used",
                          condition_id %in% c(3010, 6000) ~ "used_acceptable",
                          condition == "NEW" ~ "new",                           # the synthetic file: English names, no code
                          condition == "LIKE_NEW" ~ "new_other",
                          condition == "USED_EXCELLENT" ~ "used_excellent",
                          condition == "USED_ACCEPTABLE" ~ "used_acceptable",
                          TRUE ~ "used"),
    condition = factor(condition, levels = c("used", "used_acceptable", "used_excellent", "new_other", "new")),  # "used" first: the reference
    category = factor(category),
    seller_type = factor(coalesce(seller_type, "UNKNOWN"))              # six listings carry no seller type
  )

# ---- 4. fill the gaps -------------------------------------------------------
# Length is in the title of 300 listings only. A gap gets the median length of
# its category (skis about 156 cm, poles 115); goggles have no length at all and
# get the overall median. length_missing keeps the information that it was a gap.
listings <- listings |>
  group_by(category) |>
  mutate(length_cm = coalesce(length_cm, median(length_cm, na.rm = TRUE))) |>
  ungroup()
listings <- mutate(listings, length_cm = coalesce(length_cm, median(length_cm, na.rm = TRUE)))

# Brands with fewer than 15 listings become "Other": a model cannot learn a price
# from five listings, and a brand seen only in the test rows would break predict().
listings <- mutate(listings, brand = fct_lump_min(brand, min = 15, other_level = "Other"))

table(listings$brand)                 # eight brands and Other
table(listings$condition)             # most listings are used or new
summary(listings$length_cm)           # no NA left
sum(!is.na(listings$model_year))      # the year is known for 367 listings only: not used below

# ---- 5. one split: 80 percent to learn from, 20 percent to judge on ---------
# The test rows are not touched until the error is computed.
set.seed(2026)
n_train <- round(0.8 * nrow(listings))
train_rows <- sample(nrow(listings), size = n_train)
train <- listings[train_rows, ]
test <- listings[-train_rows, ]
nrow(train)                           # 1,598
nrow(test)                            # 399

# ---- 6. three models --------------------------------------------------------
# Baseline: every item costs the median training price.
pred_median <- rep(median(train$price), nrow(test))

# Linear model on log(price): prices are skewed, and on the log scale every
# effect is a percent change. exp() brings the predictions back to euros.
fit_lm <- lm(log(price) ~ category + condition + seller_type + brand + length_cm + length_missing +
               kids + free_shipping + image_count + days_listed, data = train)
pred_lm <- exp(predict(fit_lm, newdata = test))

# Random forest on the same features, fitted on the price in euros.
fit_rf <- ranger(price ~ category + condition + seller_type + brand + length_cm + length_missing +
                   kids + free_shipping + image_count + days_listed,
                 data = train, num.trees = 500, seed = 2026)
pred_rf <- predict(fit_rf, data = test)$predictions

# ---- 7. the error in euros on the test rows ---------------------------------
# Mean absolute error: how far off the model is on a typical listing, in euros.
mae_median <- mean(abs(test$price - pred_median))
mae_lm <- mean(abs(test$price - pred_lm))
mae_rf <- mean(abs(test$price - pred_rf))
results <- tibble(model = c("median baseline", "lm on log(price)", "random forest"),
                  mae_eur = round(c(mae_median, mae_lm, mae_rf), 1))
print(results)

# The forest has the smaller error here. Change this line when your model wins.
test$predicted_price <- round(pred_rf, 2)

# The ten worst errors: what do they have in common? Bundles, bags, antiques?
worst <- test |>
  mutate(abs_error = round(abs(price - predicted_price)), title = str_trunc(title, 50)) |>
  arrange(-abs_error) |>
  select(title, category, price, predicted_price, abs_error)
print(head(worst, 10))

# ---- 8. checks --------------------------------------------------------------
# What must be true. If one line is wrong, R stops here and names it.
stopifnot(
  "test rows are the rows not used for training" = nrow(test) == nrow(listings) - nrow(train),
  "one prediction per test row" = length(pred_rf) == nrow(test),
  "no NA predictions" = all(!is.na(test$predicted_price)),
  "all predictions positive" = all(test$predicted_price > 0),
  "no listing in both train and test" = n_distinct(c(train$item_id, test$item_id)) == nrow(listings)
)

# ---- 9. save the predictions ------------------------------------------------
predictions <- select(test, item_id, price, predicted_price)
write_csv(predictions, "outputs/predictions.csv")

# ---- 10. one picture --------------------------------------------------------
# Predicted against actual on log axes. A point far above the line is a listing
# the model thought dearer than it is; the dashed line is a perfect prediction.
p <- ggplot(test, aes(x = price, y = predicted_price)) +
  geom_point(alpha = 0.5) + geom_abline(linetype = "dashed") +
  scale_x_log10() + scale_y_log10() +
  labs(title = "Predicted against actual price, random forest, test rows",
       x = "Actual price (EUR)", y = "Predicted price (EUR)")
ggsave("outputs/price_residuals.png", p, width = 7, height = 4, dpi = 120)

# ---- 11. one line for the log -----------------------------------------------
cat("price model:", nrow(train), "training rows,", nrow(test), "test rows; MAE median",
    round(mae_median), "lm", round(mae_lm), "forest", round(mae_rf),
    "EUR; predictions in outputs/predictions.csv\n")
