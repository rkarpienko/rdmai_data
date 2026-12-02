# R/04_checks.R -- reusable data checks and sanity plots
#
# What: small helper functions that every script calls at its end. They only
#       return data frames and print; sanity_plots() also saves PNG files.
# Inputs:  a data.frame plus a few options, see each function.
# Outputs: printed tables; sanity_plots() writes PNG files into outputs/.
# How to run: source("R/04_checks.R") from the project root. Nothing runs on
#   its own; the other scripts call check_table() at their end.

# Column name, R class and one example value per column.
check_types <- function(df) {
  example <- vapply(df, function(x) {
    x <- x[!is.na(x)]
    if (length(x) == 0) "" else substr(as.character(x[1]), 1, 40)
  }, character(1))
  data.frame(column = names(df),
             class = vapply(df, function(x) class(x)[1], character(1)),
             example = example, row.names = NULL)
}

# Share of missing values per column (NA, or "" in text columns), largest first.
check_missing <- function(df) {
  is_missing <- function(x) {
    if (is.character(x) || is.factor(x)) is.na(x) | x == "" else is.na(x)
  }
  share <- vapply(df, function(x) mean(is_missing(x)), numeric(1))
  out <- data.frame(column = names(df), share_missing = round(share, 3),
                    row.names = NULL)
  out[order(-out$share_missing), ]
}

# Number of duplicated values in the id column.
check_duplicates <- function(df, id) sum(duplicated(df[[id]]))

# Count values outside the allowed range. ranges = list(Rating = c(1, 5)).
check_ranges <- function(df, ranges) {
  rows <- lapply(names(ranges), function(col) {
    x <- df[[col]]
    lo <- ranges[[col]][1]
    hi <- ranges[[col]][2]
    data.frame(column = col, min = min(x, na.rm = TRUE), max = max(x, na.rm = TRUE),
               outside = sum(x < lo | x > hi, na.rm = TRUE))
  })
  do.call(rbind, rows)
}

# Share of parsed (not NA) values per date column.
check_dates <- function(df, cols) {
  share <- vapply(cols, function(col) mean(!is.na(df[[col]])), numeric(1))
  data.frame(column = cols, share_parsed = round(share, 4), row.names = NULL)
}

# Run the checks above and print one PASS/FAIL/INFO line per check.
# rules: a named list. A logical value or vector gives PASS when nothing is
#   FALSE (NA values are reported but ignored). Anything else, for example a
#   number or a text, is printed as INFO.
check_table <- function(df, expect_rows = NULL, id = NULL, ranges = NULL,
                        dates = NULL, required = NULL, rules = NULL) {
  res <- data.frame(check = character(), result = character(), detail = character())
  add <- function(check, ok, detail = "") {
    result <- if (is.na(ok)) "INFO" else if (ok) "PASS" else "FAIL"
    res <<- rbind(res, data.frame(check = check, result = result, detail = detail))
  }
  # row count
  if (is.null(expect_rows)) {
    add("row count", NA, sprintf("%d rows", nrow(df)))
  } else {
    add(sprintf("%d rows", expect_rows), nrow(df) == expect_rows,
        sprintf("%d rows found", nrow(df)))
  }
  # required columns
  if (!is.null(required)) {
    missing <- setdiff(required, names(df))
    add("required columns present", length(missing) == 0,
        if (length(missing)) paste("missing:", paste(missing, collapse = ", ")) else "")
  }
  # unique id
  if (!is.null(id)) {
    d <- check_duplicates(df, id)
    add(paste("unique", id), d == 0, sprintf("%d duplicates", d))
  }
  # ranges
  for (col in names(ranges)) {
    r <- check_ranges(df, ranges[col])
    add(sprintf("%s within %s to %s", col, ranges[[col]][1], ranges[[col]][2]),
        r$outside == 0, sprintf("%d outside, observed %s to %s", r$outside,
                                format(r$min, digits = 4), format(r$max, digits = 4)))
  }
  # dates
  for (col in dates) {
    share <- check_dates(df, col)$share_parsed
    add(paste(col, "fully parsed"), share == 1, sprintf("%.1f%% parsed", 100 * share))
  }
  # rules
  for (nm in names(rules)) {
    x <- rules[[nm]]
    if (is.logical(x)) {
      n_false <- sum(!x, na.rm = TRUE)
      n_na <- sum(is.na(x))
      detail <- sprintf("%d of %d FALSE", n_false, length(x))
      if (n_na > 0) detail <- paste0(detail, ", ", n_na, " NA ignored")
      add(nm, n_false == 0 && n_na < length(x), detail)
    } else {
      add(nm, NA, paste(x, collapse = ", "))
    }
  }
  n_pass <- sum(res$result == "PASS")
  n_total <- sum(res$result != "INFO")
  print(res, row.names = FALSE, right = FALSE)
  cat(sprintf("%d of %d checks pass\n", n_pass, n_total))
  invisible(res)
}

# Quick plots: a histogram per numeric column and a bar chart per categorical
# column, saved as PNG. Returns the file names.
sanity_plots <- function(df, numeric = NULL, categorical = NULL,
                         prefix = "outputs/plot") {
  files <- character()
  for (col in numeric) {
    d <- data.frame(value = df[[col]])
    p <- ggplot2::ggplot(d, ggplot2::aes(x = value)) +
      ggplot2::geom_histogram(bins = 30) +
      ggplot2::labs(x = col, title = paste("Histogram of", col))
    f <- paste0(prefix, "_", col, "_hist.png")
    ggplot2::ggsave(f, p, width = 7, height = 4, dpi = 120)
    files <- c(files, f)
  }
  for (col in categorical) {
    d <- data.frame(value = factor(df[[col]]))
    p <- ggplot2::ggplot(d, ggplot2::aes(x = value)) +
      ggplot2::geom_bar() +
      ggplot2::labs(x = col, title = paste("Counts of", col))
    f <- paste0(prefix, "_", col, "_bar.png")
    ggplot2::ggsave(f, p, width = 7, height = 4, dpi = 120)
    files <- c(files, f)
  }
  files
}
