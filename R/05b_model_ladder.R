# R/05b_model_ladder.R: seven rungs of price models on one split, from the median
# to gradient boosting. Rungs 2 to 7 are the same caret::train() call with a
# different method string; after each rung the script prints what you can still
# say about the model. Every rung is judged on the same five CV folds and the
# same test rows, in euros.
# Needs:  data/raw/ski_listings.csv (or the synthetic stand-in); the packages
#         caret, glmnet, mgcv, rpart, ranger, xgboost (R/00_setup.R installs them).
# Writes: outputs/model_ladder_comparison.csv (rung, model, cv_mae, test_mae, median_ape),
#         outputs/model_ladder_gam.png (the GAM smooths).
# Run:    source("R/05b_model_ladder.R") from the project folder; about half a minute.

library(readr)
library(dplyr)
library(stringr)
library(forcats)
library(caret)
library(rpart)
started <- Sys.time()

# ---- 1. read the listings (as in R/05) --------------------------------------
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
nrow(listings)                                   # 1,997 listings
summary(listings$price)                          # 5 to 1,805 euros, median 70
table(listings$category)                         # more than half are skis
colSums(is.na(listings))[c("price", "seller_type", "listing_date", "model_year")]

# ---- 3. features: the mutate from R/05, plus six keyword flags --------------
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
    seller_type = factor(coalesce(seller_type, "UNKNOWN")),             # six listings carry no seller type
    kw_touren = str_detect(title, regex("Touren", ignore_case = TRUE)),                  # touring gear is light and dear
    kw_race = str_detect(title, regex("Race|Renn|Slalom|World ?cup", ignore_case = TRUE)),   # race gear
    kw_langlauf = str_detect(title, regex("Langlauf|Skating|Nordic", ignore_case = TRUE)),   # cross-country: a cheaper market
    kw_bindung = str_detect(title, regex("Bindung|Binding", ignore_case = TRUE)),       # ski sold with a binding
    kw_set = str_detect(title, regex("\\bSet\\b|Komplett|Paket", ignore_case = TRUE)),  # bundles
    kw_tasche = str_detect(title, regex("Tasche|\\bBag\\b|Sack|Hülle", ignore_case = TRUE))   # a bag, not a ski
  )

# ---- 4. fill the gaps (as in R/05) ------------------------------------------
listings <- listings |>
  group_by(category) |>
  mutate(length_cm = coalesce(length_cm, median(length_cm, na.rm = TRUE))) |>
  ungroup()
listings <- mutate(listings, length_cm = coalesce(length_cm, median(length_cm, na.rm = TRUE)))
listings <- mutate(listings, brand = fct_lump_min(brand, min = 15, other_level = "Other"))

table(listings$brand)                 # eight brands and Other
table(listings$condition)             # used_acceptable has three listings: watch its coefficient
colSums(listings[, c("kids", "kw_touren", "kw_race", "kw_langlauf", "kw_bindung", "kw_set", "kw_tasche")])

# ---- 5. one split and one set of folds for every rung -----------------------
set.seed(2026)
n_train <- round(0.8 * nrow(listings))
train_rows <- sample(nrow(listings), size = n_train)
train <- listings[train_rows, ]
test <- listings[-train_rows, ]
cat("Train", nrow(train), "rows, test", nrow(test), "rows\n")

# Five-fold cross-validation on the training rows. set.seed(2026) right before
# every train() makes caret draw the same five folds each time. savePredictions
# keeps the out-of-fold predictions, so the CV error can be computed in euros
# also for the models fitted on log(price). metric = "MAE" picks the tuning
# value with the smallest mean absolute error.
cv <- trainControl(method = "cv", number = 5, savePredictions = "final")

# ---- Rung 1: the median, then one median per category and condition ---------
# What you can say: "a used ski costs about 60 euros". The whole model is one
# table, nothing is estimated, so there is no cross-validation number.
pred_median <- rep(median(train$price), nrow(test))
mae_median <- mean(abs(test$price - pred_median))
ape_median <- 100 * median(abs(test$price - pred_median) / test$price)
cat("\nRung 1, median:", round(median(train$price)), "EUR for every listing\n")

group_medians <- train |>
  group_by(category, condition) |>
  summarise(group_median = median(price), n = n(), .groups = "drop")
print(group_medians, n = 30)
test_groups <- left_join(test, group_medians, by = c("category", "condition"))
pred_groups <- coalesce(test_groups$group_median, median(train$price))   # a group unseen in training gets the overall median
mae_groups <- mean(abs(test$price - pred_groups))
ape_groups <- 100 * median(abs(test$price - pred_groups) / test$price)

