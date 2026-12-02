# R/05b_model_ladder.R -- a ladder of price models, from the median to boosting
#
# What: builds the same features as R/05_price_model.R, makes ONE train/test
#       split, and fits seven rungs of models on exactly the same rows:
#         1 median and group medians     5 decision tree (rpart)
#         2 linear model on log(price)   6 random forest (ranger)
#         3 lasso (glmnet)               7 gradient boosting (xgboost)
#         4 GAM with smooths (mgcv)
#       Every rung is scored the same way: 5-fold CV on the training rows
#       (same folds for all), then MAE in euros and the median absolute
#       percentage error on the test rows. After each rung the script prints
#       what you can still say about the model. The point of the exercise: an
#       agent writes any rung in a minute, but each step up costs some of the
#       story you can tell a client. Predictions of log models are brought
#       back to euros before any error is computed.
# Needs: data/raw/ski_listings.csv (falls back to the synthetic file) and the
#        packages readr, dplyr, stringr, glmnet, mgcv, rpart, ranger, xgboost.
# Outputs: outputs/model_ladder_comparison.csv (rung, model, cv_mae, test_mae,
#          median_ape) and outputs/model_ladder_gam.png (the two GAM smooths).
# Run: source("R/05b_model_ladder.R") from the project root, or
#   "C:/Program Files/R/R-4.5.2/bin/Rscript.exe" R/05b_model_ladder.R
#   Runs in well under two minutes.

source("R/00_setup.R")
suppressPackageStartupMessages({
  library(readr)
  library(dplyr)
  library(stringr)
  library(glmnet)
  library(mgcv)
  library(rpart)
  library(ranger)
  library(xgboost)
})
source("R/04_checks.R")
t_start <- Sys.time()

# ---- 1. load the listings (as in R/05) --------------------------------------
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

# ---- 2. features (copied from R/05, plus keyword flags and a year flag) ------
BRANDS <- c("Atomic", "Head", "Rossignol", "Salomon", "Fischer", "Völkl",
            "Blizzard", "Elan", "Nordica", "K2", "Dynastar", "Stöckli")
brand_pattern <- regex(paste(BRANDS, collapse = "|"), ignore_case = TRUE)

# Words in the title that should move the price. One flag per entry.
KEYWORDS <- c(
  touren    = "Touren|Tourenski",                   # touring gear is light and dear
  carving   = "Carv",                                # mainstream piste skis
  freeride  = "Freeride|Freiride|Powder",            # wide, often newer skis
  race      = "Race|Renn|Slalom|Worldcup|World Cup", # race gear, expensive new
  freestyle = "Freestyle|Twin",                      # park skis
  langlauf  = "Langlauf|Skating|Nordic",             # cross-country, a cheaper market
  bindung   = "Bindung|Binding",                     # ski sold with a binding
  set       = "\\bSet\\b|Komplett|Paket",            # bundles
  damen     = "Damen|Women|Lady|Woman",              # women's gear
  herren    = "Herren|\\bMen\\b",                    # men's gear
  tasche    = "Tasche|\\bBag\\b|Sack|Hülle",         # a bag, not a ski
  neu       = "\\bneu\\b|\\bnew\\b|ungetragen|ungefahren")  # "new" written in the title

# Condition: eBay gives a numeric conditionId plus a name in the language of the
# marketplace; the synthetic file gives English names. Both go to five groups.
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
    category = factor(category),
    seller_type = coalesce(seller_type, "UNKNOWN"),                      # a few listings carry no seller type
    length_missing = is.na(length_cm),                                  # flag before imputing
    model_year_missing = is.na(model_year)                              # flag before imputing
  ) |>
  group_by(category) |>
  mutate(length_cm = coalesce(length_cm, median(length_cm, na.rm = TRUE))) |>  # category median
  ungroup() |>
  mutate(length_cm = coalesce(length_cm, median(length_cm, na.rm = TRUE)),      # overall median
         model_year = coalesce(model_year, median(model_year, na.rm = TRUE)))   # overall median
