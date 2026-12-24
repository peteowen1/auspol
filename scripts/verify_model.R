# scripts/verify_model.R
# Single deterministic verification gate for auspol (used by .claude/skills/verify).
#
# Usage:
#   powershell.exe -Command 'Rscript "scripts/verify_model.R"'
#   powershell.exe -Command 'Rscript "scripts/verify_model.R" --tests=test-level-sd-tf.R,test-byelection-prior.R'
#   powershell.exe -Command 'Rscript "scripts/verify_model.R" --full'

args <- commandArgs(trailingOnly = TRUE)
run_full <- "--full" %in% args
extra_tests <- character(0)
for (a in args) {
  if (startsWith(a, "--tests=")) {
    extra_tests <- trimws(strsplit(sub("^--tests=", "", a), ",", fixed = TRUE)[[1L]])
    extra_tests <- extra_tests[nzchar(extra_tests)]
  }
}

t0 <- Sys.time()
fails <- character(0)
record_fail <- function(msg) {
  fails <<- c(fails, msg)
  cat(sprintf("[FAIL] %s\n", msg))
}

cat("=== auspol verify_model.R ===\n")

# 1. Zero published_flags.R inline default drift (R/, scripts/fit_*, scripts/build_*)
cat("\n[1/4] Checking published_flags.R inline default parity...\n")
drift <- local({
  ex <- new.env()
  sys.source("scripts/published_flags.R", envir = ex)
  PF <- get("PUBLISHED_FLAGS", envir = ex)
  fs <- setdiff(
    c(Sys.glob("scripts/fit_*.R"), Sys.glob("scripts/build_*.R"), Sys.glob("R/*.R")),
    "scripts/fit_seats_full.R"
  )
  pat <- 'Sys\\.getenv\\(\\s*"(AUSPOL_[A-Z0-9_]+)"\\s*,\\s*"([^"]*)"\\s*\\)'
  out <- character(0)
  for (f in fs) {
    src <- readLines(f, warn = FALSE)
    code <- src[!grepl("^\\s*#", src)]
    if (!startsWith(f, "R/") && any(grepl("apply_published_flags|harness_defaults", code))) next
    for (hit in unlist(regmatches(code, gregexpr(pat, code)))) {
      g <- regmatches(hit, regexec(pat, hit))[[1L]]
      if (!g[2L] %in% names(PF)) next
      if (!identical(g[3L], PF[[g[2L]]])) {
        out <- c(out, sprintf("%s: %s default=%s ships=%s", f, g[2L], shQuote(g[3L]), shQuote(PF[[g[2L]]])))
      }
    }
  }
  unique(out)
})
if (length(drift)) {
  for (d in drift) cat("  ", d, "\n")
  record_fail(sprintf("%d inline Sys.getenv() default(s) disagree with scripts/published_flags.R", length(drift)))
} else {
  cat("[OK] 0 flag default drift across R/ and fitting/building scripts.\n")
}

# 2. Threat model & model-card.json invariants
cat("\n[2/4] Checking docs/THREAT-MODEL.md and model-card.json invariants...\n")
if (!file.exists("docs/THREAT-MODEL.md")) {
  record_fail("docs/THREAT-MODEL.md is missing")
} else {
  cat("[OK] docs/THREAT-MODEL.md present.\n")
}
if (!file.exists("model-card.json")) {
  record_fail("model-card.json is missing")
} else {
  mc <- jsonlite::fromJSON("model-card.json")
  if (!isTRUE(mc$market_free)) record_fail("model-card.json must set market_free: true")
  if (!nzchar(as.character(mc$frozen_holdout %||% "")) || !grepl("2027", mc$frozen_holdout)) {
    record_fail("model-card.json frozen_holdout must lock the 2027 holdout")
  }
  if (!nzchar(as.character(mc$experiment_log %||% "")) || !file.exists(mc$experiment_log)) {
    record_fail(sprintf("model-card.json experiment_log missing on disk: %s", as.character(mc$experiment_log)))
  }
  if (!length(fails)) {
    cat(sprintf("[OK] model-card.json valid (market_free=TRUE, last_validated=%s, holdout=%s).\n",
                mc$last_validated_date, mc$frozen_holdout))
  }
}

# 3. Core R integrity tests (+ any --tests=... files)
cat("\n[3/4] Running core R integrity testthat files...\n")
suppressMessages(pkgload::load_all(".", quiet = TRUE))
test_files <- unique(c(
  "tests/testthat/test-switch-registry.R",
  "tests/testthat/test-check-code-collisions.R",
  file.path("tests/testthat", extra_tests)
))
test_files <- test_files[file.exists(test_files)]
for (tf in test_files) {
  res <- testthat::test_file(tf, reporter = "silent")
  df <- as.data.frame(res)
  nf <- sum(df$failed) + sum(df$error)
  np <- sum(df$passed)
  ns <- sum(df$skipped)
  if (nf > 0L) {
    record_fail(sprintf("%s: %d failed (%d passed, %d skipped)", basename(tf), nf, np, ns))
  } else {
    cat(sprintf("[OK] %s: %d passed, %d skipped, 0 failed.\n", basename(tf), np, ns))
  }
}

# 4. Python benchmark / compass test suite
cat("\n[4/4] Running Python benchmark pytest suite...\n")
py_rc <- system2("python", c("-m", "pytest", "tests/", "-q"))
if (!identical(as.integer(py_rc), 0L)) {
  record_fail(sprintf("pytest tests/ exited with code %d", py_rc))
} else {
  cat("[OK] pytest tests/ passed.\n")
}

# Optional --full: run full CI-parity check_like_ci.R
if (run_full && !length(fails)) {
  cat("\n[FULL] Running scripts/check_like_ci.R...\n")
  ci_rc <- system2("Rscript", "scripts/check_like_ci.R")
  if (!identical(as.integer(ci_rc), 0L)) {
    record_fail(sprintf("check_like_ci.R exited with code %d", ci_rc))
  }
}

elapsed <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
cat(sprintf("\n=== verify_model.R finished in %.1fs | failures=%d ===\n", elapsed, length(fails)))
if (length(fails)) quit(status = 1L)
