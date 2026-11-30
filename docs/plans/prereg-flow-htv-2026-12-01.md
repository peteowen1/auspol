# Pre-registration: every candidate's how-to-vote card as flow information (`AUSPOL_FLOW_HTV`), 2026-12-01

Lane A of `docs/plans/more-flow-data-2026-12-01.md` (Pete, 1 Dec: "make the model better in general by using more
data, not just hacking to improve for this election"). Written before any flow was scored against a card. Looked at
so far: which files exist, card text from a handful of PDFs (to build the parser), and the two Victoria 2026
three-candidate counts quoted in the brief (Labor got 14% of the others' votes in Williamstown and Ivanhoe, against
21-22% from history). Those two numbers are known; they choose nothing below and are reported only after the fact.

## What exists (inventory, 1 Dec)

| Election | What we have | Kind |
|---|---|---|
| vic2022 | VEC registered-card archive: 2,304 card x district rows, 1,392 distinct PDFs, every district | full order per card (parsed from the PDF text layer) |
| vic2026 | VEC live registered cards, every district (fetched 1 Dec, raw saved) | full order per card; after-the-fact check only |
| nsw2019 | Tally Room and early-card posts: 30 seat rows | which party a candidate recommends, named seats |
| sa2026 | Poll Bludger, 12 Mar 2026: 27 rows | same |
| fed2025 | Poll Bludger, Bonham, Tasmanian posts: 18 rows | same |
| wa2013 | Poll Bludger: 11 rows | same |
| fed2022 | Poll Bludger: 7 rows | same |
| fed2016 | 3 rows (Labor's Liberal-over-National seats) | same |
| sa2022 | Antony Green, 9 Mar 2022: 76 rows in 16 seats; sa2018 InDaily: 22 rows | same, BUT no sa2018/sa2022 transfers file on disk, so not scoreable here (data gap) |
| all others | party-level statements only (Liberal card order, already in `coalition-card-order-researched.csv`) | not per candidate |

The news rows (scratch extraction by a reading agent, recorded literally, one row per recommending candidate) are
written to `external/reference/htv/news-recommendations.csv`. A recommendation without a stated "below" party is
used only between Labor and the Coalition, and only when the recommended party is one of the two.

## The quantity

An **exclusion event** is one excluded candidate's pile in one seat and round (transfer files,
`external/elections/*-transfers.csv`; for vic2022 the per-candidate distribution tables in
`external/elections/cache/vec-2022-vic/`). For each pair (A, B) of recipient classes both alive and each a single
candidate, among ALP, LNP, GRN, IND, ONP, the outcome is `y = votes to A / (votes to A + votes to B)`, weight
`votes to A + B`.

A card's **pair direction** `d(A,B)` = rank-score difference: `s_j = -(rank of j among the alive recipient classes on
that card)`, `d = s_A - s_B` (so top-v-bottom of three is 2). No card, open card, or a pair the card does not order:
`d = 0`. Several cards from one candidate that disagree: `d` = their mean.

## The models (all fitted time-forward: only elections dated before the target)

- **History (the reference).** `h(k, A, B)`: vote-pooled share to A from earlier elections' events with excluded class
  k and A, B alive, partial-pooled toward the pair's all-class share with weight `n/(n+3)`, n = earlier events in the
  cell. **This is NOT the production flow model** (XGBoost flow trees plus cell tables plus the shipped Liberal card
  override). It is the class history the cards are meant to add to; the production comparison is the harness screen
  at wiring time (step 5, sequenced by the lead).
- **Arm C (primary): centred card.** `logit p = logit h + beta_g * (d - dbar)`, `dbar` = mean `d` over the target
  election's events with the same excluded class and pair that carry a known card (all of it known before polling
  day). History keeps the class's average; cards move a candidate relative to the rest of its class.
- **Arm U (secondary): uncentred card.** Same with `dbar = 0`.
- `beta_g`: groups g = GRN, IND, other minor (every class but ALP, LNP, GRN, IND). Each group's estimate is a
  vote-weighted quasi-binomial fit on the earlier card elections, then shrunk: common `beta` toward 0 with prior SD
  1 (logit units), each group toward the common with prior SD 0.5, `post = prior + w (est - prior)`,
  `w = sd^2 / (sd^2 + se^2)`. No card history before the target: `beta = 0` (the arm equals history).

ALP- and LNP-excluded events are scored and reported separately, never in the primary: the Liberal card already ships
(`R/htv_flow.R`), and Labor cards hardly vary.

## Scoring

Time-forward chain by polling date: wa2013, fed2016, nsw2019, fed2022, vic2022, fed2025, sa2026. Each is scored
with beta fitted on the ones before it. Per election: n events with a non-zero card direction, n candidates, and on
those events (others are unchanged by construction):

- **log loss over votes** (primary): `-sum w [y log p + (1-y) log(1-p)] / sum w`, nats per vote, lower is better;
- **mean absolute error** in points of share to A, vote-weighted (reported, not decisive);
- change against history with SE clustered on seat; pooled over elections with SE clustered on election-seat.

Secondary cut, vic2022 only: piles at least half the excluded candidate's own first preferences (later piles carry
other candidates' preferences, which followed other cards).

## Decision rule (standard rule adapted to a flow-level screen)

1. **Primary:** pooled log loss over votes, arm C against history, better by more than 1 SE.
2. **No election materially worse:** no scored election worse by more than 2 SE of its own seat-clustered difference.
3. **Leave-one-election-out:** reported (each election's share of the gain), not a refusal.
4. **Not two seats:** the gain keeps its sign with the two largest-gain seats dropped.
5. Passing 1, 2 and 4 means: build `R/flow_htv.R` behind `AUSPOL_FLOW_HTV` (default 0) with tests, and hand the
   wiring to the lead for the harness screen, which is the shipping decision (seat log loss over all elections).
   Failing means: report it as a flow-level negative from THIS version (named inputs, n), not as "cards do not work".
6. A clause that refuses an otherwise passing result goes to Pete with the split shown.

**What would make an apparent win unacceptable:** a gain that appears only because `d` was built from the outcome
(any card dated after polling day, or a news row whose source infers the card from flows); the parser reading the
wrong district's numbers (checked: a card is used only when its numbers run exactly 1..n); arm U winning while arm C
does not, read as cards mattering, when it may be the intercept history lacks.

## After-the-fact check (Victoria 2026, chooses nothing)

Fit beta on every scored election through sa2026. For Williamstown and Ivanhoe, predict the others' three-way split
between Labor, Liberal and Greens (multinomial form of the same model: `u_j = log h_j + beta s~_j`, weighted by each
other candidate's first preferences), with and without cards, against the counted 14%.

## RESULT

(written after the scoring run)
