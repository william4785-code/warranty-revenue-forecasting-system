# Only a confirmed, complete progress snapshot is usable. Unknown != zero.
update_now <- function(base, amount, prior, confirmed) {
  if (!isTRUE(confirmed) || !is.finite(amount)) return(base)
  stopifnot(amount >= 0)
  if (nrow(prior) < 6 || sum(prior$part) <= 0) return(max(base, amount))
  curve <- amount * sum(prior$total) / sum(prior$part)
  max(amount, .5*base + .5*curve)
}

nowcasts <- function(d, panel) {
  b <- subset(d, h == 1 & !is.na(actual))
  do.call(rbind, lapply(cutoffs, function(day) {
    out <- b[c("site","origin","target","actual")]
    out$day <- day
    for (key in c("Hybrid","challenger")) {
      out[[key]] <- vapply(seq_len(nrow(b)), function(i) {
        s <- panel[[b$site[i]]]
        s$part <- s[[paste0("day", day)]]
        update_now(b[[key]][i], s$part[s$month == b$target[i]],
                   s[s$month <= b$origin[i], ], TRUE)
      }, numeric(1))
    }
    out
  }))
}

metrics <- function(y, p) {
  stopifnot(length(y)>0, length(y)==length(p), all(is.finite(c(y,p))))
  e <- p-y
  c(n=length(y), RMSE=rmse(e), MAE=mean(abs(e)), bias=mean(e),
    WAPE=if (sum(abs(y)) > 0) sum(abs(e))/sum(abs(y)) else NA_real_)
}

compare <- function(d, columns) {
  t(vapply(d[columns], function(p) metrics(d$actual,p), numeric(5)))
}

# Comparison by construction: both predictions and the label share one row.
relative <- function(d, base = "Hybrid", alt = "challenger") {
  m <- compare(d, c(base,alt))
  if (m[1,"RMSE"] == 0) return(Inf)
  m[2,"RMSE"] / m[1,"RMSE"] - 1
}

decision <- function(d, nc, sites, origins, H = 6L) {
  # Require the entire rectangle, including the last month at the longest lead.
  check_keys <- function(a, units, key) {
    stopifnot(!anyDuplicated(a[c("site","origin",key)]),
              all(a$site %in% sites), all(a$origin %in% origins),
              all(a[[key]] %in% units),
              nrow(a) == length(sites)*length(origins)*length(units))
  }
  check_keys(d, seq_len(H), "h")
  check_keys(nc, cutoffs, "day")
  stopifnot(all(d$target == d$origin+d$h), all(nc$target == nc$origin+1))
  horizon <- vapply(split(d,d$h), relative, numeric(1))
  site <- vapply(split(d,d$site), relative, numeric(1))
  day <- vapply(split(nc,nc$day), relative, numeric(1))
  site_day <- vapply(split(nc,list(nc$site,nc$day)), relative, numeric(1))
  gates <- c(enough_origins = length(unique(origins)) >= 6,
             tree_improves = relative(d,"XGB","tuned") < 0,
             hybrid_improves = relative(d) < 0,
             horizon_wins = sum(horizon < 0) >= 4,
             site_limit = all(site <= .05 + 1e-10),
             nowcast_wins = all(day < 0),
             site_day_limit = all(site_day <= .05 + 1e-10))
  list(status = if (all(gates)) "ELIGIBLE_FOR_REVIEW" else "RETAIN_BASELINE",
       gates = gates, horizon = horizon, site = site, cutoff = day, site_day = site_day)
}
