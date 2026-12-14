
#Warranty Revenue forecast system V2

library(readxl)
library(dplyr)
library(stringr)
library(purrr)
library(lubridate)
library(hms)
library(zoo)
library(xgboost)
library(Metrics)
library(ggplot2)
library(tidyr)
library(plotly)
library(forecast)
library(tibble)
library(DBI)
library(RMariaDB)
library(writexl)

get_required_env <- function(name) {
  value <- Sys.getenv(name, unset = NA_character_)
  if (is.na(value) || !nzchar(value)) {
    stop(sprintf("Missing required environment variable: %s", name), call. = FALSE)
  }
  value
}

connect_mariadb <- function(dbname) {
  mariadb_port <- as.integer(Sys.getenv("MARIADB_PORT", "3306"))
  if (is.na(mariadb_port)) {
    stop("MARIADB_PORT must be a valid integer", call. = FALSE)
  }

  DBI::dbConnect(
    RMariaDB::MariaDB(),
    host = Sys.getenv("MARIADB_HOST", "127.0.0.1"),
    port = mariadb_port,
    user = get_required_env("MARIADB_USER"),
    password = get_required_env("MARIADB_PASSWORD"),
    dbname = dbname
  )
}

close_mariadb <- function(con) {
  tryCatch(
    {
      if (DBI::dbIsValid(con)) {
        DBI::dbDisconnect(con)
      }
    },
    error = function(e) invisible(FALSE)
  )
}

load_warranty_data <- function() {
  monthly_table <- Sys.getenv("MARIADB_MONTHLY_TABLE", "warranty_claim_monthly")
  table_names <- monthly_table
  if (any(!str_detect(table_names, "^[A-Za-z0-9_]+$"))) {
    stop("MariaDB table names may contain only letters, numbers, and underscores", call. = FALSE)
  }

  con <- connect_mariadb(Sys.getenv("MARIADB_DATABASE", "warranty_analytics"))
  on.exit(close_mariadb(con), add = TRUE)

  monthly_df <- DBI::dbGetQuery(con, sprintf("SELECT * FROM `%s`", monthly_table))

  list(monthly_df = monthly_df)
}

source("R/monthly.R", local = TRUE)
# A completed month must also be certified as available by the caller.
closed_through <- as.Date(get_required_env("CLOSED_THROUGH"))
stopifnot(!is.na(closed_through), closed_through < Sys.Date(),
          day(closed_through + 1) == 1)
monthly_df <- (if (identical(Sys.getenv("FORECAST_ADAPTER_TEST"), "synthetic-only")) {
  synthetic_monthly_input
} else load_warranty_data()$monthly_df) %>%
  mutate(年月 = as.Date(年月)) %>%
  filter(年月 <= closed_through) %>%
  arrange(據點代號, 年月)
stopifnot(nrow(monthly_df) > 0, !anyNA(monthly_df$據點代號))
for (dates in split(monthly_df$年月, monthly_df$據點代號)) {
  check_months(dates)
  stopifnot(max(dates) == floor_date(closed_through, "month"))
}
model_base <- monthly_df %>%
  mutate(
    總案件數 = 對策案件數 + 保證內案件數,

    `310占比` = if_else(保證內案件數 > 0, `310件數` / 保證內案件數, NA_real_),
    `412占比` = if_else(保證內案件數 > 0, `412件數` / 保證內案件數, NA_real_),
    超保占比 = if_else(保證內案件數 > 0, 超保件數 / 保證內案件數, NA_real_),
    對策占比 = if_else(總案件數 > 0, 對策案件數 / 總案件數, NA_real_),

    零件占比 = if_else(申請總金額 > 0, 更換零件金額 / 申請總金額, NA_real_),
    工資占比 = if_else(申請總金額 > 0, 工資 / 申請總金額, NA_real_),
    外包占比 = if_else(申請總金額 > 0, 外包金額 / 申請總金額, NA_real_),

    month = month(年月),
    quarter = quarter(年月),
    year = year(年月)
  )

