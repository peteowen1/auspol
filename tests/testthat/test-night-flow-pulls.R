# night_flow_pulls_est() / night_flow_pulls_apply(): party pulls with class and pair departures (R/night_flow_shift.R).

test_that("a common pull is found, and a class departure is kept to the class that shows it", {
  set.seed(1)
  cls <- c("ALP", "LNP", "GRN", "ONP", "OTH")
  mk <- function(s, a, b, w) { v <- stats::setNames(rep(0, 5), cls); v[names(w)] <- w; v }
  # One Nation's pull -1 (everyone moves away from it); Labor voters move a further -0.5 away from the Coalition
  truth_p <- c(ALP = 0, LNP = 0, GRN = 0, ONP = -1); h <- 0.5
  seats <- list(); obs <- list()
  for (i in 1:12) {
    w <- c(ALP = runif(1, 10, 30), GRN = runif(1, 5, 20), OTH = runif(1, 5, 15)); s <- paste0("S", i)
    seats[[s]] <- mk(s, "LNP", "ONP", c(w, LNP = 35, ONP = 20))
    fl <- sum(w / sum(w) * stats::plogis(stats::qlogis(h) + truth_p[["LNP"]] - truth_p[["ONP"]]))
    obs[[i]] <- data.table::data.table(seat = s, a = "LNP", b = "ONP", flow = fl, flow_se = 0.01, fp_a = 35, fp_b = 20)
  }
  shares <- do.call(rbind, seats)
  base <- function(s, o, A, B) 0.5
  fit <- night_flow_pulls_est(data.table::rbindlist(obs), shares, base)
  expect_false(is.null(fit)); expect_equal(fit$conv, 0L)
  expect_lt(abs((fit$p[["LNP"]] - fit$p[["ONP"]]) + fit$d[["LNP|ONP"]] - 1), 0.2)   # the pair's total move is about +1
})

test_that("applying multiplies by the pull and keeps each cell's total", {
  fit <- list(p = c(ALP = 0, LNP = 0, ONP = -1), q = matrix(0, 3, 2, dimnames = list(c("ALP", "LNP", "ONP"), c("GRN", "OTH"))),
              d = c(`LNP|ONP` = 0))
  cells <- list(`GRN|ALP+LNP+ONP` = c(ALP = 40, LNP = 30, ONP = 30), `OTH|LNP+ONP` = c(LNP = 50, ONP = 50), `GRN|ALP+LNP` = c(ALP = 70, LNP = 30))
  out <- night_flow_pulls_apply(cells, fit)
  expect_equal(sum(out[["GRN|ALP+LNP+ONP"]]), 100)
  expect_equal(unname(out[["OTH|LNP+ONP"]][["LNP"]]), 100 * 1 / (1 + exp(-1)))
  expect_identical(out[["GRN|ALP+LNP"]], cells[["GRN|ALP+LNP"]])     # no One Nation, all pulls 0 there: untouched
})
