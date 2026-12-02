# R/00_setup.R: install the packages the scripts use, create the folders.
# Run once: source("R/00_setup.R") from the project folder (the one with
# rdmai_data.Rproj). After that, every script starts with its own library() lines.

# ---- 1. the packages --------------------------------------------------------
# readr reads and writes CSV, dplyr and tidyr tidy tables, stringr handles text,
# lubridate dates, ggplot2 draws, httr2 talks to APIs, jsonlite reads JSON,
# rvest reads HTML, caret fits the models in R/05b, ranger is the random forest.
packages <- c("readr", "dplyr", "tidyr", "stringr", "lubridate", "ggplot2",
              "httr2", "jsonlite", "rvest", "forcats",
              "caret", "ranger", "glmnet", "rpart", "mgcv", "xgboost")

installed <- packages %in% rownames(installed.packages())
print(data.frame(package = packages, installed = installed))

# Install only what is missing. Nothing happens if everything is there.
if (any(!installed)) {
  install.packages(packages[!installed], repos = "https://cloud.r-project.org")
}

# ---- 2. the folders ---------------------------------------------------------
# Scripts read data/raw, write data/clean and outputs, and cache downloads in data/cache.
dir.create("data/clean", showWarnings = FALSE)
dir.create("data/cache", showWarnings = FALSE)
dir.create("outputs", showWarnings = FALSE)

# ---- 3. check ---------------------------------------------------------------
stopifnot(
  "working directory is the project folder" = file.exists("rdmai_data.Rproj"),
  "all packages installed" = all(packages %in% rownames(installed.packages())),
  "folders exist" = all(dir.exists(c("data/clean", "data/cache", "outputs")))
)
cat("Setup complete. Next: source(\"R/01_local_reviews.R\")\n")
