# check.R -- checks your submission for the exercise "predict the price of used ski gear"
#
# What: reads outputs/predictions.csv and R/05_price_model.R and prints one
#       PASS/FAIL line per check, then "n of m checks pass". Base R only.
# Inputs:  outputs/predictions.csv, R/05_price_model.R, the listings file
#          (data/raw/ski_listings.csv if it exists, else the synthetic one),
#          optional lecturer file data/raw/ski_listings_test_prices.csv
# Outputs: printed lines only. Exit status 1 on failure when run with Rscript.
# How to run: source("check.R") from the project root, or
#   "C:/Program Files/R/R-4.5.2/bin/Rscript.exe" check.R

# md5 of the shipped template, with line endings normalised (see norm_md5).
# Lecturer: after editing the template run norm_md5("R/05_price_model.R")
# and paste the result here.
TEMPLATE_MD5 <- "ee20c546338b663b85609e514c68d484"

results <- data.frame(check = character(), result = character(), detail = character())
add <- function(check, ok, detail = "") {
  result <- if (is.na(ok)) "INFO" else if (ok) "PASS" else "FAIL"
  results <<- rbind(results, data.frame(check = check, result = result, detail = detail))
}
# md5 of a text file after removing CRLF/LF differences (git may change them).
norm_md5 <- function(path) {
  tmp <- tempfile()
  con <- file(tmp, "wb")
  writeLines(readLines(path, warn = FALSE), con, sep = "\n", useBytes = TRUE)
  close(con)
  unname(tools::md5sum(tmp))
}

# ---- 1. predictions file ----------------------------------------------------
pred_file <- "outputs/predictions.csv"
has_pred <- file.exists(pred_file)
add("outputs/predictions.csv exists", has_pred)
pred <- if (has_pred) read.csv(pred_file, stringsAsFactors = FALSE) else data.frame()
has_cols <- all(c("item_id", "predicted_price") %in% names(pred))
add("columns item_id and predicted_price", has_cols,
    if (has_pred) paste(names(pred), collapse = ", ") else "")
if (has_cols) {
  p <- pred$predicted_price
  add("no NA values", !anyNA(pred$item_id) && !anyNA(p),
      sprintf("%d NA", sum(is.na(pred$item_id)) + sum(is.na(p))))
  add("predicted_price > 0 and < 5000", all(p > 0 & p < 5000, na.rm = TRUE),
      sprintf("%d outside, observed %s to %s", sum(!(p > 0 & p < 5000), na.rm = TRUE),
              format(min(p, na.rm = TRUE), digits = 4), format(max(p, na.rm = TRUE), digits = 4)))
  # ids must come from the listings file the model used
  listings_file <- if (file.exists("data/raw/ski_listings.csv")) {
    "data/raw/ski_listings.csv"
  } else {
    "data/raw/ski_listings_synthetic.csv"
  }
  listings <- read.csv(listings_file, stringsAsFactors = FALSE)
  unknown <- sum(!pred$item_id %in% listings$item_id)
  cat("Listings file:", listings_file, "\n")
  add("item_id values exist in the listings", unknown == 0,
      sprintf("%d unknown of %d ids", unknown, nrow(pred)))
}

# ---- 2. the model script ----------------------------------------------------
script <- "R/05_price_model.R"
add("R/05_price_model.R exists", file.exists(script))
if (file.exists(script)) {
  add("you have changed the template", norm_md5(script) != TEMPLATE_MD5,
      "edit R/05_price_model.R first")
}

# ---- 3. lecturer only: error against the held-out prices --------------------
truth_file <- "data/raw/ski_listings_test_prices.csv"
if (file.exists(truth_file) && has_cols) {
  truth <- read.csv(truth_file, stringsAsFactors = FALSE)
  m <- merge(pred, truth, by = "item_id", suffixes = c("_pred", "_true"))
  price_true <- if ("price_true" %in% names(m)) m$price_true else m$price
  mae <- mean(abs(price_true - m$predicted_price))
  add("MAE against held-out prices", NA,
      sprintf("%.1f EUR on %d matched items", mae, nrow(m)))
}

# ---- 4. report --------------------------------------------------------------
print(results, row.names = FALSE, right = FALSE)
n_pass <- sum(results$result == "PASS")
n_total <- sum(results$result != "INFO")
cat(sprintf("%d of %d checks pass\n", n_pass, n_total))
if (!interactive() && n_pass < n_total) quit(status = 1)
