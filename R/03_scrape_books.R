# R/03_scrape_books.R: read two robots.txt files, then scrape the 50 catalogue pages
# of books.toscrape.com (a shop built for scraping practice), cached, one row per book.
# Needs:  the internet once; afterwards the cache in data/cache/books/page-<n>.html.
# Writes: data/raw/books.csv, outputs/books_price_hist.png, outputs/books_rating_bar.png.
# Run:    source("R/03_scrape_books.R") from the project folder.

library(httr2)
library(rvest)
library(dplyr)
library(stringr)
library(readr)
library(ggplot2)

user_agent <- "rdmai-course/1.0 (WU Vienna teaching repository; https://github.com/rkarpienko/rdmai_data)"
options(HTTPUserAgent = user_agent)        # readLines() below sends it too

# ---- 1. robots.txt: what does each site allow a robot to do? -----------------
# willhaben.at says in its first line that automated access is forbidden, and its
# Disallow lines cover every search URL with a keyword. So no script of this
# course fetches a willhaben page; this file is all we ever read from the site.
robots_willhaben <- readLines("https://www.willhaben.at/robots.txt", warn = FALSE)
length(robots_willhaben)                       # about 130 lines
robots_willhaben[1:4]                          # the comment, then "User-agent: *"
str_subset(robots_willhaben, "keyword")        # "Disallow: /*?*keyword=*"

# books.toscrape.com has no robots.txt at all: the server answers 404, which the
# course treats as "nothing disallowed". readLines() stops on a 404, so this one
# request goes through httr2 with the rule that no status counts as an error.
robots_books <- request("https://books.toscrape.com/robots.txt") |>
  req_user_agent(user_agent) |>
  req_error(is_error = ~ FALSE) |>
  req_perform()
resp_status(robots_books)                      # 404: no file. 200 would mean: read it first.
if (resp_status(robots_books) == 200) cat(resp_body_string(robots_books))

# ---- 2. collect: 50 pages, cached, one second between live requests ----------
# Each page has 20 article.product_pod blocks. Title and link sit in h3 a, the
# price in p.price_color, the rating is the second class of p.star-rating
# ("star-rating Three"), the stock text in p.instock.availability.
dir.create("data/cache/books", showWarnings = FALSE)
books <- NULL
for (n in 1:50) {
  cache_file <- paste0("data/cache/books/page-", n, ".html")
  if (!file.exists(cache_file)) {
    url <- paste0("https://books.toscrape.com/catalogue/page-", n, ".html")
    resp <- request(url) |>
      req_user_agent(user_agent) |>
      req_perform()
    writeLines(resp_body_string(resp), cache_file, useBytes = TRUE)
    Sys.sleep(1)
  }
  page <- read_html(cache_file, encoding = "UTF-8")
  pods <- html_elements(page, "article.product_pod")
  links      <- html_element(pods, "h3 a")
  price_text <- html_text2(html_element(pods, "p.price_color"))          # "£51.77"
  star_class <- html_attr(html_element(pods, "p.star-rating"), "class")  # "star-rating Three"
  stock_text <- html_text2(html_element(pods, "p.instock.availability"))  # line breaks around "In stock"
  one_page <- tibble(page = n,
                     title = html_attr(links, "title"),
                     price_gbp = parse_number(price_text),
                     rating_word = str_remove(star_class, "star-rating "),
                     availability = str_squish(stock_text),
                     url = html_attr(links, "href"))
  books <- bind_rows(books, one_page)
}

# ---- 3. look before you touch anything --------------------------------------
nrow(books)                     # 50 pages times 20 books
head(books, 3)
table(books$rating_word)        # One to Five, as words
range(books$price_gbp)          # 10.00 to 59.99
table(books$availability)       # "In stock" for every book

# ---- 4. tidy: the rating word becomes a number ------------------------------
rating_words <- c(One = 1L, Two = 2L, Three = 3L, Four = 4L, Five = 5L)
books <- books |>
  mutate(rating = unname(rating_words[rating_word])) |>
  select(page, title, price_gbp, rating, availability, url)

# ---- 5. checks --------------------------------------------------------------
stopifnot(
  "1,000 books" = nrow(books) == 1000,
  "20 books on every page" = all(table(books$page) == 20),
  "url unique" = n_distinct(books$url) == 1000,
  "prices between 10 and 60 pounds" = all(books$price_gbp >= 10 & books$price_gbp <= 60),
  "rating between 1 and 5" = all(books$rating %in% 1:5)
)

# ---- 6. save ----------------------------------------------------------------
write_csv(books, "data/raw/books.csv")

# ---- 7. two pictures --------------------------------------------------------
# Prices spread evenly between 10 and 60, ratings evenly over the five stars:
# the shop is generated data, which is why both pictures look flat.
p1 <- ggplot(books, aes(x = price_gbp)) + geom_histogram(bins = 30) +
  labs(title = "Book prices", x = "Price (GBP)", y = "Books")
ggsave("outputs/books_price_hist.png", p1, width = 7, height = 4, dpi = 120)

p2 <- ggplot(books, aes(x = factor(rating))) + geom_bar() +
  labs(title = "Star ratings", x = "Rating", y = "Books")
ggsave("outputs/books_rating_bar.png", p2, width = 7, height = 4, dpi = 120)

# ---- 8. one line for the log ------------------------------------------------
cat("books:", nrow(books), "books on", n_distinct(books$page), "pages, median price",
    median(books$price_gbp), "GBP, mean rating", round(mean(books$rating), 2), "; two plots in outputs/\n")
