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

## RESULT (1 Dec 2026, `scripts/score_flow_htv.R`, log codes CHV1-CHV23)

### Data actually built

- **vic2022:** all 1,392 cards fetched from the VEC archive (raw PDFs in `external/reference/htv/raw/vic2022/vec-cards/`,
  outside the brief's named approval, which covered vic2026; same public VEC site). Parsed full order (numbers exactly
  1..n) on 1,719 of 2,304 card x district rows. Coverage is NOT random: the Freedom Party (0 of 59) and One Nation (0
  of 23) cards are image-only, with no text layer and no OCR here; Victorian Socialists 16 of 42 (text layer prints the
  party name over the candidate's). Greens 135/224, Animal Justice 70/90, Family First 84/87.
- **vic2026:** every non-Labor, non-Liberal card (2,163 card x district rows; 1,585 full). Labor and Liberal cards
  were not downloaded (never applied: the Liberal card ships via `R/htv_flow.R`).
- **Distributions matched:** vic2022 per-candidate exclusions from the VEC distribution pages, 452 in 76 seats; a card
  for the excluded candidate on 235 of them. News rows matched to a distribution: 25 (sa2026 10, the rest 1-3 each).
- Image spot-checks: two parsed-full cards (Socialists Bendigo East 2026, One Nation statewide card, Brunswick block)
  read correctly against the rendered page; one Socialists card whose text layer puts a number on the wrong line
  (Ivanhoe 2026) came out "partial" and was not used.

### Scores (primary arm C against class history; log loss in nats per vote, lower is better; MAE in points)

| Election | card pairs scored | events (candidates) | seats | beta used (MINOR / GRN) | log loss history | log loss card | change (SE) | MAE history | MAE card |
|---|---|---|---|---|---|---|---|---|---|
| wa2013 | 1 | 1 | 1 | 0 / 0 | 1.1555 | 1.1555 | 0 | 53.9 | 53.9 |
| nsw2019 | 2 | 2 | 2 | 0 / 0 | 0.6263 | 0.6263 | 0 | 5.7 | 5.7 |
| fed2022 | 1 | 1 | 1 | 0 / 0 | 0.6545 | 0.6545 | 0 | 3.3 | 3.3 |
| vic2022 | 665 | 227 | 73 | 0 / 0 (no earlier card election) | 0.5897 | 0.5897 | 0 | 10.6 | 10.6 |
| fed2025 | 2 | 2 | 2 | 0.30 / 0.67 | 0.6721 | 0.6721 | 0 | 26.9 | 26.9 |
| sa2026 | 6 | 6 | 6 | 0.30 / 0.67 | 0.5335 | 0.5099 | -0.0236 (0.0165) | 14.4 | 8.7 |
| **Pooled** | 677 | 239 | 85 | | 0.5938 | 0.5934 | **-0.0004 (0.0003)** | 11.1 | 11.0 |

Clause by clause: (1) pooled better by 1.5 SE: passes. (2) no election worse: passes. (3) leave-one-election-out:
without sa2026 the change is 0.0000, so the entire gain is the six sa2026 Greens rows (Finniss, Hammond, Kavel,
MacKillop, Narungga, and Adelaide with an open card, so unchanged; Labor v independent pairs, from Poll Bludger's
12 Mar 2026 summary of the Greens' cards). Finniss alone, where the Greens put the independent above Labor, carries
most of it (history 56% to Labor, card 31%, actual 33%). (4) two largest-gain seats dropped
(Finniss, Kavel): -0.0001 (SE 0.0001), sign kept: passes. **So the rule passes on its letter, but only 5 rows moved
at all** (both fed2025 rows and Adelaide have centred direction 0), all from one Poll Bludger paragraph (12 Mar 2026,
before polling day; re-read against the saved page 1 Dec: Labor ahead of the independents in Narungga, MacKillop,
Kavel, Hammond; independents higher in Finniss and Flinders; no recommendation in Adelaide). Not testable
time-forward yet: one card election before the scored ones, five rows, one source.
vic2022, the one election with every candidate's card (665 rows), is scored with beta = 0, because no election before
it has enough card variation to fit one. Arm U (uncentred) is worse: +0.0074 (SE 0.0038), vic2022 +0.0114 (SE 0.0018).

Beta fitted on everything through sa2026 (what vic2026 gets): MINOR 0.30, GRN 0.68, IND 0.12 log-odds per rank step
(common 0.28, SE 0.04 before shrinkage, 659 pair rows, almost all vic2022).

**POST-HOC, descriptive, not preregistered (CHV21):** vic2022 leave-one-seat-out, beta from the other 72 seats:
log loss 0.5897 -> 0.5870, change -0.0027 (SE 0.0012), MAE 10.56 -> 10.19 points over 665 pairs in 73 seats.
Minor-party and Greens cards help; independents' cards slightly hurt (0.6963 -> 0.6990). Same-election fitting shares
that election's mood, so this is an upper bound, not a time-forward result.

### Victoria 2026 after-the-fact check (chooses nothing)

Others' votes at the three-candidate stage, Labor's share. Cards hand-read from the PDFs for every other candidate
(`external/reference/htv/vic2026/hand-read-cards.csv`), weighted by each one's first preferences:

| Seat | history | + centred cards | + uncentred cards | counted (partial three-candidate count) |
|---|---|---|---|---|
| Williamstown | 25.1% | 23.8% | 23.2% | 14.3% |
| Ivanhoe | 24.7% | 25.3% | 23.7% | 13.7% |

Cards do not explain the 14%. No other candidate put Labor first of the three in Williamstown (Socialists and the West
Party put the Greens first; One Nation and Family First the Liberal); in Ivanhoe Family First put Labor first
(Carbines marked pro-life), which moves the centred arm the wrong way. With a card effect of 0.3 log-odds per rank
step, cards move Labor's share by about one point; the counted 14% needs a far larger shift. Our history here is
24-25% (events with exactly Labor, Coalition and Greens receiving), not the brief's 21-22% (a different history).

**On the model's own cells** (`build_flow_matrix()` on the published recipe's transfers, before the XGBoost flow override
and the Liberal card; `flow_htv_override()` with the vic2026 beta; 46 cells moved in the two seats): Labor's share of the
others Williamstown 21.0% -> 21.1%, Ivanhoe 21.3% -> 21.4%. These cells are the brief's 21-22% history. Cards move it a
tenth of a point because the others' cards are typical of their class (Socialists and the West Party share the OTH
cell and their cards average; One Nation's is One Nation's usual order) and centring leaves typical cards alone.

