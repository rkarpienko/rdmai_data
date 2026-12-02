# PROJECT.md

The page the AI reads first. Fill in the gap in angle brackets and delete the brackets. Save a copy as `AGENTS.md` (Copilot, Codex, Cursor) or `CLAUDE.md` (Claude Code); in a chat app, paste it as your first message.

- Who: <your name>, course RDMAI, WU Vienna, winter term 2026/27, session 3: data access.
- What: an R project with four data routes (a local file, an API without a key, an API with a key, a web page), a survey tool with an API, and a price-prediction exercise. Scripts live in `R/` and run from the project folder. Read `codebook/` before touching any data file.
- How we work: propose a plan and wait for my approval before you act. One script at a time. Show me the output of every run, including the checks at the end.
- Checks: every script ends with a `stopifnot()` block whose conditions have names. A script is done when it runs top to bottom without stopping and I have looked at one output file myself.
- Keys: API keys live in `.Renviron` and are read with `Sys.getenv()`. Never print them, never write them into a file, never commit them.
- Fetching: read robots.txt and the terms first; one request per second; cache raw responses in `data/cache/`; never loop over willhaben.at (the one saved page in `R/03b` is the opener for a discussion, not a data source).
- Never: edit `data/raw/`, install packages without asking, delete files, invent a number, put personal data into `outputs/`.

## How the scripts are written (keep this style when you extend them)

- One script is one straight line, top to bottom, in numbered steps with a one-line comment each: read or collect, look, tidy, check, save, picture, one line for the log.
- No function definitions. No `lapply`, `sapply`, `vapply`, `do.call`, `tryCatch`. A loop is a plain `for` with a short body that does one page or one item.
- Generic functions from the packages only: readr (`read_csv`, `write_csv`, `cols`), dplyr (`mutate`, `filter`, `select`, `count`, `group_by`, `summarise`, `arrange`, `left_join`, `bind_rows`, `distinct`), tidyr (`pivot_longer`), stringr (`str_detect`, `str_extract`), lubridate, ggplot2, httr2 (`request`, `req_headers`, `req_url_query`, `req_body_json`, `req_perform`, `resp_body_string`), jsonlite (`fromJSON` with `flatten = TRUE`), rvest (`read_html`, `html_elements`, `html_element`, `html_text2`, `html_attr`), caret (`train`, `trainControl`, `varImp`), forcats (`fct_lump_min`).
- Pipes are fine: at most four steps, one verb per line, never inside a function argument. Function calls nest at most one level: `round(mean(x), 1)` is fine, `exp(predict(fit, test))` is fine, three levels is not.
- Every intermediate result gets a noun as its name: `reviews`, `token`, `page`, `books`, `train`, `test`.
- Looking comes before checking: print `nrow()`, `n_distinct()`, `range()`, `table()`, `summary()`, `head()`. Then one `stopifnot()` block with a named condition per line. A rule that fails on real data is printed and explained, not silenced.
- Comments say what the step does and why, in plain English, one or two lines. No comment repeats the code.
- The header of every script has four lines: what it does, what it needs, what it writes, how to run it.
- No error handling: if the network fails, R stops and says so; the cache lines make the second run work.
- Run scripts line by line with Ctrl+Enter, or `source("R/01_local_reviews.R", echo = TRUE)` to see every line with its result.
