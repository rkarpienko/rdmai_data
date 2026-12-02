# Codebook: books.csv

File: `data/raw/books.csv`, 1,000 books, one row per `article.product_pod` on the 50 catalogue pages of https://books.toscrape.com (a demo shop built for scraping practice; the books and prices are fictional). Script: `R/03_scrape_books.R`.
The raw HTML of every page is cached in `data/cache/books/page-{n}.html` (not committed).

## Columns

| Column | Meaning | Type | Values or format |
|---|---|---|---|
| page | Catalogue page the book was found on | integer | 1 to 50, 20 books per page |
| title | Full book title (from the `title` attribute of `h3 a`) | character | free text |
| price_gbp | Price in British pounds | numeric | 10.00 to 59.99; the `£` sign is removed |
| rating | Star rating shown on the page | integer | 1 to 5 |
| availability | Stock text from `p.instock.availability` | character | `In stock` for every book on the catalogue pages |
| url | Link to the book's own page, relative to `https://books.toscrape.com/catalogue/` | character | e.g. `a-light-in-the-attic_1000/index.html`; unique |

## Conventions and known quirks

- Prices are printed as `£51.77`. The page is UTF-8; if the HTML is read with the wrong encoding the pound sign turns into the mojibake `Â£`. The script removes both characters and then uses `readr::parse_number()`.
- The rating is not a number in the HTML but the second CSS class of `p.star-rating`, one of `One`, `Two`, `Three`, `Four`, `Five`; the script maps these to 1 to 5.
- The relative `url` is the stable id of a book; titles are not guaranteed to be unique.
- The site has no `robots.txt` (HTTP 404), which the course treats as "nothing disallowed". The script still waits one second between live requests and re-uses the cache afterwards.
- The site is a fixed snapshot; the numbers above should not change between runs.
