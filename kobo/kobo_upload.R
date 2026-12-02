# kobo/kobo_upload.R: create a survey on KoboToolbox from an XLSForm, deploy it,
# and print the links people open. Run once, from the project root:
#   source("kobo/kobo_upload.R")
#
# Needs KOBO_TOKEN in .Renviron (KoboToolbox: account menu, Security, API key),
# then restart R. The key never appears in code or output.
# API: https://kf.kobotoolbox.org/api/v2/ (imports, assets, deployment);
# documentation at https://support.kobotoolbox.org (checked 1 Dec 2026).
library(httr2)
library(jsonlite)

FORM  <- "kobo/fair_price_form.xlsx"      # swap in your own XLSForm
NAME  <- "Fair price for used ski gear"   # the project name shown in Kobo
KOBO  <- "https://kf.kobotoolbox.org"
token <- Sys.getenv("KOBO_TOKEN")
if (token == "") stop("Set KOBO_TOKEN in .Renviron (account menu, Security, API key) and restart R.")
auth <- function(req) req_headers(req, Authorization = paste("Token", token))

# 1. import the XLSForm as a new project
imp <- request(paste0(KOBO, "/api/v2/imports/")) |> auth() |>
  req_body_multipart(file = curl::form_file(FORM), name = NAME, library = "false") |>
  req_perform() |> resp_body_json()
cat("import started:", imp$uid, "\n")

# 2. wait until the import is processed
repeat {
  st <- request(imp$url) |> auth() |> req_perform() |> resp_body_json()
  if (st$status %in% c("complete", "error")) break
  Sys.sleep(2)
}
if (st$status != "complete") stop("import failed: ", toJSON(st$messages, auto_unbox = TRUE))
uid <- st$messages$created[[1]]$uid
cat("asset created:", uid, "\n")

# 3. deploy (this is what makes the form reachable)
request(paste0(KOBO, "/api/v2/assets/", uid, "/deployment/")) |> auth() |>
  req_body_json(list(active = TRUE)) |> req_perform()

# 4. the links: 'url' allows several submissions from one browser, 'single_url'
#    shows one form and a thank-you page, which is what respondents should get.
asset <- request(paste0(KOBO, "/api/v2/assets/", uid, "/")) |> auth() |>
  req_url_query(format = "json") |> req_perform() |> resp_body_json()
links <- asset$deployment__links
cat("\nrespondent link (one submission): ", links$single_url, "\n",
    "test link (many submissions):     ", links$url, "\n", sep = "")
writeLines(uid, "kobo/kobo_asset_uid.txt")
cat("asset uid saved to kobo/kobo_asset_uid.txt; kobo_download.R reads it.\n")
