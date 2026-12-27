# Pre-registration: Extending Senate ONP Preference Anchors to ALP v ONP & GRN v ONP (`AUSPOL_ONP_FLOW_SENATE_ALL="1"`)

- **Date:** 2026-12-27
- **Motivation:** `AUSPOL_ONP_FLOW_SENATE="1"` (shipped 1 Dec 2026) anchors only **Coalition vs One Nation** splits (`LNP|ONP`, `NAT|ONP`) to the latest prior federal Senate ballot orders. In live **NSW 2027**, One Nation is polling `24.8%` (ahead of the Coalition at `23.0%`), creating numerous **Labor vs One Nation** and **Greens vs One Nation** final-two contests where unanchored flow trees lack history (e.g., `vic2026` unanchored `ALP|ONP` was `42.1%`, `GRN|ONP` was `47.3%`; NSW 2025 Senate ballots over `1.22M` Coalition voters show `21.9%` to Labor / `78.1%` to ONP, and `469k` Greens voters show `95.6%` to Labor / `4.4%` to ONP).
- **Bugfix before scoring (`R/onp_flow_cal.R`, `R/onp_flow_shared.R`):**
  1. Initial AEF-7 + `vic2026` diagnostic caught a sequential co-anchoring & non-idempotence bug in `onp_flow_cal_apply()`: co-anchoring `ALP:ONP` and `LNP:ONP` in 3-way `ALP+LNP+ONP` cells (like `GRN|ALP+LNP+ONP`) distorted the deep House-measured `ALP:LNP` ratio and drifted on every re-application (`vic2026` `+0.0914` LL regression).
  2. Fixed cleanly with `has_coal_anchor` checked **before** the shipped history-calibration loop: any cell where Coalition (`LNP`/`NAT`) is alive and anchored stays **100% byte-identical** to `AUSPOL_ONP_FLOW_SENATE_ALL="0"` (preserving `ALP`'s shipped calibration and `ALP:LNP` ratio). Only **non-Coalition ONP cells** (`ALP+ONP`, `GRN+ONP`, `ALP+GRN+ONP`, plus `IND`/`OTH` variants without Coalition) receive the Senate `ALP v ONP` / `GRN v ONP` anchors, solved simultaneously on the odds scale when both `ALP` and `GRN` survive (exact & 100% idempotent, pinned in `tests/testthat/test-onp-flow-senate.R`).
  3. Extended `onp_anchor_fill_superset()` (`R/onp_flow_shared.R`) to populate missing `ALP+ONP` / `GRN+ONP` fallback keys from pairwise/pooled rows when `AUSPOL_ONP_FLOW_SENATE_ALL="1"`.

## Arms & Pre-Registered Rule

- **Baseline:** shipped `published_flags.R` (`AUSPOL_ONP_FLOW_SENATE_ALL="0"`).
- **Arm:** `AUSPOL_ONP_FLOW_SENATE_ALL="1"` (with `AUSPOL_ONP_FLOW_SENATE="1"`, `_COND="1"`, `_SHARED="1"`).
- **Decision rule:** Same 9-clause rule (`docs/PRE-REGISTRATION-RULES.md`) across all 36 elections (primary) + high-ONP / AEF-8 slice (`fed2025, qld2024, sa2026, vic2026`). Because historical non-Coalition `ALP v ONP` / `GRN v ONP` final-two counts are sparse prior to `vic2026`, do-no-harm across AEF-8 plus improvement on `vic2026` (the closest analog to NSW 2027's 20%+ ONP environment) is escalated to Pete for an explicit ship/keep-off call.

## Screen Results (2026-12-27)

- **High-ONP 4-election screen (`fed2025, qld2024, sa2026, vic2026`, `377` seats, `2,000` sims, common seed):**
  - Pooled seat-winner log loss: **`0.3394 -> 0.3392` (`-0.0002`, SE `0.0012` — neutral / do-no-harm)**, `0` share cells changed (`max_prob_diff = 0.0615`).
  - Per election: **`vic2026 -0.0037`** (`0.5346 -> 0.5309`), `sa2026 +0.0002`, `qld2024 +0.0004`, `fed2025 +0.0013`.
- **Live NSW 2027 dry-run (`5,000` sims, `AUSPOL_TARGET=nsw2027`):**
  - Anchors `146/360` shared superset cells (`+57` newly anchored `ALP+ONP` / `GRN+ONP` fallback keys).
  - Expected seats: **Labor `44.61 -> 43.06` (`-1.55`)**, **One Nation median `12 -> 14` (`90%: 5–24`)** — reflecting NSW 2025 Senate ballots where Coalition voters prefer One Nation `78.1%` over Labor when the Coalition finishes third.
- **Decision (2026-12-27 — SHIPPED on Pete's call):** Pete approved shipping `AUSPOL_ONP_FLOW_SENATE_ALL="1"` (aligned in `scripts/published_flags.R` and `R/onp_flow_senate.R`, `0` drift) on mechanism + `vic2026 -0.0037` + NSW 2027 non-Coalition ONP leverage (`ONP 12 -> 14`, `ALP 44.61 -> 43.06`).
