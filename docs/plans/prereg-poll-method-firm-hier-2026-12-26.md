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

## Result

*Pending deciding run (`deciding-runs/*-poll-method-firm-hier`).*
