# Predicting High-Cost Adults with MEPS
## Risk Stratification project using MEPS data

A small risk-stratification project using the Medical Expenditure Panel Survey (MEPS). The goal was to identify adults likely to be in the top 5% of health spending next year, the way a care management team might build an outreach list, and to test whether a model adds anything over the obvious rule of flagging last year's highest spenders.

## Summary
- Data: adults 18-64 in MEPS Panel 28 (2023-2024): 4,826 people, 268 of them high-cost in year 2.
- Finding: every model I tried ranked people about equally well. A logistic regression on 26 year-1 variables, the same model with two engineered features, and a one-variable model using only year-1 spending were statistically indistinguishable in 5-fold cross-validation.
- Test-set result: flagging the top 10% by predicted risk caught 38 of 73 high-cost people (52%), about 5 times what random selection would catch. Flagging the top 10% by last year's spending alone caught 41 (56%).
- Takeaway: in this dataset, prior-year spending carries most of the usable signal, and the extra variables did not add measurable value. A transparent "flag last year's top spenders" rule is hard to beat here, so I stopped before adding model complexity.

## Question and outcome
- Outcome: high cost = top 5% of year-2 total spending among adults 18-64, using a survey-weighted cutoff (about $33,400 in year-2 dollars).
- Use case: a care management team that can contact only the top 10% of members. The metric that matters most is capture rate: of the people who truly became high-cost, what share were on the flagged list?
  
## Data
- MEPS longitudinal panel file HC-257 (Panel 28, 2023-2024), Stata format, from the MEPS website.
Kept people present in both years with a positive longitudinal weight, aged 18-64, with non-missing year-2 spending.
Raw data is not committed to this repo (see "Reproducing this").

## Methods
- Predictors (year 1 only, 26 variables): age, sex, race/ethnicity, poverty category, insurance coverage, region, marital status, self-rated physical and mental health, total spending, prescription spending, office visits, ER visits, inpatient stays, prescription fills, and 11 chronic-condition flags (diabetes, hypertension, coronary heart disease, angina, heart attack, other heart disease, stroke, emphysema, high cholesterol, asthma, arthritis). Year-2 variables were used only to define the outcome, never as predictors.
- Engineered features: log of year-1 spending, and a count of chronic conditions.
- Missing data: under 0.4% missing for any predictor. Filled with the median (numeric) or most common category (categorical) inside the modeling recipe, so fill-in values come from training data only.
- Split: 75/25 train/test, split by household so that members of the same household never appear on both sides. Train: 3,620 people (195 high-cost). Test: 1,206 people (73 high-cost).
- Models (all logistic regression):
  1. Full model on the 26 original predictors
  2. Full model plus the two engineered features
  3. Spend-only baseline using year-1 spending alone
- Comparison: 5-fold cross-validation on the training data, with folds grouped by household. All models were scored on the same folds.
- Metrics: ROC AUC and PR AUC (cross-validation); capture rate and precision in the top 10% (test set).

## Results
Cross-validation (5 folds, training data)
| Model | ROC AUC | PR AUC |
|---|---|---|
| Spend-only baseline | 0.850 (±0.020) | 0.357 (±0.032) |
| Full + engineered features | 0.840 (±0.016) | 0.393 (±0.034) |
| Full (original predictors) | 0.827 (±0.016) | 0.390 (±0.035) |

Values are fold means with standard errors. Every gap between models is smaller than about one standard error, so the ordering is not meaningful. The pattern was also stable across two different random fold assignments. For reference, PR AUC for a random model is about the base rate of roughly 0.05.

## Held-out test set: top 10% flagged (121 people)
| Rule | High-cost caught (of 73) | Capture rate | Precision |
|---|---|---|---|
| Logistic model (original predictors) | 38 | 52.1% | 31.4% |
| Top 10% by year-1 spending | 41 | 56.2% | 33.9% |

The logistic model's test-set ROC AUC was 0.832 and PR AUC was 0.320. Random selection would catch about 10% of high-cost people, so both rules are roughly 5 times better than chance. With only 73 events, the 3-person gap between the rules is well within noise.

## Interpretation

Year-1 spending already summarizes chronic conditions, utilization, and drug use, which is why the added variables did not move performance. A more complex model would be harder to explain and maintain without a demonstrated gain, so for this data the simple rule is the defensible choice.

## Limitations
- Few events. 195 training and 73 test events make single estimates noisy. For example, 38 of 73 corresponds to roughly a 41%-63% range.
Unweighted evaluation. Capture rate and precision describe the 1,206 people in the test sample, not the US population. Survey weights were used only to define the top-5% cutoff.
- Models not tried. Regularized regression and gradient boosting were considered but not run, because the engineered features showed minimal gains over the baseline. A flexible model could behave differently, and I have not shown that it wouldn't.
- No intervals on test metrics. I did not compute bootstrap confidence intervals.
- Survey data. MEPS is a survey of about 5,000 adults per panel, not claims data. A health plan with more members and richer diagnosis and procedure history might see a different result.
- Prediction is not impact. Identifying who is likely to be high-cost does not show who benefits from an intervention. Estimating a program's ROI would need a quasi-experimental design (for example, difference-in-differences).

## Possible next steps
Weighted capture rate and precision, with bootstrap intervals.
Pool additional MEPS panels for more events, then revisit regularized regression and boosting.
A quasi-experimental evaluation of program impact on cost.