for (k in names(KEYWORDS)) {
  d[[paste0("kw_", k)]] <- str_detect(d$title, regex(KEYWORDS[[k]], ignore_case = TRUE))
}

# Rare levels go to a common level: a level that appears only in the test rows
# (or only in one CV fold) makes predict() fail, and a model cannot learn a
# price from three listings. Same rule as the rare-brand rule in R/05.
rare_brands <- names(which(table(d$brand) < 15))
d$brand <- factor(ifelse(d$brand %in% rare_brands, "Other", d$brand))
if (sum(d$condition == "used_acceptable") < 15) d$condition[d$condition == "used_acceptable"] <- "used"
if (sum(d$seller_type == "UNKNOWN") < 15) d$seller_type[d$seller_type == "UNKNOWN"] <- "BUSINESS"
# Condition is a plain factor here with "used" as reference, so every
# coefficient reads "x percent compared with a used item".
d$condition <- relevel(factor(d$condition, levels = intersect(CONDITION_LEVELS, unique(d$condition))), ref = "used")
d$seller_type <- factor(d$seller_type)

# ---- 3. one split, one set of folds, for every rung -------------------------
set.seed(2026)
train_rows <- sample(nrow(d), size = round(0.8 * nrow(d)))
test_rows <- setdiff(seq_len(nrow(d)), train_rows)
train <- d[train_rows, ]
test <- d[test_rows, ]
set.seed(2026)
fold_id <- sample(rep(1:5, length.out = nrow(train)))   # 5 CV folds on the training rows
cat(sprintf("Train %d rows, test %d rows, %d CV folds\n", nrow(train), nrow(test), max(fold_id)))

# Two feature sets. The compact one is what a person can still read off a
# coefficient table; the extended one adds the keyword flags and goes to the
# models that can shrink or ignore what does not help (lasso, trees, boosting).
rhs_compact <- c("category", "condition", "seller_type", "brand", "length_cm",
                 "length_missing", "model_year", "model_year_missing", "kids",
                 "free_shipping", "image_count", "days_listed")
rhs_extended <- c(rhs_compact, paste0("kw_", names(KEYWORDS)))
f_small <- log(price) ~ category + condition
f_full <- reformulate(rhs_compact, response = "log(price)")
f_lasso <- reformulate(rhs_extended, response = "log(price)")
f_tree <- reformulate(rhs_extended, response = "price")
# One numeric matrix for glmnet and xgboost, built on all rows so that train
# and test have identical columns. The intercept column is dropped.
X_all <- model.matrix(f_lasso, data = d)[, -1]

mae <- function(actual, predicted) mean(abs(actual - predicted))
median_ape <- function(actual, predicted) 100 * median(abs(actual - predicted) / actual)
pct <- function(b) 100 * (exp(b) - 1)   # a log coefficient as a percent change

# Every rung is a fit function (training rows -> model) and a predict function
# (model, new rows -> euros). The CV loop at the end reuses both.
rungs <- list()
test_preds <- list()
add_rung <- function(rung, model, fit, pred) {
  rungs[[model]] <<- list(rung = rung, model = model, fit = fit, pred = pred)
  m <- fit(train, X_all[train_rows, , drop = FALSE])
  test_preds[[model]] <<- setNames(pred(m, test, X_all[test_rows, , drop = FALSE]), test$item_id)
  cat(sprintf("\n==== Rung %d: %s | test MAE %.1f EUR ====\n", rung, model,
              mae(test$price, test_preds[[model]])))
  invisible(m)
}

# ---- Rung 1: the median, then one median per category x condition -----------
# What you can say: "a used ski costs about X"; the whole model is one table.
m_median <- add_rung(1, "median",
  fit = function(tr, Xtr) median(tr$price),
  pred = function(m, te, Xte) rep(m, nrow(te)))

