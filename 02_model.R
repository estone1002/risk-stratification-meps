source("00_setup.R")
set.seed(123)

saved      <- readRDS(file.path("data", "processed", "analysis_file.rds"))
analysis   <- saved$data
predictors <- saved$predictors

model_data <- analysis |>
  select(household_id, weight, high_cost_y2, all_of(predictors))

## Keeping households together
split <- group_initial_split(model_data, group = household_id, prop = 0.75)
train <- training(split)
test  <- testing(split)

## checking numbers
nrow(train); nrow(test)
table(train$high_cost_y2)
table(test$high_cost_y2)
length(intersect(train$household_id, test$household_id))


add_features <- function(data) {
  data |>
    mutate(
      log_spend_y1 = log1p(spend_y1),
      n_conditions = rowSums(
        across(starts_with("dx_"), ~ as.numeric(as.character(.x)) == 1),
        na.rm = TRUE)
    )
}

train <- add_features(train)
test  <- add_features(test)
rec <- recipe(high_cost_y2 ~ ., data = train) |>
  update_role(household_id, weight, new_role = "id") |>
## imputation for missing vlaues
  step_impute_median(all_numeric_predictors()) |>
  step_impute_mode(all_nominal_predictors()) |>
##converting to binary indicators
  step_dummy(all_nominal_predictors()) |>
  step_zv(all_predictors()) |>
  step_normalize(all_numeric_predictors())

## logistic model 
log_spec <- logistic_reg() |>
  set_engine("glm") |>
  set_mode("classification")

log_wf <- workflow() |>
  add_recipe(rec) |>
  add_model(log_spec)

log_fit <- fit(log_wf, data = train)

test_preds <- predict(log_fit, test, type = "prob") |>
  bind_cols(test |> select(household_id, weight, high_cost_y2))

head(test_preds)

## Evaluate outcomes
top_pct <- 0.10

flagged <- test_preds |>
  arrange(desc(.pred_yes)) |>
  mutate(flagged = row_number() <= ceiling(top_pct * n()))

flagged |>
  summarise(
    people_flagged = sum(flagged),
    events_total   = sum(high_cost_y2 == "yes"),
    events_caught  = sum(flagged & high_cost_y2 == "yes"),
    capture_rate   = events_caught / events_total,
    precision      = events_caught / people_flagged
  )

## standard metrics
roc_auc(test_preds, truth = high_cost_y2, .pred_yes) ##how well model ranks high-cost pts above everyone else 
pr_auc(test_preds, truth = high_cost_y2, .pred_yes)

##compare to baseline
naive <- test |>
  arrange(desc(spend_y1)) |>
  mutate(flagged = row_number() <= ceiling(top_pct * n()))

naive |>
  summarise(
    events_caught = sum(flagged & high_cost_y2 == "yes"),
    capture_rate  = events_caught / sum(high_cost_y2 == "yes")
  )

## Adding in cross-validation 
set.seed(456)
folds <- group_vfold_cv(train, group = household_id, v = 5)
ctrl  <- control_resamples(save_pred = TRUE)
metrics <- metric_set(roc_auc, pr_auc)

log_cv <- fit_resamples(log_wf, resamples = folds,
                        metrics = metrics, control = ctrl)
collect_metrics(log_cv)

## look at new features
summary(train$n_conditions)
table(train$dx_diabetes_y1)

## Last Years spending only
rec_spend <- recipe(high_cost_y2 ~ spend_y1, data = train) |>
  step_impute_median(spend_y1)

spend_wf <- workflow() |>
  add_recipe(rec_spend) |>
  add_model(log_spec)

spend_cv <- fit_resamples(spend_wf, resamples = folds,
                          metrics = metrics, control = ctrl)
collect_metrics(spend_cv)

## see both models side by side
bind_rows(
  collect_metrics(log_cv)   |> mutate(model = "full logistic"),
  collect_metrics(spend_cv) |> mutate(model = "spend_y1 only")
) |>
  select(model, .metric, mean, std_err) |>
  arrange(.metric, desc(mean))


## at this point,the additional features are not adding much value from a simple model. Next step is to go back and add features, or propose a more flexible model.

# 1. Full model WITHOUT the new features (the original, on the new folds)
rec_orig <- recipe(high_cost_y2 ~ ., data = train) |>
  update_role(household_id, weight, new_role = "id") |>
  step_rm(log_spend_y1, n_conditions) |>
  step_impute_median(all_numeric_predictors()) |>
  step_impute_mode(all_nominal_predictors()) |>
  step_dummy(all_nominal_predictors()) |>
  step_zv(all_predictors()) |>
  step_normalize(all_numeric_predictors())

# 2. Full model WITH the new features
rec_feat <- recipe(high_cost_y2 ~ ., data = train) |>
  update_role(household_id, weight, new_role = "id") |>
  step_impute_median(all_numeric_predictors()) |>
  step_impute_mode(all_nominal_predictors()) |>
  step_dummy(all_nominal_predictors()) |>
  step_zv(all_predictors()) |>
  step_normalize(all_numeric_predictors())

# 3. Spend-only (unchanged, but must be re-run on the new folds)
rec_spend <- recipe(high_cost_y2 ~ spend_y1, data = train) |>
  step_impute_median(spend_y1)

wf_list <- list(
  "full (original)"   = workflow() |> add_recipe(rec_orig)  |> add_model(log_spec),
  "full + features"   = workflow() |> add_recipe(rec_feat)  |> add_model(log_spec),
  "spend_y1 only"     = workflow() |> add_recipe(rec_spend) |> add_model(log_spec)
)

cv_results <- lapply(wf_list, fit_resamples,
                     resamples = folds, metrics = metrics, control = ctrl)

bind_rows(lapply(names(cv_results), function(nm) {
  collect_metrics(cv_results[[nm]]) |> mutate(model = nm)
})) |>
  select(model, .metric, mean, std_err) |>
  arrange(.metric, desc(mean))