# 00_setup.R
# Shared packages and helper functions for the MEPS risk-stratification project.


#install.packages("dplyr")
library(dplyr)
#install.packages("tidyverse")
#install.packages("haven")
library(haven)
#install.packages("glmnet")
#install.packages("vip") 
#install.packages("tidyr") 
library(tidyr)
#install.packages("tidymodels") 
library(tidymodels)

for (d in c("data/raw", "data/processed", "output/figures")) {
  dir.create(d, recursive = TRUE, showWarnings = FALSE)
}


# Weighted quantile: the smallest value whose cumulative weight share is >= p.
weighted_quantile <- function(x, w, probs) {
  keep <- !is.na(x) & !is.na(w)
  x <- x[keep]
  w <- w[keep]
  ord <- order(x)
  x <- x[ord]
  cum_w <- cumsum(w[ord]) / sum(w)
  vapply(probs, function(p) x[which(cum_w >= p)[1]], numeric(1))
}


# Flag the top `shares` of a risk score and report, weighted by survey weight:
#   capture   = share of all true high-cost people who were flagged
#   precision = share of flagged people who were truly high-cost
# `truth_yes` is 1 for high-cost, 0 otherwise.
capture_table <- function(score, truth_yes, w, shares = c(0.05, 0.10, 0.20)) {
  do.call(rbind, lapply(shares, function(s) {
    cutoff  <- weighted_quantile(score, w, 1 - s)
    flagged <- !is.na(score) & score >= cutoff
    hits    <- sum(w * flagged * truth_yes, na.rm = TRUE)
    data.frame(
      top_share = s,
      capture   = hits / sum(w * truth_yes, na.rm = TRUE),
      precision = hits / sum(w * flagged, na.rm = TRUE)
    )
  }))
}
