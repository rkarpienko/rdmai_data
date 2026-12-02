# Codebook: pageviews_ski.csv

File: `data/raw/pageviews_ski.csv`, one row per article and day. Script: `R/02_api_pageviews.R`.
Source: Wikimedia REST API, endpoint `metrics/pageviews/per-article/de.wikipedia/all-access/user/{article}/daily/{start}/{end}`, no API key. The raw JSON answers are kept in `data/cache/pageviews_{article}.json` (not committed; the script re-downloads them when missing).

## Columns

| Column | Meaning | Type | Values or format |
|---|---|---|---|
| article | Title of the German Wikipedia article | character | `Skifahren`, `Ski` |
| date | Day (UTC) | Date | `YYYY-MM-DD`, 2023-01-01 to 2026-11-30 |
| views | Page views on that day by human users (agent = `user`), all platforms (`all-access`) | integer | 0 or more |

About 1,430 rows per article (2,860 in total at the time of writing).

## Conventions

- `date` comes from the API field `timestamp`, which is a text like `2023010100` (year, month, day, hour); the script keeps the first eight characters.
- Days with no data are simply missing from the API answer, not returned as 0. The script lists such gaps as INFO; both articles had none.
- The API filters `all-access` (desktop plus mobile) and `user` (no spiders, no automated traffic). Other options are `desktop`, `mobile-web`, `mobile-app` and `spider`, `automated`, `all-agents`.
- Article titles with spaces or special characters must be URL-encoded (`URLencode(x, reserved = TRUE)`); the two titles here are plain ASCII.
- Wikimedia asks for a descriptive `User-Agent` header. The script sends `rdmai-course/1.0 (WU Vienna teaching repository; https://github.com/rkarpienko/rdmai_data)`; change it for your own project.
- Documentation: https://wikimedia.org/api/rest_v1/#/Pageviews%20data (anonymous use is limited to a modest number of requests per second; the cache avoids repeated calls).
