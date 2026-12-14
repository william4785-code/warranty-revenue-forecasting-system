source("R/monthly.R")
source("R/synthetic.R")
source("R/research.R")
source("R/governance.R")
fails <- function(x) inherits(try(force(x), silent = TRUE), "try-error")
stopifnot(fails(check_months(as.Date(c("2000-01-01","2000-03-01")))))
x <- monthly_panel(simulate_visits())$Cedar$total[1:29]
perturbed <- x
perturbed[28:29] <- 999
# t=28 input can use t=27 but not t=28.
stopifnot(identical(training(x,1)$X[1:15, ],training(perturbed,1)$X[1:15, ]))
a <- walk_site(x)
b <- walk_site(perturbed)
pred <- c(models,"Hybrid","lower95","upper95")
stopifnot(identical(a[a$origin <= 27,pred],b[b$origin <= 27,pred]),
          all(a$target == a$origin + a$h),
          all(is.na(a$actual[a$target>29])),
          all(walk_site(x[1:9])$route == "short_history"))
# Poison current/future outcomes and check the tuner and weights ignore them.
d <- expand.grid(origin=25:40,h=1:6)
d$target <- d$origin+d$h
d$actual <- 10
for (nm in union(models,tuning_grid)) d[[nm]] <- 9
d$deep <- 11.1
bad <- d
bad$actual[bad$target > 35] <- 1e5
stopifnot(identical(weights_at(d,35,3),weights_at(bad,35,3)),
          identical(choose_policy(d,35),choose_policy(bad,35)),
          fails(combine_paths(data.frame(ARIMA=1,ETS=1,XGB=NA_real_),d,35)))
hist <- data.frame(part=rep(1,6),total=rep(4,6))
stopifnot(update_now(12,0,hist,FALSE) == 12,update_now(12,0,hist,TRUE) == 6,
          update_now(12,NA,hist,TRUE) == 12)
# Test false promotions, incomplete keys, and the site guard.
m <- expand.grid(site=c("x","y"),origin=1:6,h=1:6)
m$target <- m$origin+m$h
nc <- expand.grid(site=c("x","y"),origin=1:6,day=cutoffs)
nc$target <- nc$origin+1
m$XGB <- m$Hybrid <- nc$Hybrid <- 2
m$tuned <- m$challenger <- nc$challenger <- 1.2
m$actual <- nc$actual <- 1
verdict <- function(x,y) decision(x,y,c("x","y"),1:6)$status
stopifnot(verdict(m,nc)=="ELIGIBLE_FOR_REVIEW", fails(verdict(m[-1,],nc)))
m$challenger[m$site=="x"] <- 2.1
stopifnot(verdict(m,nc)=="RETAIN_BASELINE")
cat("All time and decision invariants passed.\n")
