# Phase 6 — Adaptive Forecasting & Structural Break Detection

**Research plan · Synthetic only · Not implemented**  
Baseline: [PR #5](https://github.com/william4785-code/warranty-revenue-forecasting-system/pull/5) at [728da21](https://github.com/william4785-code/warranty-revenue-forecasting-system/commit/728da2186838d9cd682a9f5acc79f9775a9a1a5d). No operational results or production changes.

> **換機接續點：** 先重現公開基準，再做 6A 的「穩定、單期尖峰、永久位移」三組對照。先驗證警報，暫不調整預測。不要接公司資料庫、搬移真實資料或使用私人模型。

**Question.** Can a forecaster tell a one-off spike from a persistent change in level early enough to improve the next forecast? Regime weighting asks which model to trust. Phase 6 asks **when to intervene, and whether intervention helps**.

## 0. Resume on a new machine

Install Git and R. In a terminal, run the following from a fresh working directory. The two R scripts below **already exist**; they reproduce the public benchmark, not Phase 6.

~~~sh
git clone https://github.com/william4785-code/warranty-revenue-forecasting-system.git
cd warranty-revenue-forecasting-system
git diff --stat 728da21 HEAD -- R scripts tests
git switch -c research/phase-6
Rscript --vanilla -e "install.packages(c('forecast','xgboost'), repos='https://cloud.r-project.org')"
Rscript --vanilla tests/invariants.R
Rscript --vanilla scripts/run_research.R
~~~

Check any code differences reported by the diff before treating results as comparable. Create the branch only once. On later visits use `git switch research/phase-6`.

- [Tests](../tests/invariants.R) should print `All time and decision invariants passed.` The [research runner](../scripts/run_research.R) prints a decision; the [recorded synthetic run](validation.md) returned `RETAIN_BASELINE`. That is a valid research result, not a failed test.
- Reference versions: R 4.5.0, forecast 8.24.0, xgboost 3.2.1.1. Package installation above is not version-pinned. Record package versions, commit and seeds. Investigate differences before adjusting anything.
- Read the [model card](model-card.md). No SQL adapter, credentials, private files, or companion dbt project are needed. Use fictional sites and arbitrary units; never fit simulation parameters to confidential records.

## 6A. Detect first, without changing forecasts

Start in a new `research/phase6/` directory. Keep the generator, forecast engine and decision policy in the baseline untouched. Suggested files below are **to build**, not current entry points.

### A1. Paired synthetic scenarios — first task

Wrap [simulate_visits() and monthly_panel()](../R/synthetic.R) in `01_scenarios.R`. Pass the same `n` to both. One period is 28 days, not a calendar month. Begin with 120 periods, three established sites and the late-opening site as a fallback test only. Use identical underlying draws for each control/intervention pair.

| Scenario | Proposed intervention | What a useful detector does |
| --- | --- | --- |
| Stable control | Keep seasonality, noise and baseline drift; no added break | Rarely alerts |
| Temporary spike | Multiply applied amounts in period 73 only by 1.4 | Avoids a lasting correction |
| Level shift | Apply the same multiplier from 73 onward | Detects sustained underprediction |
| Later stress tests | Downward shift, gradual slope change, higher variance, more visits, larger claims, longer application delays, single-site shift | Separates direction, mechanism and scope |

The spike and shift must look identical through the first affected period. For the first three scenarios change amounts by **application period** before aggregation. Recompute each cutoff and total from the same events. Later, for arrival-based interventions, record both intervention time and first affected application period. Store truth separately for scoring only.

**Acceptance test:** equal pre-break histories; identical spike/shift observations through period 73; the spike rejoins the control in 74; cumulative amounts are nondecreasing and never exceed the period total. No detector gets scenario labels, start times or future outcomes.

### A2. Replay the observation clock

- Build `02_ledger.R` around [walk_site()](../R/monthly.R). Use expanding prefixes. Key: run, site, origin, horizon; target = origin + h. Keep h = 1–6 separate. At origin o, use only earlier origins whose targets and verified availability dates are both at or before o. Record missing or revised observations as separate vintages; do not backfill an earlier decision.
- Start with one h=1 stream per site. At each close, process each newly settled error once. Use **actual minus baseline Hybrid** so positive means underprediction. This is the opposite sign of [metrics() bias](../R/governance.R). Scale by prior same-site, same-lead RMSE before adding the current error; require 12 prior settled errors and a positive finite scale, otherwise stay on baseline.
- Optional business signals: confirmed application count, mean amount, high-value share using a training-only threshold, and cumulative progress. Use only events visible by the decision time. Unknown progress is not zero. Test missing confirmations separately: the existing nowcasts() simulation assumes confirmation; use update_now() with explicit flags for stress tests.
- Change future amounts and release dates in tests. Previously issued predictions, alarms and decisions must remain identical. Never use an outcome to revise the forecast that produced its error.

### A3. Compare alarms

In `03_detectors.R` compare two-sided CUSUM, EWMA and Page–Hinkley to a no-alarm control. For directional implementations run both signs. Log raw statistics, first warning, confirmed shift, reset and cooldown. Calibrate thresholds to the same false-alarm budget on development controls. Freeze thresholds, warm-up, persistence, direction and reset rules **before** evaluation.

Report false alarms per 100 eligible control periods, fraction of spikes misclassified as shifts, detection within six periods, missed breaks and delay from first affected period to alarm. Report misses separately so fast detections do not conceal failures. A transient warning is not a confirmed shift.

## 6B. Test the cost and benefit of acting

Proceed only if a detector clears predeclared development limits for false alarms, misses and delay. Otherwise stop at the alarm report. In `04_adaptation.R` compare the unchanged Hybrid with one intervention at a time:

- **Stable:** unchanged forecast. **Warning:** log only. **Shift:** first try a bounded, decaying correction based on prior signed errors. Reset on recovery; keep forecasts nonnegative.
- Later alternatives: recent-error weighting, shorter fitting history, or revised nowcast weights. Compare with an always-on correction to isolate the value of triggering. Keep an unmodified forecast stream for detector inputs.
- Evaluate monthly predictions on identical site/origin/h keys. For days 5, 10, 15, 20 and 25 compare updated vs original **same-day** nowcasts. Separately report the value of later information vs the same target's h=1 forecast. Do not attribute the difference vs h=2 solely to nowcasting. For confirmed amounts respect the cumulative floor; otherwise retain the corresponding baseline.

## 6C. Confirm on unseen simulations

1. Debug on a few seeds. Before running confirmation, record disjoint development and holdout seed lists, randomized break windows and sizes, threshold budgets, recovery criterion and one nominated policy. Start with 100 paired holdout runs per scenario if affordable; time a pilot first. Cache each baseline ledger once per scenario and seed. Never tune on the final runs.
2. Report RMSE, MAE, WAPE, signed bias and recovery time. Show paired changes and uncertainty across seeds, not independent-row intervals for overlapping horizons. Include stable controls, all periods, and a sensitivity excluding the first affected period **from scoring only**. Report site, site-by-cutoff and horizon results as well as totals.
3. Proposed review rule: reject missing, duplicate or nonfinite comparisons. Require at least six complete origins, lower pooled Hybrid RMSE, wins at four or more horizons and all five cutoffs, and no site or site-by-cutoff RMSE deterioration above 5%. Check stable-control harm separately. Predeclare treatment of zero denominators. Use a separate Phase 6 review function: the existing decision() also requires a better tree, which this intervention does not change.
4. If gains disappear outside a single spike or the limits fail, retain the baseline. Even a pass only supports further synthetic research, not deployment. Save a reproducible configuration, alarm timeline, paired scorecard and decision note. Publish only synthetic summaries, never private artifacts or machine-specific logs.

## Restart prompt / 下次接續

> 請先閱讀 docs/phase-6.md、docs/model-card.md 和 docs/validation.md，確認公開合成基準能重現。先只做 6A-A1：在 research/phase6/ 建立配對情境產生器與測試，驗證穩定、單期尖峰及永久位移。回報測試與運算成本後停下；先不調參、不改原模型、不動用任何公司資料。
