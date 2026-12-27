# auspol architecture

How the pieces fit and why they are shaped this way. For the work queue and
measured findings see [docs/NEXT-STEPS.md](docs/NEXT-STEPS.md); for the anchor
model this is built on, [docs/ANCHOR-MODEL.md](docs/ANCHOR-MODEL.md); for a
one-page map of the forecast steps and the rebuild stages, [docs/PIPELINE.md](docs/PIPELINE.md).

## The shape of the thing

```
  anchor clone (external/, gitignored, third-party, hand-maintained)
        │  polls · prior results · preference flows · incumbency
        │  eventual results · seat margins
        ▼
  ┌─────────────┐
  │ load_polls  │  freshness check runs FIRST, before anything is computed
  └──────┬──────┘
         ▼
  ┌─────────────┐   per party, per cycle:
  │  fit_trend  │   latent daily vote share + pollster house effects
  └──────┬──────┘   exact posterior, one sparse Cholesky, no MCMC
         │
         ├──► unfold_others()      One Nation hidden inside "Others" — detected
         │                         arithmetically, imputed, subtracted, iterated
         │
         ├──► derive_tpp()         first preferences → two-party, via flows
         │
         ▼
  ┌─────────────┐   trend says "now"; fundamentals say "usually"
  │ projection  │   weight fitted per horizon on past elections
  └──────┬──────┘   ▲
         │          └── fit_fundamentals()  history alone: previous result,
         │                                  incumbency, federal alignment
         ▼
  ┌─────────────┐   statewide draw + regional block + per-seat residual
  │   seats     │   → distribution of seat counts
  └──────┬──────┘   (two-party only: cannot produce a non-major winner)
         ▼
   build_page.R  →  a self-contained HTML forecast
```

**A second seat path exists and does not feed the page.** The two-party model
above applies a statewide swing to each seat's margin, so a Green, an
independent or One Nation wins with probability exactly zero — not because it
is unlikely but because a two-party margin is the only thing that model knows
about a seat. The candidate-level path runs the count instead:

```
  VEC 2022 per-district pages          ECSA 2026 JSON API
  fetch_preferences_vic.R              fetch_preferences_sa.R
        │  452 exclusions, 76 seats          │  294 exclusions, 47 seats
        │  Greens / independents /           │  the ONLY source of One Nation
        │  minor-right behaviour             │  behaviour — it contested 5 of
        │                                    │  88 Victorian seats in 2022
        └───────────────┬────────────────────┘
                        ▼
              build_flow_matrix()      transfer rates keyed on the excluded
                        │              party AND who is still standing
                        ▼
            simulate_seat_contests()   per seat: exclude lowest, distribute,
                        │              repeat to a final two
                        ▼
              fit_seats_full.R  →  per-seat win probability by party
```

Both fetchers write to `output/`, which is gitignored: neither commission
publishes a licence. So this path **runs locally and not in CI**, and
`fit_seats_full.R` exits with instructions when the data is absent. The three
functions take a plain transfers table and are fully tested without it.

`scripts/run_all.R` runs that whole chain in one command. The stages are *not*
independent: `fit_projection.R` writes the mix table both `fit_seats_full.R` and
`build_page.R` read, so out-of-order runs silently use last time's numbers.

### How one party's seat share actually gets projected

Four steps, run in this order, for one party in one seat:

**1. Pick the starting point (`x`).** Normally `x` is that party's own prior
vote in that seat last time. Exception: if the leading candidate is personally
the same person as last time (`personal_prior_vote()`), and they were not
previously registered for a major party (ALP/LNP/NAT), `x` is *their own*
prior vote instead — even under a different party label then. Philip Donato
held Orange at 49.1% as a Shooter in 2019 and 53.1% as an independent in 2023;
without this, the seat's IND-class prior vote in 2019 is 0%, since nobody was
registered IND there, and his entire personal incumbency would vanish. The
major-party exclusion is deliberate: the one example of a major-party
defector in this data (McBride, MacKillop, LNP 62.3% → IND 14.8%) shows a
defector can lose most of a major party's vote along with the party label,
where a minor-to-minor relabelling (Donato's case) does not behave that way.

The major-party case is now a fitted carry, not an exclusion. A sitting member who leaves a
major party keeps a fraction of their previous personal vote, `discount_mp` from
`fit_defector_discount()` in `R/candidate_returns.R`, fitted on elections before the target
(federal targets get their own shrunk rate, `AUSPOL_DEFECT_BY_LEVEL = "2"`, read inside the same function). The live
forecast fits it every run (the `AUSPOL_LIVE_DEFECT_FIT` block calling `fit_defector_discount()` in `scripts/fit_seats_full.R`); it read
a frozen 0.282 until 2026-10-18, and the fitted value then was 0.313 (the frozen number is
now only the fallback if the fit fails). A minor-to-minor switcher gets the separate
`fit_minor_defector_discount()` rate, passed to the live base and the live xgb feature alike
(`:950-975`). A departed independent's cell is held at a time-forward rate
(`AUSPOL_DEPARTED_SUCCESSOR`, replacing a leaked corpus-wide 0.38), and a major's departed or
present seat gets its own slope (`AUSPOL_MAJOR_DEPARTED`, `AUSPOL_MAJOR_SLOPE`).

**2. Swing it by the statewide trend** (`dev_slope()`):
```
base = level_now + slope × (x − level_prev)
```
`level_prev`/`level_now` are that party's statewide vote last time / this
time. `slope` controls how much of the seat's individual deviation from the
statewide figure is assumed to persist — near 1 keeps the seat's quirk intact,
near 0 shrinks it to the statewide average. `slope` is 0.907 when the same
candidate is personally returning, 0.326 for a fresh face, or 1.0 (uniform
swing, no penalty) when the salience screen (`salience_permit_for()`,
`screened_slopes()`) judges a fresh face as a plausible emergence rather than
a no-hoper. Sitting members take their own slope tier (`AUSPOL_MP_SLOPE`,
the `.MP_SLOPE` block in `scripts/fit_seats_full.R`), and since 2026-10-14 that table and the minor-defector
carry are fitted on earlier elections only, shrunk toward a structural prior until 2026-10-30. Since then
(`AUSPOL_MP_SLOPE_POOL = "1"`, shipped) the sitting-member table is read from `output/mp-slope-pooled.csv`: each
class partially pooled toward the all-class member slope, not toward a structural prior. The minor-defector carry is unchanged
(`AUSPOL_MP_SLOPE_TF`, `AUSPOL_CONSERVE_TF`, `AUSPOL_CONSERVE_SHRINK_K = "3"`, which replaced an
8-case cliff).

**3. Pull toward a typical emergence, weighted by how likely one looks**
(`surge_blend_estimate()`):
```
final = (1 − p_hat) × base + p_hat × surge_mu
```
`p_hat` comes from a SEPARATE model (`surge_hazard_for()`) — a ridge-penalised
logistic regression on salience (search-interest jump, percentile-ranked
within its own election), prior vote and party class, fitted only on the
GOVERNED population (`governed_population()`: low prior vote, not a surging
class, not personally returning — which excludes a declining incumbent like
Adam Bandt by construction, not by tuning). `surge_mu` is the mean share of
past governed candidates who *did* emerge (~35%, from 9 known cases across 5
elections). At `p_hat` near 0 this step does nothing; the closer to 1, the
more the estimate is pulled toward that ~35%. No class counts as "surging" in the
salience screen (`AUSPOL_SURGE_SOURCE = "none"`, `R/party_surge.R:95`, decided 2026-10-16
because the "surging" flag had been computed from the election's own swing). The same hazard
feeds the xgb primary model as the feature `surge_h`; since 2026-10-18 that feature is built
only from canon elections strictly before each training election (`AUSPOL_SURGE_H_TF`,
the `SURGE_H_TF` loop over `SAL_PAIRS` in `scripts/fit_xgb_primary_v6.R`), where it had been leave-one-out and so let fed2016
learn from fed2022 and sa2026.

**4. Renormalise every party in the seat to sum to 100%.**

**This is a patchwork, not one framework, and it shows.** Step 2's slope is a
multiplier bolted onto a linear vote-share formula; step 1 is a hard override
of that formula's input in raw percentage points; step 3 is a linear blend
using the OUTPUT of a genuinely different model (a logistic regression, which
is properly additive on the logit scale) as a blend weight applied back in raw
percentage-point space. Three signals — personal incumbency, defection type,
salience — arrived as three separate bespoke mechanisms discovered one at a
time (2026-08-27/28), not as three terms in one coherent model. That is
mechanically why fixing the salience gap did not also fix the party-defection
gap: they live in structurally different code, and any new signal needs its
own bespoke wiring rather than one more coefficient in an existing sum.

**The actual fix is B2 (compositional/softmax shares)**, already named as the
next structural priority once B1 (full candidate-level rows) was sized and
found not to justify its cost
(`docs/archive/reviews/b1-sizing-2026-08-27.md`). A proper multinomial/softmax model
would put every party's seat share on one additive-logit scale, the way
`surge_hazard_for()` already does for its own probability — at which point
personal incumbency, defection type and salience are each just a coefficient
in the same linear predictor, and a new signal is "add a term" rather than
"invent a new mechanism."

## What the simulator actually does, end to end

Written 2026-09-11 because nobody could hold it in their head — Pete asked
"what are all the steps" and was surprised the insurgency surge was still in.
It is, and it is on. Read this before adding another mechanism.

### Part A — building the inputs (`fit_seats_full.R`, once)

**The numbers below are a grouping, NOT execution order.** Re-read against the file
2026-10-19. Execution order is: 1-3, 9, 5-7, 8 (the post-xgb corrections), then 4, then 10.
The statewide draws (step 4) are built AFTER the whole `shares` chain, because `sw_draws`
and `shares` are different objects that never touch until `simulate_seat_contests()`.

| # | step | where |
|---|---|---|
| 1 | flow table from the previous election's transfers | `:265` |
| 2 | baseline per-seat primaries (`mat22`), normalised; by-election winners take the sitting level (`byelection_prior`) | `:335`, `:1023` |
| 3 | statewide level: trend, anchored to the projection (the `LL1` block in `fit_seats_full.R`), then pulled toward a 7-day-half-life average (`AUSPOL_LEVEL_RECENT_HALFLIFE`, default 7 since 2026-12-18, was 10 from 2026-12-08) of recent polls plus federal polls' state breakdowns at weight 0.15 (`level_recent_apply()` in `R/level_recent.R`, called from the `LR2` block of `fit_seats_full.R`) | `:373-640` |
| 4 | statewide projection → `sw_draws`, one vector per draw, independent across parties (`AUSPOL_PARTY_COR = "off"`) with sd `sqrt(trend_sd^2 + 2.419^2)` | `:1481-1620` (sd at `:572`, draws `:1559-1569`) |
| 5 | apply the swing per seat via the dev slopes | `:1186-1267` |
| 6 | One Nation written over the swung value from a concentration ratio (CV 0.365) | `:814-823`, `:1308-1325` |
| 7 | **xgb primary model replaces every seat's primaries** (`xgb_primary_predict_live`), served the per-class level it trained on (`AUSPOL_LIVE_LEVEL_SPLIT`) and the raw prior-election matrix (`AUSPOL_LIVE_SEATPREV_RAW`) | `:1361-1383` |
| 8 | post-xgb corrections, in order: independent's own record (`ind_person`), WA seat-swing nudge, **seat-poll blend**, demographic residual, leader-seat bonus, departed-member blend, salience point blend, nomination zeroing | `:1396-1475` |
| 9 | surge hazard → per-seat `surge_h`, `surge_mu`, `surge_sd`, `surge_party` | `:1105-1137` |
| 10 | xgb flow override (time-forward trees `tf2`) then the how-to-vote card order → per-seat `conditional_override` | `:1767-1777` |
| 11 | per-cell seat sd: level form, widened by seat size and seat composition, then re-derived net of the statewide draws; empirical error quantiles per class; Liberal/National split | `:1780-1792` |

**The seat-poll blend (step 8).** Each polled (seat, class) cell is pulled toward its poll
average by `v / (v + 1/P + t2)` (`seat_poll_blend_apply()`, `R/seat_poll_blend.R`; the weight itself is `wvec <- v / (v + 1 / tb$wsum + t2)` inside that function). `P` is the sum over that
cell's polls of recency x precision: a weight `0.5^(days/H)` (half-life `H`, prior 60 days,
fitted on earlier elections; the old 90-day window is gone) divided by sampling variance
plus a non-sampling floor for the poll's method group (mrp, independent direct, stake-holder
direct, opt-in link; one firm's polls in a cell count once). `v` is our own model's error
variance for the class, fitted on every earlier seat-class cell, scaled by predicted size and
(for independents) by the campaign rise in search interest. `t2` is an election-wide miss
all seat polls share. A poll votes only on classes it names in full, and an MRP never votes
on an independent's cell. All of it is time-forward; the priors are in `docs/CONSTANTS.md`.
Polled-seat log loss fell 0.0136 (SE 0.0021) when this shipped (2026-10-18, arm H).

**The seat sd (step 11).** Per cell it is `level_sd` (1.10 + 8.67 sqrt(p(1-p))), widened by
a factor fitted on earlier elections for small seats (`AUSPOL_SIZE_SD`, `R/size_sd.R`) and for
seats with large non-major shares (`AUSPOL_COMPOSITION_SD`). Then, because `level_sd` was
fitted net of a flat 1.5-point statewide piece while the live draws are about 2.6 points for
the majors, the statewide miss was counted about twice. `harness_sw_net_sd()`
(in `R/forecast_statewide.R`, called in `fit_seats_full.R` under the `AUSPOL_SW_NET_LIVE` block, `AUSPOL_SW_NET_LIVE = "1"`,
shipped 2026-10-19) lowers each cell's sd so the total is what `level_sd` was fitted to,
never below half the original sd. The state and federal harnesses do the same
(`AUSPOL_HARNESS_SW_DRAWS = "net"`, so a backtest scores the spread the live forecast ships).

### Part B — the per-draw loop (`src/seat_sim_core.cpp`, x `n_sims`)

One statewide shift per draw (`:150-165`; the draws from step 4 are passed in as
`statewide_draws`), then per seat:

1. **statewide shift**, taken from the draws (independent across parties since 2026-10-16)
2. **seat noise**: `v = base + shift + e`, clamped at 0 (`:169-189`). `e` is
   `sd_cell * z`, where `z` is drawn from that class's empirical standardised-error
   quantiles (201 quantiles from earlier elections, `AUSPOL_ERROR_DIST = "1"`, shipped
   2026-10-17: heavy tails, a right skew for the candidate classes, width unchanged); it falls back to
   `rnorm(0, sd_cell)` when a target has too little history
3. **breakout mixture** (off), then **insurgency surge** (`:223`): with probability `surge_h[i]`,
   add `N(surge_mu, surge_sd)` to the recipient and scale the others down
4. **Liberal and National as two candidates** (`:252`, `AUSPOL_COALITION_SPLIT = "1"`,
   shipped 2026-10-17): the combined Coalition cell is split by a Beta draw around the seat's
   previous split before the count, with its own random stream
5. **eliminations**: exclude the lowest, distribute by conditional flow, looking
   up per-seat override → shared table → seat-specific → pooled
6. **winner** = higher of the last two; TCP recorded (`:406-421`)
7. **calibration shrink**: with probability `shrink` (0.01), replace the winner with a
   uniform pick among the alive (`:422`)

### The naming trap that caused the confusion

**Since 2026-10-31 the surge IS off**: `AUSPOL_SALIENCE_SURGE_V2 = "0"`
(`docs/archive/plans/prereg-surge-off-2026-10-31.md`), so the flat `AUSPOL_SURGE_H = "0"` is the
live value and no draw surges. Before that, `AUSPOL_SURGE_H = "0"` looked off but was
only the FLAT FALLBACK: the per-seat hazard came from `AUSPOL_SALIENCE_SURGE_V2` and
**overwrote `surge_arg` in `fit_seats_full.R`** (`surge_arg <- unname(v)`, inside the
`if (.surge_v2_on)` block). Also off: `AUSPOL_IND_SALIENCE`,
`AUSPOL_INSURGENCY_SHRINK`, `AUSPOL_SALIENCE_EXPECTED`, `AUSPOL_SALIENCE_EXP_SD`
and the retired two-party `simulate_seats()`.

### The two-step is stacking, and it is load-bearing — do not "simplify" it

The obvious objection is that steps 5-6 compute primaries the classical way and
step 7 throws them away. They do not. **`pred_share` — the classical
pipeline's own output — is the FIRST feature of the xgb primary model**, and
`cond_rate`/`pool_rate` are 87% of the flow model's gain. xgb learns a
correction on top, it does not replace.

Measured 2026-09-11 rather than assumed: setting `AUSPOL_ONP_CV` from 0.365 to
0.15 moves the published One Nation median from **8 seats to 1**, entirely
through `pred_share`. The classical path is live.

### Where it IS Frankenstein: three mechanisms for one problem

The mean is set in many places (5, 6, 7, and the eight post-xgb corrections in 8). The
uncertainty is set in nine (statewide draws, `level_sd`, the size and composition widenings,
the error shape, the net-out, surge, `flow_sd`, `shrink`). Two of the five exist
only because another was wrong:

- **`level_sd`** is a global curve, so it cannot reach an emergence. For IND
  predicted at 10-15%: actual p10 2.0, p50 10.1, p90 26.3, 12.1% above 25% —
  against an assumed sd of 3.70, which puts a 30% outcome 5.4 sd away.
- **`surge`** was bolted on to reach that tail, and its hazard does not fire:
  `surge_h <= 0.05` on **184 of 201** historical emergences.
- **`shrink`** is not a model of anything. It is a 1% coin toss that caps every
  seat at 99.5%, applied AFTER the count where nothing can distinguish
  "genuinely 99.9%" from "we do not model this".

**`shrink` is the tell, and it gives the redesign a falsifiable prediction: if
the per-cell variance is specified correctly, the best `shrink` should go to
zero.** It is 0.01 today, and 0.00 costs 0.0235 concentrated in fed2013 — an
emergence-heavy pair. That is what a patch for a missing tail looks like.

### Suspected double count, gated so it can be measured

Step 8 sets the mean to `(1 - p_hat) * base + p_hat * surge_mu`. Step B3 then
ALSO adds `N(surge_mu, surge_sd)` with probability `surge_h`. Both derive from
the same hazard fit. From a base of 5 with p = 0.1 and `surge_mu` = 15.6:

| | expected share |
|---|---|
| blend only | 5 + 10.6p |
| draw only | 5 + 15.6p |
| **both, as shipped** | **5 + 26.2p** |

`p_hat` is per seat-PARTY and `surge_h` per SEAT, so they are not obviously the
same quantity — which is why `AUSPOL_SALIENCE_BLEND` was added (default `"1"`,
the existing behaviour) to settle it by measurement rather than argument.

### MEASURED 2026-09-11: the double count is REAL, and removing it makes things WORSE

**The mechanism is confirmed.** `surge_h` is the per-seat maximum of `p_hat` —
correlation 0.984 on fed2022 and 0.991 on nsw2019, with identical maxima. One
hazard fit drives both effects. And it is larger than the function signature
suggests: `surge_mu` is fitted per election, not the 15.6 default, and fed2022
gives **35.1** with sd 12.8.

**And the arm still refuses.** `AUSPOL_SALIENCE_BLEND=0` over 9 pairs:

| | mean change | better in |
|---|---|---|
| as measured | −0.0034 | 5 of 9 |
| **excluding one floor seat** | **+0.0029** | **4 of 9** |

The apparent gain was **one seat**. Barwon in nsw2019 went 0.0000 → 0.0002
across the `eps = 1e-6` floor, worth −5.298 on its own against a total of
−4.799 across all 93 seats — **114% of the change from the top three seats**.
Excluding Barwon, nsw2019 gets *worse* by 0.0054, and removing the blend also
costs fed2013 +0.0094 and fed2022 +0.0096, the two most emergence-heavy
federal pairs.

**Read this correctly.** The double count is real arithmetic, and the model is
nonetheless better with it than without, because the underlying under-prediction
of emergences is larger than the over-counting. The blend is a **third patch on
the same missing tail**, alongside `surge` and `shrink`.

So it joins them in the falsifiable prediction: **if the per-cell variance is
specified correctly, `AUSPOL_SALIENCE_BLEND=0` should become the better arm.**
Do not remove it before then — that would strip a compensation while leaving
the defect it compensates for.

This is also the third time in this repo that a pooled log-loss gain turned out
to be one seat crossing the floor. Check the per-seat breakdown before believing
any of them.

### The target architecture

Two stages, not ten:

1. **One model emits a predictive DISTRIBUTION per (seat, party)**, not a point.
   Everything now hard-coded as its own step becomes a feature — the classical
   baseline (keep the stacking), the statewide projection, incumbency, ONP
   concentration, salience. The output is a mixture: P(ordinary), P(surge), and
   the parameters of each, which is the shape the data actually shows.
2. **The simulator samples that distribution**, applies the correlated
   statewide shock, and runs the preference count. Nothing else — no
   `level_sd`, no bolted-on surge, no `shrink`.

The preference side stays as it is; table → xgb override → elimination loop is
already clean.

What this buys is legibility, not elegance: one place the mean lives, one place
the uncertainty lives. The double count above could sit unnoticed precisely
because neither is true today.

**Do NOT attempt this as one rewrite.** Every layer was added for a measured
reason and a big-bang would lose those without a way to tell which. Subtract one
layer at a time, measuring each. The pre-registered variance work
(`docs/archive/plans/prereg-xgb-surge-parameters-2026-09-11.md`) is the first
subtraction, because if it lands then `surge` and `shrink` both become
removable.

## Load-bearing decisions

**The posterior is exact, not sampled.** Every term in the trend model is
Gaussian, so the whole thing is one sparse linear solve. The anchor's Stan
implementation of the same model takes one to four hours per election; this
takes seconds. That is what makes it affordable to refit the trend at five
horizons for every past election, which is what the projection stage needs to
be honest.

**Fat tails did not require giving that up.** A Student-t likelihood is a scale
mixture of normals, so robustness is a reweighting of the same exact solve
(`fit_trend(nu =)`). It is implemented, tested, and off by default because it
measurably did not help.

**Hyperparameters are estimated, not chosen.** Observation noise and walk size
come from maximising the exact marginal likelihood — pooled across completed
cycles, then re-estimated per cycle and shrunk back. A party's volatility
belongs to the cycle, not to its whole history: One Nation federally needed a
walk 4.9× the pooled value.

**Model scale is per party, decided by evidence.** Vote shares are modelled in
logit or in raw points, whichever the comparable log evidence prefers. Comparing
across scales requires the transform's log Jacobian; without it the two numbers
are densities in different units.

**Everything downstream reads shares, not the model scale.** `fit_trend()`
back-transforms before returning, so `derive_tpp()`, `plot_trends()` and the
seat model never need to know which scale was used. That seam is why adding the
logit scale did not touch them.

## Where the guards are

The unusual thing about this codebase is not the model, it is the checking.
Nearly every real bug found while building it produced *plausible output* and
was caught only against a number someone already knew.

- **Pre-registered checks live in the fit scripts**, not the package, and halt
  the pipeline. **This list is the codes each script actually EMITS**, which
  is what `run_all.R`'s uniqueness guard can see — not the codes its header
  comment pre-registered, which in several scripts were later restated under
  different labels:

  | Script | Emits |
  |---|---|
  | `fit_vic.R` | `F1`, `L2`, `L3`, `L3a`, `L4a`–`L4c`, `V5` |
  | `fit_federal.R` | `A1`–`A4` (plus `A2b`, `A3b`), `FF1`, `FL1`–`FL3`, `FL3a`, `FL4a`–`FL4c`, `FO1` |
  | `fit_nsw.R` | `N1`–`N3`, `NF1`, `NL2`, `NL3`†, `NL3a`, `NL4a`–`NL4c` |
  | `fit_projection.R` | `P1`–`P4`, `B1` |
  | `fit_seats.R` (retired, not a `run_all.R` stage) | `S1`–`S4`, `R1`–`R3` |
  | `fit_seats_full.R` | `S5`, `S7`‡ |
  | `fit_scorecard.R` | `C1`–`C3`, `PLC1` |

  † **`NL3` reports rather than halting at the check**, like `fit_vic.R`'s
  `L3`. Both write a marker (`output/NL3-BREACH.txt`,
  `output/L3-BREACH.txt` — deliberately separate files) and `run_all.R` exits
  non-zero on either; `fit_nsw.R` also exits non-zero itself, at the very end,
  after its output is written. NSW 2027's One Nation breaches at 5.15 on three
  polls, and two pre-registered experiments aborted on whether that is the fit
  or the check — see `docs/archive/plans/prereg-poll-tracking-bound-scaling.md`.
  Neither `POLL_TRACKING_BOUND` nor `min_polls` may be moved to clear it.
  Every other check in both scripts still halts where it fires.

  ‡ **`S7` is `L3` applied to the fit that actually publishes**, added
  2026-09-14. `poll_tracking_check()` had been wired into every fit script
  *except* `fit_seats_full.R` — and those three fit with
  `sigmas = "per_cycle"`, while the published call takes the defaults. So a
  green `L3` asserted on a model this repo does not ship. The two are not
  interchangeable: they give different answers for the same party on the same
  polls, and on data four weeks stale they sat on **opposite sides of the
  bound** — One Nation 2.44 points off its polls in the fit `L3` checks against
  **2.85 in the fit that ships**. On current data it is 2.44 against 2.47, both
  inside. Which side of 2.5 the published fit lands on is decided by a couple
  of polls, so "`L3` is green" has never been evidence about it. Like `L3` it
  reports rather than halting, writes `output/S7-BREACH.txt` (a third,
  separate marker), and `run_all.R` exits non-zero after the page is built.
  It also fires on a party `dropped` from the published fit for falling under
  `min_polls`, which nothing else on that path would notice — the published
  path never calls `refold_unfitted()`, so a dropped party simply vanishes.
  Victoria 2026 did exactly this at 6–7 One Nation polls.

  **`S7-BREACH.txt` is written on EVERY run and carries a provenance header**,
  `#run <timestamp> default_run=<TRUE|FALSE>`, which `L3-BREACH.txt` and
  `NL3-BREACH.txt` do not. Two review findings forced it, and both are worth
  knowing before copying this pattern:

  - **A marker with two states cannot describe three.** Gating the write on
    `default_run` (every `AUSPOL_*` at its published value *and* no output
    suffix) while `run_all.R` gated the read on `!quick` left a full run with
    `AUSPOL_OUT_SUFFIX` set neither refreshing nor clearing the file — so a
    previous run's verdict was reported as the current one's. Writing
    unconditionally instead would report a diagnostic arm's breach as a breach
    on the published forecast; unlinking unconditionally but writing only when
    default would let a diagnostic run *erase* a real breach and go green. The
    header removes the ambiguity: a missing file means the stage never got
    here, which is distinguishable from "ran and was clean".
  - **`S7`'s read is deliberately NOT gated on `quick`, the opposite of
    `NL3`.** `NL3`'s gate is right because `fit_nsw.R` validates a cycle nobody
    publishes. `build_page.R` is **not** a `slow` stage, so `--quick` skips
    `fit_seats_full.R` **and still republishes the page** from the seat-probs
    already on disk — the very files `S7`'s marker describes. Gating the read
    on `quick` therefore republished a breaching page and exited 0 with no
    message anywhere. The marker applies whenever the page was built, not
    whenever the stage ran.

  `S7` is also wrapped in `tryCatch`, and a check that throws is written into
  the marker as a breach line. This stage publishes, so a crashing check would
  take the page down for exactly the reason the report-don't-halt design says
  it must not — and treating "the check could not run" as a pass would be the
  silent failure `S7` exists to catch, arriving through `S7`.

  The version of this table before 2026-08-18 listed `fit_vic.R` as `V1`–`V5`,
  `fit_federal.R` as including `H1`–`H4`, and `fit_projection.R` as `B1`–`B3`.
  **None of `V1`–`V4`, `H1`–`H4`, `B2` or `B3` is emitted by any script.** They
  are pre-registrations recorded in the script headers, and the header of
  `fit_vic.R` explains why `V1`/`V3` were restated. A registry listing codes
  that do not exist, while omitting `FF1`, `FO1` and `N1`–`N3` that do, cannot
  serve as the hand-check backstop it exists to be. Open question, not settled
  here: whether the `V`/`H`/`B` pre-registrations still run under other names
  or were dropped.

  The **G codes are the registry worth writing down**, because they are spread
  across scripts that are not all pipeline stages, and `run_all.R`'s clash
  detector only sees the stages:

  | Code | Where | In the pipeline? |
  |---|---|---|
  | G1 | `build_page.R` — the page's blocks all drew | yes |
  | G2 | `build_page.R` — ONP flow against an independent trend fit | yes |
  | G3 | `backtest_flows.R` — the adopted flow estimator still wins | yes |
  | G4 | `tune_szc.R` — sum-to-zero prior by held-out error | no, run on demand |
  | G5 | `tune_sigma_house.R` — house-effect prior | no, run on demand |
  | G6 | `compare_backtest_model.R` — default vs per-cycle volatility | no, run on demand |
  | G7 | `build_page.R` — the **published** fit is structurally valid | yes |

  One-off analysis scripts carry their own prefixes. They are **not** pipeline
  stages, so `run_all.R`'s clash detector never sees them and nothing but this
  list stops a future script reusing a prefix — which is exactly how `B1` came
  to mean two different things:

  | Prefix | Script | What it measures |
  |---|---|---|
  | `SC` | `test_seat_probability_calibration.R` | are per-seat win probabilities calibrated |
  | `EV` | `estimate_fp_extra_var.R` | the first-preference variance the posterior lacks |
  | `FW` | `compare_fp_widening.R` | which widening factor, against the pre-registered rule |
  | `PL` | `test_poll_lag.R` | does the trend's lag behind recent polls hurt |

  **Collision ratchet (2026-10-09).** A sweep found 208 codes printed by more
  than one file, 163 of them meaning different things in different files (`SP2` was
  both the seat-swing port and the salience screen; `SC1` the surge-hazard line
  in every harness and an unrelated line in each of five other scripts). Each
  different-meaning pair was renamed in the less-referenced file (156 codes), so the codes
  in the three tables above are unchanged except where noted here. The
  `SC` prefix now belongs to `test_seat_probability_calibration.R` alone (its
  `SC0`–`SC6`; the harnesses' surge-hazard line is `SHZ1`, the scenario and
  corpus builders use their own prefixes). `tests/testthat/test-check-code-collisions.R`
  rebuilds the code-to-files map from `R/` and `scripts/` and fails on any code
  printed by two files that is not a row in `tests/testthat/check-code-allowlist.csv`.
  The allowlist holds only (a) the same check printed from several entry points
  (the six harnesses and `fit_seats_full.R`) and (b) pre-registration clause ids
  (`C2`, `C3`, `R1`–`R3`, `T3`, `P4`), which name a different clause in each plan
  and so are left alone. A new script takes a prefix nothing uses; that test is
  the check, not this paragraph. Prefixes added 2026-10-25, one switch each: `SLV`
  (`AUSPOL_SURGE_LEVEL`), `PXN`/`PXR` (F8 netting and residual port), `ONR`/`ONF`
  (One Nation Senate rank and fill), `ONN` (One Nation new-seat rule), `OH`
  (`build_onp_house.R`), `LCV` (`AUSPOL_LEVEL_CONSERVE`), `LLP`/`LPR` (F12 live and
  training level_pred), `S3C` (port line-up change), `RMF` (returning-member rule),
  `MPP` (`AUSPOL_MP_SLOPE_POOL`; `MP8` is its table in `fit_mp_slope.R`), `IGR` (`AUSPOL_IND_GAP_RESTAND`).
  The scan also reads `code = "XX1"` arguments and
  `.py`/`.sh` scripts, which the grep below misses.

  Codes must be unique and `run_all.R` stops if two stages claim the same one
  — but only for stages. Adding a code to a standalone script means checking
  this table by hand, and **grepping for it is not enough**: three separate
  greps for these codes have come back incomplete because the pattern assumed
  a quote adjacent to the code, and `cat(sprintf("\nG3 ...` does not have one.
  That is how `B1` came to mean two different things.
- **Structural guards live in the package**, where they can be unit-tested:
  `scale_breaches()`, `trend_tracking()`, `binomial_sd_link()`,
  `check_poll_freshness()`.
- **The published page is executed, not just generated.** `tools/check-page.js`
  runs the page's own JavaScript against a stub DOM and fails if any block did
  not draw. Nothing else covers it: `R CMD check` never looks at HTML, and in
  a browser a page missing three of four charts still renders a headline and
  enough furniture to look fine.
- **Skipped work is counted, not ignored.** `build_projection_data()` returns a
  `skipped` attribute distinguishing "too thin to fit" from "errored", because
  a bug that quietly dropped elections would refit the mix on a shrunken subset
  with no symptom.

Several checks have *failed and changed the design* rather than being explained
away — a global switch to logit was rejected by its own test, and the Victorian
validation checks were restated twice because the check was wrong, not the
model.

## Recurring hazards, all of which have bitten

- **data.table NSE shadowing.** A function argument sharing a name with a
  column, used bare inside `dt[...]`, filters nothing and returns every row.
  Eight times here; `CLAUDE.md` keeps the list. Masks are computed outside
  the brackets with `which()`, and the argument is copied to a local with a
  different name before it goes anywhere near `[`.
- **`fread` stops early on a ragged row** without erroring. It read 263 of
  `eventual-results.csv`'s 421 lines and trained the fundamentals model on 62%
  of the data. All hand-maintained files now go through `read_anchor_csv()`.
- **Untranslated constants after a scale change.** A hard-coded `0.3` in points
  became a ~20× weaker constraint in log-odds; house effects stopped being
  centred and nothing errored.
- **Leakage in the backtest.** Preference flows were keyed to the election
  being backtested — the realised post-count distribution. Fixing it moved the
  fitted trend weight from 0.57 to 0.52.
- **Blanket `tryCatch`.** Wrapping `load_polls()` swallows its deliberate
  corruption stop and lets a whole region vanish while every check still passes.
- **A guard that reports success for the wrong reason.** The most expensive
  class here, because it is indistinguishable from working. Four instances:
  a page test that counted only `innerHTML` and so called three healthy SVG
  charts missing; the same test then passing a page whose pendulum had failed,
  because the block draws its axes before it touches the data; a conditional
  block exempted from the must-render rule outright, so a caveat that silently
  failed to render still read as OK; and `G1` able to print `NA of NA ... PASS`
  when a log line it parses gets reworded. The rule that catches all four:
  **prove the check fails on a deliberately broken input before trusting it to
  pass.** Every guard in `tools/check-page.js` has been run against a page
  corrupted in the specific way it claims to detect.
- **Hand-maintained identifiers with nothing enforcing uniqueness.** Check
  codes live across seven scripts; `B1` was independently claimed by
  `fit_projection.R` and the page check, so the summary carried two different
  `B1` lines. `run_all.R` now records which stage owns each code and stops on
  a clash. Worth generalising: any hand-maintained key set needs a collision
  check, and a grep for existing keys must match every format they are written
  in — the one run before choosing `B1` matched only some, and so came back
  clean when it was not.
- **A fetch loop dropped failures with `next` and no counter, then scored the
  survivors as the full sample.** 2026-08-23: a Google Trends batch-fetch loop
  hit `widget$status_code == 200 is not TRUE` (an assertion with no status
  code in it, indistinguishable from a real bug) on every NSW batch, `next`ed
  past it silently, and reported "AUC national 0.850 vs state-level 0.775"
  from 9 of 22 candidates — Allegra Spender (34.9% in Wentworth) simply absent
  from the table. Caught by Pete reading the output, not by any check: *"There's
  no way Allegra Spender would be absent from NSW Google Trends, she was
  everywhere."* Same species as the guard-reports-success-for-the-wrong-reason
  bullet above, but the failure mode is an absent guard rather than a wrong
  one. Fixed in `scripts/trends_fetch.R`: every batch outcome is logged, and
  `trends_require_complete()` **aborts** rather than let a caller compute a
  statistic over a subset — proven against a 9-of-22 input before being
  trusted. Re-run complete (22 of 22, both geographies): the real AUCs are
  0.854 national vs 0.846 state-level, materially different from the withdrawn
  numbers. **The general rule this keeps re-teaching: any loop that can skip
  an item needs a counter that a downstream consumer is forced to check —
  "most of it worked" must never look identical to "all of it worked."**

- **Serving the model a different input from the one it trained on.** The 2026-10-18 audit
  (`docs/archive/reviews/pipeline-overwrite-audit-2026-10-18.md`) found the live forecast feeding
  the xgb layer a statewide level with independents and OTH_RIGHT at zero (training had
  them split), a by-election-edited prior matrix (training saw the raw one) and a frozen
  defector constant (every harness fitted it). Each passed every check because the
  harnesses never exercise the live path. When a feature is built in two scripts, diff the
  two on one real row (F1, F3, F11, all fixed).
- **Removing a directory that holds a junction deletes the target.** 2026-10-15: a worktree
  removal deleted `external/elections/` and the anchor clone through junctions; 107 files
  were rebuilt from cached raw downloads. List and unlink junctions before any removal.

## Data boundary

Nothing from the anchor clone is ever committed: no CSVs, no `external/`, no
`output/`. The clone is disposable and re-cloneable; `anchor_data_path()` is
the single point where the package touches it, and `options(auspol.anchor_dir)`
redirects it for tests. Every test needing that data calls
`skip_if_no_anchor()`, which is why CI runs 217 assertions with the clone
absent.
