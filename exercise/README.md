# Exercise: predict the price of used ski gear

Voluntary, feedback within a week. Start in the session, finish at home. Submit the link to your fork in the Canvas assignment "Ski price prediction" (date in Canvas).

## The data

`data/raw/ski_listings.csv`: listings of ski equipment from the eBay Browse API, searched around postal code 1020 Vienna and across Austria, one row per listing. Columns in `codebook/ski_listings.md`: title, price in euros, condition, category (Ski, Skischuhe, Skihelm, Skistöcke, Skibrille, Skijacke), seller type, postal code and city, shipping cost, image count, listing date. Until the snapshot exists, `data/raw/ski_listings_synthetic.csv` stands in: invented data in the same shape, clearly labelled.

## The task

1. **Pick features.** From the fields (category, condition, seller type, shipping, image count, days listed, location) and from the title (brand, length in cm, model year, a Kinder or Junior flag, keywords such as Touren, Carving, Freeride). Say why each one should move the price.
2. **Pick a model.** Start with the baseline and the two models in the template (median, linear model on log price, random forest). Keep the one that predicts best on data it has not seen, or add one of your own.
3. **Evaluate honestly.** A held-out test set, a fixed seed, mean absolute error in euros. Then look at the ten worst errors: what do they have in common?
4. **Write ten lines.** What the model says about what drives the price, where it fails, what you would collect next.

## Where to start

`R/05_price_model.R` already loads the data, builds a few features, splits the data, fits the three models and writes `outputs/predictions.csv`. Extend it; do not start from scratch. `source("check.R")` tells you whether your submission has the right shape: the predictions file with its three columns and sensible values, `outputs/model_notes.md` with at least ten lines, and the script in place. It also prints the MAE of your predictions next to the median baseline. It does not check whether you changed the template; your MAE against the baseline shows that.

## A ladder of models

`R/05b_model_ladder.R` fits seven rungs of models on one split (seed 2026, 80/20, the same rows for every model), scores them all the same way (5-fold CV on the training rows, then MAE in euros on the test rows) and writes the comparison to `outputs/model_ladder_comparison.csv`. Run it once and read the output top to bottom: after each rung it prints what you can still say about the model. That is the point of the exercise. An agent writes any rung in a minute. Every step up the ladder buys some accuracy and costs some of the explanation you can give a client. Rungs 2 to 7 are the same `caret::train()` call with a different `method` string: the effort is constant, the explanation is not.

| Rung | Model | R function | What it needs from you | What you can say afterwards |
|---|---|---|---|---|
| 1 | Median, then group medians | `median()`, `group_by()` + `summarise()` | the grouping variables | "a used ski costs about 125 euros": one table, no assumptions |
| 2 | Linear model on log(price) | `train(method = "lm")`, then `coef()` and `confint()` on the final model | which features, the log, the reference levels | every effect in percent with a confidence interval |
| 3 | Lasso | `train(method = "glmnet")` with a grid of penalties | a few lambda values, as many candidate flags as you like | which features survive and in which direction; the sizes are shrunk, so they are no longer clean effects |
| 4 | GAM | `train(method = "gam")` (mgcv) | nothing extra: every numeric predictor gets a smooth | the shape of the length, picture-count and age effects (a plot); the factor effects read as in the lm |
| 5 | Decision tree | `train(method = "rpart")` | a depth limit and a few pruning values | a page of if-then rules in euros; brittle: another split gives another tree |
| 6 | Random forest | `train(method = "ranger", importance = "permutation")` | the number of trees, a few mtry values | which features matter (importance), not how or by how much |
| 7 | Gradient boosting | `train(method = "xgbTree")` | a grid with depth, learning rate and rounds | the same importance ranking and a tuning table; the model itself is hundreds of trees no one reads |

**Required.** Try at least two rungs: one statistical (rungs 2 to 4) and one machine learning (rungs 5 to 7). Report CV MAE and test MAE for both against the median baseline, on the same split, in one table. Write one paragraph per model: the three strongest effects in euros or percent (for rungs 5 to 7: the three most important features, and for one of them what the model does with it), one listing's prediction taken apart (why did the model say 220 euros for this item?), and where it fails (what the worst errors have in common). End with one sentence: which model you would hand over to a client, and why.

**Assessment**, two columns of equal weight:

| Quality of predictions | Quality of communication |
|---|---|
| MAE against the median baseline on an honest test set | one paragraph per model, as above |
| CV spread reported (the five fold errors, not only the mean) | the three strongest effects in euros or percent, with the uncertainty where the model gives one |
| no leakage: the test rows are not used to pick features, tune or fit; the test MAE is computed once, at the end | one prediction taken apart, the failures named |
| predictions back in euros before any error is computed | a hand-over decision with a reason a client would accept |

## What to submit

- Your `R/05_price_model.R`.
- `outputs/predictions.csv` with `item_id`, `price`, `predicted_price` for your test rows.
- Your ten lines, as `outputs/model_notes.md` (at least ten lines; `check.R` counts them), followed by the ladder paragraphs and your hand-over decision.
- `source("check.R")` shows 7 of 7 checks PASS.

## Working with the agent

The brief, as in session 2:

> Goal: improve the price model in R/05_price_model.R. Done when: MAE on the test set is reported for every model, the ten worst errors are listed, check.R passes, and every new feature has a one-line comment on why it should matter. You may change R/05 and outputs/ only; data/raw/ stays as it is. Stop after the plan, and again after the features, before fitting. Ask me clarifying questions until you could write this brief yourself. Propose a plan. Do not execute until I approve.

Read the plan: does it keep the test set untouched until the end? Does it use the log of the price? Does it explain each feature? Change one step, then approve.

## Hints

- Prices are skewed: model the log, report errors in euros.
- Condition is ordered; treat it that way.
- Length matters for skis and poles, not for helmets. A feature can be allowed to mean different things per category.
- One split can mislead. Repeat the split with five seeds and report the spread.
- A prediction below five euros or above the most expensive listing is a bug, not a finding.
