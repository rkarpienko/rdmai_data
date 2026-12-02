# R/00_setup.R -- packages and folders
#
# What: lists the packages the course scripts need, tells you which ones are
#       missing, installs them on request, and creates the working folders.
# Inputs:  none.
# Outputs: folders data/clean, data/cache, outputs (created if missing).
# How to run: source("R/00_setup.R") from the project root, then ONCE:
#             ensure_packages(install = TRUE)
#   or from a terminal:
#             "C:/Program Files/R/R-4.5.2/bin/Rscript.exe" R/00_setup.R
# Every other script sources this file at the top.

# All scripts assume the working directory is the project root.
if (!file.exists("R/00_setup.R")) {
  stop("Please set the working directory to the project root (the folder ",
       "that contains rdmai_data.Rproj) and run again.")
}

# Packages used across the scripts.
NEEDED <- c("readr", "dplyr", "tidyr", "ggplot2", "stringr", "lubridate",
            "httr2", "jsonlite", "rvest", "ranger",
            "glmnet", "rpart", "mgcv", "xgboost")   # R/05b_model_ladder.R

# Print which packages are missing. Install them only when install = TRUE.
ensure_packages <- function(pkgs = NEEDED, install = FALSE) {
  missing <- pkgs[!pkgs %in% rownames(installed.packages())]
  if (length(missing) == 0) {
    cat("All", length(pkgs), "packages are installed.\n")
  } else {
    cat("Missing packages:", paste(missing, collapse = ", "), "\n")
    if (install) {
      install.packages(missing, repos = "https://cloud.r-project.org")
    } else {
      cat("Run ensure_packages(install = TRUE) to install them.\n")
    }
  }
  invisible(missing)
}

# Create the folders the scripts write into.
FOLDERS <- c("data/clean", "data/cache", "outputs")
for (folder in FOLDERS) {
  if (!dir.exists(folder)) dir.create(folder, recursive = TRUE)
}

ensure_packages()

# ---- checks -----------------------------------------------------------------
source("R/04_checks.R")
pkg_status <- data.frame(package = NEEDED,
                         installed = NEEDED %in% rownames(installed.packages()))
check_table(pkg_status, expect_rows = length(NEEDED),
            rules = list("all packages installed" = pkg_status$installed,
                         "folders exist" = dir.exists(FOLDERS)))
