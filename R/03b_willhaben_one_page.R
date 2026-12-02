# R/03b_willhaben_one_page.R: one search page of willhaben.at, 50 ski offers in
# Vienna, turned into a table. Then the file that says we should have asked first.
# The opener of the scraping block: one request, saved, read once, for a discussion.
# Needs:  the network once; afterwards the saved page in data/cache/.
# Writes: data/cache/willhaben_ski_vienna.html (the one page). Nothing else.
# Run:    source("R/03b_willhaben_one_page.R") from the project folder.

library(httr2)
library(rvest)
library(jsonlite)
library(dplyr)
library(tidyr)
library(stringr)

# ---- 1. one request, like a browser, saved so it is never repeated ----------
# The URL is what the browser shows after a search: keyword ski, area Vienna
# (areaId 900), 50 rows. If the page is already saved, nothing is requested.
url <- "https://www.willhaben.at/iad/kaufen-und-verkaufen/marktplatz?keyword=ski&areaId=900&rows=50"
page_file <- "data/cache/willhaben_ski_vienna.html"
if (!file.exists(page_file)) {
  resp <- request(url) |> req_perform()
  writeLines(resp_body_string(resp), page_file, useBytes = TRUE)
}
page <- read_html(page_file)

# ---- 2. where the data is ---------------------------------------------------
# Modern shop pages carry their data as JSON inside a <script> element and build
# the visible page from it in the browser. Right-click, Inspect, search for
# __NEXT_DATA__: the whole result list is in there, nothing has to be parsed
# from the visible HTML.
json <- page |> html_element("script#__NEXT_DATA__") |> html_text()
nchar(json)                                              # a few hundred thousand characters
data <- fromJSON(json)
search <- data$props$pageProps$searchResult
search$rowsFound                                         # offers on the site for this search: 34,523 on 1 Dec 2026
adverts <- search$advertSummaryList$advertSummary
nrow(adverts)                                            # 50 on this page
names(adverts)

# ---- 3. the fields of an advert are name-value pairs: unnest, then spread ----
# Every advert carries a small table of attributes (HEADING, PRICE, POSTCODE, ...).
# Unnest them into one long table, keep five names, spread them into columns.
attributes <- tibble(advert = adverts$id, attribute = adverts$attributes$attribute) |>
  unnest(attribute) |>
  unnest(values)
head(attributes, 12)
table(attributes$name)[1:15]                             # the names an advert can carry

offers <- attributes |>
  filter(name %in% c("HEADING", "PRICE", "POSTCODE", "LOCATION", "ISPRIVATE", "PUBLISHED_String")) |>
  pivot_wider(names_from = name, values_from = values, values_fn = first) |>
  mutate(price = as.numeric(PRICE), private = ISPRIVATE == "1", published = substr(PUBLISHED_String, 1, 10)) |>
  select(advert, title = HEADING, price, postcode = POSTCODE, district = LOCATION, private, published)

# ---- 4. look ----------------------------------------------------------------
nrow(offers)
print(select(offers, title, price, postcode, private), n = 10)
summary(offers$price)                                    # 1 to 999 euros on 1 Dec: is 999 a price?
sum(str_detect(offers$title, regex("ski", ignore_case = TRUE)))   # 29 of 50: the keyword also matches descriptions
table(offers$postcode)                                   # whose postcode is this, the seller's?

# ---- 5. check ---------------------------------------------------------------
stopifnot(
  "at most 50 offers, as requested" = nrow(offers) <= 50,
  "every offer has a title" = all(!is.na(offers$title)),
  "every price is a number" = all(!is.na(offers$price))
)

# ---- 6. the question we should have asked first ------------------------------
# robots.txt is where a site tells robots what they may fetch. It is meant to be
# read, so reading it is always allowed. Read it now, after the fact.
robots <- readLines("https://www.willhaben.at/robots.txt", warn = FALSE)
head(robots, 4)                                          # the first lines forbid automatic access altogether
robots[str_detect(robots, "keyword")]                    # every search URL is disallowed

# So: one page, read once, for this discussion. Not a loop, not a tool, not a
# data source for a project. The terms of use are a contract, the listings carry
# personal data, and the university's name is on what you do. What to do instead:
# ask for an API or permission, use a licensed provider, or practise on a site
# built for it: R/03_scrape_books.R.

# ---- 7. one line for the log ------------------------------------------------
cat("willhaben: one page,", nrow(offers), "offers, median price", median(offers$price), "EUR;",
    "robots.txt forbids automated access, so this stays one page\n")
