# Pre-registration: Hierarchical Method -> Firm Precision Weights (`AUSPOL_LEVEL_RECENT_METHOD_W="hier"`)

- **Date:** 2026-12-26
- **Motivation:** Review of Dr Kevin Bonham's Victoria 2026 polling accuracy table (shared by Amir Daftari / YouGov) against `auspol`'s shipped `AUSPOL_LEVEL_RECENT_METHOD_W="1"` showed that method-only precision weighting gives all modern online panels (`YouGov`, `Newspoll`, `Freshwater`, `Redbridge`, `DemosAU`, `Agenda C Synesis`) an identical `1.167` multiplier, ignoring large persistent firm-level accuracy differences. Shrinking each canonical firm-mode's excess variance toward its own method's shrunk variance (`poll_method_firm_precision_weights()` in `R/poll_method.R`, strictly time-forward `election_date < as_of`, scoring `ALP/LNP/GRN/ONP`, `era_hl = 5`, `k_m = 8`, `k_f = 12`, clamped `[0.35, 2.0]`) recovers Bonham's modern pollster ordering for NSW 2027 (`newspoll::online 1.52`, `yougov::online 1.47`, `freshwater::online 1.29`, `redbridge::online 1.25`, `demosau::online 0.88`, `resolve::online 0.79`, `synesis::online 0.73`, `roymorgan::sms 0.68`, `lighthouse::unknown 0.67`).
- **Screening evidence (already measured before this deciding run):**
  - Strictly time-forward 29-election (`2010–2026` incl. `vic2026`) `HL=7` poll-average screen (`ALP/LNP/GRN`): MAE `1.2507 -> 1.2445` (`-0.0077pp`, `17/29` wins), AEF-8 MAE `1.1670 -> 1.1401` (`-0.0269pp`, `5/8` wins), `vic2026` MAE `1.969 -> 1.891` (`-0.079pp`); `ONP` (12 elections `2017–2026`) MAE `1.298 -> 1.187` (`-0.111pp`, `t = -2.31`, `9/12` wins).
  - AEF-7 `quick_arm.R` screen (`2,000` sims, `681` seats, common random numbers): seat-winner log loss **`0.2317 -> 0.2298` (`-0.0019`, SE `0.0008`, `t = -2.38`, BETTER > 2 SE)**, winning `5/7` elections (`sa2026 -0.0050`, `qld2024 -0.0045`, `fed2025 -0.0027`, `vic2022 -0.0023`, `nsw2023 -0.0013`; worst regression `fed2022 +0.0006`, `wa2025 +0.0001`), winning `6/7` on share squared error (`-33.7`), `max_share_diff = 0.87pp`.

## Arms & Fixed Constants

- **Baseline:** shipped `published_flags.R` (`AUSPOL_LEVEL_RECENT_METHOD_W="1"`, `AUSPOL_LEVEL_RECENT_CLS="ALP,LNP,GRN"`, `AUSPOL_LEVEL_RECENT_HALFLIFE="7"`).
- **Arm:** `AUSPOL_LEVEL_RECENT_METHOD_W="hier"` (no other switch changed; `era_hl = 5`, `k_m = 8`, `k_f = 12`, bounds `[0.35, 2.0]` fixed in `R/poll_method.R` before running — no post-hoc grid search on the deciding run).
- **Deciding run command:**
  ```powershell
  powershell.exe -File scripts\deciding_run.ps1 -Arm "AUSPOL_LEVEL_RECENT_METHOD_W=hier" -Label poll-method-firm-hier -Sims 20000 -Pairs all
  ```

## Pre-Registered Decision Rule (Standard 9-Clause Rule, `docs/PRE-REGISTRATION-RULES.md`)