model_df_final <- model_base %>%
  arrange(據點代號, 年月) %>%
  group_by(據點代號) %>%
  mutate(
    # -------------------------
    # lag features
    # -------------------------
    `lag1_申請總金額`   = lag(申請總金額, 1),
    `lag2_申請總金額`   = lag(申請總金額, 2),
    `lag3_申請總金額`   = lag(申請總金額, 3),
    `lag6_申請總金額` = lag(申請總金額, 6),

    `lag1_310件數`     = lag(`310件數`, 1),
    `lag2_310件數`     = lag(`310件數`, 2),
    `lag3_310件數`     = lag(`310件數`, 3),

    `lag1_412件數`     = lag(`412件數`, 1),
    `lag2_412件數`     = lag(`412件數`, 2),
    `lag3_412件數`     = lag(`412件數`, 3),

    `lag1_對策案件數`   = lag(對策案件數, 1),
    `lag2_對策案件數`   = lag(對策案件數, 2),
    `lag3_對策案件數`   = lag(對策案件數, 3),

    `lag1_保證內案件數` = lag(保證內案件數, 1),
    `lag2_保證內案件數` = lag(保證內案件數, 2),
    `lag3_保證內案件數` = lag(保證內案件數, 3),

    # -------------------------
    # rolling mean
    # 用「過去資料」做平均，不含本月
    # -------------------------
    rolling3_申請總金額 = zoo::rollapply(
      lag(申請總金額, 1),
      width = 3,
      FUN = mean,
      align = "right",
      fill = NA,
      na.rm = TRUE
    ),

    rolling6_申請總金額 = zoo::rollapply(
      lag(申請總金額, 1),
      width = 6,
      FUN = mean,
      align = "right",
      fill = NA,
      na.rm = TRUE
    ),

    rolling3_310件數 = zoo::rollapply(
      lag(`310件數`, 1),
      width = 3,
      FUN = mean,
      align = "right",
      fill = NA,
      na.rm = TRUE
    ),

    rolling6_310件數 = zoo::rollapply(
      lag(`310件數`, 1),
      width = 6,
      FUN = mean,
      align = "right",
      fill = NA,
      na.rm = TRUE
    ),

    rolling3_412件數 = zoo::rollapply(
      lag(`412件數`, 1),
      width = 3,
      FUN = mean,
      align = "right",
      fill = NA,
      na.rm = TRUE
    ),

    rolling6_412件數 = zoo::rollapply(
      lag(`412件數`, 1),
      width = 6,
      FUN = mean,
      align = "right",
      fill = NA,
      na.rm = TRUE
    ),

    # -------------------------
    # YoY / 去年同月
    # -------------------------
    yoy_申請總金額 = lag(申請總金額, 12),
    yoy_310件數   = lag(`310件數`, 12),
    yoy_412件數   = lag(`412件數`, 12),
    yoy_對策案件數 = lag(對策案件數, 12),
    yoy_保證內案件數 = lag(保證內案件數, 12),
    #Trend
    trend_3m = lag1_申請總金額 - lag3_申請總金額,
    trend_6m = lag1_申請總金額 - lag6_申請總金額,
    #Growth
    growth_1m = if_else(
      !is.na(lag2_申請總金額) & lag2_申請總金額 != 0,
      (lag1_申請總金額 - lag2_申請總金額) / lag2_申請總金額,
      NA_real_
    ),

    growth_3m = if_else(
      !is.na(lag3_申請總金額) & lag3_申請總金額 != 0,
      (lag1_申請總金額 - lag3_申請總金額) / lag3_申請總金額,
      NA_real_
    ),
    #Volatility
    volatility_3m = zoo::rollapply(
      lag(申請總金額, 1),
      width = 3,
      FUN = sd,
      align = "right",
      fill = NA,
      na.rm = TRUE
    ),

    volatility_6m = zoo::rollapply(
      lag(申請總金額, 1),
      width = 6,
      FUN = sd,
      align = "right",
      fill = NA,
      na.rm = TRUE
    ),
    #Seasonality
    sin_month = sin(2 * pi * month / 12),
    cos_month = cos(2 * pi * month / 12)
  ) %>%
  ungroup()

# t-1 versus t-13; never use the outcome or counts from t.
model_df_final <- model_df_final %>%
  group_by(據點代號) %>%
  mutate(prior_yoy = lag1_申請總金額 / pmax(1, lag(申請總金額, 13)) - 1) %>%
  ungroup()
