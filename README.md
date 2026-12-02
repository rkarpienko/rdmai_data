# rdmai_data: four ways to get data, one way to work

Session 3 of RDMAI (WU Vienna, winter term 2026/27). Fork this repository, open it as a project, and run the scripts in order with your AI agent beside you. Each script is a worked example you extend: one straight line of numbered steps, and at the end a few lines that check what must be true.

## Setup (10 min)

1. Fork on GitHub, then clone with GitHub Desktop, as in the ladder exercise.
2. Open the folder. RStudio: double-click `rdmai_data.Rproj`. VS Code: File, Open Folder.
3. In the R console, once:

   ```r
   source("R/00_setup.R")
   ```

4. Then the first script:

   ```r
   source("R/01_local_reviews.R")
   ```

## The four routes

| Route | Script | Data | What you practise |
|---|---|---|---|
| File | `R/01_local_reviews.R` | `data/raw/reviews_sample.csv`, 1,000 product reviews | types on load, wide to long, the checks |
| API without a key | `R/02_api_pageviews.R` | Wikimedia pageviews of "Skifahren" | an endpoint from the documentation, JSON to a table, a cache |
| API with a key | `R/02b_api_ebay.R` | eBay Browse search: ski gear near 1020 Vienna | a token, keys in `.Renviron`, pagination, a snapshot |
| Page | `R/03_scrape_books.R` | books.toscrape.com, a site built for practice | robots.txt first, selectors, a pause, a cache |
| Page, once | `R/03b_willhaben_one_page.R` | one willhaben.at search page, 50 ski offers in Vienna | the data hidden in a script tag, unnest to a table, then robots.txt and the discussion |
| Model | `R/05_price_model.R` | `data/raw/ski_listings.csv` | the exercise template |
| Ladder | `R/05b_model_ladder.R` | `data/raw/ski_listings.csv` | seven models on one split, from the median to boosting: what each predicts, what you can still explain |
| Survey API | `kobo/kobo_upload.R`, `kobo/kobo_download.R` | a KoboToolbox survey you create and read through its API | a form as a spreadsheet, create and deploy by API, JSON to one row per answer; see `kobo/README.md` |

`R/06_hf_sentiment.R` sends review titles to a text model on Hugging Face (needs `HF_TOKEN`). `kobo/` runs a survey through the KoboToolbox API. `codebook/` explains every column of every file. Read the codebook before you read the data.

Run a script line by line with Ctrl+Enter in VS Code (or Ctrl+Enter in RStudio) to see every result, or all at once with `source("R/01_local_reviews.R", echo = TRUE)`. The scripts are written to be read top to bottom: no helper functions, generic package functions only, one step per block. The rules are in `PROJECT.md` under "How the scripts are written"; keep them when you extend a script, and point your agent at them.

## Working with your agent

The ladder from session 2, applied to data:

1. **Context.** Fill in `PROJECT.md` and save a copy as `AGENTS.md` (Copilot, Codex, Cursor) or `CLAUDE.md` (Claude Code). Point the agent at the codebook.
2. **Brief and plan.** For every script: the goal, what done looks like (the checks), what it may touch, where it stops. Then: "Propose a plan. Do not execute until I approve." Read the plan against the codebook before you say yes.
3. **Check.** Every script prints what it looked at (counts, ranges, tables) and ends with a `stopifnot()` block with a named condition per line. Read the printed evidence, then open one output file yourself.
4. **Keys and rules.** Keys live in `.Renviron`, never in code, never in a commit. One request per second to any site. Raw files are never edited.

Commit after each script runs clean, with a message that names the script.

## The exercise

`exercise/README.md`: predict the price of used ski gear. Extend `R/05_price_model.R`, run `source("check.R")`, submit the link to your fork in Canvas.

## Rules that apply to data

- `data/raw/` is never edited. Scripts write to `data/clean/` and `outputs/`.
- Read robots.txt and the terms of use before fetching any page. willhaben.at forbids automated access: `R/03b` fetches one page once, for the discussion in the session, and nothing more.
- Keys and tokens stay in `.Renviron`. If a key ever lands in a commit, treat it as leaked and replace it.
- One request per second, and cache what you fetched in `data/cache/` (ignored by git).
- No personal data beyond what the source publishes, and none in `outputs/` or in the repository.

The review sample is third-party data used for teaching. The ski listings come from the eBay Browse API; until the snapshot exists, `data/raw/ski_listings_synthetic.csv` is invented data in the same shape.
