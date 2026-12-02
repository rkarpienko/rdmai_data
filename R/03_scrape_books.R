# R/03_scrape_books.R -- robots.txt check, then scrape books.toscrape.com
#
# What: a small base-R robots.txt checker, shown on a real shop (not allowed)
#       and on books.toscrape.com (a site built for scraping practice). Then
#       scrapes 50 catalogue pages with rvest, caching every page's HTML.
# Inputs:  the two websites (or the cache in data/cache/books/).
# Outputs: data/cache/books/page-{n}.html, data/raw/books.csv,
#          outputs/books_price_hist.png, outputs/books_rating_bar.png
# How to run: source("R/03_scrape_books.R") from the project root, or
#   "C:/Program Files/R/R-4.5.2/bin/Rscript.exe" R/03_scrape_books.R

source("R/00_setup.R")
library(httr2)
library(rvest)
library(readr)
library(ggplot2)
source("R/04_checks.R")

USER_AGENT <- "rdmai-course/1.0 (WU Vienna teaching repository; https://github.com/rkarpienko/rdmai_data)"
options(HTTPUserAgent = USER_AGENT)   # also used by base R downloads

# ---- 1. robots_allowed(): may this URL be fetched by a robot? ---------------
# Simplified: reads the block for "User-agent: *" (lines until the next
# User-agent line), ignores Allow lines, converts Disallow patterns to regex.
robots_allowed <- function(url, agent = "*") {
  host <- sub("^(https?://[^/]+).*$", "\\1", url)
  path <- sub("^https?://[^/]+", "", url)          # path plus query string
  if (path == "") path <- "/"
  txt <- tryCatch(readLines(paste0(host, "/robots.txt"), warn = FALSE),
                  warning = function(w) w, error = function(e) e)
  if (inherits(txt, "condition")) {                 # no file, or no network
    if (grepl("404", conditionMessage(txt))) {
      cat("No robots.txt (404): nothing is disallowed.\n")
      return(TRUE)
    }
    stop("Could not read robots.txt: ", conditionMessage(txt))
  }
  cat("robots.txt header:\n"); cat(head(txt[grepl("^#", txt)], 3), sep = "\n")
  ua_lines <- grep("^User-agent:", txt, ignore.case = TRUE)
  ua_names <- trimws(sub("^User-agent:", "", txt[ua_lines], ignore.case = TRUE))
  start <- ua_lines[ua_names == agent][1]
  if (is.na(start)) { cat("No block for this agent: allowed.\n"); return(TRUE) }
  later <- ua_lines[ua_lines > start]
  end <- if (length(later) > 0) later[1] - 1 else length(txt)
  block <- txt[start:end]
  rules <- trimws(sub("^Disallow:", "", block[grepl("^Disallow:", block, ignore.case = TRUE)]))
  rules <- rules[rules != ""]                       # "Disallow:" alone allows all
  to_regex <- function(p) {                         # escape . ? + then * -> .*
    p <- gsub(".", "\\.", p, fixed = TRUE)
    p <- gsub("?", "\\?", p, fixed = TRUE)
    p <- gsub("+", "\\+", p, fixed = TRUE)
    paste0("^", gsub("*", ".*", p, fixed = TRUE))   # a final $ keeps its meaning
  }
  hit <- rules[sapply(rules, function(r) grepl(to_regex(r), path))]
  if (length(hit) > 0) cat("Matching rule: Disallow:", hit[1], "-> NOT allowed\n")
  else cat("No Disallow rule matches", path, "-> allowed\n")
  length(hit) == 0
}

cat("\n== willhaben.at ==\n")
ok_willhaben <- tryCatch(
  robots_allowed("https://www.willhaben.at/iad/kaufen-und-verkaufen/marktplatz?keyword=ski"),
  error = function(e) { cat(conditionMessage(e), "\n"); NA })
cat("willhaben allowed:", ok_willhaben, "- so we do not scrape it.\n")

cat("\n== books.toscrape.com ==\n")
ok_books <- tryCatch(robots_allowed("https://books.toscrape.com/catalogue/page-1.html"),
                     error = function(e) { cat(conditionMessage(e), "\n"); NA })
if (isFALSE(ok_books)) stop("robots.txt does not allow this URL. Do not scrape it.")
online <- !is.na(ok_books)                         # NA means the network is down
if (!online) cat("Network seems down: using cached pages only.\n")

# ---- 2. fetch pages (cache first, 1 second pause between live requests) -----
dir.create("data/cache/books", showWarnings = FALSE)
get_page <- function(n) {
  cache_file <- sprintf("data/cache/books/page-%d.html", n)
  if (!file.exists(cache_file)) {
    if (!online) return(NULL)
    url <- sprintf("https://books.toscrape.com/catalogue/page-%d.html", n)
    resp <- tryCatch(request(url) |> req_user_agent(USER_AGENT) |> req_perform(),
                     error = function(e) { cat("Page", n, "failed:", conditionMessage(e), "\n"); NULL })
    Sys.sleep(1)
    if (is.null(resp)) return(NULL)
    writeLines(resp_body_string(resp), cache_file, useBytes = TRUE)
  }
  read_html(cache_file, encoding = "UTF-8")
}

# ---- 3. parse one page: one row per article.product_pod ---------------------
RATING_WORDS <- c(One = 1L, Two = 2L, Three = 3L, Four = 4L, Five = 5L)
parse_page <- function(page, n) {
  pods <- html_elements(page, "article.product_pod")
  price_text <- html_text2(html_element(pods, "p.price_color"))
  star_class <- html_attr(html_element(pods, "p.star-rating"), "class")  # "star-rating Three"
  data.frame(
    page = n,
    title = html_attr(html_element(pods, "h3 a"), "title"),
    price_gbp = parse_number(gsub("[£Â]", "", price_text)),   # drop pound sign and mojibake
    rating = unname(RATING_WORDS[sub("^star-rating ", "", star_class)]),
    availability = trimws(html_text2(html_element(pods, "p.instock.availability"))),
    url = html_attr(html_element(pods, "h3 a"), "href")
  )
}

books <- do.call(rbind, lapply(1:50, function(n) {
  page <- get_page(n)
  if (is.null(page)) NULL else parse_page(page, n)
}))
write_csv(books, "data/raw/books.csv")

# ---- 4. plots ---------------------------------------------------------------
p1 <- ggplot(books, aes(x = price_gbp)) + geom_histogram(bins = 30) +
  labs(title = "Book prices", x = "Price (GBP)", y = "Books")
ggsave("outputs/books_price_hist.png", p1, width = 7, height = 4, dpi = 120)
p2 <- ggplot(books, aes(x = factor(rating))) + geom_bar() +
  labs(title = "Star ratings", x = "Rating", y = "Books")
ggsave("outputs/books_rating_bar.png", p2, width = 7, height = 4, dpi = 120)

# ---- checks -----------------------------------------------------------------
check_table(
  books, expect_rows = 1000, id = "url",
  ranges = list(price_gbp = c(5, 70), rating = c(1, 5)),
  rules = list(
    "20 books per page" = as.vector(table(books$page)) == 20,
    "rating never NA" = !is.na(books$rating),
    "availability values" = unique(books$availability)
  )
)
