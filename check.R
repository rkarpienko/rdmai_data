# check.R: checks a submission for the exercise "predict the price of used ski
# gear": the predictions file, the notes, the script. One PASS or FAIL line per
# check, then the error of the predictions next to the median baseline.
# Needs:  outputs/predictions.csv, outputs/model_notes.md, R/05_price_model.R,
#         data/raw/ski_listings.csv (or the synthetic stand-in).
# Writes: nothing, printed lines only. Exit status 1 on a failure when run with Rscript.
# Run:    source("check.R") from the project folder.

# ---- 1. the predictions file ------------------------------------------------
has_file <- file.exists("outputs/predictions.csv")
cat(ifelse(has_file, "PASS", "FAIL"), "outputs/predictions.csv exists\n")
predictions <- data.frame()
if (has_file) predictions <- read.csv("outputs/predictions.csv", stringsAsFactors = FALSE)

has_cols <- all(c("item_id", "price", "predicted_price") %in% names(predictions))
cat(ifelse(has_cols, "PASS", "FAIL"), "columns item_id, price, predicted_price present\n")

no_na <- has_cols && !anyNA(predictions$item_id) && !anyNA(predictions$price) && !anyNA(predictions$predicted_price)
cat(ifelse(no_na, "PASS", "FAIL"), "no NA values\n")

in_range <- has_cols && all(predictions$predicted_price >= 1 & predictions$predicted_price <= 5000, na.rm = TRUE)
cat(ifelse(in_range, "PASS", "FAIL"), "predicted_price between 1 and 5000 euros\n")

# ---- 2. the ids must come from the listings file ----------------------------
listings_file <- "data/raw/ski_listings.csv"
if (!file.exists(listings_file)) listings_file <- "data/raw/ski_listings_synthetic.csv"
listings <- read.csv(listings_file, stringsAsFactors = FALSE)
ids_known <- has_cols && all(predictions$item_id %in% listings$item_id)
cat(ifelse(ids_known, "PASS", "FAIL"), "every item_id exists in", listings_file, "\n")

# ---- 3. the notes and the script --------------------------------------------
has_notes <- file.exists("outputs/model_notes.md")
notes_text <- ""
if (has_notes) notes_text <- readLines("outputs/model_notes.md", warn = FALSE)
notes_lines <- length(notes_text)
placeholder_left <- any(grepl("replace this", notes_text))
notes_ok <- has_notes && notes_lines >= 10 && !placeholder_left
cat(ifelse(notes_ok, "PASS", "FAIL"), "outputs/model_notes.md written: at least 10 lines and the placeholder replaced:", notes_lines, "lines\n")

has_script <- file.exists("R/05_price_model.R")
cat(ifelse(has_script, "PASS", "FAIL"), "R/05_price_model.R exists\n")

# ---- 4. the error in euros --------------------------------------------------
# Your predictions against the price column of your own file, next to the
# baseline every model has to beat: the median of all listing prices.
median_price <- median(listings$price)
mae_model <- mean(abs(predictions$price - predictions$predicted_price))
mae_median <- mean(abs(predictions$price - median_price))
cat("MAE of your predictions:", round(mae_model, 1), "EUR on", nrow(predictions), "rows\n")
cat("MAE of the median baseline:", round(mae_median, 1), "EUR\n")

# ---- 5. the count -----------------------------------------------------------
n_pass <- sum(has_file, has_cols, no_na, in_range, ids_known, notes_ok, has_script)
cat(n_pass, "of 7 checks pass\n")
if (!interactive() && n_pass < 7) quit(status = 1)
