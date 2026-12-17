# Victoria 2026 Final 88-Seat Forecast Benchmark (`i1214vs`)

> **Scored:** 17 December 2026 against the official final VEC results (`20261216_110614`, all **88/88** Legislative Assembly districts declared, `3,899,189` formal votes).
> **Official Result:** Coalition **74** (Liberal 63, Nationals 11) · Greens **9** · Labor **3** · One Nation **2** · Independent **0**.
> **Reproducible scorer:** [score_benchmarks_vic2026.R](../../scripts/score_benchmarks_vic2026.R) (`--results=docs/benchmarks/vic2026/vic2026-declared-results.csv`) and [score_vic2026_final_benchmark.py](../../scripts/score_vic2026_final_benchmark.py) ([JSON output](../benchmarks/vic2026/vic2026-final-benchmark-2026-12-17.json)).

---

## 1. Pre-Registered Comparison of Record (Fri 27 Nov 2026 Freeze — 88/88 Seats)

Every rule follows [external-benchmark-vic2026-2026-10-20.md](../plans/external-benchmark-vic2026-2026-10-20.md) verbatim (lower log-loss and Brier are better; zero seats hit the `1e-6` clamp floor).

| Source | Seats Called Right | Log Loss | Brier | Paired Δ LL vs Ours (SE)* | Called Seats (LNP / ALP / GRN / ONP / IND) |
|---|---:|---:|---:|---:|---|
| **Actual VEC Final** | **88/88** | — | — | — | **74 / 3 / 9 / 2 / 0** |
| **Poliwave** | **71/88** | **0.4964** | **0.1568** | `-0.2582` (`0.0664`) | 66 / 13 / 6 / 3 / 0 |
| **AE Forecasts** | 68/88 | 0.5873 | 0.1926 | `-0.1673` (`0.0568`) | 63 / 18 / 6 / 1 / 0 |
| **Sportsbet** | 60/88 | 0.5994 | 0.2055 | `-0.1553` (`0.0507`) | 51 / 22 / 6 / 9 / 0 |
| **Betfair** *(10 seats)* | 7/9 (1 tie) | 0.6036 | 0.2170 | `-0.6142` (`0.2772`) | 6 / 0 / 2 / 1 / 0 |
| **TAB** | 62/88 | 0.6254 | 0.2089 | `-0.1293` (`0.0550`) | 52 / 21 / 7 / 8 / 0 |
| **Global Election Sim (GES)** | 69/88 | — | — | — | 64 / 5 / 8 / 10 / 1 |
| **In The Game (Ours)** | **52/88** | **0.7547** | **0.2633** | `0.0000` | 44 / 25 / 5 / 14 / 0 |
| **Jago-Ours** | 59/88 | — | — | — | 52 / 29 / 6 / 1 / 0 |
| **First Preference** | 57/88 | 0.7858 | 0.2664 | `+0.0311` (`0.0684`) | 49 / 25 / 7 / 6 / 1 |
| **The Swing Is On** | 58/88 | 0.8440 | 0.2877 | `+0.0893` (`0.0621`) | 50 / 24 / 6 / 8 / 0 |

*\*Per-seat SE treats 88 seats as independent; because all 88 seats share one statewide polling miss, SE overstates precision.*

---

## 2. Polling-Day Pre-Close Freeze (Sat 28 Nov 3:35pm — 88/88 Seats)

Includes BludgerTrack and the 1 Dec after-the-fact single-switch counterfactual (`AUSPOL_ONP_FLOW_SENATE=1`: replacing our 50/50 Coalition-vs-ONP preference flow with 2025 Senate ballot flows, using strictly pre-election data and keeping primaries untouched).

