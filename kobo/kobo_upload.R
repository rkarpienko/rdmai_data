# kobo/kobo_upload.R: create a survey project on KoboToolbox from an XLSForm, deploy
# it, print the links respondents open, save the project id for kobo_download.R.
# Needs:  KOBO_TOKEN in .Renviron (KoboToolbox: account menu, Security, API key; then
#         restart R) and the form kobo/fair_price_form.xlsx. Every run creates a new project.
# Writes: kobo/kobo_asset_uid.txt (the project id; git-ignored).
# Run:    source("kobo/kobo_upload.R") from the project folder, once.
# API: kf.kobotoolbox.org/api/v2/ (imports, assets, deployment); documentation at
#   support.kobotoolbox.org (checked 1 Dec 2026). Every request carries the header
#   "Authorization: Token <key>"; the key never appears in code or output.

library(httr2)
library(jsonlite)

form  <- "kobo/fair_price_form.xlsx"      # swap in your own XLSForm
name  <- "Fair price for used ski gear"   # the project name shown in Kobo
kobo  <- "https://kf.kobotoolbox.org"
token <- Sys.getenv("KOBO_TOKEN")
if (token == "") stop("Set KOBO_TOKEN in .Renviron (account menu, Security, API key) and restart R.")

# ---- 1. import the XLSForm as a new project ----------------------------------
import_resp <- request(paste0(kobo, "/api/v2/imports/")) |>
  req_headers(Authorization = paste("Token", token)) |>
  req_body_multipart(file = curl::form_file(form), name = name, library = "false") |>
  req_perform()
import <- resp_body_json(import_resp)
cat("import started:", import$uid, "\n")

# ---- 2. wait until Kobo has processed the import ----------------------------
# Ask every two seconds until the status is complete (or error).
repeat {
  status_resp <- request(import$url) |>
    req_headers(Authorization = paste("Token", token)) |>
    req_perform()
  status <- resp_body_json(status_resp)
  if (status$status %in% c("complete", "error")) break
  Sys.sleep(2)
}
if (status$status != "complete") stop("import failed: ", toJSON(status$messages, auto_unbox = TRUE))
uid <- status$messages$created[[1]]$uid
cat("asset created:", uid, "\n")

# ---- 3. deploy: this is what makes the form reachable -----------------------
request(paste0(kobo, "/api/v2/assets/", uid, "/deployment/")) |>
  req_headers(Authorization = paste("Token", token)) |>
  req_body_json(list(active = TRUE)) |>
  req_perform()

# ---- 4. the links ------------------------------------------------------------
# 'url' allows several submissions from one browser (good for testing);
# 'single_url' shows one form and a thank-you page, which is what respondents get.
asset_resp <- request(paste0(kobo, "/api/v2/assets/", uid, "/")) |>
  req_headers(Authorization = paste("Token", token)) |>
  req_url_query(format = "json") |>
  req_perform()
asset <- resp_body_json(asset_resp)
links <- asset$deployment__links
cat("respondent link (one submission):", links$single_url, "\n")
cat("test link (many submissions):    ", links$url, "\n")

# ---- 5. check, then save the project id -------------------------------------
stopifnot(
  "project id received" = nchar(uid) > 10,
  "form is deployed and has links" = !is.null(links$single_url)
)
writeLines(uid, "kobo/kobo_asset_uid.txt")
cat("kobo_upload: project", uid, "deployed; id saved to kobo/kobo_asset_uid.txt, kobo_download.R reads it.\n")