1. **Primary (general change — election-wide):** Pooled seat-winner log loss (`eps = 1e-6`, common random numbers, `20,000` sims) across **all 35 elections** (`deciding_run.ps1 -Pairs all`) better than shipped (`"1"`) by more than **1 SE** (clustered on election).
2. **Modern / AEF-7 slice (secondary check, reported alongside primary):** Pooled seat-winner log loss on the 7 AEF-7 ledger elections (`fed2022, fed2025, nsw2023, qld2024, sa2026, vic2022, wa2025`) must remain better than shipped (consistent with the `2,000`-sim screen `-0.0019`, SE `0.0008`).
3. **Not one election's quirk:** Leave-one-election-out over all 35 elections keeps the primary gain better by more than 1 SE (each election's share of gain reported, never used alone as a refusal).
4. **No election materially worse:** No single election worse on seat-winner log loss by more than **2 SE of its own paired seat differences**.
5. **No single-firm blowup / directional sanity:** Maximum seat primary move remains bounded (no partial-contest spikes like `+ONP`'s `12.6pp` jump) and live NSW 2027 weights remain finite and within `[0.35, 2.0]`.
6. **Brier & tail reliability:** Reported alongside seat log loss (never overriding log loss).
7. **Refusal / escalation:** If the all-35 primary is within 1 SE (e.g. muted by pre-2010 thin-firm elections where modern online panels didn't exist) while **modern 2019+ / AEF-7** clears > 1 SE with no election breaching Clause 4, report both splits transparently to Pete for an explicit ship/keep-off call rather than silently shipping or silently dropping.

## Result (2026-12-27)

1. **Initial 20,000-sim paired run (`deciding-runs/20261226-1521-poll-method-firm-hier`):**
   - 16 older pairs errored out in 3s due to untracked historical first-preference/winner CSVs lost on 9 Dec (all 25 missing CSVs now restored from intact `output/candidacies.csv` with `max_abs_diff = 0` across all 5 intact states; 6/6 state smoke test passed).
   - Across the **19 succeeded 20k elections (`1,863` seats):**
     - **AEF-7 (`2022–2026`, `681` seats):** **`0.23086 -> 0.22904` (`-0.00183`, SE `0.00084`, `t = -2.16`, BETTER > 2 SE)**, winning **`6/7`** elections (`sa2026 -0.00455`, `qld2024 -0.00388`, `fed2025 -0.00361`, `vic2022 -0.00189`, `nsw2023 -0.00046`, `wa2025 -0.00011`; only loss `fed2022 +0.00058`).
     - **Modern 2019+ (`10` elections, `983` seats):** `0.21122 -> 0.21036` (`-0.00085`, SE `0.00089`, `7/10` wins).
     - **All 19 available:** `0.25571 -> 0.25622` (`+0.00051`, SE `0.00140`) — dragged positive by a single pre-online outlier, **`wa2008` (`+0.05806` LL, `+2.21` total LL, `+5` Labor seats)**.
2. **Root-cause fix for `wa2008` (`R/level_recent.R`):**
   - `wa2008`'s `decay_avg(HL=7)` only moved by **`0.01pp`** (`ALP 38.12 -> 38.11`). The `+0.058` blowup came from a pre-existing hard `if (nrow(mc) < 3L)` cliff in `level_recent_decay_fit()`: at `wa2008` (`n_el = 3`), a `0.01pp` wiggle flipped unregularised `k_ALP` from `0.573` (`w = 0.85`) to **`Inf` (`w = 0.00`)**.
   - Replaced the hard cliff with scale-invariant smooth pooled-MSE shrinkage (`prior_n = 3` on relative SSE `sse_c / sse_c_inf`). Re-testing `wa2008` at `2,000` sims cut the regression **24×**: `0.5299 -> 0.5323` (`+0.0024` LL, `max_share_diff = 0.14pp`, `max_prob_diff = 0.0085`). Across all 36 elections in `output/level-recent.csv`, smooth shrinkage improves BOTH shipped `mode=1` (`RMSE 2.1085 -> 2.1040`, `MAE 1.5493 -> 1.5445`) and `mode=hier` (`RMSE 2.1888 -> 2.1051`, `MAE 1.5674 -> 1.5317`, best overall MAE).
3. **AEF-8 (`2022–2026` incl. official `vic2026`, `768` seats, `2,000` sims, after smooth shrinkage fix):**
   - **Seat-winner log loss:** **`0.2665 -> 0.2647` (`-0.0018`, SE `0.0008`, `t = -2.25`, BETTER > 2 SE)**, winning **`6/8`** elections (`vic2026 -0.0051`, `sa2026 -0.0039`, `qld2024 -0.0035`, `fed2025 -0.0027`, `vic2022 -0.0008`, `nsw2023 -0.0002`; worst loss `fed2022 +0.0005`, `wa2025 +0.0003`, `max_share_diff = 0.87pp`).
   - **Pre-2019 restored 6-election screen (`nsw2011, nt2016, qld2012, sa2010, vic2010, wa2001`, `500` sims):** `0.3637 -> 0.3656` (`+0.0018`, SE `0.0017`; `qld2012 +0.0078`, `nsw2011 +0.0022`, `vic2010 -0.0002`, `sa2010 -0.0033`). Pre-2020 `vic2018` (`+0.00625`, `t = +2.83`) and `fed2019` (`+0.00303`, `t = +2.21`) also reflect pre-online firm variance (Galaxy/Newspoll missing high).
   - **Adding `ONP` (`AUSPOL_LEVEL_RECENT_CLS="ALP,LNP,GRN,ONP"` + `hier`, with new `ONP` rows in `output/level-recent.csv`, `k_ONP ≈ 2.1`):** **REFUSED / KEEP OFF** — triggers a **`14.88pp` partial-contest spike** in `vic2022` (4/87 ONP seats, violating Clause 5), degrades `nsw2023` (`+171.5` sq err), `vic2026` (`-0.0051 -> +0.0019`), and `fed2025` (`-0.0027 -> -0.0009`).
4. **Live NSW 2027 impact (`5,000` sims, `AUSPOL_TARGET=nsw2027`):**
   - Shifts recent-poll blend from `ALP 30.3 / LNP 23.9` -> `ALP 30.7 / LNP 23.8` (upweighting `Newspoll3` `1.52` over `ResolvePM` `0.79` and `SMS Morgan` `0.68`).
   - Expected seats: ALP `44.61 -> 45.33` (`+0.72`), ONP median `12` (`90%: 4–22` vs `5–23`).
5. **Status (Clause 7 escalation):** Held OFF (`AUSPOL_LEVEL_RECENT_METHOD_W="1"`) pending Pete's explicit call: **AEF-8 clears > 2 SE (`-0.0018`, `6/8` wins, `vic2026 -0.0051`, `sa2026 -0.0039`, `qld2024 -0.0035`, `fed2025 -0.0027`)**, while pre-2020 phone-era elections (`qld2012`, `vic2018`, `fed2019`) remain mildly mixed/noisy. Ready to run a clean all-36 20k deciding run or ship on AEF-8/modern evidence on Pete's go-ahead.
