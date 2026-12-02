# R/06_hf_sentiment.R: a text model from the Hugging Face Hub, run on the review sample
#
# What: sends review titles to a sentiment model through Hugging Face Inference
#   Providers (an HTTP API, same contract as eBay: token, endpoint, JSON) and
#   compares the predicted sentiment with the star rating. A check of the text
#   against the number, and a first taste of "smart tools" an agent can call.
# Needs: HF_TOKEN in .Renviron (huggingface.co, Settings, Access Tokens, a
#   fine-grained token with the "Inference Providers" permission). Free tier,
#   rate-limited; 200 titles take about a minute.
# Run: source("R/06_hf_sentiment.R") from the project root.
# Not yet run by the lecturer without a token: if the endpoint URL has moved,
#   open the model page on huggingface.co, tab "Inference Providers", and copy
#   the URL shown there into MODEL_URL.
# Docs (checked 1 Dec 2026): huggingface.co/docs/inference-providers/tasks/text-classification

source("R/00_setup.R")
library(httr2)
library(dplyr)
library(readr)
source("R/04_checks.R")

token <- Sys.getenv("HF_TOKEN")
if (token == "") stop("Set HF_TOKEN in .Renviron and restart R.")
MODEL_URL <- "https://router.huggingface.co/hf-inference/models/distilbert/distilbert-base-uncased-finetuned-sst-2-english"
N <- 200   # titles to classify; raise once it works

reviews <- read_csv("data/clean/reviews.csv", show_col_types = FALSE)
set.seed(2026)
sample_rows <- reviews |> filter(!is.na(Title), nchar(Title) > 3) |> slice_sample(n = N)

# One call per text. The response is a list of {label, score} pairs; keep the top one.
classify <- function(text) {
  resp <- request(MODEL_URL) |>
    req_headers(Authorization = paste("Bearer", token)) |>
    req_body_json(list(inputs = text)) |>
    req_retry(max_tries = 3, backoff = ~ 5) |>
    req_perform() |> resp_body_json()
  top <- resp[[1]][[1]]
  data.frame(label = top$label, score = top$score)
}
out <- bind_rows(lapply(sample_rows$Title, function(t) { Sys.sleep(0.3); classify(t) }))
sample_rows <- bind_cols(sample_rows, out)
write_csv(select(sample_rows, Review_ID, Rating, Title, label, score), "outputs/hf_sentiment.csv")

# ---- the comparison: does the text agree with the stars? -----------------------
cat("\nPredicted sentiment by star rating:\n")
print(table(stars = sample_rows$Rating, sentiment = sample_rows$label))
agree <- with(sample_rows, (label == "POSITIVE" & Rating >= 4) | (label == "NEGATIVE" & Rating <= 2))
cat("\nAgreement on 1-2 and 4-5 star reviews:", round(mean(agree[sample_rows$Rating != 3]), 2), "\n")
cat("Where they disagree, read five titles:\n")
print(head(sample_rows[!agree & sample_rows$Rating != 3, c("Rating", "label", "Title")], 5))

check_table(sample_rows, expect_rows = N,
            rules = list("every title got a label" = !is.na(sample_rows$label),
                         "scores between 0 and 1" = sample_rows$score >= 0 & sample_rows$score <= 1,
                         "agreement above chance" = mean(agree[sample_rows$Rating != 3]) > 0.6))
