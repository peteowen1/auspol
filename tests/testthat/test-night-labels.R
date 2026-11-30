test_that("night_class_labels names classes by their largest candidate and follows the class split", {
  live <- data.frame(
    district = c(rep("Brunswick", 5), "Kew", "Kew", "Kew"),
    candidate = c("PULFORD, Adam", "FARMER, Naomi", "ROSE, India", "YUAN, Melissa", "AMANATIDIS, Jack",
                  "TORNEY, Kate", "SMITH, Al", "JONES, Bo"),
    party = c("The Greens", "Victorian Socialists", "Animal Justice Party", "", "",
              "", "", ""),
    votes = c(100, 60, 5, 4, 2, 50, 3, 2), stringsAsFactors = FALSE)
  a <- night_class_labels(live)
  expect_equal(a$Brunswick[["GRN"]], "Greens")
  expect_equal(a$Brunswick[["OTH"]], "Victorian Socialists +1")
  expect_equal(a$Brunswick[["IND"]], "Independent (Yuan) +1")
  expect_equal(a$Kew[["IND"]], "Independent (Torney) +2")
  # a split class's second candidate runs separately, so the bar holds one candidate fewer
  b <- night_class_labels(live, split = data.frame(seat = c("Brunswick", "Kew"), cls = c("OTH", "IND")))
  expect_equal(b$Brunswick[["OTH"]], "Victorian Socialists")
  expect_equal(b$Brunswick[["IND"]], "Independent (Yuan) +1")   # not the split class here
  expect_equal(b$Kew[["IND"]], "Independent (Torney) +1")
  expect_equal(night_class_labels(live[0, ]), list())
})