# ---- Rung 2: linear model on log(price) -------------------------------------
# What you can say: every coefficient is a percent change in price with a
# confidence interval, compared with the reference (a used ski, Other brand,
# business seller). exp(coefficient) - 1 turns the log effect into a percent.
set.seed(2026)
fit_lm <- train(log(price) ~ category + condition + seller_type + brand + length_cm + length_missing +
                  kids + free_shipping + image_count + days_listed +
                  kw_touren + kw_race + kw_langlauf + kw_bindung + kw_set + kw_tasche,
                data = train, method = "lm", trControl = cv, metric = "MAE")
pred_lm <- exp(predict(fit_lm, test))
mae_lm <- mean(abs(test$price - pred_lm))
ape_lm <- 100 * median(abs(test$price - pred_lm) / test$price)
cv_lm <- mutate(fit_lm$pred, obs = exp(obs), pred = exp(pred))       # out-of-fold predictions, back in euros
cv_mae_lm <- mean(abs(cv_lm$obs - cv_lm$pred))
cat("\nRung 2, lm on log(price): CV MAE", round(cv_mae_lm, 1), "EUR\n")

lm_coefs <- coef(fit_lm$finalModel)
lm_ci <- confint(fit_lm$finalModel)
lm_effects <- tibble(term = names(lm_coefs),
                     pct = round(100 * (exp(lm_coefs) - 1), 1),
                     pct_low = round(100 * (exp(lm_ci[, 1]) - 1), 1),
                     pct_high = round(100 * (exp(lm_ci[, 2]) - 1), 1))
lm_effects <- lm_effects |>
  filter(term != "(Intercept)") |>
  arrange(-abs(pct))
print(lm_effects, n = 12)     # the largest effects in percent, with 95 percent intervals

# ---- Rung 3: lasso ----------------------------------------------------------
# What you can say: which features survive the penalty and in which direction.
# The sizes are shrunk towards zero, so they are no longer clean effects.
# The grid is the set of penalties the cross-validation chooses from.
lasso_grid <- data.frame(alpha = 1, lambda = c(0.001, 0.003, 0.01, 0.03, 0.1))
set.seed(2026)
fit_lasso <- train(log(price) ~ category + condition + seller_type + brand + length_cm + length_missing +
                     kids + free_shipping + image_count + days_listed +
                     kw_touren + kw_race + kw_langlauf + kw_bindung + kw_set + kw_tasche,
                   data = train, method = "glmnet", tuneGrid = lasso_grid, trControl = cv, metric = "MAE")
pred_lasso <- exp(predict(fit_lasso, test))
mae_lasso <- mean(abs(test$price - pred_lasso))
ape_lasso <- 100 * median(abs(test$price - pred_lasso) / test$price)
cv_lasso <- mutate(fit_lasso$pred, obs = exp(obs), pred = exp(pred))
cv_mae_lasso <- mean(abs(cv_lasso$obs - cv_lasso$pred))
cat("\nRung 3, lasso: CV MAE", round(cv_mae_lasso, 1), "EUR at lambda", fit_lasso$bestTune$lambda, "\n")

# With 1,600 rows and 31 columns the penalty has little to do: the smallest
# lambda wins and every coefficient survives. The strictest lambda shows which
# features the lasso keeps longest.
print(select(fit_lasso$results, lambda, MAE))         # the tuning table, MAE on the log scale
lasso_coefs <- as.matrix(coef(fit_lasso$finalModel, s = fit_lasso$bestTune$lambda))
lasso_effects <- tibble(term = rownames(lasso_coefs), coef = lasso_coefs[, 1])
lasso_effects <- lasso_effects |>
  filter(coef != 0, term != "(Intercept)") |>
  mutate(pct = round(100 * (exp(coef) - 1), 1)) |>
  arrange(-abs(coef))
cat(nrow(lasso_effects), "of", nrow(lasso_coefs) - 1, "coefficients survive at the chosen lambda\n")
print(lasso_effects, n = 40)
strict_coefs <- as.matrix(coef(fit_lasso$finalModel, s = 0.1))
cat("Kept at the strictest lambda in the grid (0.1):\n")
print(round(strict_coefs[strict_coefs[, 1] != 0, ], 2))

