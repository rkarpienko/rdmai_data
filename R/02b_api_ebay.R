# R/02b_api_ebay.R: used ski gear on ebay.at from the eBay Browse API: one token,
# six searches in two scopes, every raw answer cached, one tidy row per listing.
# Needs:  EBAY_CLIENT_ID and EBAY_CLIENT_SECRET in .Renviron (copy .Renviron.example,
#         fill it in, restart R). Without keys skip this script: the snapshot
#         data/raw/ski_listings.csv is in the repository. Read codebook/ski_listings.md first.
# Writes: data/cache/ebay/<scope>_<query>_<offset>.json, data/raw/ski_listings.csv,
#         outputs/ebay_price_hist.png, outputs/ebay_category_bar.png.
# Run:    source("R/02b_api_ebay.R") from the project folder.

library(httr2)
library(jsonlite)
library(dplyr)
library(stringr)
library(readr)
library(ggplot2)

client_id     <- Sys.getenv("EBAY_CLIENT_ID")
client_secret <- Sys.getenv("EBAY_CLIENT_SECRET")
if (client_id == "" || client_secret == "") {
  stop("No eBay keys found. Copy .Renviron.example to .Renviron, fill it in, restart R.")
}

# ---- 1. the token -----------------------------------------------------------
# One POST with id and secret as Basic auth asks for an application token
# (client credentials grant, public api_scope). It is valid for two hours and
# stays in memory. Docs (checked 1 Dec 2026): developer.ebay.com, "Authorization",
# "Browse API" item_summary/search, "Browse API filters".
token_resp <- request("https://api.ebay.com/identity/v1/oauth2/token") |>
  req_auth_basic(client_id, client_secret) |>
  req_body_form(grant_type = "client_credentials", scope = "https://api.ebay.com/oauth/api_scope") |>
  req_perform()
token <- fromJSON(resp_body_string(token_resp))$access_token
cat("token received, valid for two hours\n")

# ---- 2. collect: six queries, two scopes, 200 items a page, every page cached --
# Scope pickup_1020_50km: local pickup within 50 km of 1020 Vienna. Scope austria:
# everything located in Austria. Prices 5 to 3,000 EUR, at most 1,000 items per
# search. A page that is already in data/cache/ebay/ is not requested again.
queries <- c(Ski = "Ski", Skischuhe = "Skischuhe", Skihelm = "Skihelm",
             Skistoecke = "Skistöcke", Skibrille = "Skibrille", Skijacke = "Skijacke")
scopes  <- c(
  pickup_1020_50km = "price:[5..3000],priceCurrency:EUR,deliveryOptions:{SELLER_ARRANGED_LOCAL_PICKUP},pickupCountry:AT,pickupPostalCode:1020,pickupRadius:50,pickupRadiusUnit:km",
  austria          = "price:[5..3000],priceCurrency:EUR,itemLocationCountry:AT"
)
dir.create("data/cache/ebay", showWarnings = FALSE, recursive = TRUE)

items <- NULL
for (scope in names(scopes)) for (query in names(queries)) {
  offset <- 0
  repeat {
    cache_file <- sprintf("data/cache/ebay/%s_%s_%05d.json", scope, query, offset)
    if (!file.exists(cache_file)) {
      resp <- request("https://api.ebay.com/buy/browse/v1/item_summary/search") |>
        req_headers(Authorization = paste("Bearer", token), `X-EBAY-C-MARKETPLACE-ID` = "EBAY_AT") |>
        req_url_query(q = queries[[query]], filter = scopes[[scope]], limit = 200, offset = offset, sort = "newlyListed") |>
        req_perform()
      writeLines(resp_body_string(resp), cache_file, useBytes = TRUE)
      Sys.sleep(0.5)
    }
    page <- fromJSON(cache_file, flatten = TRUE)     # flatten: price$value becomes price.value
    page_items <- page$itemSummaries                 # a data frame, or NULL when the page is empty
    cat(sprintf("%-16s %-10s offset %4d: %3d items of %d\n", scope, query, offset, NROW(page_items), page$total))
    if (is.null(page_items)) break
    items <- bind_rows(items, mutate(page_items, category = query, search_scope = scope))
    offset <- offset + 200
    if (offset >= page$total || offset >= 1000) break
  }
}

# ---- 3. look before you touch anything --------------------------------------
nrow(items)                       # 2,390 rows in the snapshot, before removing duplicates
n_distinct(items$itemId)          # 1,997 different listings: some are in both scopes
table(items$category, items$search_scope)
names(items)[1:12]                # nested fields got dotted names, lists stayed lists

