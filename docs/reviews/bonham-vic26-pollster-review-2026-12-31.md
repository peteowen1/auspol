# Dr Kevin Bonham — Victoria 2026 Final Pollster Accuracy Review

> **Source:** [Victoria 2026 Final Lower House Results & Polling Review](https://kevinbonham.blogspot.com/2026/12/victoria-2026-final-lower-house-results.html) (Dr Kevin Bonham, Dec 2026; surfaced via [@AnalyseDis](https://x.com/AnalyseDis/status/2136606479209869587)).
> **Companion doc:** [vic2026-final-benchmark-2026-12-17.md](vic2026-final-benchmark-2026-12-17.md) (our 88-seat forecast benchmark).
> **Purpose:** Preserve exact final-poll primary & 2PP accuracy metrics by pollster as a reference prior ahead of **NSW 2027 (13 March 2027)** and future federal/state poll-house weighting audits.

---

## 1. Final Statewide Polls vs Official Vic 2026 Result

Bonham scores each pollster's final statewide release on primary error (`Ave` = mean absolute primary error across ALP, L-NP, GRN, ON, Other; `RMSQ` = root-mean-square primary error) and 2PP-inclusive error (`Ave2`, `RMSQ2`), downweighting classic Coalition-vs-Labor 2PP from 50% to **25%** because Labor finished third behind the Greens. Lighthouse received a 1-point penalty on `Ave2`/`RMSQ2` for publishing no 2PP.

| Pollster | Fieldwork | Sample | ALP | L-NP | GRN | ON | Other | 2PP (L-NP) | Ave | RMSQ | Ave2 | RMSQ2 |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **YouGov** | 6–23 Nov | 3,890 | 20.0 | 31.0 | 16.0 | 21.0 | 12.0 | 58.0 | **1.71** | 2.21 | **2.02** | **2.40** |
| **Newspoll** | 20–25 Nov | 1,506 | 20.0 | 33.0 | 17.0 | 18.0 | 12.0 | 57.5 | 1.90 | **2.00** | 2.29 | 2.41 |
| **Freshwater** | 23–26 Nov | 1,026 | 21.0 | **34.0** | 15.0 | 23.0 | 7.0 | 58.0 | 2.24 | 2.68 | 2.42 | 2.74 |
| **Resolve** | 20–23 Nov | 1,000 | 20.0 | 31.0 | 13.0 | 25.0 | **11.0** | **59.0** | 2.64 | 3.08 | 2.47 | 2.86 |
| **Redbridge/Accent** | 13–20 Nov | 1,507 | 22.0 | 33.0 | **15.0** | 23.0 | 7.0 | 58.0 | 2.64 | 3.05 | 2.72 | 3.03 |
| **DemosAU** | 21–25 Nov | 2,092 | **19.0** | **34.0** | 16.0 | 16.0 | 15.0 | 55.0 | 2.30 | 2.74 | 3.21 | 3.73 |
| **Morgan** | 18–19 Nov | 1,563 | 22.5 | 31.0 | 13.0 | **20.0** | 13.5 | 55.0 | 2.71 | 3.11 | 3.52 | 3.95 |
| **Agenda C/Antenna** | 10–18 Nov | 1,772 | 25.0 | 33.0 | 11.0 | 24.0 | 7.0 | **59.0** | 4.24 | 4.52 | 3.67 | 4.08 |
| **Lighthouse** | 9–22 Nov | 1,200 | 22.0 | 28.0 | 15.0 | 26.0 | 9.0 | NR | 3.84 | 4.59 | 4.84 | 5.59 |
| **Simple Average** | — | — | **21.28** | **32.00** | **14.56** | **21.78** | **10.39** | **57.44** | **1.91** | **2.25** | **2.51** | **2.86** |
| **Actual (Final)** | — | — | **17.93** | **35.28** | **15.03** | **20.47** | **11.29** | **60.95** | — | — | — | — |

*(Note: Unrounded Agenda C Synesis/Antenna 2PP was `59.3`, outright closest on 2PP. Bonham's final actual shares reflect post-Eureka updates and minor-party groupings, within ~0.3pp of our 17 Dec snapshot.)*

---

## 2. Key Empirical Takeaways for `auspol` (NSW 2027 & House-Effect Priors)

1. **Universal correlated directional miss in a landslide:** Every single final poll overestimated Labor (`+1.07` to `+7.07pp`, mean `+3.35pp`), underestimated Coalition (`-1.28` to `-7.28pp`, mean `-3.28pp`), and underestimated Coalition 2PP (`-1.95` to `-5.95pp`, mean `-3.51pp`). Confirming `vic2026-final-benchmark-2026-12-17.md`, this was a **systematic industry-wide miss** (bandwagon + preference shift), not just one rogue pollster.
2. **Equal #1 tier — YouGov & Newspoll:** YouGov led `Ave` (`1.71`), `Ave2` (`2.02`), and `RMSQ2` (`2.40`) — extending its Voice23 → QLD24 → Fed25 → SA26 → Vic26 consistency streak — while Newspoll led `RMSQ` (`2.00`) and had a smaller Coalition primary miss (`33` vs `31`). Caveat: YouGov's statewide table was from its preliminary sample (`n = 3,890`), whereas Simon Jackman's MRP-synthesised statewide figures placed YouGov 3rd/4th. Bonham explicitly moves **YouGov and Newspoll to equal #1** in his federal aggregate weights.
3. **DemosAU is a genuine tail-signal pollster worth keeping in the aggregate:** Despite high `Other` (`15%`, `+3.71pp`) and weak 2PP (`55%`), DemosAU was the **only** pollster to release Labor in the teens (`19%`, plus `18%` in its penultimate poll) and tied Freshwater for closest Coalition primary (`34%`), ranking #3 on primary `Ave` (`2.30`). Do not over-penalise DemosAU's primary-vote signal for its low 2PP assumptions.
4. **Preference-flow regime shift (critical for `auspol` ONP modelling):** One Nation's flow to the Coalition over Labor surged to **~87% at 3CP exclusions** (approaching **~90%** from primary ONP voters) — breaking previous-election preference assumptions. In 4CP exclusions, ONP → Liberal over Greens was ~5pp stronger than in 3CP exclusions, while ALP → Greens over Liberal was ~2pp stronger in 4CP than 3CP.
5. **High-error pollsters on Vic26:** Resolve (`ON +4.53pp`, `L-NP -4.28pp`, though `2PP 59` tied closest), Redbridge/Accent (`ALP +4.07pp`, `Other -4.29pp`), Morgan (`ALP +4.57pp`, `L-NP -4.28pp`, `2PP -5.95pp`), Agenda C/Antenna (`ALP +7.07pp`), and Lighthouse (`L-NP -7.28pp`, `ON +5.53pp`, no 2PP). Note that `nsw2027` currently relies heavily on **Resolve (20 polls)**, **DemosAU (5)**, and **Redbridge (4)** — watch Resolve/Redbridge ONP & Other house effects closely as YouGov/Newspoll/Freshwater enter late in the NSW 2027 campaign.