### Wiring facts (for the lead)

- Call `flow_htv_override(ov, fm, TGT, rownames(shares))` on `.htv_ov` right after the Liberal card override in
  `fit_seats_full.R` (and each harness's equivalent), when `flow_htv_on()`; add `AUSPOL_FLOW_HTV = "0"` to
  `scripts/published_flags.R`. Cells are per CLASS, so two same-class candidates in a seat get the average of their
  cards (unweighted); the flow-level score measured each candidate on its own pile.
- Its inputs are `external/reference/htv/<election>/card-orders.csv`, which are gitignored (3 MB each, rebuilt from
  the raw PDFs by `scripts/parse_htv_cards_vec.py`), so another checkout or the daily runner has none: `CHV0!` says so
  and nothing changes. `flow-htv-beta.csv` (committed) is written by `scripts/score_flow_htv.R` with
  `FLOW_HTV_WRITE_BETA=1`, outside `rebuild_forecasts.sh`, so it goes stale when a card or transfers file is added.
- Backtests: beta is 0 for every target but fed2025 and sa2026, which have no parsed card files, so every harness run
  would be byte-identical. Only the live vic2026 forecast would move, by about a tenth of a point on minor splits.
- The comparison is against class history, not the production flow model (XGBoost flow trees and cells).
- Not yet in `docs/CONSTANTS.md` (prior SDs 1 and 0.5, history shrink n/(n+3)), `published_flags.R` or the model
  registry: left for the lead, since other lanes have uncommitted edits to those files.

### Recommendation

Built behind `AUSPOL_FLOW_HTV` (default 0) in `R/flow_htv.R` with tests, beta table
`external/reference/htv/flow-htv-beta.csv`. Not worth wiring ahead of other lanes: in backtests it acts only on
elections with no parsed card files (so backtests would not move) and the live vic2026 effect is about a tenth of
a point on the model's own cells. The real test needs a second election with every candidate's card and a full distribution: vic2026 once the
VEC publishes its distributions (vic2022 -> vic2026 time-forward; Pete's call under rule 1), or SA (cards displayed
in the booth; sa2022 cards are summarised on disk but no sa2022 transfers file exists) or NSW registered material.