# ---- 4. one row per listing ---------------------------------------------------
# A listing found in both scopes keeps the pickup label: sort so that pickup
# comes first, then keep the first row per item.
items <- items |>
  arrange(itemId, search_scope != "pickup_1020_50km") |>
  distinct(itemId, .keep_all = TRUE)

# ---- 5. the list columns ------------------------------------------------------
# Four columns hold a small table or a vector per item, not a value. One pass
# over the items takes the first shipping option (type and cost), the first and
# most specific category name, the number of extra pictures, and the buying
# options glued together with "|". An item without shipping options gets NA.
n <- nrow(items)
shipping_type  <- rep(NA_character_, n)
shipping_cost  <- rep(NA_real_, n)
ebay_category  <- rep(NA_character_, n)
extra_images   <- rep(0L, n)
buying_options <- rep("", n)
for (i in 1:n) {
  shipping <- items$shippingOptions[[i]]            # a table with one row per option, or NULL
  shipping_type[i]  <- as.character(shipping$shippingCostType)[1]
  shipping_cost[i]  <- as.numeric(shipping$shippingCost.value)[1]
  ebay_category[i]  <- items$categories[[i]]$categoryName[1]
  extra_images[i]   <- NROW(items$additionalImages[[i]])
  buying_options[i] <- paste(items$buyingOptions[[i]], collapse = "|")
}
items <- mutate(items, shipping_type, shipping_cost, ebay_category, extra_images, buying_options)

# ---- 6. tidy: the columns of the codebook, with the right types --------------
# The API returns numbers as text and never a city for this marketplace. A model
# year is a four-digit year 2010 to 2029 somewhere in the title.
listings <- items |>
  mutate(price = as.numeric(price.value),
         seller_feedback_pct = as.numeric(seller.feedbackPercentage),
         free_shipping = coalesce(shipping_type == "FIXED" & shipping_cost == 0, FALSE),
         has_image = !is.na(image.imageUrl),
         image_count = has_image + extra_images,
         listing_date = as.Date(itemCreationDate),
         year_in_title = str_extract(title, "\\b20[12][0-9]\\b"),
         model_year = as.integer(year_in_title),
         location_city = NA_character_) |>
  select(item_id = itemId, title, price, currency = price.currency,
         condition, condition_id = conditionId, category, ebay_category,
         seller_type = seller.sellerAccountType, seller_feedback_pct,
         seller_feedback_n = seller.feedbackScore,
         location_postal_code = itemLocation.postalCode, location_city,
         location_country = itemLocation.country,
         shipping_cost, free_shipping, image_count, buying_options,
         listing_date, model_year, item_url = itemWebUrl, search_scope)

# ---- 7. look, then check -----------------------------------------------------
nrow(listings)
table(listings$category, listings$search_scope)
range(listings$price)
table(listings$seller_type, useNA = "ifany")
table(listings$buying_options)
summary(listings$image_count)
colSums(is.na(listings))

stopifnot(
  "at least 100 listings" = nrow(listings) >= 100,
  "item_id unique" = n_distinct(listings$item_id) == nrow(listings),
  "prices inside the filter, 5 to 3,000 EUR" = all(listings$price >= 5 & listings$price <= 3000),
  "currency is EUR everywhere" = all(listings$currency == "EUR"),
  "every listing date parsed" = all(!is.na(listings$listing_date)),
  "image count between 0 and 30" = all(listings$image_count >= 0 & listings$image_count <= 30),
  "postal code known for most" = mean(!is.na(listings$location_postal_code)) > 0.8,
  "every category has 10 or more" = all(table(listings$category) >= 10)
)

# ---- 8. save ------------------------------------------------------------------
# readr writes UTF-8 on every operating system, so the umlauts in the titles survive.
write_csv(listings, "data/raw/ski_listings.csv", na = "")

# ---- 9. two pictures -----------------------------------------------------------
# A price histogram with a long right tail is normal here; a bar far below the
# others says a search term found almost nothing.
p1 <- ggplot(listings, aes(x = price)) + geom_histogram(bins = 40) +
  labs(title = "Asking prices of ski gear on ebay.at", x = "Price (EUR)", y = "Listings")
ggsave("outputs/ebay_price_hist.png", p1, width = 7, height = 4, dpi = 120)

p2 <- ggplot(listings, aes(x = category, fill = search_scope)) + geom_bar() +
  labs(title = "Listings per search term and scope", x = NULL, y = "Listings", fill = NULL)
ggsave("outputs/ebay_category_bar.png", p2, width = 7, height = 4, dpi = 120)

# ---- 10. one line for the log --------------------------------------------------
cat("ski_listings:", nrow(listings), "listings,", sum(listings$search_scope == "pickup_1020_50km"),
    "in the pickup scope, median price", median(listings$price), "EUR; two plots in outputs/\n")
