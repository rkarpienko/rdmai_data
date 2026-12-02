# R/02b_api_ebay.R: used ski gear near 1020 Vienna from the eBay Browse API
#
# What it does: gets an application token (OAuth client credentials), searches
#   item summaries for six kinds of ski gear, pages through the results, caches
#   every raw JSON response in data/cache/ebay/, flattens the fields we need and
#   writes data/raw/ski_listings.csv. Then the usual checks and two plots.
# Needs: EBAY_CLIENT_ID and EBAY_CLIENT_SECRET in .Renviron (copy
#   .Renviron.example, fill it in, restart R). The keys never appear in code,
#   output or git. If you have no keys, skip this script: the snapshot in
#   data/raw/ski_listings.csv is already in the repository.
# Run: source("R/02b_api_ebay.R") from the project root.
# Documentation (checked 1 Dec 2026): developer.ebay.com, "Authorization", the
#   client credentials grant flow (token URL, Basic auth, scope, 7,200 s, limit
#   1,000 token requests per day); "Browse API", item_summary/search (at most
#   10,000 items per search, limit up to 200 per call); "Browse API filters"
#   (price with priceCurrency, pickup filters, itemLocationCountry).

source("R/00_setup.R")
library(httr2)
library(jsonlite)
library(dplyr)
source("R/04_checks.R")

client_id     <- Sys.getenv("EBAY_CLIENT_ID")
client_secret <- Sys.getenv("EBAY_CLIENT_SECRET")
if (client_id == "" || client_secret == "") {
  stop("No eBay keys found. Copy .Renviron.example to .Renviron, fill it in, restart R.")
}

# ---- 1. the token ---------------------------------------------------------
# POST to the token endpoint with Basic auth (client id and secret), asking for
# the public api_scope. Keep the token in memory only.
get_token <- function() {
  request("https://api.ebay.com/identity/v1/oauth2/token") |>
    req_auth_basic(client_id, client_secret) |>
    req_body_form(grant_type = "client_credentials",
                  scope = "https://api.ebay.com/oauth/api_scope") |>
    req_perform() |>
    resp_body_json() |>
    _$access_token
}
token <- get_token()
cat("token received (valid for two hours)\n")

# ---- 2. the searches ------------------------------------------------------
# One search per kind of gear. Two scopes: local pickup within 50 km of 1020
# Vienna, and everything located in Austria. Both are kept, with a label.
MARKET  <- "EBAY_AT"
QUERIES <- c(Ski = "Ski", Skischuhe = "Skischuhe", Skihelm = "Skihelm",
             Skistoecke = "Skistöcke", Skibrille = "Skibrille", Skijacke = "Skijacke")
SCOPES  <- c(
  pickup_1020_50km = "price:[5..3000],priceCurrency:EUR,deliveryOptions:{SELLER_ARRANGED_LOCAL_PICKUP},pickupCountry:AT,pickupPostalCode:1020,pickupRadius:50,pickupRadiusUnit:km",
  austria          = "price:[5..3000],priceCurrency:EUR,itemLocationCountry:AT"
)
LIMIT <- 200          # the maximum per call
MAX_PER_SEARCH <- 1000  # enough for a class; the API would allow 10,000
dir.create("data/cache/ebay", showWarnings = FALSE, recursive = TRUE)

search_page <- function(q, filter, offset, cache_file) {
  if (file.exists(cache_file)) return(fromJSON(cache_file, simplifyVector = FALSE))
  resp <- request("https://api.ebay.com/buy/browse/v1/item_summary/search") |>
    req_headers(Authorization = paste("Bearer", token),
                `X-EBAY-C-MARKETPLACE-ID` = MARKET) |>
    req_url_query(q = q, filter = filter, limit = LIMIT, offset = offset, sort = "newlyListed") |>
    req_perform()
  writeLines(resp_body_string(resp), cache_file, useBytes = TRUE)
  Sys.sleep(0.5)
  resp_body_json(resp)
}

