# A survey through an API: KoboToolbox

A survey tool you can drive from R without asking anyone to switch an API on for you. KoboToolbox is free to use, the form is a spreadsheet (an XLSForm), the slider is a built-in question type, and every project has a token-based REST API. Use this folder as a template for a survey of your own: swap the form, keep the scripts.

The example form asks respondents what they consider a fair price for ten used ski items from the eBay snapshot in `data/raw/ski_listings.csv`. Each respondent gets one of five blocks of ten at random and moves a slider per item.

## Files

| File | What |
|---|---|
| `fair_price_form.xlsx` | The XLSForm: sheets `survey`, `choices`, `settings`. Nickname, skiing experience, a random block assigned with `once(random())`, five groups of ten `range` (slider) questions, only the respondent's block is shown. Open it to see how a form is written. |
| `items.csv` | Question name to listing: category, title, condition, region, asking price, slider maximum, URL. The key for the analysis. |
| `make_xlsform.py` | How the form and `items.csv` were generated from the snapshot (Python, needs `openpyxl`). Not needed to reuse the scripts. |
| `kobo_upload.R` | Creates the project from the XLSForm through the API, deploys it, prints the respondent link, saves the asset id to `kobo_asset_uid.txt`. |
| `kobo_download.R` | Pulls all submissions, tidies them to one row per answer, joins the asking prices, prints the table, draws the plot, splits by experience. |

## Steps (15 minutes)

1. Create an account at kf.kobotoolbox.org. Confirm the e-mail.
2. In Kobo: account menu, Security, API key. Copy the key into `.Renviron` in the project root as `KOBO_TOKEN=...` (see `.Renviron.example`), then restart R. Never commit it.
3. In the R console, from the project root: `source("kobo/kobo_upload.R")`. It prints two links and writes `kobo/kobo_asset_uid.txt`.
4. Open the test link once yourself, answer with the nickname `test`, submit. Then `source("kobo/kobo_download.R")`: you should see one submission and ten rows. Delete the test later in Kobo (Data, select, delete) or filter `code != "test"`.
5. Share the respondent link (the `single` one: one submission, then a thank-you page). Run `kobo_download.R` again whenever you want the current state.

## The API calls behind the scripts

| Step | Call |
|---|---|
| Who you are | header `Authorization: Token <key>` on every request |
| Create a project | `POST /api/v2/imports/` with the XLSForm as a file; poll the returned `url` until `status` is `complete`; the new asset's `uid` is in `messages.created` |
| Deploy | `POST /api/v2/assets/{uid}/deployment/` with body `{"active": true}` |
| The links | `GET /api/v2/assets/{uid}/?format=json`, field `deployment__links` (`url`, `single_url`) |
| The data | `GET /api/v2/assets/{uid}/data/?format=json&limit=10000`: `count` and `results`, one object per submission |

Documentation: support.kobotoolbox.org (API, API key, XLSForm), xlsform.org (form syntax). The API is browsable in the browser at kf.kobotoolbox.org/api/v2/ once you are logged in. An R package that wraps the reading side exists on CRAN: robotoolbox (`kobo_setup()`, `kobo_asset()`, `kobo_data()`).

## Your own survey

- Write the questions as rows of the `survey` sheet: `type`, `name`, `label`, and for sliders `parameters` such as `start=0;end=600;step=5`. An agent can draft the sheet from a list of questions; read it before you upload it.
- Change `form` and `name` at the top of `kobo_upload.R`. Every upload creates a new project; delete test projects in Kobo.
- Adapt the `pivot_longer()` step in `kobo_download.R` to your question names. Open `data/cache/kobo_submissions.json` to see the raw shape first.
- Personal data: nicknames and free text are personal data once they can be linked to a person. Keep the raw JSON in `data/cache/` (ignored by git) and never in `outputs/`.

## If something goes wrong

- The import fails: upload the XLSForm in the Kobo web interface instead (Projects, New, Upload an XLSForm), deploy by hand, and paste the asset id from the project URL into `kobo/kobo_asset_uid.txt`.
- "No answers yet": nobody has submitted, or the asset id belongs to another project.
- 401 or 403: the key is missing, wrong, or belongs to an account that does not own the project.
