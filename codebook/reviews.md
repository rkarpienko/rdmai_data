# Codebook: reviews_sample.csv

File: `data/raw/reviews_sample.csv`, 1,000 product reviews, 58 columns. Script: `R/01_local_reviews.R`.
Clean outputs: `data/clean/reviews.csv` (one row per review, without the 48 vote columns) and `data/clean/votes_long.csv` (one row per review and week).

## Columns in the raw file

| Column | Meaning | Type | Values or format |
|---|---|---|---|
| Review_ID | Unique id of the review | character | e.g. `R10F8YE9V1FBF0`; unique |
| Item_ID | Id of the product variant that was reviewed | character | e.g. `B00413PEZS` |
| Base_item_ID | Id of the parent product, if the item is a variant | character | empty for 82% of rows |
| Review_date | Date the review was posted | character in the file, parsed to Date | **month/day/year**, e.g. `5/25/2011`; parse with `lubridate::mdy()`; range 2009-01-27 to 2012-07-11 |
| Reviewer_ID | Id of the reviewer | character | e.g. `A2A4DJHAVP1QQU` |
| Real_name | Reviewer shows a real name | logical | `TRUE`/`FALSE` as text |
| Verified_purchase | Review is marked as a verified purchase | logical | `TRUE`/`FALSE` as text; 68% TRUE |
| Rating | Star rating | integer | 1 to 5, no missing values |
| Title | Review headline | character | free text |
| Content | Review text | character | free text, 96 to 1,984 characters |
| Total_votes_week1 ... Total_votes_week24 | Cumulative number of "was this helpful?" votes observed in week 1 to 24 after the review was first observed | integer | 0 to 260; empty = not yet observed in that week |
| Helpful_votes_week1 ... Helpful_votes_week24 | Cumulative number of those votes that said "helpful" | integer | 0 to 189; empty = not yet observed |

## Derived columns in data/clean/reviews.csv

| Column | Meaning | Type | Values or format |
|---|---|---|---|
| date | Review_date parsed | Date | `YYYY-MM-DD` |
| review_length | Characters in Content | integer | `nchar(Content)` |
| review_month | First day of the review's month | Date | `YYYY-MM-01` |
| rating | Rating as an ordered factor | factor | levels 1 < 2 < 3 < 4 < 5 |

## data/clean/votes_long.csv

| Column | Meaning | Type | Values or format |
|---|---|---|---|
| Review_ID | Review id | character | joins to reviews.csv |
| week | Week number | integer | 1 to 24 |
| total_votes | Cumulative total votes in that week | integer | NA if not observed |
| helpful_votes | Cumulative helpful votes in that week | integer | NA if not observed |

24,000 rows = 1,000 reviews x 24 weeks.

## Conventions and known quirks

- Dates are US style, month first. `as.Date("5/25/2011")` fails; use `mdy()`.
- Logical columns are stored as the text `TRUE`/`FALSE`; `readr` reads them as logical when told so (`col_logical()`).
- The weekly votes are stored **wide** (48 columns). Week 1 is empty for 412 reviews and the number of empty cells falls week by week (week 24 is complete), so the counts look like snapshots taken after the review appeared. Votes are cumulative: they never decrease from one week to the next.
- Two reviews break the rule "helpful votes <= total votes": `RW451640917C8` has total 1 and helpful 79 in all 24 weeks (the two columns look swapped at the source), and `RZRAIMRWAK41E` has total 0 and helpful 1 in weeks 9 to 11. The check in `R/01_local_reviews.R` therefore reports FAIL for 27 of 24,000 rows. This is left in on purpose: decide how to treat it.
- The ids look like Amazon review, product (ASIN) and reviewer ids, but the sample is anonymous teaching data; do not try to look the ids up.