model_data <- model_df_final %>%
  filter(據點代號 %in% c("B01", "B02", "B03", "B04", "B05")) %>%
  arrange(據點代號, 年月)

feature_cols_v1 <- c(
  "month", "quarter", "year",
  "lag1_申請總金額", "lag2_申請總金額", "lag3_申請總金額",
  "lag1_310件數", "lag2_310件數", "lag3_310件數",
  "lag1_412件數", "lag2_412件數", "lag3_412件數",
  "lag1_對策案件數", "lag2_對策案件數", "lag3_對策案件數",
  "lag1_保證內案件數", "lag2_保證內案件數", "lag3_保證內案件數",
  "rolling3_申請總金額", "rolling6_申請總金額",
  "rolling3_310件數", "rolling6_310件數",
  "rolling3_412件數", "rolling6_412件數",
  "trend_3m", "trend_6m",
  "growth_1m", "growth_3m",
  "volatility_3m", "volatility_6m",
  "sin_month", "cos_month"
)

feature_cols_v2 <- c(
  feature_cols_v1,
  "yoy_申請總金額", "yoy_310件數", "yoy_412件數",
  "yoy_對策案件數", "yoy_保證內案件數",
  "prior_yoy"
)

# One calendar boundary across all sites, same train/test keys for both sets.
# Later test rows represent rolling ONE-step forecasts with earlier months closed.
common <- model_data %>%
  filter(if_all(all_of(feature_cols_v2), is.finite)) %>%
  mutate(branch_id = match(據點代號, sprintf("B%02d", 1:5)))
dates <- sort(unique(common$年月))
if (length(dates) < 5) stop("Insufficient common history for feature comparison")
cut <- dates[floor(length(dates) * .8)]
train_v1 <- train_v2 <- filter(common, 年月 <= cut)
test_v1 <- test_v2 <- filter(common, 年月 > cut)
stopifnot(max(train_v1$年月) < min(test_v1$年月))
feature_cols_v1_xgb <- c(feature_cols_v1, "branch_id")
feature_cols_v2_xgb <- c(feature_cols_v2, "branch_id")
train_matrix_v1 <- xgb.DMatrix(
  nthread = 1,
  data = as.matrix(train_v1[, feature_cols_v1_xgb]),
  label = train_v1$申請總金額
)

test_matrix_v1 <- xgb.DMatrix(
  nthread = 1,
  data = as.matrix(test_v1[, feature_cols_v1_xgb]),
  label = test_v1$申請總金額
)

train_matrix_v2 <- xgb.DMatrix(
  nthread = 1,
  data = as.matrix(train_v2[, feature_cols_v2_xgb]),
  label = train_v2$申請總金額
)

test_matrix_v2 <- xgb.DMatrix(
  nthread = 1,
  data = as.matrix(test_v2[, feature_cols_v2_xgb]),
  label = test_v2$申請總金額
)

params <- list(
  objective = "reg:squarederror",
  eval_metric = "rmse",
  eta = 0.05,
  max_depth = 4,
  min_child_weight = 3,
  subsample = 0.8,
  colsample_bytree = 0.8
)

# Fixed budget: the test labels never control early stopping.
params$nthread <- 1
set.seed(17)
xgb_fit_v1 <- xgb.train(params = params, data = train_matrix_v1, nrounds = 200, verbose = 0)
set.seed(17)
xgb_fit_v2 <- xgb.train(params = params, data = train_matrix_v2, nrounds = 200, verbose = 0)
pred_v1 <- predict(xgb_fit_v1, test_matrix_v1)
rmse_v1 <- Metrics::rmse(test_v1$申請總金額, pred_v1)
mae_v1  <- Metrics::mae(test_v1$申請總金額, pred_v1)
positive_mape <- function(y, p) {
  keep <- y > 0
  if (!any(keep)) return(NA_real_)
  mean(abs((y[keep]-p[keep]) / y[keep])) * 100
}
mape_v1 <- positive_mape(test_v1$申請總金額, pred_v1)

pred_v2 <- predict(xgb_fit_v2, test_matrix_v2)
rmse_v2 <- Metrics::rmse(test_v2$申請總金額, pred_v2)
mae_v2  <- Metrics::mae(test_v2$申請總金額, pred_v2)
mape_v2 <- positive_mape(test_v2$申請總金額, pred_v2)

