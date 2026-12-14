# Model card · synthetic warranty applications

## Intended use and boundary

This is a teaching implementation, not a copy of an operational model. Use
it to inspect how information becomes available and why a challenger may be
rejected. Do not use these scores for budgeting, customer decisions or estimates
of real-world accuracy. A period in the generator is 28 days; the separate
reporting adapter uses calendar months. One site opens late. No real identifiers,
dates, prices, source extracts or trained models supply the simulation.

The generator draws visit counts, age, prior-visit indicators, application
events, positive amounts and delays. A hidden monthly shock affects occurrence
but is never a predictor. After the study endpoint, unknown claims are censored.
The monthly outcome is the sum applied in a period, **not** an accounting assertion.

## What is known when?

| Decision | Available | Excluded |
| --- | --- | --- |
| End of period o | Monthly outcomes through o and deterministic calendar | Later labels, open periods and future counts |
| Lead 2 to 6 | Earlier forecasts appended to history | Later actuals, even in a retrospective run |
| Weight update | Same-site errors with origin before o and target at most o | Unsettled forecasts |
| Day 5/10/15/20/25 | Confirmed cumulative applications through cutoff, prior curves | Remainder of this period |
| Arrival | Age and repeat-visit flag | Site effects, application outcome, amount, delay |

For t, prior growth compares t−1 to t−13 with denominator floored at one.
Annual level uses t−12. Rolling moments end at t−1. The first target for a
tree fit is tick 14. With fewer than 25 closed months, return the mean of up
to three recent months, no interval and no right to enter promotion scoring.

ARIMA, ETS and recursive XGBoost share a six-lead forecast ledger. Inverse
RMSE uses the matching lead after three realized errors, then lead one as
fallback, then equal weights. The error floor is 1e-8. The nominal 95% band
uses 1.96 times historical Hybrid RMSE after 12 settled same-lead errors,
with a zero floor. It is neither calibrated nor a simultaneous interval.

The synthetic nowcast averages the monthly forecast and confirmed cumulative
amount divided by the pooled historical share. It cannot fall below confirmed
applications. Without confirmation keep the baseline; a confirmed zero is
different. Assumes no reversals. Historical input is assumed immutable and
available at close. A cutoff cannot reconstruct revisions: operational use
would require dated source snapshots and separate completion evidence.

## Separate cohort experiment

Train logistic propensity without site effects and log-linear positive
severity with training-only mean residual smearing. Learn the empirical lag
distribution from training positives. Score arrival cohorts in three-period
blocks starting at 31, using only visits with the entire 60-day outcome window
closed at the training boundary. Exclude immature evaluation rows as well.
Compare Brier and conditional RMSE with training means, then sum probabilities
and expected amounts by site and **arrival** period. Apply the empirical lag CDF
to estimate the same-period fraction. This assumes conditional amount and delay
are independent. It omits carry-in from older cohorts and unseen future arrivals.
These diagnostics cannot promote a monthly forecast.

## Limitations

Overlapping horizons share outcomes. The simulated shock and delay process,
small site count, short sample, uniform month length and absence of late
corrections constrain interpretation. Repeated inspection of the last block
turns it into development evidence. No autonomous retraining, drift triggers,
meta-learner or production rollout is implemented.
