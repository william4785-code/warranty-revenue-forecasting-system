# Warranty Revenue Forecasting System

**Can a more accurate component actually improve a forecast?** This R project
tests a challenger twice: first at the start of a month, then as applications
arrive. A lower tree-model RMSE alone cannot replace the incumbent.

The public research lab generates fictional visits and applications in memory.
All scores are synthetic, in arbitrary units. No database, private extracts or
production model are required. The older PDFs are historical background, not
the specification or evidence for this version.

## Run from the repository root

```sh
# Small example: standard R only
Rscript --vanilla examples/synthetic-nowcast/demo.R

# Once, in R: install.packages(c("forecast", "xgboost"))
Rscript --vanilla tests/invariants.R
Rscript --vanilla scripts/run_research.R
```

The full run fits many small models and may take several minutes. It prints
scores and a review decision, not a deployable model. Tested locally with R
4.5.0, forecast 8.24.0 and xgboost 3.2.1.1. Numeric results can vary by build.

## Research map

| Question | Implementation | Evidence |
| --- | --- | --- |
| What was knowable at the origin? | [Monthly engine](R/monthly.R) | Expanding six-step forecasts, recursive lags, predictions awaiting outcomes, short-history fallback |
| Can fewer features help? | [Experiments](R/research.R) | Fold-local recursive feature elimination, seasonality and volatility ablations |
| Does tuning transfer? | [Runner](scripts/run_research.R) | Nested chronological selection and a final frozen-policy evaluation |
| Do different assumptions help? | [Challengers](R/research.R) | Rule-based regimes, local-level Kalman model, error correlations and augmented ensembles |
| Which visits become claims, for how much and when? | [Synthetic pipeline](R/synthetic.R) | Purged cohort tests of probability, conditional severity and application timing |
| Is the change safe to recommend? | [Governance](R/governance.R) | Common keys, five nowcast cutoffs, site guardrails, fail-closed checks |

Read the [model card](docs/model-card.md) and [validation record](docs/validation.md)
before interpreting results. The lab demonstrates a review workflow, not
autonomous model deployment or a production performance claim.

## Companion analytics engineering layer

[dbt Core + DuckDB](https://github.com/william4785-code/warranty-analytics-engineering-layer)
illustrates data tests, point-in-time feature contracts and common-key monitoring.
It is a separate synthetic example; this lab does not assume its seeds are the same.

## Optional reporting adapter

[The legacy R entry point](scripts/warranty_revenue_forecasting.R) retains
the monthly SQL adapter, feature comparison, Plotly views and Excel export.
It is **not** used by the research lab. For a database-free integration test:

```r
install.packages(c("readxl", "dplyr", "stringr", "purrr", "lubridate", "hms",
  "zoo", "xgboost", "Metrics", "ggplot2", "tidyr", "plotly",
  "forecast", "tibble", "DBI", "RMariaDB", "writexl"))
# In a clean UTF-8 session:
source("tests/adapter.R", encoding = "UTF-8")
```

For an authorized, compatible monthly source only, configure the MariaDB
connection and monthly table per [.env.example](.env.example), REPORT_OUTPUT_DIR
and CLOSED_THROUGH (a certified, past month-end in YYYY-MM-DD format).
Run `source("scripts/warranty_revenue_forecasting.R", encoding="UTF-8")` in a
new session. Use the [adapter test](tests/adapter.R) for the column contract
and fictional site codes. Months must be contiguous and keyed by first day.
The comparison requires at least five common months after the lag warm-up.
Do not commit credentials, operational records, identifiers, workbooks or logs.
