test_that("flow_htv_scores ranks the survivors and centres them", {
  s <- flow_htv_scores(c(GRN = 2, ALP = 4, LNP = 6, ONP = 8), c("ALP", "LNP", "GRN"))
  expect_equal(unname(s[c("GRN", "ALP", "LNP")]), c(1, 0, -1))
  # a pair: +0.5 / -0.5, so the pair direction s_A - s_B is 1
  s2 <- flow_htv_scores(c(ALP = 7, LNP = 3), c("ALP", "LNP"))
  expect_equal(unname(s2["LNP"] - s2["ALP"]), 1)
  # open card or a survivor the card does not rank: no information
  expect_equal(unname(flow_htv_scores(c(ALP = 1), c("ALP", "GRN"))), c(0, 0))
  expect_equal(unname(flow_htv_scores(numeric(0), c("ALP", "GRN"))), c(0, 0))
})

test_that("flow_htv_apply leaves history alone at beta 0 and moves toward the card otherwise", {
  h <- c(ALP = 0.25, LNP = 0.45, GRN = 0.30)
  s <- c(ALP = 0, LNP = -1, GRN = 1)
  expect_identical(flow_htv_apply(h, s, 0), h)
  p <- flow_htv_apply(h, s, 0.8)
  expect_equal(sum(p), 1)
  expect_gt(p[["GRN"]], h[["GRN"]])
  expect_lt(p[["LNP"]], h[["LNP"]])
})

test_that("flow_htv_override moves only the carded seat's own-class cells, centred on the class's cards", {
  fm <- list(conditional = list("OTH|ALP+GRN+LNP" = c(ALP = 0.25, GRN = 0.35, LNP = 0.40),
                                "LNP|ALP+GRN" = c(ALP = 0.6, GRN = 0.4)))
  cards <- data.table::data.table(district = c("Williamstown", "Footscray"), from = c("OTH", "OTH"),
                                  ranks = list(c(GRN = 2, ALP = 3, LNP = 7), c(LNP = 2, ALP = 3, GRN = 7)))
  b <- c(GRN = 0, IND = 0, MINOR = 0.5)
  out <- flow_htv_override(NULL, fm, "vic2026", c("Williamstown", "Footscray", "Kew"), cards = cards, beta = b)
  w <- out[["Williamstown"]][["OTH|ALP+GRN+LNP"]]
  f <- out[["Footscray"]][["OTH|ALP+GRN+LNP"]]
  expect_equal(sum(w), 1)
  expect_gt(w[["GRN"]], 0.35); expect_lt(w[["LNP"]], 0.40)   # Greens-first card, centred against a Liberal-first one
  expect_gt(f[["LNP"]], 0.40)
  expect_identical(out[["Williamstown"]][["LNP|ALP+GRN"]], fm$conditional[["LNP|ALP+GRN"]])   # Liberal cells untouched
  expect_null(out[["Kew"]])                                                                   # no card: no entry
  # zero effect or no cards: the caller's value comes back unchanged
  expect_null(flow_htv_override(NULL, fm, "vic2026", "Williamstown", cards = cards, beta = c(GRN = 0, IND = 0, MINOR = 0)))
  # two candidates of one class in a seat share the class's cell: their cards average, never compound
  two <- data.table::data.table(district = c("W", "W"), from = "OTH",
                                ranks = list(c(GRN = 1, ALP = 2, LNP = 3), c(GRN = 1, LNP = 2, ALP = 3)))
  o3 <- flow_htv_override(NULL, fm, "x", "W", cards = two, beta = b)
  expect_equal(o3[["W"]][["OTH|ALP+GRN+LNP"]], fm$conditional[["OTH|ALP+GRN+LNP"]])   # centred on their own mean
  # every class's cards identical: centring leaves nothing to move
  same <- data.table::data.table(district = c("A", "B"), from = "OTH", ranks = list(c(GRN = 1, ALP = 2, LNP = 3), c(GRN = 1, ALP = 2, LNP = 3)))
  o2 <- flow_htv_override(NULL, fm, "x", c("A", "B"), cards = same, beta = b)
  expect_equal(o2[["A"]][["OTH|ALP+GRN+LNP"]], fm$conditional[["OTH|ALP+GRN+LNP"]])
})

test_that("flow_htv_beta_for returns the target's own row, not the first rows of the table", {
  f <- tempfile(fileext = ".csv")
  data.table::fwrite(data.table::data.table(target = c("a2020", "a2020", "a2020", "b2024", "b2024", "b2024"), n_train = 1,
                                            group = rep(c("GRN", "IND", "MINOR"), 2), beta = c(0, 0, 0, 0.7, 0.1, 0.3)), f)
  expect_equal(flow_htv_beta_for("b2024", f), c(GRN = 0.7, IND = 0.1, MINOR = 0.3))
  expect_equal(flow_htv_beta_for("zz", f), c(GRN = 0, IND = 0, MINOR = 0))
})

test_that("flow_htv_beta recovers a planted card effect and shrinks a thin one", {
  set.seed(1)
  n <- 400
  d <- sample(c(-1, 1), n, replace = TRUE)
  h <- stats::runif(n, 0.3, 0.7)
  y <- stats::plogis(stats::qlogis(h) + 0.9 * d)
  tr <- data.frame(y = y, w = 1000, h = h, d = d, group = "MINOR")
  b <- flow_htv_beta(tr, "d")
  expect_equal(b$groups[["MINOR"]], 0.9, tolerance = 0.05)
  # MAJOR rows never fit; fewer than 3 informative rows gives zero
  expect_equal(flow_htv_beta(transform(tr, group = "MAJOR"), "d")$common, 0)
  expect_equal(flow_htv_beta(tr[1:2, ], "d")$common, 0)
})