# ---- Rung 4: generalised additive model -------------------------------------
# What you can say: the shape of each numeric effect (a curve, not one slope);
# the factor effects read as in the lm. caret wraps every numeric predictor with
# more than ten distinct values in a smooth s() and drops dummies that are
# almost constant (fewer than one in twenty rows), so the small categories and
# rare brands are not in this model: a limit of the wrapper, not of GAMs.
gam_grid <- data.frame(select = FALSE, method = "REML")
set.seed(2026)
fit_gam <- train(log(price) ~ category + condition + seller_type + brand + length_cm + length_missing +
                   kids + free_shipping + image_count + days_listed +
                   kw_touren + kw_race + kw_langlauf + kw_bindung + kw_set + kw_tasche,
                 data = train, method = "gam", tuneGrid = gam_grid, trControl = cv, metric = "MAE")
pred_gam <- exp(predict(fit_gam, test))
mae_gam <- mean(abs(test$price - pred_gam))
ape_gam <- 100 * median(abs(test$price - pred_gam) / test$price)
cv_gam <- mutate(fit_gam$pred, obs = exp(obs), pred = exp(pred))
cv_mae_gam <- mean(abs(cv_gam$obs - cv_gam$pred))
cat("\nRung 4, GAM: CV MAE", round(cv_mae_gam, 1), "EUR\n")

print(fit_gam$finalModel$formula)                 # the terms caret kept, smooths marked s()
gam_summary <- summary(fit_gam$finalModel)
print(round(gam_summary$s.table, 2))              # edf near 1 means a straight line would do
png("outputs/model_ladder_gam.png", width = 1100, height = 400, res = 110)
plot(fit_gam$finalModel, pages = 1, shade = TRUE)
dev.off()

# ---- Rung 5: decision tree --------------------------------------------------
# What you can say: a page of if-then rules in euros. Fitted on the price itself
# so the leaves read as prices. Brittle: another split gives another tree.
# The grid tunes the pruning (cp); depth and leaf size are fixed in the control.
tree_grid <- data.frame(cp = c(0.005, 0.01, 0.02))
tree_control <- rpart.control(maxdepth = 4, minbucket = 20)
set.seed(2026)
fit_tree <- train(price ~ category + condition + seller_type + brand + length_cm + length_missing +
                    kids + free_shipping + image_count + days_listed +
                    kw_touren + kw_race + kw_langlauf + kw_bindung + kw_set + kw_tasche,
                  data = train, method = "rpart", tuneGrid = tree_grid, control = tree_control,
                  trControl = cv, metric = "MAE")
pred_tree <- predict(fit_tree, test)
mae_tree <- mean(abs(test$price - pred_tree))
ape_tree <- 100 * median(abs(test$price - pred_tree) / test$price)
cv_tree <- fit_tree$pred
cv_mae_tree <- mean(abs(cv_tree$obs - cv_tree$pred))
cat("\nRung 5, tree: CV MAE", round(cv_mae_tree, 1), "EUR at cp", fit_tree$bestTune$cp, "\n")

print(fit_tree$finalModel)      # n = rows in the node, yval = mean price in euros; a dummy >= 0.5 means "yes"

# ---- Rung 6: random forest --------------------------------------------------
# What you can say: which features matter (permutation importance: how much the
# error grows when one feature is shuffled), not how or by how much.
forest_grid <- data.frame(mtry = c(5, 10, 15), splitrule = "variance", min.node.size = 5)
set.seed(2026)
fit_forest <- train(price ~ category + condition + seller_type + brand + length_cm + length_missing +
                      kids + free_shipping + image_count + days_listed +
                      kw_touren + kw_race + kw_langlauf + kw_bindung + kw_set + kw_tasche,
                    data = train, method = "ranger", tuneGrid = forest_grid,
                    num.trees = 500, importance = "permutation", trControl = cv, metric = "MAE")
pred_forest <- predict(fit_forest, test)
mae_forest <- mean(abs(test$price - pred_forest))
ape_forest <- 100 * median(abs(test$price - pred_forest) / test$price)
cv_forest <- fit_forest$pred
cv_mae_forest <- mean(abs(cv_forest$obs - cv_forest$pred))
cat("\nRung 6, random forest: CV MAE", round(cv_mae_forest, 1), "EUR at mtry", fit_forest$bestTune$mtry, "\n")

print(varImp(fit_forest))       # scaled to 100 for the most important feature

