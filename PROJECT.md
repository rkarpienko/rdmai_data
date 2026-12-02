# PROJECT.md

The page the AI reads first. Fill in the gap in angle brackets and delete the brackets. Save a copy as `AGENTS.md` (Copilot, Codex, Cursor) or `CLAUDE.md` (Claude Code); in a chat app, paste it as your first message.

- Who: <your name>, course RDMAI, WU Vienna, winter term 2026/27, session 3: data access.
- What: an R project with four data routes (a local file, an API without a key, an API with a key, a web page) and a price-prediction exercise. Scripts live in `R/` and run from the project root. Read `codebook/` before touching any data file.
- How we work: propose a plan and wait for my approval before you act. One script at a time. Show me the output of every run and the check table at the end.
- Checks: every script ends with `check_table()` from `R/04_checks.R`. A script is done when its checks pass and I have looked at one output file myself.
- Keys: eBay credentials live in `.Renviron` and are read with `Sys.getenv()`. Never print them, never write them into a file, never commit them.
- Fetching: read robots.txt and the terms first; one request per second; cache raw responses in `data/cache/`; never fetch willhaben.at.
- Never: edit `data/raw/`, install packages without asking, delete files, invent a number, put personal data into `outputs/`.
- Style: R with readr, dplyr, tidyr, ggplot2, httr2, jsonlite, rvest, ranger; base R where it is simpler; short comments in English.