| Source | Seats Called Right | Log Loss | Brier | Called Seats (LNP / ALP / GRN / ONP / IND) |
|---|---:|---:|---:|---|
| **Actual VEC Final** | **88/88** | — | — | **74 / 3 / 9 / 2 / 0** |
| **Sportsbet** | 68/88 | **0.4945** | 0.1606 | 57 / 14 / 7 / 10 / 0 |
| **Poliwave** | 71/88 | 0.4964 | **0.1568** | 66 / 13 / 6 / 3 / 0 |
| **TAB** | 70/88 | 0.5108 | 0.1635 | 59 / 13 / 7 / 9 / 0 |
| **AE Forecasts** | 71/88 | 0.5575 | 0.1761 | 66 / 15 / 6 / 1 / 0 |
| **In The Game (2025 Senate ONP flow rerun)** | **62/88** | **0.6426** | **0.2178** | 58 / 23 / 5 / **2** / 0 |
| **In The Game (published)** | 53/88 | 0.7467 | 0.2607 | 45 / 24 / 5 / 14 / 0 |
| **First Preference** | 57/88 | 0.7858 | 0.2664 | 49 / 25 / 7 / 6 / 1 |
| **The Swing Is On** | 57/88 | 0.8541 | 0.2904 | 49 / 24 / 6 / 9 / 0 |
| **Betfair** *(20 seats)* | 14/20 | 1.1074 | 0.1886 | 14 / 3 / 1 / 2 / 0 |
| **Global Election Sim (GES)** | **73/88** | — | — | 67 / 6 / 9 / 6 / 0 |
| **BludgerTrack (Poll Bludger)** | 60/88 | — | — | 52 / 22 / 3 / 11 / 0 |
| **Jago-Ours** | 59/88 | — | — | 52 / 29 / 6 / 1 / 0 |

---

## 3. Official Final Statewide Vote & Miss Decomposition

| Party Class | 2022 Final FP | 2026 Final FP | Statewide Swing |
|---|---:|---:|---:|
| **Coalition (`LNP`)** | `34.59%` | `35.66%` | `+1.07pp` |
| **One Nation (`ONP`)** | `0.22%` | `20.38%` | **`+20.15pp`** |
| **Labor (`ALP`)** | `37.01%` | `18.03%` | **`-18.98pp`** |
| **Greens (`GRN`)** | `11.43%` | `14.75%` | `+3.31pp` |
| **Other (`OTH`)** | `4.76%` | `5.71%` | `+0.95pp` |
| **Independent (`IND`)** | `5.46%` | `3.42%` | `-2.04pp` |
| **Other Right (`OTH_RIGHT`)** | `6.53%` | `2.06%` | `-4.46pp` |

### Why Our Published Forecast Missed 35/88 Seats
1. **Statewide Labor collapse (`21 of 35` misses = `60%`):** `15` seats called `ALP` won by `LNP`, `5` called `ALP` won by `GRN` (including `Broadmeadows`, `LL=4.386`, and `Williamstown`, `LL=2.315`), and `1` called `ALP` won by `ONP`. Statewide polls lagged the final week collapse to `18.03%`; Poliwave, AE Forecasts, and late polling-day Sportsbet/TAB odds moved faster toward the final-week trend.
2. **50/50 Coalition-vs-ONP preference flow assumption (`13 of 35` misses = `37%`):** `13` seats called `ONP` won by `LNP` (led by `Narre Warren North`, `LL=3.993`). Replacing **only** that single flow assumption with 2025 Senate ballots (`AUSPOL_ONP_FLOW_SENATE`) cuts log-loss by **`-0.1041`** (`0.7467 → 0.6426`), adds **`+9` correct calls** (`53 → 62/88`), hits ONP seats **exactly (`2` vs `2`)**, and achieves `5.46pp` 2CP MAE (`12.48pp` margin RMSE) across all 88 final districts.
3. **Only 1 other miss (`1 of 35`):** `Prahran` (`pred GRN 89.5%` vs actual `LNP 8.9%`).

### Key Takeaways Baked Into NSW 2027 (13 March 2027)
- **Preference flows for emerging minor-right challengers:** Never default to 50/50 flows against Coalition/Labor when recent Senate/Legislative Council ballot data shows strong asymmetric preference leakage (and NSW's OPV exhaustion model is already live-tested at `48.1%` median exhaustion in `night_replay_nswec.R`).
- **Late-campaign poll responsiveness:** Weight late-window polls and market-implied drift cleanly when a sitting government is in steep late-campaign decline (note how Sportsbet jumped from `60/88` on 27 Nov to `68/88` and `0.4945` LL on polling-day afternoon!).