group_median_fit <- function(tr, Xtr) {
  list(groups = tr |> group_by(category, condition) |> summarise(med = median(price), .groups = "drop"),
       cats = tr |> group_by(category) |> summarise(med_cat = median(price), .groups = "drop"),
       overall = median(tr$price))
}
group_median_pred <- function(m, te, Xte) {
  te |> select(category, condition) |>
    left_join(m$groups, by = c("category", "condition")) |>
    left_join(m$cats, by = "category") |>
    mutate(p = coalesce(med, med_cat, m$overall)) |>
    pull(p)
}
m_groups <- add_rung(1, "group medians", group_median_fit, group_median_pred)
cat("Median price per category and condition (training rows):\n")
m_groups$groups |> mutate(med = round(med, 1)) |>
  tidyr::pivot_wider(names_from = condition, values_from = med) |>
  as.data.frame() |> print(row.names = FALSE)

# ---- Rung 2: linear model on log(price) -------------------------------------
# What you can say: each coefficient is a percent change with a confidence
# interval, and anova() tells you whether the extra features earn their place.
m_lm <- add_rung(2, "lm log(price)",
  fit = function(tr, Xtr) lm(f_full, data = tr),
  pred = function(m, te, Xte) exp(predict(m, newdata = te)))
m_lm_small <- lm(f_small, data = train)
cat("Does the full model beat category + condition alone? anova():\n")
print(anova(m_lm_small, m_lm))
ci <- confint(m_lm)
effects <- data.frame(term = rownames(ci), estimate = coef(m_lm),
                      pct = round(pct(coef(m_lm)), 1),
                      pct_low = round(pct(ci[, 1]), 1), pct_high = round(pct(ci[, 2]), 1),
                      row.names = NULL)
effects <- effects[effects$term != "(Intercept)", ]
effects <- effects[order(-abs(effects$estimate)), ]
cat("\nCoefficients as percent change in price, with 95% intervals (largest first):\n")
print(head(effects[, c("term", "pct", "pct_low", "pct_high")], 12), row.names = FALSE)
cat("\nThe three largest effects:\n")
for (i in 1:3) {
  cat(sprintf("  %s: %+.0f%% (95%% CI %+.0f%% to %+.0f%%)\n", effects$term[i],
              effects$pct[i], effects$pct_low[i], effects$pct_high[i]))
}
cat("  (numeric terms such as length_cm are per unit; flags compare with the reference level)\n")
cat(sprintf("Adjusted R squared on log(price): %.2f\n", summary(m_lm)$adj.r.squared))

# ---- Rung 3: lasso on the extended matrix ------------------------------------
# What you can say: which features survive the penalty, and their direction.
# The size of a shrunken coefficient is no longer an unbiased effect.
m_lasso <- add_rung(3, "lasso (glmnet)",
  fit = function(tr, Xtr) {
    set.seed(2026)
    cv.glmnet(Xtr, log(tr$price), alpha = 1, nfolds = 5)
  },
  pred = function(m, te, Xte) exp(as.numeric(predict(m, newx = Xte, s = "lambda.min"))))
coefs <- as.matrix(coef(m_lasso, s = "lambda.min"))
surv <- data.frame(term = rownames(coefs), coef = round(coefs[, 1], 3), pct = round(pct(coefs[, 1]), 1), row.names = NULL)
surv <- surv[surv$coef != 0 & surv$term != "(Intercept)", ]
surv <- surv[order(-abs(surv$coef)), ]
cat(sprintf("%d of %d coefficients survive at lambda.min (%d at the stricter lambda.1se):\n",
            nrow(surv), ncol(X_all), sum(as.matrix(coef(m_lasso, s = "lambda.1se"))[-1, 1] != 0)))
print(surv, row.names = FALSE)

