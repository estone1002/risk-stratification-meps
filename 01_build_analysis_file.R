# 01_build_analysis_file.R
# Read a MEPS longitudinal panel file, keep adults 18-64, define the year-2
# high-cost outcome, and save an analysis file.
#

source("00_setup.R")

# ---- Settings --------------------------------------------------------------
# One entry per panel: tagging panel with MEPS file number. 
panel_files <- c(p28 = "h257")

top_share <- 0.05   # "high cost" = top 5% of year-2 spending, within each panel

# Variable names follow the longitudinal file's naming scheme (Y1 = first year
# of the panel, Y2 = second year). 
id_vars      <- c("DUPERSID", "DUID", "PANEL", "LONGWT", "VARSTR", "VARPSU")
outcome_vars <- c("TOTEXPY2", "ERTOTY2", "IPDISY2")

num_vars <- c("AGEY1X", "TOTEXPY1", "RXEXPY1", "OBTOTVY1", "ERTOTY1",
              "IPDISY1", "RXTOTY1")

cat_vars <- c("SEX", "RACETHX", "POVCATY1", "INSCOVY1", "REGIONY1",
              "MARRYY1X", "RTHLTH1", "MNHLTH1",
              # chronic condition flags: confirm names using the DX listing
              # that this script prints for each panel
              "DIABDXY1_M18", "HIBPDXY1", "CHDDXY1", "ANGIDXY1", "MIDXY1",
              "OHRTDXY1", "STRKDXY1", "EMPHDXY1", "CHOLDXY1", "ASTHDXY1",
              "ARTHDXY1")


# ---- Read one panel --------------------------------------------------------
read_panel <- function(stub) {
  path <- file.path("data", "raw", paste0(stub, ".dta"))
  if (!file.exists(path)) {
    stop("Missing ", path, ". Download the Stata (.dta) zip for ", stub,
         " from the MEPS website and unzip it into data/raw/.", call. = FALSE)
  }
  raw <- read_dta(path)
  raw <- zap_labels(raw) ##stripping labels 
  names(raw) <- toupper(names(raw))
  raw
}

## inspect data
names(raw)[1:10]
c("DUPERSID", "TOTEXPY2", "LONGWT") %in% names(raw)


build_panel <- function(stub) {
  raw <- read_panel(stub)

  cat("\nPanel file:", stub, "-", nrow(raw), "rows,", ncol(raw), "columns\n")
  ## checking that desired variables are in panel
  not_found <- setdiff(c(id_vars, outcome_vars, num_vars, cat_vars), names(raw))
  if (length(not_found) > 0) {
    cat("Not found (check the codebook):", paste(not_found, collapse = ", "), "\n")
  }
  cat("Variables containing 'DX':",
      paste(grep("DX", names(raw), value = TRUE), collapse = ", "), "\n")
  
  raw |>
    # persons present in both years with a positive longitudinal weight
    filter(YEARIND == 1, LONGWT > 0) |>
    # MEPS codes missing values as negative numbers
    mutate(
      across(any_of(c(num_vars, outcome_vars)),
             ~ if_else(.x < 0, NA_real_, as.numeric(.x))),
      
      ##factorizing categoricals
      across(any_of(cat_vars),
             ~ factor(if_else(.x < 0, NA_real_, as.numeric(.x))))
    ) |>
    filter(!is.na(AGEY1X), AGEY1X >= 18, AGEY1X <= 64, !is.na(TOTEXPY2)) |>
    select(any_of(c(id_vars, outcome_vars, num_vars, cat_vars))) |>
   
    ## converting panel to a label instead of numerical
    mutate(PANEL = as.character(PANEL))
}


# ---- Build and define the outcome ------------------------------------------
analysis <- do.call(rbind, unname(lapply(panel_files, build_panel)))

## Outcome: defining high cost
analysis <- analysis |>
  group_by(PANEL) |>
  mutate(
    cutoff_y2    = weighted_quantile(TOTEXPY2, LONGWT, 1 - top_share),
    
    ##"yes" first because thats the event group we are tracking
    high_cost_y2 = factor(if_else(TOTEXPY2 >= cutoff_y2, "yes", "no"),
                          levels = c("yes", "no"))
  ) |>
  ungroup()