result_compare <- tibble::tibble(
  模型版本 = c("v1_穩定版", "v2_YoY完整版"),
  RMSE = c(rmse_v1, rmse_v2),
  MAE  = c(mae_v1, mae_v2),
  MAPE = c(mape_v1, mape_v2)
)

print(result_compare)

imp_v1 <- xgb.importance(
  feature_names = feature_cols_v1_xgb,
  model = xgb_fit_v1
)
print(imp_v1)
imp_v2 <- xgb.importance(
  feature_names = feature_cols_v2_xgb,
  model = xgb_fit_v2
)
print(imp_v2)
imp_v1_df <- imp_v1 %>%
  select(Feature, Gain) %>%
  mutate(model = "V1")

imp_v2_df <- imp_v2 %>%
  select(Feature, Gain) %>%
  mutate(model = "V2")

imp_all <- bind_rows(imp_v1_df, imp_v2_df)

top_features <- imp_all %>%
  group_by(Feature) %>%
  summarise(Gain = max(Gain, na.rm = TRUE)) %>%
  slice_max(order_by = Gain, n = 20) %>%
  pull(Feature)

imp_plot <- imp_all %>%
  filter(Feature %in% top_features)

ggplot(imp_plot, aes(x = reorder(Feature, Gain), y = Gain, fill = model)) +
  geom_col(position = "dodge") +
  coord_flip() +
  labs(
    title = "Feature Importance Comparison (V1 vs V2)",
    x = "Feature",
    y = "Gain",
    fill = "Model"
  ) +
  theme_minimal(base_size = 14)

imp_wide <- imp_all %>%
  pivot_wider(names_from = model, values_from = Gain, values_fill = 0) %>%
  mutate(diff = V2 - V1)

ggplot(imp_wide %>% slice_max(abs(diff), n = 20),
       aes(x = reorder(Feature, diff), y = diff)) +
  geom_col() +
  coord_flip() +
  labs(
    title = "Feature Importance Shift (V2 - V1)",
    x = "Feature",
    y = "Gain Difference"
  ) +
  theme_minimal(base_size = 14)


# Identical rolling-origin and final forecast code; never join on aliases.
branch_list <- sort(unique(model_data$據點代號))
ledger <- map_dfr(split(model_data, model_data$據點代號), function(d) {
  b <- walk_site(d$申請總金額, month(d$年月[1]))
  dates <- seq(d$年月[1], by = "month", length.out = nrow(d) + 6L)
  mutate(b, 據點代號 = d$據點代號[1], 年月 = .env$dates[target],
         origin_date = .env$dates[origin], latest = origin == nrow(.env$d))
})
backtest_all_h <- ledger %>% filter(!is.na(actual)) %>%
  pivot_longer(all_of(c(models, "Hybrid")), names_to = "model", values_to = "pred")
backtest_all <- filter(backtest_all_h, h == 1)
forecast_all <- ledger %>% filter(latest) %>%
  select(據點代號, 年月, h, all_of(models)) %>%
  pivot_longer(all_of(models), names_to = "model", values_to = "pred")
hybrid_auto <- ledger %>% filter(latest) %>%
  transmute(據點代號, 年月, h, pred = Hybrid, lower95, upper95, route, model = "Hybrid_auto")
history_plot_df <- model_df_final %>%
  filter(據點代號 %in% branch_list) %>%
  select(年月, 據點代號, 申請總金額) %>%
  mutate(
    type = "歷史",
    value = 申請總金額,
    lower95 = NA_real_,
    upper95 = NA_real_
  ) %>%
  select(年月, 據點代號, type, value, lower95, upper95)

forecast_plot_df <- bind_rows(
  forecast_all %>%
    mutate(
      type = model,
      value = pred,
      lower95 = NA_real_,
      upper95 = NA_real_
    ) %>%
    select(年月, 據點代號, type, value, lower95, upper95),

  hybrid_auto %>%
    mutate(
      type = model,
      value = pred
    ) %>%
    select(年月, 據點代號, type, value, lower95, upper95)
)

plot_df <- bind_rows(history_plot_df, forecast_plot_df)