# ---- Rung 4: GAM with smooth terms for length and model year -----------------
# What you can say: the shape of the length and year effects (a plot), plus
# the factor coefficients as in the lm. NA in length or year was replaced by
# the median and flagged, so the smooth is estimated on real values only in
# effect: the flag absorbs the imputed rows.
f_gam <- reformulate(c("s(length_cm)", "s(model_year, k = 5)", setdiff(rhs_compact, c("length_cm", "model_year"))),
                     response = "log(price)")
m_gam <- add_rung(4, "GAM (mgcv)",
  fit = function(tr, Xtr) gam(f_gam, data = tr, method = "REML"),
  pred = function(m, te, Xte) exp(as.numeric(predict(m, newdata = te))))
cat("Smooth terms (edf near 1 means a straight line would do):\n")
print(round(summary(m_gam)$s.table, 3))
png("outputs/model_ladder_gam.png", width = 1100, height = 450, res = 110)
plot(m_gam, pages = 1, shade = TRUE, scale = 0)
dev.off()
cat("Smooth plots written to outputs/model_ladder_gam.png\n")

# ---- Rung 5: decision tree -----------------------------------------------------
# What you can say: a set of if-then rules in euros that fits on one page.
# The tree is fitted on the price in euros so that the leaves read as prices.
m_tree <- add_rung(5, "tree (rpart)",
  fit = function(tr, Xtr) rpart(f_tree, data = tr, method = "anova",
                                control = rpart.control(cp = 0.01, maxdepth = 4, minbucket = 20)),
  pred = function(m, te, Xte) as.numeric(predict(m, newdata = te)))
cat("The tree as text (n = rows in the node, yval = mean price in euros):\n")
print(m_tree, digits = 4)

# ---- Rung 6: random forest -----------------------------------------------------
# What you can say: which features matter (permutation importance), not how.
m_rf <- add_rung(6, "random forest (ranger)",
  fit = function(tr, Xtr) ranger(f_tree, data = tr, num.trees = 500,
                                 importance = "permutation", seed = 2026),
  pred = function(m, te, Xte) predict(m, data = te)$predictions)
imp_rf <- sort(importance(m_rf), decreasing = TRUE)
cat("Permutation importance (increase in MSE when the feature is shuffled), top 10:\n")
print(round(head(imp_rf, 10), 0))

# ---- Rung 7: gradient boosting -------------------------------------------------
# What you can say: the same importance ranking, plus a tuning table. The
# model itself is hundreds of trees that no one reads.
xgb_folds <- lapply(1:5, function(k) which(fold_id == k))   # the same five folds
dtrain <- xgb.DMatrix(X_all[train_rows, , drop = FALSE], label = log(train$price))
xgb_tuning <- lapply(c(3, 5), function(depth) {
  set.seed(2026)
  cv <- xgb.cv(params = list(objective = "reg:squarederror", eta = 0.05, max_depth = depth,
                             subsample = 0.8, colsample_bytree = 0.8, min_child_weight = 5),
               data = dtrain, nrounds = 400, folds = xgb_folds,
               early_stopping_rounds = 25, verbose = 0)
  data.frame(max_depth = depth, best_rounds = cv$best_iteration,
             cv_rmse_log = round(cv$evaluation_log$test_rmse_mean[cv$best_iteration], 4))
})
xgb_tuning <- do.call(rbind, xgb_tuning)
xgb_best <- xgb_tuning[which.min(xgb_tuning$cv_rmse_log), ]
xgb_params <- list(objective = "reg:squarederror", eta = 0.05, max_depth = xgb_best$max_depth,
                   subsample = 0.8, colsample_bytree = 0.8, min_child_weight = 5)
m_xgb <- add_rung(7, "boosting (xgboost)",
  fit = function(tr, Xtr) {
    set.seed(2026)
    xgb.train(params = xgb_params, data = xgb.DMatrix(Xtr, label = log(tr$price)),
              nrounds = xgb_best$best_rounds, verbose = 0)
  },
  pred = function(m, te, Xte) exp(predict(m, newdata = Xte)))