# Secondary outcome: any emergency department visit or inpatient stay in year 2
if (all(c("ERTOTY2", "IPDISY2") %in% names(analysis))) {
  analysis <- analysis |>
    mutate(any_ed_ip_y2 = factor(
      if_else(coalesce(ERTOTY2, 0) > 0 | coalesce(IPDISY2, 0) > 0, "yes", "no"),
      levels = c("yes", "no")))
}

## checking cutoff for high spend and distribution
table(analysis$high_cost_y2)
unique(analysis$cutoff_y2)

predictors <- intersect(c(num_vars, cat_vars), names(analysis))
stopifnot(length(predictors) > 0)


# ---- Sanity checks ---------------------------------------------------------
cat("\n--- Analysis file ---\n")
cat("Rows:", nrow(analysis), "| households:", n_distinct(analysis$DUID), "\n")
cat("High-cost cutoff (year-2 dollars):",
    paste(round(unique(analysis$cutoff_y2)), collapse = ", "), "\n")
cat("Unweighted high-cost rate:",
    round(mean(analysis$high_cost_y2 == "yes"), 3), "\n")
cat("Weighted high-cost rate:  ",
    round(weighted.mean(analysis$high_cost_y2 == "yes", analysis$LONGWT), 3),
    "(should be close to", top_share, ")\n")

cat("\nShare missing, by predictor (highest first):\n")
analysis |>
  summarise(across(all_of(predictors), ~ mean(is.na(.x)))) |>
  pivot_longer(everything(), names_to = "variable", values_to = "share_missing") |>
  arrange(desc(share_missing)) |>
  print(n = 15)


# ---- Rename to readable names ---------------------------------------------
# new_name = "MEPS name" per the MEPS R coding guide
rename_map <- c(
  person_id           = "DUPERSID",
  household_id        = "DUID",
  panel               = "PANEL",
  weight              = "LONGWT",
  variance_stratum    = "VARSTR",
  variance_psu        = "VARPSU",
  age_y1              = "AGEY1X",
  sex                 = "SEX",
  race_ethnicity      = "RACETHX",
  poverty_cat_y1      = "POVCATY1",
  insurance_y1        = "INSCOVY1",
  region_y1           = "REGIONY1",
  marital_y1          = "MARRYY1X",
  perceived_health_y1 = "RTHLTH1",
  mental_health_y1    = "MNHLTH1",
  spend_y1            = "TOTEXPY1",
  rx_spend_y1         = "RXEXPY1",
  office_visits_y1    = "OBTOTVY1",
  er_visits_y1        = "ERTOTY1",
  ip_stays_y1         = "IPDISY1",
  rx_fills_y1         = "RXTOTY1",
  spend_y2            = "TOTEXPY2",
  er_visits_y2        = "ERTOTY2",
  ip_stays_y2         = "IPDISY2",
  dx_diabetes_y1      = "DIABDXY1_M18",
  dx_hypertension_y1  = "HIBPDXY1",
  dx_chd_y1           = "CHDDXY1",
  dx_angina_y1        = "ANGIDXY1",
  dx_heart_attack_y1  = "MIDXY1",
  dx_other_heart_y1   = "OHRTDXY1",
  dx_stroke_y1        = "STRKDXY1",
  dx_emphysema_y1     = "EMPHDXY1",
  dx_cholesterol_y1   = "CHOLDXY1",
  dx_asthma_y1        = "ASTHDXY1",
  dx_arthritis_y1     = "ARTHDXY1"
)

analysis <- analysis |> rename(any_of(rename_map))

# Keep the predictor list in sync with the new names
predictors <- ifelse(predictors %in% rename_map,
                     names(rename_map)[match(predictors, rename_map)],
                     predictors)
predictors

# Save a data dictionary so every new name traces back to its MEPS name
write.csv(data.frame(new_name = names(rename_map), meps_name = unname(rename_map)),
          file.path("data", "processed", "data_dictionary.csv"),
          row.names = FALSE)


saveRDS(list(data = analysis, predictors = predictors),
        file.path("data", "processed", "analysis_file.rds"))
cat("\nSaved data/processed/analysis_file.rds\n")