ggplot(plot_df, aes(x = 年月, y = value, color = type)) +
  geom_line(linewidth = 0.9) +
  facet_wrap(~ 據點代號, scales = "free_y") +
  theme_minimal(base_size = 14) +
  labs(
    title = "Auto-horizon Hybrid Forecast",
    x = "年月",
    y = "申請總金額",
    color = "模型"
  )

make_branch_plotly <- function(df_branch) {

  branch <- unique(df_branch$據點代號)
  model_levels <- c("歷史", "ARIMA", "ETS", "XGB", "Hybrid_auto")

  df_branch <- df_branch %>%
    mutate(
      type = factor(type, levels = model_levels)
    ) %>%
    arrange(type, 年月)

  p <- plot_ly()

  # 先全部加進去
  for (i in seq_along(model_levels)) {
    m <- model_levels[i]
    df_m <- df_branch %>% filter(type == m)

    p <- p %>%
      add_lines(
        data = df_m,
        x = ~年月,
        y = ~value,
        name = m,
        visible = if (m == "Hybrid_auto") TRUE else if (m == "歷史") TRUE else FALSE,
        hovertemplate = paste0(
          "據點: ", branch,
          "<br>模型: ", m,
          "<br>年月: %{x}",
          "<br>金額: %{y:,.0f}<extra></extra>"
        )
      )

    if (m == "Hybrid_auto") {
      p <- p %>%
        add_ribbons(
          data = df_m,
          x = ~年月,
          ymin = ~lower95,
          ymax = ~upper95,
          name = "Hybrid nominal 95% PI",
          line = list(color = "transparent"),
          fillcolor = "rgba(0, 100, 255, 0.15)",
          showlegend = TRUE,
          visible = TRUE
        )
    }
  }

  # 下拉選單
  buttons <- list(
    list(
      method = "update",
      args = list(
        list(visible = c(TRUE, FALSE, FALSE, FALSE, FALSE, FALSE)),
        list(title = paste0(branch, " 預測圖：歷史"))
      ),
      label = "歷史"
    ),
    list(
      method = "update",
      args = list(
        list(visible = c(TRUE, TRUE, FALSE, FALSE, FALSE, FALSE)),
        list(title = paste0(branch, " 預測圖：歷史 + ARIMA"))
      ),
      label = "ARIMA"
    ),
    list(
      method = "update",
      args = list(
        list(visible = c(TRUE, FALSE, TRUE, FALSE, FALSE, FALSE)),
        list(title = paste0(branch, " 預測圖：歷史 + ETS"))
      ),
      label = "ETS"
    ),
    list(
      method = "update",
      args = list(
        list(visible = c(TRUE, FALSE, FALSE, TRUE, FALSE, FALSE)),
        list(title = paste0(branch, " 預測圖：歷史 + XGB"))
      ),
      label = "XGB"
    ),
    list(
      method = "update",
      args = list(
        list(visible = c(TRUE, FALSE, FALSE, FALSE, TRUE, TRUE)),
        list(title = paste0(branch, " 預測圖：歷史 + Hybrid"))
      ),
      label = "Hybrid"
    ),
    list(
      method = "update",
      args = list(
        list(visible = c(TRUE, TRUE, TRUE, TRUE, TRUE, TRUE)),
        list(title = paste0(branch, " 預測圖：全部模型"))
      ),
      label = "全部"
    )
  )

  p <- p %>%
    layout(
      title = paste0(branch, " 預測圖：歷史 + Hybrid"),
      xaxis = list(title = "年月"),
      yaxis = list(title = "申請總金額"),
      updatemenus = list(
        list(
          type = "dropdown",
          active = 4,
          buttons = buttons,
          x = 1.05,
          y = 1
        )
      ),
      legend = list(orientation = "h", x = 0, y = -0.2)
    )

  return(p)
}
plotly_list <- plot_df %>%
  filter(據點代號 %in% branch_list) %>%
  group_split(據點代號) %>%
  setNames(branch_list) %>%
  map(make_branch_plotly)
plotly_list[["B01"]]
plotly_list[["B02"]]
plotly_list[["B03"]]
plotly_list[["B04"]]
plotly_list[["B05"]]

output_dir <- Sys.getenv("REPORT_OUTPUT_DIR", "outputs")
dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)

writexl::write_xlsx(
  hybrid_auto,
  path = file.path(output_dir, "hybrid_forecast.xlsx")
)
