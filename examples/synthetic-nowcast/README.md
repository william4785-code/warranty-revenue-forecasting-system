# Synthetic service-revenue forecasting demo

This standalone example generates 48 months of synthetic revenue for a fictional site in arbitrary units. It runs with a standard R installation and needs no external data, credentials, network access or extra packages.

Run `Rscript --vanilla demo.R` from this directory. It generates monthly first-half and second-half amounts, forecasts the next month one origin at a time, prints **synthetic** benchmark scores and stops on failed checks. It writes no result files.

## Model card

| Estimate | Information available at prediction time |
| --- | --- |
| Seasonal naive | Revenue from the same month one year earlier. |
| Hybrid | Last month's revenue and the seasonal forecast. Before a year of history, use last month alone. Start with equal weights, then use inverse RMSE after three completed comparisons. |
| Midmonth nowcast | Blend the Hybrid forecast equally with first-half revenue divided by the historical first-half share. Keep the Hybrid forecast until six months of history are available or if the historical share is zero. |

All three synthetic RMSE scores use months 13–48. Only the nowcast sees the current month's first-half revenue, so its score measures the value of a later update, not a head-to-head comparison at the same forecast origin.

**Checks and limitations.** The script changes second-half outcomes from month 24 onward and checks that forecasts through month 24 stay unchanged. A separate eight-month simulation tests the short-history fallback. The example assumes complete, on-time observations and nonnegative amounts. It provides no calibrated intervals, target probabilities or real-world performance estimates.
