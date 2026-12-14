# Validation record · synthetic run

**Decision: RETAIN_BASELINE.** A better tree and a slightly better monthly
ensemble did not yield reliable within-month gains. This is a reproducible
example of a failed review, not a finding about a real business.

## Protocol

- Run `Rscript --vanilla scripts/run_research.R` from the repository root.
  Seed 728; 60 generated periods; three established sites and one nine-period
  fallback. The older baseline-only example uses a different generator.
- At each origin starting at 25, refit on the expanding prefix. Generate six
  forecasts once per candidate. Inner validation reuses only those earlier
  forecasts for which the outcome is known. Choose one policy across all
  established sites and leads, minimizing pooled RMSE. Use the base tree
  until six distinct prior target months have settled.
- Four arms: full tree (depth 2, eta .10, 32 rounds), reduced tree with the
  same settings, shallow reduced tree (1, .06, 48), deep reduced tree
  (3, .15, 24). RFE refits after removing the three lowest gain features,
  down to five. Unused features have zero gain. No-cycle and no-volatility
  ablations are diagnostics, not extra selection arms.
- The development summary starts at origin 31 and only includes targets
  through 46. Freeze the winning **policy** at 46. Refit trees, feature
  rankings and realized-error weights at each successive origin, without
  reselecting the policy. The evaluation block contains origins 46–54,
  targets 47–60 and 162 site/origin/lead keys. Nowcasts use the 27 one-step
  keys at each of five cutoffs. These are overlapping forecasts, not 162
  independent months. An origin is the end of a completed period.
- Two diagnostic alternatives: reweight from prior forecasts with matching
  six-period trend/volatility regime (four matching origins required);
  add a local-level structural model fitted via Kalman filtering. Do not
  switch the nominated challenger based on its competitors' final scores.

## Observed example (synthetic only)

R 4.5.0 / forecast 8.24.0 / xgboost 3.2.1.1. Bias = prediction minus actual.
WAPE = sum of absolute errors divided by sum of absolute actuals.

| Frozen evaluation | RMSE | MAE | Bias | WAPE |
| --- | ---: | ---: | ---: | ---: |
| Full XGB | 76.73 | 64.95 | 23.51 | 34.30% |
| Selected shallow RFE | 67.01 | 55.58 | 15.13 | 29.35% |
| Incumbent Hybrid | 66.15 | 55.93 | 11.04 | 29.54% |
| Hybrid with selected tree | 65.36 | 53.74 | 8.18 | 28.38% |
| Regime weighting | 66.39 | 56.29 | 11.28 | 29.72% |
| Hybrid plus local level | 65.69 | 54.86 | 9.10 | 28.97% |

Four leads improved but the first two did not. Compared with the incumbent
nowcast at the same cutoff, relative RMSE changes for days 5/10/15/20/25
were −0.003%, +0.185%, +0.705%, −0.129% and +0.864%. At the fictional Linen
site, errors increased by 7.62% on day 20 and 6.67% on day 25.

## Review contract

Reject duplicate or missing keys and nonfinite scores. Require six origins,
lower tree and Hybrid RMSE, at least four improved leads, improvement at
every nowcast cutoff, and no site or site-by-cutoff deterioration above 5%.
Passing means eligible for human review only. The runner never writes back
predictions, changes a deployment, or uses real operational data.

The time-invariance tests change unseen outcomes, try an incomplete join,
force site deterioration and distinguish missing from confirmed-zero
progress. The separate adapter test exercises calendar filtering, a common
time split, lagged growth, fallback and workbook creation on a synthetic
fixture. Its one-step feature comparison does not select the recursive model.
