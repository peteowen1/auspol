# night_flow_pulls2_est() / night_flow_pulls2_apply(): party pulls v2 (R/night_flow_pulls2.R).

.p2_fit <- function(p = c(ALP = 0, GRN = 0, LNP = 0), q = numeric(), d = c(`ALP|GRN` = 0)) {
  par <- c(stats::setNames(p, paste0("p:", names(p))), if (length(q)) stats::setNames(q, paste0("q:", names(q))),
           stats::setNames(d, paste0("d:", names(d))))
  list(par = par)
}

test_that("the pair departure reaches a three-survivor cell (version 1 does not), keeping the third party's share", {
  cells <- list(`OTH|ALP+GRN+LNP` = c(ALP = 30, GRN = 30, LNP = 40), `OTH|ALP+GRN` = c(ALP = 50, GRN = 50))
  fit <- .p2_fit(d = c(`ALP|GRN` = -0.4))
  out <- night_flow_pulls2_apply(cells, fit)
  v <- out[["OTH|ALP+GRN+LNP"]]
  expect_equal(unname(v[["LNP"]]), 40)                                        # the others' total kept
  expect_equal(sum(v), 100)
  expect_equal(unname(v[["ALP"]] / (v[["ALP"]] + v[["GRN"]])), stats::plogis(-0.4))   # 50/50 moved by -0.4 on the logit
  expect_equal(unname(out[["OTH|ALP+GRN"]][["ALP"]]), 100 * stats::plogis(-0.4))
  expect_equal(attr(out, "moved"), 2L)
  # version 1 with the same departure leaves the three-survivor cell alone: the flaw this version fixes
  f1 <- list(p = c(ALP = 0, GRN = 0, LNP = 0), q = matrix(0, 3, 1, dimnames = list(c("ALP", "GRN", "LNP"), "OTH")), d = c(`ALP|GRN` = -0.4))
  expect_equal(night_flow_pulls_apply(cells, f1)[["OTH|ALP+GRN+LNP"]], cells[["OTH|ALP+GRN+LNP"]])
})

test_that("a draw replaces the mode, and must carry the fit's names", {
  cells <- list(`OTH|ALP+LNP` = c(ALP = 50, LNP = 50))
  fit <- .p2_fit(p = c(ALP = 0, LNP = 0), d = c(`ALP|LNP` = 0))
  dr <- fit$par; dr[["p:LNP"]] <- 1
  expect_equal(unname(night_flow_pulls2_apply(cells, fit, draw = dr)[[1]][["LNP"]]), 100 * stats::plogis(1))
  expect_identical(night_flow_pulls2_apply(cells, fit)[[1]], cells[[1]])
  expect_error(night_flow_pulls2_apply(cells, fit, draw = unname(dr)), "NFS3!")
})

.p2_synth <- function(truth_p, n = 14, seed = 1) {
  set.seed(seed)
  cls <- c("ALP", "LNP", "GRN", "ONP", "OTH")
  seats <- list(); obs <- list()
  for (i in seq_len(n)) {
    w <- c(ALP = runif(1, 10, 30), GRN = runif(1, 5, 20), OTH = runif(1, 5, 15)); s <- paste0("S", i)
    v <- stats::setNames(rep(0, 5), cls); v[names(w)] <- w; v[c("LNP", "ONP")] <- c(35, 20); seats[[s]] <- v
    fl <- sum(w / sum(w) * stats::plogis(truth_p[["LNP"]] - truth_p[["ONP"]]))       # history 50/50 from every class
    obs[[i]] <- data.table::data.table(seat = s, a = "LNP", b = "ONP", flow = fl, flow_se = 0.01, fp_a = 35, fp_b = 20)
  }
  list(shares = do.call(rbind, seats), obs = data.table::rbindlist(obs))
}

