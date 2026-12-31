# Exercise the optional reporting adapter exclusively with fictional data.
local({
previous <- Sys.getenv(c("FORECAST_ADAPTER_TEST","CLOSED_THROUGH","REPORT_OUTPUT_DIR"), unset=NA)
on.exit({
  Sys.unsetenv(names(previous))
  for (nm in names(previous)[!is.na(previous)]) {
    do.call(Sys.setenv, setNames(list(previous[[nm]]), nm))
  }
})
set.seed(101)
Sys.setenv(FORECAST_ADAPTER_TEST = "synthetic-only", CLOSED_THROUGH = "2020-06-30", REPORT_OUTPUT_DIR = tempfile("synthetic-"))
synthetic_monthly_input <- do.call(rbind, lapply(1:5, function(i) {
  m <- seq(as.Date("2018-01-01"), by = "month", length.out = 31)
  if (i == 5) m <- tail(m, 10)
  n <- length(m)
  data.frame(年月 = m, 據點代號 = sprintf("B%02d", i),
             申請總金額 = rpois(n, 180), 對策案件數 = rpois(n, 3),
             保證內案件數 = rpois(n, 40), 超保件數 = rpois(n, 5),
             `310件數` = rpois(n, 14), `412件數` = rpois(n, 6),
             更換零件金額 = rpois(n, 50), 工資 = rpois(n, 60),
             外包金額 = rpois(n, 10), check.names = FALSE)
}))
source("scripts/warranty_revenue_forecasting.R", encoding = "UTF-8", local = TRUE)
stopifnot(max(model_data$年月) == as.Date("2020-06-01"),
          nrow(hybrid_auto) == 30L, all(is.finite(hybrid_auto$pred)),
          sum(hybrid_auto$route == "short_history") == 6L,
          file.exists(file.path(Sys.getenv("REPORT_OUTPUT_DIR"), "hybrid_forecast.xlsx")))
stopifnot(!any(grepl("^yoy_growth", feature_cols_v2_xgb)),
          max(train_v2$年月) < min(test_v2$年月))
g <- subset(model_data, 據點代號 == "B01")
stopifnot(isTRUE(all.equal(g$prior_yoy[14], g$申請總金額[13]/g$申請總金額[1]-1)))
cat("Synthetic adapter OK\n")
})
