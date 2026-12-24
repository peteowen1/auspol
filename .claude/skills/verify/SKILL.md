---
name: verify
description: The real executable check that proves an auspol change works (flag-drift check, switch/collision integrity, model-card invariants, Python benchmark tests, and CI-parity R CMD check). Use BEFORE every commit or PR in auspol, and whenever asking "is this done?", "did that work?", or "can I merge this?".
---

# verify: what counts as done in auspol

"Done" means a real check exercised the change. A syntax check, a mocked test alone, or a command that failed to start does not count. Read `docs/THREAT-MODEL.md` before changing any feature, calibration, or switch.

Run R through PowerShell (not Git Bash R for arrow/parquet paths).

## 1. Fast Gate (every commit — ~10-15 seconds)

```powershell
powershell.exe -Command 'Rscript "scripts/verify_model.R"'
```

Runs five deterministic checks and exits non-zero on any failure:
1. **Zero `published_flags.R` default drift:** Verifies every inline `Sys.getenv("AUSPOL_*", default)` in `R/*.R`, `scripts/fit_*.R`, and `scripts/build_*.R` matches `scripts/published_flags.R`.
2. **Switch & check-code integrity:** Runs `tests/testthat/test-switch-registry.R` and `tests/testthat/test-check-code-collisions.R`.
3. **Threat-model & `model-card.json` lock:** Verifies `docs/THREAT-MODEL.md` exists, `model-card.json` has `market_free: true`, names `NSW` March 2027 as frozen holdout, and points to an existing experiment log.
4. **Targeted `testthat` files** (pass `--tests test-foo.R,test-bar.R` to also run tests for the specific `R/` files you touched).
5. **Python benchmark scorer suite:** Runs `python -m pytest tests/ -q` (`15+` tests covering Vic 2026 benchmark scoring and compass scoring).

## 2. Full CI-Parity Gate (before opening or pushing to any PR to `main`)

```powershell
powershell.exe -Command 'Rscript "scripts/check_like_ci.R"'
```

Copies only git-tracked files into a no-anchor temp root (matching GitHub Actions CI), runs the full `testthat` suite (`7,000+` assertions), checks `published_flags.R` default drift, and runs `rcmdcheck(args = "--as-cran", error_on = "warning")`.
- Pass `--force-tests` / `--force-check` when you want to bypass the file fingerprint cache.
- If you changed any exported function signature or `@param`/`@return` roxygen tag, run `devtools::document()` and commit the regenerated `man/*.Rd` + `NAMESPACE` in the same commit.

## 3. Model / Feature / Calibration Changes (before promoting to `published_flags.R`)

1. **Pre-register first** (`docs/PRE-REGISTRATION-RULES.md`) and verify no `docs/THREAT-MODEL.md` violation (strictly `date < target_date`, zero market inputs, train/serve parity).
2. **Screen on AEF-8** (`scripts/quick_arm.R` or `scripts/screen_level_share.R`) and verify target-cell outcomes plus aggregate do-no-harm.
3. **Run all six harnesses in lockstep** (`scripts/deciding_run.ps1` / `scripts/pool_backtests.R`) and inspect the worst seat misses with `.claude/skills/biggest-misses`.
4. **Inline shipped defaults:** Whenever a switch is promoted in `scripts/published_flags.R`, update its inline `Sys.getenv()` default in `R/*.R` in the same commit (or within the weekly routine) so `verify_model.R` stays at `0 drift`.
5. **Update `model-card.json` and `docs/research-experiments-log.md`** (`Shipped` or `Rejected + Why`) before merging to `main`.