# ---- Rung 7: gradient boosting ----------------------------------------------
# What you can say: an importance ranking (gain) and a tuning table. The model
# itself is 300 small trees that no one reads. The grid tries two depths and
# fixes the rest; verbosity = 0 keeps xgboost quiet.
boost_grid <- data.frame(nrounds = 300, max_depth = c(3, 5), eta = 0.05, gamma = 0,
                         colsample_bytree = 0.8, min_child_weight = 5, subsample = 0.8)
set.seed(2026)
fit_boost <- train(log(price) ~ category + condition + seller_type + brand + length_cm + length_missing +
                     kids + free_shipping + image_count + days_listed +
                     kw_touren + kw_race + kw_langlauf + kw_bindung + kw_set + kw_tasche,
                   data = train, method = "xgbTree", tuneGrid = boost_grid, verbosity = 0,
                   trControl = cv, metric = "MAE")
pred_boost <- exp(predict(fit_boost, test))
mae_boost <- mean(abs(test$price - pred_boost))
ape_boost <- 100 * median(abs(test$price - pred_boost) / test$price)
cv_boost <- mutate(fit_boost$pred, obs = exp(obs), pred = exp(pred))
cv_mae_boost <- mean(abs(cv_boost$obs - cv_boost$pred))
cat("\nRung 7, boosting: CV MAE", round(cv_mae_boost, 1), "EUR at depth", fit_boost$bestTune$max_depth, "\n")

print(select(fit_boost$results, max_depth, MAE, RMSE))    # the tuning table, errors on the log scale
print(varImp(fit_boost))

# ---- 6. the comparison: one table, same folds and same test rows for every rung
# cv_mae: mean absolute error on the out-of-fold training rows (NA for rung 1,
# nothing was estimated). test_mae: on the 20 percent held out. median_ape: the
# median absolute error in percent of the price. All in euros before averaging.
comparison <- tibble(
  rung = c(1, 1, 2, 3, 4, 5, 6, 7),
  model = c("median", "group medians", "lm on log(price)", "lasso", "gam", "tree", "random forest", "boosting"),
  cv_mae = c(NA, NA, cv_mae_lm, cv_mae_lasso, cv_mae_gam, cv_mae_tree, cv_mae_forest, cv_mae_boost),
  test_mae = c(mae_median, mae_groups, mae_lm, mae_lasso, mae_gam, mae_tree, mae_forest, mae_boost),
  median_ape = c(ape_median, ape_groups, ape_lm, ape_lasso, ape_gam, ape_tree, ape_forest, ape_boost)
)
comparison <- mutate(comparison, cv_mae = round(cv_mae, 1), test_mae = round(test_mae, 1), median_ape = round(median_ape, 1))
cat("\n")
print(comparison)
write_csv(comparison, "outputs/model_ladder_comparison.csv")

# ---- 7. the ten worst test errors of the best rung --------------------------
# Best by the cross-validation error: the test rows take no part in the choice.
predictions <- tibble(median = pred_median, `group medians` = pred_groups, `lm on log(price)` = pred_lm,
                      lasso = pred_lasso, gam = pred_gam, tree = pred_tree,
                      `random forest` = pred_forest, boosting = pred_boost)
best <- comparison$model[which.min(comparison$cv_mae)]
mae_best <- mean(abs(test$price - predictions[[best]]))
cat("\nBest rung by CV MAE:", best, "with test MAE", round(mae_best, 1), "EUR\n")
test$predicted <- round(predictions[[best]])
worst <- test |>
  mutate(abs_error = abs(price - predicted), title = str_trunc(title, 45)) |>
  arrange(-abs_error) |>
  select(title, category, price, predicted, abs_error)
print(head(worst, 10))

# ---- 8. checks --------------------------------------------------------------
stopifnot(
  "no NA prediction from any rung" = !anyNA(predictions),
  "every prediction positive" = all(predictions > 0),
  "every rung scored on the same test rows" = nrow(predictions) == nrow(test),
  "five CV folds stored" = length(fit_lm$control$index) == 5,
  "same CV folds in every rung" = identical(fit_lm$control$index, fit_boost$control$index),
  "at least one rung beats the median baseline" = min(comparison$test_mae) < mae_median,
  "comparison file written" = file.exists("outputs/model_ladder_comparison.csv"),
  "GAM plot written" = file.exists("outputs/model_ladder_gam.png")
)

# ---- 9. one line for the log ------------------------------------------------
elapsed <- Sys.time() - started
cat("model ladder:", nrow(train), "training rows,", nrow(test), "test rows, 8 models; best by CV:", best,
    "with test MAE", round(mae_best), "EUR; runtime", round(as.numeric(elapsed, units = "secs")), "seconds\n")
