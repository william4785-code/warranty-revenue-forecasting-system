# All indices are monthly ticks. x contains completed outcomes only.
check_months <- function(dates) {
  stopifnot(length(dates) > 0, !anyNA(dates), all(format(dates, "%d") == "01"),
            all(dates == seq(dates[1], by = "month", length.out = length(dates))))
}

features <- function(x, month) {
  stopifnot(length(x) >= 13, all(is.finite(x)))
  z <- rev(tail(x, 13))
  c(lag1 = z[1], lag2 = z[2], lag3 = z[3], lag12 = z[12],
    avg3 = mean(z[1:3]), avg6 = mean(z[1:6]), trend = z[1] - z[6],
    volatility = sd(z[1:6]), prior_yoy = z[1] / max(1, z[13]) - 1,
    sine = sin(2*pi*month/12), cosine = cos(2*pi*month/12))
}

training <- function(x, first_month) {
  stopifnot(length(x) >= 14)
  i <- 14:length(x)
  X <- do.call(rbind, lapply(i, function(t) features(x[1:(t-1)], first_month+t-1)))
  list(X = X, y = x[i])
}

fit_tree <- function(train, cols, depth = 2, eta = .1, rounds = 32) {
  mat <- xgboost::xgb.DMatrix(train$X[, cols, drop = FALSE], label = train$y, nthread = 1)
  xgboost::xgb.train(
    params = list(objective = "reg:squarederror", max_depth = depth,
                  eta = eta, nthread = 1, seed = 31, min_child_weight = 2),
    data = mat, nrounds = rounds, verbose = 0)
}

recursive_path <- function(fit, cols, x, first_month, H) {
  out <- numeric(H)
  for (h in seq_len(H)) {
    inputs <- features(x, first_month + length(x))[cols]
    out[h] <- max(0, predict(fit, xgboost::xgb.DMatrix(rbind(inputs), nthread = 1))[1])
    x <- c(x, out[h])  # Never append a held-out outcome.
  }
  out
}

base_paths <- function(x, first_month, H = 6) {
  stopifnot(length(x) >= 25, all(is.finite(x)), all(x >= 0))
  y <- ts(x, frequency = 12, start = c(1, first_month))
  train <- training(x, first_month)
  cols <- colnames(train$X)
  point <- function(fit) pmax(0, as.numeric(forecast::forecast(fit, h = H)$mean))
  data.frame(ARIMA = point(forecast::auto.arima(y, approximation = FALSE)),
             ETS = point(forecast::ets(y)),
             XGB = recursive_path(fit_tree(train, cols), cols, x, first_month, H))
}

models <- c("ARIMA", "ETS", "XGB")
rmse <- function(e) sqrt(mean(e^2))
weights_at <- function(past, origin, lead, cols = models) {
  stopifnot(!anyDuplicated(cols))
  eligible <- function(h) {
    if (!NROW(past)) return(NULL)
    k <- past$origin < origin & past$target <= origin & past$h == h
    past[k, , drop = FALSE]
  }
  d <- eligible(lead)
  if (NROW(d) < 3) d <- eligible(1)
  if (NROW(d) < 3) return(setNames(rep(1/length(cols), length(cols)), cols))
  stopifnot(!anyDuplicated(d$target), all(is.finite(d$actual)))
  err <- vapply(d[cols], function(p) rmse(p - d$actual), numeric(1))
  stopifnot(all(is.finite(err)))
  inv <- 1 / pmax(1e-8, err)
  inv / sum(inv)
}

combine_paths <- function(paths, past, origin, cols = models) {
  stopifnot(all(is.finite(as.matrix(paths[cols]))))
  vapply(seq_len(nrow(paths)), function(h) {
    w <- weights_at(past, origin, h, cols)
    sum(unlist(paths[h, cols], use.names = FALSE) * w)
  }, numeric(1))
}

# Monthly forecast ledger: retain pending forecasts, but attach outcomes only at maturity.
walk_site <- function(x, first_month = 1, H = 6, start = 25) {
  stopifnot(length(x) > 0, all(is.finite(x)), all(x >= 0), start >= 25, H >= 1)
  n <- length(x)
  if (n < start) {
    return(data.frame(origin = n, target = n + seq_len(H), h = seq_len(H),
      ARIMA = NA_real_, ETS = NA_real_, XGB = NA_real_, Hybrid = mean(tail(x, 3)),
      route = "short_history", actual = NA_real_, lower95 = NA_real_, upper95 = NA_real_))
  }
  history <- NULL
  for (o in start:n) {
    if (NROW(history)) history$actual[history$target == o] <- x[o]
    paths <- base_paths(x[seq_len(o)], first_month, H)
    pred <- combine_paths(paths, history, o)
    # Descriptive intervals from realized Hybrid errors; no independence assumption.
    scale <- vapply(seq_len(H), function(h) {
      ok <- history$h == h & history$target <= o
      if (sum(ok) < 12) return(NA_real_)
      rmse(history$Hybrid[ok] - history$actual[ok])
    }, numeric(1))
    history <- rbind(history, data.frame(origin = o, target = o + seq_len(H),
      h = seq_len(H), paths, Hybrid = pred, route = "ensemble", actual = NA_real_,
      lower95 = pmax(0, pred - 1.96*scale), upper95 = pred + 1.96*scale))
  }
  history
}
