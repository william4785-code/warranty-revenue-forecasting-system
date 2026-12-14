# Synthetic teaching example only; no I/O or production dependencies.
set.seed(417)
simulate <- function(n) {
  t <- seq_len(n)
  signal <- 60 + 9 * sin(2*pi*t/12) + t/5
  data.frame(first = rpois(n, .45*signal), second = rpois(n, .55*signal))
}
predict_series <- function(d) {
  total <- d$first + d$second
  out <- data.frame(t=seq_along(total), seasonal=NA_real_, last=NA_real_,
                    hybrid=NA_real_, midmonth=NA_real_, actual=total)
  for (t in seq_len(nrow(d))[-1]) {
    prev <- seq_len(t-1L)
    out$last[t] <- total[t-1L]
    if (t>12L) out$seasonal[t] <- total[t-12L]
    hist <- prev[is.finite(out$seasonal[prev])]
    w <- if (length(hist)>=3L) {
      err <- vapply(out[c("seasonal","last")], function(p)
        sqrt(mean((p[hist]-total[hist])^2)), numeric(1))
      inv <- 1/pmax(err,1e-8); unname(inv[1]/sum(inv))
    } else .5
    out$hybrid[t] <- if(t<=12L) out$last[t] else w*out$seasonal[t]+(1-w)*out$last[t]
    out$midmonth[t] <- if(length(prev)<6L || sum(d$first[prev])==0) out$hybrid[t] else
      max(d$first[t], .5*out$hybrid[t] + .5*d$first[t]*sum(total[prev])/sum(d$first[prev]))
  }
  out
}
site <- simulate(48)
fit <- predict_series(site)
changed <- site; changed$second[24:48] <- changed$second[24:48]+100
stopifnot(identical(fit[1:24,c("hybrid","midmonth")],
                    predict_series(changed)[1:24,c("hybrid","midmonth")]))
short <- predict_series(simulate(8))
stopifnot(all(short$hybrid[-1]==short$last[-1]), all(is.finite(short$midmonth[-1])))
rows <- which(is.finite(fit$seasonal))
cat("Synthetic scores only; midmonth uses later information.\n")
print(vapply(fit[c("seasonal","hybrid","midmonth")], function(p)
  sqrt(mean((fit$actual[rows]-p[rows])^2)), numeric(1)))