test_that("a fit recovers a planted pull, with a covariance, and applying it reproduces the observed flow", {
  sy <- .p2_synth(c(LNP = 0, ONP = -1))
  cell <- function(s, o, S) stats::setNames(rep(1 / length(S), length(S)), S)
  fit <- night_flow_pulls2_est(sy$obs, sy$shares, cell)
  expect_false(is.null(fit)); expect_equal(fit$conv, 0L); expect_equal(fit$n2, 14L)
  total <- fit$p[["LNP"]] - fit$p[["ONP"]] + fit$d[["LNP|ONP"]]
  expect_lt(abs(total - 1), 0.15)                                                   # the pair's total move is about +1
  expect_true(is.matrix(fit$cov) && all(diag(fit$cov) > 0))
  out <- night_flow_pulls2_apply(list(`GRN|LNP+ONP` = c(LNP = 50, ONP = 50)), fit)
  expect_lt(abs(out[[1]][["LNP"]] / 100 - stats::plogis(1)), 0.04)
})

test_that("prior scales behave: a strong prior moves nothing, and a wider prior moves more", {
  sy <- .p2_synth(c(LNP = 0, ONP = -1), n = 1)    # one seat: a heavy-tailed prior gives way to many seats, by design
  cell <- function(s, o, S) stats::setNames(rep(1 / length(S), length(S)), S)
  mv <- function(sc) { f <- night_flow_pulls2_est(sy$obs, sy$shares, cell, scale_p = sc, scale_q = sc, scale_d = c(`LNP|ONP` = sc),
                                                  scale_d_other = sc, hessian = FALSE)
    expect_null(f$cov); f$p[["LNP"]] - f$p[["ONP"]] + f$d[["LNP|ONP"]] }
  m <- vapply(c(1e-4, 0.05, 0.2, 1), mv, 0)
  expect_lt(abs(m[1]), 1e-3)
  expect_true(all(diff(m) > 0))
  expect_gt(m[4], 0.8)
})

test_that("three-candidate counts are fitted, and the fit's three-way prediction equals applying it to the cells", {
  cls <- c("ALP", "GRN", "LNP", "OTH")
  shares <- rbind(T1 = c(ALP = 30, GRN = 25, LNP = 35, OTH = 10))
  base <- c(ALP = 0.3, GRN = 0.3, LNP = 0.4)
  cell <- function(s, o, S) if (identical(sort(S), c("ALP", "GRN", "LNP"))) base[S] else NULL
  # counted: the others went 14/46/40, history says 30/30/40
  three <- list(seats = list(T1 = list(list(party = "Australian Labor Party", fp = 3000, flow = 140, total = 3140),
                                       list(party = "The Greens", fp = 2500, flow = 460, total = 2960),
                                       list(party = "Liberal", fp = 3500, flow = 400, total = 3900))))
  fit <- night_flow_pulls2_est(NULL, shares, cell, three = three)
  expect_equal(fit$n3, 1L); expect_equal(fit$n2, 0L); expect_equal(fit$three_seats, "T1")
  pr <- night_flow_pulls2_apply(list(`OTH|ALP+GRN+LNP` = base * 100), fit)[[1]] / 100
  expect_lt(pr[["ALP"]], 0.3); expect_gt(pr[["GRN"]], 0.3)                          # moved toward the count
  # the likelihood's own prediction (.nfp2_move on the same cell) is what apply gives
  grab <- function(pre) { i <- startsWith(names(fit$par), pre); stats::setNames(fit$par[i], substring(names(fit$par)[i], nchar(pre) + 1L)) }
  mv <- .nfp2_move(base, "OTH", list(p = grab("p:"), q = grab("q:"), d = grab("d:")))
  expect_equal(unname(mv[c("ALP", "GRN", "LNP")]), unname(pr[c("ALP", "GRN", "LNP")]))
})

test_that("nothing to fit gives NULL", {
  expect_null(night_flow_pulls2_est(NULL, matrix(0, 1, 1, dimnames = list("S", "ALP")), function(...) NULL))
})
