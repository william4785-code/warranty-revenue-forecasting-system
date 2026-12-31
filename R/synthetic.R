# Every period has 28 days. No input files, stored estimates or actual site IDs.
simulate_visits <- function(seed = 728L, n = 60L) {
  set.seed(seed)
  visits <- expand.grid(month = seq_len(n), site = c("Cedar", "Linen", "Reed", "Sprout"),
                        stringsAsFactors = FALSE)
  visits <- subset(visits, site != "Sprout" | month > n-9)
  volume <- with(visits, 62 + 10*sin(month*pi/6) + .3*month + 9*(site == "Cedar"))
  v <- visits[rep(seq_len(nrow(visits)), rpois(nrow(visits), volume)), ]
  N <- nrow(v)
  v$arrival <- (v$month-1)*28 + sample.int(28, N, TRUE)
  v$age <- runif(N, 0, 8)
  v$repeat_visit <- rbinom(N, 1, .4)
  shocks <- rnorm(n, 0, .18)
  probability <- with(v, plogis(-.6 - .25*age + .45*repeat_visit + shocks[month]))
  claim <- runif(N) < probability
  v$applied <- ifelse(claim, v$arrival + sample(0:38, N, TRUE), NA_integer_)
  v$amount <- ifelse(claim, rlnorm(N, 2 + .09*v$age, .7), 0)
  # Censor the simulation at the study end.
  pending <- !is.na(v$applied) & v$applied > n*28
  v$applied[pending] <- NA_integer_
  v$amount[pending] <- 0
  rownames(v) <- NULL
  v
}

cutoffs <- seq(5, 25, 5)
monthly_panel <- function(v, n = 60L) {
  lapply(split(v, v$site), function(d) {
    m <- min(d$month):n
    cumulative <- function(day) vapply(m, function(t) {
      eligible <- !is.na(d$applied) & d$applied > (t-1)*28 & d$applied <= (t-1)*28+day
      sum(d$amount[eligible])
    }, numeric(1))
    data.frame(month = m, total = cumulative(28),
               setNames(lapply(cutoffs, cumulative), paste0("day", cutoffs)))
  })
}

# Conditional on observed arrivals, not an unconditional monthly forecast.
# Score non-overlapping cohorts with a 60-day follow-up window.
cohort_test <- function(v, n = 60L) {
  blocks <- lapply(seq(31, n-5, 3), function(start) {
    train <- subset(v, arrival + 60 <= (start-1)*28)
    test <- subset(v, month >= start & month < start+3 & arrival + 60 <= n*28)
    stopifnot(max(train$arrival + 60) < min(test$arrival))
    train$claim <- with(train, !is.na(applied) & applied <= arrival+60)
    pos <- subset(train, claim)
    propensity <- glm(claim ~ age + repeat_visit, train, family = binomial())
    severity <- lm(log(amount) ~ age + repeat_visit, pos)
    p <- predict(propensity, test, type = "response")
    conditional <- exp(predict(severity, test)) * mean(exp(resid(severity)))
    lag <- pos$applied - pos$arrival
    remaining <- 28 - (test$arrival-1) %% 28 - 1
    fraction <- ecdf(lag)(remaining)
    y <- with(test, !is.na(applied) & applied <= arrival+60)
    same <- y & test$applied <= test$month*28
    data.frame(site = test$site, month = test$month, p, y, conditional,
               severity_null = mean(pos$amount), p_null = mean(train$claim),
               observed = ifelse(y, test$amount, 0),
               expected = p * conditional, same_month = p * conditional * fraction,
               actual_same = ifelse(same, test$amount, 0))
  })
  d <- do.call(rbind, blocks)
  totals <- aggregate(cbind(p, y, expected, observed, same_month, actual_same) ~ site + month, d, sum)
  with(d, c(brier = mean((p-y)^2), brier_null = mean((p_null-y)^2),
            severity_rmse = rmse(conditional[y]-observed[y]),
            severity_null = rmse(severity_null[y]-observed[y]),
            count_rmse = rmse(totals$p-totals$y),
            amount_rmse = rmse(totals$expected-totals$observed),
            timing_rmse = rmse(totals$same_month-totals$actual_same)))
}
