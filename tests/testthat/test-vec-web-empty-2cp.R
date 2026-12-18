# Fixture tests for VWB10 empty-2CP-table guard in R/vec_web.R (Eureka 8 Dec 2026 bug)

test_that(".vw_table_no_rows detects emptied complete 2CP page but rejects truncated or populated pages", {
  td <- tempfile("vwb10_")
  dir.create(td)
  on.exit(unlink(td, recursive = TRUE), add = TRUE)

  f_empty <- file.path(td, "eureka-2cp.html")
  writeLines(c(
    "<!DOCTYPE html><html><head><title>2CP</title></head><body>",
    "<table class='results'><tbody></tbody></table>",
    "</body></html>"
  ), f_empty)
  expect_true(.vw_table_no_rows(f_empty))

  # Truncated page (no closing </html>) must NOT match so vec_web_parse still fails on VWB1
  f_trunc <- file.path(td, "trunc-2cp.html")
  writeLines(c(
    "<!DOCTYPE html><html><body>",
    "<table class='results'><tbody></tbody></table>"
  ), f_trunc)
  expect_false(.vw_table_no_rows(f_trunc))

  # Populated table with at least one <tr> row must NOT match
  f_rows <- file.path(td, "ok-2cp.html")
  writeLines(c(
    "<!DOCTYPE html><html><body>",
    "<table><tr><th>Candidate</th><th>Votes</th></tr></table>",
    "</body></html>"
  ), f_rows)
  expect_false(.vw_table_no_rows(f_rows))
})

test_that("night_web_read skips emptied 2CP table with VWB10 while keeping valid seats and stopping on truncated pages", {
  td <- tempfile("vwb10_snap_")
  dir.create(td)
  on.exit(unlink(td, recursive = TRUE), add = TRUE)

  fp_html <- c(
    "<!DOCTYPE html><html><body>",
    "<table>",
    "<tr><th>Voting centre</th><th>SMITH, Jane<br/>Labor</th><th>DOE, John<br/>Liberal</th><th>Total formal</th><th>Informal</th><th>Total</th></tr>",
    "<tr><td>Ballan</td><td>500</td><td>600</td><td>1100</td><td>30</td><td>1130</td></tr>",
    "</table></body></html>"
  )
  writeLines(fp_html, file.path(td, "eureka-fp.html"))
  writeLines(c(
    "<!DOCTYPE html><html><body><table class='results'></table></body></html>"
  ), file.path(td, "eureka-2cp.html"))
  data.table::fwrite(
    data.table::data.table(district = "Eureka", fp = "eureka-fp.html", tcp = "eureka-2cp.html"),
    file.path(td, "manifest.csv")
  )

  res <- NULL
  expect_message(res <- night_web_read(td), "VWB10 Eureka eureka-2cp\\.html")
  expect_equal(nrow(res$tcp), 0L)
  expect_true(nrow(res$fp) > 0L)

  # Truncated 2CP page must still error loudly (not silently skipped)
  writeLines("<!DOCTYPE html><html><body><table></table>", file.path(td, "eureka-2cp.html"))
  expect_error(night_web_read(td))
})
