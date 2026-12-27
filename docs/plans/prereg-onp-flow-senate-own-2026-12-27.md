# Pre-Registration: Senate Anchor for One Nation Voters' Own Preferences (`AUSPOL_ONP_FLOW_SENATE_OWN`)

- **Date:** 2026-12-27
- **Author:** Pete + Antigravity
- **Switch:** `AUSPOL_ONP_FLOW_SENATE_OWN` (`"0"` off / shipped default; `"1"` on)
- **Code:** `R/onp_flow_senate.R` (`senate_onp_own_rates()`, `onp_flow_senate_own_on()`), `R/onp_flow_cal.R` (`onp_own_pair_rates()`, `onp_flow_cal_setup()`, `onp_flow_cal_apply()`), `R/onp_flow_shared.R` (`onp_anchor_fill_superset()`, `onp_anchor_setup()`, `onp_anchor_apply()`), `scripts/published_flags.R`.

## 1. Motivation & Hypothesis
When One Nation (`ONP`) is excluded (most notably in 3-cornered contests where `ONP` finishes 3rd behind `ALP` and `LNP`, or in seats where `ONP` is eliminated before `ALP` vs `GRN`), recent House preference flows shifted sharply toward the Coalition (`nsw2023` `62.0%` -> `qld2024` `70.0%` -> `fed2025` `71.4%` -> `vic2026` `85.8%`). Prior federal Senate ballots track that shift directly (`fed2022` NSW `62.4%`, `fed2025` VIC `78.8%`, `fed2025` NSW `82.4%` on `211,826` ballots).

Note: the shipped flow blend already incorporates `FRK4` (`sen_own = 4` inside the Plackett-Luce `e1` / Event-Simplex CE components, pushing live `nsw2027` `ONP|ALP+LNP` to `78.0%` Coalition), whereas the XGBoost trees (`55%` weight) and shared `nsw2023` flow matrix (`62.0%`) remain softer. This experiment tests whether **directly anchoring `ONP`-excluded cells** to `senate_onp_own_rates()` (shrunk toward House `ONP`-excluded history by `w = E / (E + k)`, `k = 20`) improves out-of-sample seat log loss on top of Wave 11.3.

## 2. Mechanism & Guardrails
1. **Per-state party presence guard (`senate_cond_rates()` & `senate_onp_own_rates()`):** Drop any state whose Senate four-order file has zero rankings for either party in a pair (discovered `senate-four-order-2022-QLD.csv` had `GRN = 0` because `Queensland Greens` missed `PATS["GRN"]` in `scripts/senate_four_order.py`; fixed both the parser regex and the runtime guard).
2. **Mutually exclusive, idempotent pairwise anchor on `from == "ONP"`:**
   - If Coalition (`LNP`/`NAT`) and `ALP` both survive -> anchor `COAL : ALP` inside their combined share (preserving `LNP:NAT` ratio and leaving `GRN`/`IND`/`OTH` untouched — avoids distorting `ALP:GRN` in 3-way `ALP+GRN+LNP` cells).
   - Else if Coalition and `GRN` survive -> anchor `COAL : GRN` inside their combined share.
   - Else if `ALP` and `GRN` survive -> anchor `ALP : GRN` inside their combined share.
3. **Zero leakage:** Strictly prior federal Senate file (`date < target_date`) and strictly prior House flow history (`elections_before`).
4. **Byte-identical when `"0"`.**

## 3. Evaluation Plan & Decision Rule
- **Primary screen:** Paired **AEF-8** (`fed2022`, `fed2025`, `nsw2023`, `qld2024`, `sa2026`, `vic2022`, `vic2026`, `wa2025`) via `quick_arm.R` at `2,000` sims (same seed, Wave 11.3 baseline `OWN="0"` vs `OWN="1"`).
- **Decision rule:**
  - Promote to `"1"` ONLY if pooled AEF-8 seat log loss improves (`delta <= -0.0005` or wins >= 5/8 elections with no single election regressing by `> +0.003` LL).
  - If neutral/worse (e.g. because `FRK4` inside Event-Simplex + PL e1 already captures the signal while letting XGB retain seat-level covariates), keep `"0"` and ship only the `2022-QLD` parser + runtime guard fix!
- **Secondary diagnostic:** Check live NSW 2027 impact (`5,000` sims dry-run) on `Penrith`, `Camden`, `Monaro`, `Holsworthy`, `Terrigal`, `Winston Hills`, `Drummoyne`, `Epping`, and statewide seat totals.

## 4. RESULT (2026-12-27) — REFUSED (Kept OFF `"0"`; `2022-QLD` Parser + Runtime Guard Retained)

Paired AEF-8 screen (`768` seats, `2,000` sims, same seed, `scripts/quick_arm.R "AUSPOL_ONP_FLOW_SENATE_OWN=1"`, code `tf90d2d3xefa4b884`):

| Election | Seats | Baseline LL | Arm (`OWN=1`) LL | Delta LL | Max Prob Diff |
|---|---:|---:|---:|---:|---:|
| `fed2025` | 150 | 0.2981 | 0.2865 | **-0.0116** | 0.0750 |
| `qld2024` | 93 | 0.2658 | 0.2634 | **-0.0025** | 0.0360 |
| `nsw2023` | 93 | 0.1704 | 0.1700 | -0.0004 | 0.0090 |
| `vic2022` | 88 | 0.2450 | 0.2450 | +0.0001 | 0.0050 |
| `wa2025` | 59 | 0.1748 | 0.1751 | +0.0003 | 0.0230 |
| `fed2022` | 151 | 0.1918 | 0.1934 | +0.0016 | 0.0525 |
| `vic2026` | 87 | 0.5269 | 0.5312 | **+0.0043** | 0.1485 |
| `sa2026` | 47 | 0.2396 | 0.2475 | **+0.0079** | 0.0835 |
| **Pooled AEF-8** | **768** | **0.2646** | **0.2633** | **-0.0013 (SE 0.0024)** | — |

- **Verdict:** **REFUSED.** Pooled delta (`-0.0013`, SE `0.0024`) is within 1 SE, wins only `3/8` elections (driven entirely by `fed2025`), and breaches the pre-registered `> +0.003` single-election guard on **both** `sa2026` (`+0.0079`) and `vic2026` (`+0.0043`).
- **Mechanism:** The shipped flow blend already incorporates `FRK4` (`sen_own = 4` inside Plackett-Luce `e1` + Event-Simplex CE), pushing live `nsw2027` `ONP|ALP+LNP` to `78.0%` Coalition while allowing XGBoost to preserve seat-level covariates. Hard-anchoring `ONP`-excluded cells to federal Senate ballots overshoots collapsing state Oppositions (`sa2026`: `fed2025 SA` Senate `81.5%` vs actual SA House `68.9%`) and overrides seat-level signal in `vic2026`.
- **Kept:** `AUSPOL_ONP_FLOW_SENATE_OWN = "0"` (byte-identical when off) + the **real `2022-QLD` Senate `Queensland Greens` bug fix** (`scripts/senate_four_order.py` regex fix + per-state party presence guards in `senate_cond_rates()` and `senate_onp_own_rates()` so a missing/unparsed party never reads as `0%` or `100%`).