cat("xgb.cv over depth 3 and 5 (eta 0.05, RMSE on the log scale):\n")
print(xgb_tuning, row.names = FALSE)
cat(sprintf("Chosen: depth %d with %d rounds\n", xgb_best$max_depth, xgb_best$best_rounds))
imp_xgb <- as.data.frame(xgb.importance(model = m_xgb))
cat("Importance by gain, top 10:\n")
print(head(transform(imp_xgb[, c("Feature", "Gain")], Gain = round(Gain, 3)), 10), row.names = FALSE)

# ---- 4. 5-fold CV on the training rows, same folds for every rung ------------
cat("\n==== 5-fold CV on the training rows ====\n")
cv_mae <- sapply(names(rungs), function(nm) {
  r <- rungs[[nm]]
  fold_errors <- sapply(1:5, function(k) {
    tr_idx <- train_rows[fold_id != k]
    va_idx <- train_rows[fold_id == k]
    m <- r$fit(d[tr_idx, ], X_all[tr_idx, , drop = FALSE])
    mae(d$price[va_idx], r$pred(m, d[va_idx, ], X_all[va_idx, , drop = FALSE]))
  })
  cat(sprintf("  %-24s fold MAE: %s\n", nm, paste(round(fold_errors), collapse = " ")))
  mean(fold_errors)
})

# ---- 5. the comparison table ----------------------------------------------------
comparison <- data.frame(
  rung = sapply(rungs, function(r) r$rung),
  model = names(rungs),
  cv_mae = round(cv_mae, 1),
  test_mae = round(sapply(test_preds, function(p) mae(test$price, p)), 1),
  median_ape = round(sapply(test_preds, function(p) median_ape(test$price, p)), 1),
  row.names = NULL)
cat("\n==== Comparison (MAE in euros, median APE in percent, same split for all) ====\n")
print(comparison, row.names = FALSE)
write_csv(comparison, "outputs/model_ladder_comparison.csv")
baseline_mae <- comparison$test_mae[comparison$model == "median"]
beats <- comparison$test_mae < baseline_mae
cat(sprintf("\nBeat the median baseline (%.1f EUR) on the test set: %s\n", baseline_mae,
            paste(comparison$model[beats & comparison$model != "median"], collapse = ", ")))

# ---- 6. the ten worst test errors of the best model -----------------------------
best <- comparison$model[which.min(comparison$test_mae)]
cat(sprintf("\nTen worst test errors of the best model (%s):\n", best))
test |>
  mutate(predicted = round(test_preds[[best]]), abs_error = abs(price - predicted),
         title = str_trunc(title, 45)) |>
  arrange(desc(abs_error)) |>
  select(title, category, price, predicted) |>
  head(10) |>
  as.data.frame() |>
  print(row.names = FALSE)

cat(sprintf("\nRuntime: %.0f seconds\n", as.numeric(Sys.time() - t_start, units = "secs")))

# ---- checks -----------------------------------------------------------------
all_preds <- unlist(test_preds, use.names = FALSE)
check_table(
  comparison, expect_rows = length(rungs),
  required = c("rung", "model", "cv_mae", "test_mae", "median_ape"),
  rules = list(
    "no negative prediction from any model" = all_preds > 0,
    "no NA prediction from any model" = !is.na(all_preds),
    "every model scored on the same test rows" =
      vapply(test_preds, function(p) identical(names(p), test$item_id), logical(1)),
    "train and test rows do not overlap" = length(intersect(train_rows, test_rows)) == 0,
    "rungs that beat the median baseline on the test set" =
      sprintf("%d of %d (list printed above)", sum(beats & comparison$model != "median"),
              sum(comparison$model != "median")),
    "at least one rung beats the median baseline" = any(beats),
    "comparison file written" = file.exists("outputs/model_ladder_comparison.csv"),
    "GAM plot written" = file.exists("outputs/model_ladder_gam.png")
  )
)
