# Codebook: ski_listings.csv (and the synthetic stand-in)

`data/raw/ski_listings.csv` is a snapshot of active listings on ebay.at, taken on 1 Dec 2026 with `R/02b_api_ebay.R` through the eBay Browse API (`GET /buy/browse/v1/item_summary/search`, marketplace `EBAY_AT`). Six searches (Ski, Skischuhe, Skihelm, Skistöcke, Skibrille, Skijacke), each in two scopes: local pickup within 50 km of postal code 1020 Vienna, and everything located in Austria, capped at 1,000 items per search. 1,997 listings after removing duplicates; 234 of them in the pickup scope. Asking prices of active listings, not sold prices.

`data/raw/ski_listings_synthetic.csv` (600 rows) is **invented data** in the same shape, made before the snapshot existed so that the scripts could be tested. It has the first fourteen columns only and English condition names. `R/05_price_model.R` uses the real file when it exists.

## Columns

| Column | Meaning | Type | Values or format |
|---|---|---|---|
| item_id | eBay item id | character | `v1|114249348953|0`; unique |
| title | Listing title as the seller wrote it | character | free text, mostly German, umlauts intact |
| price | Asking price | numeric | euros; 5 to 1,805 in the snapshot |
| currency | Currency of `price` | character | `EUR` everywhere |
| condition | Condition name in the marketplace language | character | `Gebraucht`, `Neu`, `Neu mit Karton`, `Neu mit Etikett`, `Neu ohne Etikett`, `Gebraucht - Hervorragend`, a few English or Italian names, 28 empty |
| condition_id | eBay condition code | character | `1000` new, `1500` new other, `1750` new with defects, `2500` refurbished, `2750` like new, `2990` used excellent, `3000` used, `3010` used acceptable, `4000` to `6000` used (very good, good, acceptable); 34 empty |
| category | The search term that found the listing | character | `Ski`, `Skischuhe`, `Skihelm`, `Skistoecke`, `Skibrille`, `Skijacke` |
| ebay_category | eBay's own leaf category | character | e.g. `Skier`, `Herrenschuhe & -boots`, `Sonstige` |
| seller_type | Kind of seller | character | `BUSINESS` (1,320), `INDIVIDUAL` (671), 6 empty |
| seller_feedback_pct | Seller's positive feedback share | numeric | 0 to 100 |
| seller_feedback_n | Seller's feedback count | integer | 0 and up |
| location_postal_code | Item location, **masked to the first digit** | character | `1***` Vienna, `2***` Lower Austria and Burgenland, `5***` Salzburg, and so on; 96 empty |
| location_city | City | character | **always empty**: the API does not return it |
| location_country | Country of the item location | character | `AT` everywhere (that was the filter) |
| shipping_cost | Cheapest shipping option | numeric | euros; `0` when free; 143 empty (pickup only or not stated) |
| free_shipping | First shipping option is free | logical | `TRUE`/`FALSE` as text |
| image_count | Pictures in the listing | integer | 0 to 24 |
| buying_options | How the item can be bought | character | `FIXED_PRICE`, `FIXED_PRICE|BEST_OFFER`, `FIXED_PRICE|AUCTION` |
| listing_date | Day the listing was created | Date | `YYYY-MM-DD` |
| model_year | A four-digit year found in the title | integer | 2010 to 2029 or empty (empty for most rows; `2027` means the 2026/27 model) |
| item_url | The listing on ebay.at | character | URL |
| search_scope | Which search found it first | character | `pickup_1020_50km` or `austria` |

## Where the columns come from

Flattened from the `itemSummaries[]` objects: `itemId`, `title`, `price.value`, `price.currency`, `condition`, `conditionId`, `categories[1].categoryName`, `seller.sellerAccountType`, `seller.feedbackPercentage`, `seller.feedbackScore`, `itemLocation.postalCode`, `itemLocation.city`, `itemLocation.country`, `shippingOptions[1].shippingCost.value` and `shippingCostType`, `image` plus `additionalImages`, `buyingOptions`, `itemCreationDate`, `itemWebUrl`. The raw JSON of every call is cached in `data/cache/ebay/` (not in git); open one file to see the nesting.

## Conventions and traps

- The `Ski` search is noisy: it also returns ski bags, antique skis, jet-ski parts and bundles. Use `ebay_category` and the title to decide what counts as a ski.
- `condition` is a label in the seller's language; model with `condition_id` (grouped in `R/05_price_model.R` into five ordered levels), not with the text.
- Postal codes are masked, so "1020" as such does not exist in the data; `search_scope == "pickup_1020_50km"` is the local signal.
- `location_postal_code` is text; keep it that way.
- Prices are asking prices; the same item can be listed several times by a dealer with the same title and price.
- The lecturer-side file `data/raw/ski_listings_test_prices.csv` (columns `item_id`, `price`) is not shipped; `check.R` reports the error of a submission against it when it is present.