`%||%` <- function(a, b) if (is.null(a)) b else a
flatten_item <- function(it, category, scope) {
  data.frame(
    item_id              = it$itemId %||% NA_character_,
    title                = it$title %||% NA_character_,
    price                = as.numeric(it$price$value %||% NA),
    currency             = it$price$currency %||% NA_character_,
    condition            = it$condition %||% NA_character_,
    condition_id         = it$conditionId %||% NA_character_,
    category             = category,
    ebay_category        = it$categories[[1]]$categoryName %||% NA_character_,
    seller_type          = it$seller$sellerAccountType %||% NA_character_,
    seller_feedback_pct  = as.numeric(it$seller$feedbackPercentage %||% NA),
    seller_feedback_n    = as.integer(it$seller$feedbackScore %||% NA),
    location_postal_code = it$itemLocation$postalCode %||% NA_character_,
    location_city        = it$itemLocation$city %||% NA_character_,
    location_country     = it$itemLocation$country %||% NA_character_,
    shipping_cost        = as.numeric(it$shippingOptions[[1]]$shippingCost$value %||% NA),
    free_shipping        = identical(it$shippingOptions[[1]]$shippingCostType %||% "", "FIXED") &&
                             isTRUE(as.numeric(it$shippingOptions[[1]]$shippingCost$value %||% 1) == 0),
    image_count          = (!is.null(it$image)) + length(it$additionalImages %||% list()),
    buying_options       = paste(unlist(it$buyingOptions %||% list()), collapse = "|"),
    listing_date         = substr(it$itemCreationDate %||% NA_character_, 1, 10),
    model_year           = NA_integer_,
    item_url             = it$itemWebUrl %||% NA_character_,
    search_scope         = scope,
    stringsAsFactors = FALSE
  )
}

rows <- list()
for (scope in names(SCOPES)) for (qn in names(QUERIES)) {
  offset <- 0
  repeat {
    cache_file <- sprintf("data/cache/ebay/%s_%s_%05d.json", scope, qn, offset)
    page <- search_page(QUERIES[[qn]], SCOPES[[scope]], offset, cache_file)
    items <- page$itemSummaries %||% list()
    total <- page$total %||% 0
    cat(sprintf("%-18s %-10s offset %5d: %3d items of %d\n", scope, qn, offset, length(items), total))
    if (length(items) == 0) break
    rows <- c(rows, lapply(items, flatten_item, category = qn, scope = scope))
    offset <- offset + LIMIT
    if (offset >= total || offset >= MAX_PER_SEARCH) break
  }
}
listings <- bind_rows(rows)

# One row per item: an item found in both scopes keeps the pickup label.
listings <- listings |>
  arrange(item_id, search_scope != "pickup_1020_50km") |>
  distinct(item_id, .keep_all = TRUE)
year_in_title <- regmatches(listings$title, regexpr("\\b20[12][0-9]\\b", listings$title))
listings$model_year <- NA_integer_
listings$model_year[grepl("\\b20[12][0-9]\\b", listings$title)] <- as.integer(year_in_title)
# readr writes UTF-8 bytes on every operating system (write.csv does not on Windows).
readr::write_csv(listings, "data/raw/ski_listings.csv", na = "")
cat("written data/raw/ski_listings.csv:", nrow(listings), "listings\n")

# ---- 3. checks and pictures --------------------------------------------------
check_table(listings, id = "item_id",
            ranges = list(price = c(5, 3000), image_count = c(0, 30)),
            dates = "listing_date",
            rules = list(
              "currency is EUR everywhere"      = all(listings$currency == "EUR", na.rm = TRUE),
              "postal code known for most"      = mean(!is.na(listings$location_postal_code)) > 0.8,
              "at least 100 listings"           = nrow(listings) >= 100,
              "every category has 10 or more"   = all(table(listings$category) >= 10)))
print(table(listings$category, listings$search_scope))
sanity_plots(listings, numeric = c("price", "image_count"),
             categorical = c("category", "condition", "seller_type"), prefix = "outputs/ebay")
