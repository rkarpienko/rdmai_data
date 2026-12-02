# R/06_hf_sentiment.R: a sentiment model from the Hugging Face Hub, called over HTTP
# for 200 review titles, and compared with the star rating of each review.
# Needs:  HF_TOKEN in .Renviron (huggingface.co, Settings, Access Tokens, fine-grained,
#         permission "Inference Providers"; free tier, 200 titles take about a minute)
#         and data/clean/reviews.csv from R/01_local_reviews.R.
# Writes: outputs/hf_sentiment.csv.
# Run:    source("R/06_hf_sentiment.R") from the project folder.
# If the endpoint has moved: open the model page on huggingface.co, tab "Inference
#   Providers", and copy the URL shown there into model_url. Docs (checked 1 Dec 2026):
#   huggingface.co/docs/inference-providers/tasks/text-classification

library(httr2)
library(jsonlite)
library(dplyr)
library(readr)

token <- Sys.getenv("HF_TOKEN")
if (token == "") stop("Set HF_TOKEN in .Renviron and restart R.")
model_url <- "https://router.huggingface.co/hf-inference/models/distilbert/distilbert-base-uncased-finetuned-sst-2-english"

# ---- 1. read: 200 review titles, the same ones on every run -------------------
reviews <- read_csv("data/clean/reviews.csv", show_col_types = FALSE)
set.seed(2026)
titles <- reviews |>
  filter(!is.na(Title), nchar(Title) > 3) |>
  slice_sample(n = 200)
nrow(titles)
head(titles$Title, 3)

# ---- 2. collect: one call per title, label and score appended to two vectors --
# The body is {"inputs": "<the title>"}. The answer is a list with one table of
# labels and scores, best first; row 1 is what we keep. Three tries per call,
# because the free tier answers 429 or 503 now and then; a short pause after each.
label <- c()
score <- c()
for (title in titles$Title) {
  resp <- request(model_url) |>
    req_headers(Authorization = paste("Bearer", token)) |>
    req_body_json(list(inputs = title)) |>
    req_retry(max_tries = 3) |>
    req_perform()
  answer <- fromJSON(resp_body_string(resp))
  label <- c(label, answer[[1]]$label[1])
  score <- c(score, answer[[1]]$score[1])
  Sys.sleep(0.3)
}
titles <- mutate(titles, label = label, score = score)

# ---- 3. look: does the text agree with the stars? -----------------------------
# Agreement means POSITIVE on 4 or 5 stars, NEGATIVE on 1 or 2. Three-star
# reviews can go either way, so they stay out of the agreement rate.
table(stars = titles$Rating, sentiment = titles$label)
agree <- (titles$label == "POSITIVE" & titles$Rating >= 4) | (titles$label == "NEGATIVE" & titles$Rating <= 2)
clear <- titles$Rating != 3
cat("Agreement on 1-2 and 4-5 star reviews:", round(mean(agree[clear]), 2), "\n")
cat("Where they disagree, read five titles:\n")
print(head(titles[!agree & clear, c("Rating", "label", "Title")], 5))

# ---- 4. checks --------------------------------------------------------------
stopifnot(
  "200 titles classified" = length(label) == 200,
  "every title got a label" = all(!is.na(titles$label)),
  "scores between 0 and 1" = all(titles$score >= 0 & titles$score <= 1),
  "agreement above chance" = mean(agree[clear]) > 0.6
)

# ---- 5. save ----------------------------------------------------------------
sentiment <- select(titles, Review_ID, Rating, Title, label, score)
write_csv(sentiment, "outputs/hf_sentiment.csv")

# ---- 6. one line for the log ------------------------------------------------
cat("hf_sentiment:", nrow(sentiment), "titles,", sum(sentiment$label == "POSITIVE"), "positive,",
    "agreement with the stars", round(mean(agree[clear]), 2), "; written to outputs/hf_sentiment.csv\n")
