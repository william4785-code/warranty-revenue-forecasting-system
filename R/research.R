# Predeclared XGB arms; all feature ranking is redone in each training prefix.
tree_arms <- function(x, H) {
  tr <- training(x, 1)
  cols <- colnames(tr$X)
  run <- function(vars, ...) recursive_path(fit_tree(tr, vars, ...), vars, x, 1, H)
  reduced <- cols
  while (length(reduced) > 5L) {
    fit <- fit_tree(tr, reduced)
    gains <- xgboost::xgb.importance(feature_names = reduced, model = fit)
    score <- setNames(numeric(length(reduced)), reduced)
    if (nrow(gains)) score[gains$Feature] <- gains$Gain
    reduced <- reduced[order(score, decreasing = TRUE)][seq_len(max(5, length(reduced)-3))]
  }
  list(paths = data.frame(no_cycle = run(setdiff(cols, c("sine","cosine"))),
                          no_vol = run(setdiff(cols, "volatility")),
                          rfe = run(reduced), shallow = run(reduced, depth=1, eta=.06, rounds=48),
                          deep = run(reduced, depth=3, eta=.15, rounds=24)),
       kept = paste(reduced, collapse = "|"))
}

# Local level structural model, fitted by the Kalman filter.
state_path <- function(x, H) {
  fit <- stats::StructTS(x, type = "level")
  if (fit$code != 0) stop("Local level did not converge")
  pmax(0, as.numeric(predict(fit, n.ahead = H)$pred))
}

regime <- function(x) {
  m <- mean(tail(x, 6))
  slope <- (mean(tail(x, 3)) - mean(tail(head(x, -3), 3))) / max(m, 1)
  if (sd(tail(x, 6)) > .55*m) "volatile" else if (slope > .18) "growth" else
    if (slope < -.18) "decline" else "stable"
}

# Each key is (site, origin, h); actual joins are never used for fitting these arms.
research_site <- function(x, H = 6L) {
  b <- walk_site(x, H = H)
  if (all(b$route == "short_history")) return(b)
  do.call(rbind, lapply(unique(b$origin), function(o) {
    hist <- x[seq_len(o)]
    arms <- tree_arms(hist, H)
    data.frame(b[b$origin == o, ], arms$paths, kept = arms$kept,
               state = state_path(hist, H), regime = regime(hist))
  }))
}

# Cache inner predictions, not a full-sample feature ranking. One tuning
# decision across sites and horizons. An inner forecast must have matured.
tuning_grid <- c("XGB","rfe","shallow","deep")
choose_policy <- function(ledger, o) {
  d <- subset(ledger, origin < o & target <= o)
  if (!nrow(d) || length(unique(d$target)) < 6L) return("XGB")
  stopifnot(all(is.finite(d$actual)))
  scores <- vapply(d[tuning_grid], function(p) rmse(p - d$actual), numeric(1))
  stopifnot(all(is.finite(scores)))
  names(which.min(scores))
}

apply_policies <- function(ledger, freeze_origin) {
  stopifnot(!anyDuplicated(ledger[c("site", "origin", "h")]))
  arms <- vapply(ledger$origin, function(o) choose_policy(ledger, min(o,freeze_origin)), "")
  ledger$arm <- arms
  ledger$tuned <- as.matrix(ledger[tuning_grid])[cbind(seq_len(nrow(ledger)),match(arms,tuning_grid))]
  do.call(rbind, lapply(split(ledger, ledger$site), function(d) {
    do.call(rbind, lapply(unique(d$origin), function(o) {
      block <- d[d$origin == o, ]
      prior <- d[d$target <= o & d$origin < o, ]
      similar <- prior[prior$regime == block$regime[1], ]
      block$dynamic <- if (length(unique(similar$origin)) < 4) block$Hybrid else
        combine_paths(block, similar, o)
      block$augmented <- combine_paths(block, prior, o, c(models, "state"))
      block$challenger <- combine_paths(block, prior, o, c("ARIMA", "ETS", "tuned"))
      block
    }))
  }))
}
