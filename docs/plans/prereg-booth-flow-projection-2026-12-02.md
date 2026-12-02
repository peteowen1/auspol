# Pre-registration: projecting preference flows booth by booth (2 Dec 2026)

Status as at 2 Dec 2026: live (written before any scoring).

## The question

Pete, 2 Dec 2026, about 10:30am: project live seats from booths the way first preferences are projected, using the
flows counted at each booth (and, in the two three-candidate seats, the three-candidate count): project the flow of
each UNSEEN booth from the SEEN booths, add everything up, and then go from three candidates to two.

Pete said "go" to a hide-and-predict test first. A switch is built only if an arm wins below.

## What the model does today (read from the code, dev 61ea03b2)

- `night_tcp_obs()` (`R/night_update.R`) reads ONE flow per seat: the share of the votes for neither finalist that
  reaches the first-named finalist. It reads a flow per counted unit (a booth, or a vote type such as postal), then
  takes their mean weighted by two-candidate votes times the unit's others' share.
- Vote-type offsets (`.night_type_offsets()`, on unless `NIGHT_TCP_TYPE_OFFSET=0`): each type's gap to the
  election-day flow, pooled across tonight's seats by pair and shrunk. The seat's flow is re-mixed over the types of
  its COUNTED units only.
- When the VEC's seat-level two-candidate totals cover 5% more votes than the booth pages
  (`NIGHT_TCP_SEAT_TOTALS`, on in take 12), the flow is re-read from those seat totals instead.
- That one flow is applied to the seat's projected first preferences as a whole (`share_a = fp_a + flow * rest`).
  Nothing projects a flow for an individual unseen booth.
- `tcp_by_type` (B3, off in take 12) mixes per-type flows over the reference election's type mix.
- Three-candidate seats: `R/night_three_cp.R` pulls the three-way cells toward the seat's 3CP total, and
  `R/night_three_cp_booth.R` (`NIGHT_TCP_3CP_BOOTH=1`, take 12) weights each centre's split of the others' votes by
  the centre's share of the seat's others' votes. That is a re-weighting of counted centres, not a projection of
  uncounted ones.
- Booth-level projection exists only for FIRST PREFERENCES (lane F, booth-knn `10,1,10,2`: each uncounted booth's
  swing from the counted booths most like it at the reference election).

## Data and truth

- Archived VEC website snapshots `C:/night28/web/<stamp>/` (by-booth first-preference and two-candidate pages),
  parsed by `vec_web_booth_table(include_late = TRUE)` in `scripts/night_side/what_swung/booth_flow_parse.R`.
- Snapshots: the one nearest 28 Nov 8:30pm, 9:30pm, 11pm, 29 Nov 8am, 8pm, 30 Nov 8am, 8pm, 1 Dec 8am, 8pm, and the
  latest. The 28 Nov ones are added to the brief's schedule to fill the early counted-% bins.
- TRUTH is the latest snapshot's by-booth two-candidate count. No certified final count exists yet; the count is
  about 90% done. A seat is scored for the pair the latest snapshot publishes.
- Units: a booth for election-day votes; otherwise the vote type (early centres are their own booth rows on these
  pages, as the parser names them). A unit is SEEN at snapshot t when its two-candidate count has votes at t.
- Pile growth: a seen unit whose two-candidate count grows after t (postal, early piles) keeps its counted flow at t
  for the votes counted at t; the growth is unseen votes of that unit's type and is projected by the arm.
- Truth for a unit only part-counted in the latest two-candidate count is its counted share scaled to its
  first-preference total, as `night_tcp_obs()` NTS5 does.
- A seat-snapshot whose counted pair differs from the final pair is dropped and counted in the output.

## First preferences of the unseen votes

- ORACLE (primary, isolates the flow step, per the "score components in isolation" rule): each unit's latest
  first preferences.
- MODEL-PROJECTED: the model's own per-booth first-preference projection cannot be called per unit from the saved
  snapshots without re-running the night state. If it is not feasible this is reported as not run, with the reason.

## Arms (one change each)

- **A0** seat-wide flow: the flow of all seen units, pooled (weighted as `night_tcp_obs()`), applied to every unseen
  vote.
- **A1** = A0 plus the cross-seat vote-type offsets exactly as `.night_type_offsets()` computes them from the
  snapshot's own counts (what ships, apart from the seat-totals path). Each unseen vote gets the seat's election-day
  flow plus its type's offset. This is the baseline every other arm must beat.
- **B** = A1 with the SEAT'S OWN type gap: per type, the seat's counted gap partial-pooled toward A1's cross-seat
  offset, `w = tau^2 / (tau^2 + se^2)`, tau^2 the between-seat spread of the gap less sampling (method of moments,
  per type, as-at the snapshot). No minimum counts.
- **C** = A1 plus a neighbour term for unseen ELECTION-DAY booths: the residual (booth flow minus A1's flow) of the
  seen booths in the same seat, kernel-weighted by similarity of this year's first-preference profile (the booth's
  shares of every class), shrunk by `tau^2 / (tau^2 + var)` with tau^2 the between-booth residual spread less
  sampling. The unseen booth's own first preferences are known before its two-candidate count on the night, so this
  is information the model could use.
- **D** = B + C.

Every arm prints what it applied (mean absolute change from A1 in flow points, per seat-snapshot).

## Metric and decision rule

- Error: predicted final two-candidate share of the first-named finalist minus truth, in points.
- MAE by the seat's counted-% bin at the snapshot (two-candidate votes counted / final two-candidate votes:
  under 30, 30-60, 60-85, 85+) and pooled. Every cell shows seats, seat-snapshots and the two-candidate votes
  still to come (unseen) it rests on.
- Comparison: paired difference in absolute error, arm minus A1, SE clustered on seat.
- **Ship an arm only if pooled MAE improves on A1 by more than 1 SE and no counted-% bin is worse** (a bin is worse
  when its mean paired difference is above zero by more than 1 SE).
- Arms with nothing to act on in a bin (for example no unseen election-day booths, for C) are reported as NOT
  TESTED in that bin, never as "no effect".

## What would make a win unacceptable

- It comes from one seat (leave one seat out: the pooled gain must keep its sign without any single seat).
- C's or D's gain disappears when the unseen booth's own first-preference composition is already used (this is the
  composition effect the per-source-party flow cells already carry in the prior; C must add to it, not restate it).
- It only appears at 85%+ counted, where the error is too small to change a call.

## Dry runs before scoring

- A1 scored against itself gives exactly 0.
- A planted postal offset (+0.10 flow on postal in every seat of the latest snapshot's seen data) is recovered by B
  and moves the prediction in the right direction.

## The three-candidate seats (Ivanhoe, Williamstown): reported separately, flagged tiny

- Truth: the VEC 3CP workbook units (`C:/night28/3cp-booths-vic2026.json`). Seen order: the order each unit's
  first preferences first appear in the snapshots (the 3CP count's own order is not archived).
- Checks before scoring: workbook unit names join to snapshot units at 100%; workbook votes match first
  preferences; the latest 2CP pair is the 3CP top two (else the 3CP-to-2CP half has no truth and is reported as
  unscoreable).
- Arms on 3CP shares: seat-wide split of the others' votes (A0), by type (B), neighbour (C).
- 3CP to 2CP: at 60-85% counted, which candidate each approach puts third and the final 2CP it implies (the third's
  votes split by the split counted so far), against the latest 2CP. Two seats: description, not a decision.

## Amendments (added after the first scoring run; the clauses above are left as written)

1. **Baseline changed from A1 to M.** The first run showed A1 is not what ships: the shipped formula (M) mixes the
   type offsets over the COUNTED units' type mix, which nearly undoes them (M and A0 differ by 0.001 points pooled
   on the masked replay). A1 applies them to the unseen votes' types, which the model never does. The decision rule
   is applied against M; verdicts against A1 are reported too. This favours neither arm family (B, C, D are built on
   A1 and are compared with both).
2. **Masked replay added as a second design.** The by-booth 2CP pages were frozen from 7:48pm 28 Nov to 30 Nov
   (61,793 two-candidate votes, under 2% of the count, at every snapshot up to 30 Nov 8am), so the as-published
   design has almost nothing in the 30-85% bins. The masked replay hides units in the order their first preferences
   reached 90% of their latest total and gives each seen unit its latest two-candidate count. A pile (postal, early
   centre) is seen only once 90% counted, so its seen flow leaks at most the last 10%.
3. **Dry run planted on early as well as postal**: postal piles are never 90% counted before the end, so a postal
   plant alone never reaches the masked replay's seen data.
4. The as-published design repeats the frozen 2CP count at six snapshots (only M's first-preference mix changes
   between them). Results are shown with and without those duplicates; the prereg schedule (with them) is the
   primary reading.

5. **The model's own function added as a baseline (Mm)**, after review: `night_tcp_obs()` called on each published
   snapshot with oracle first preferences over the truth units. M stays as the re-implementation (0.20 points mean
   absolute from Mm at 30 Nov 8pm). The masked replay has no Mm (it has no real pages at each moment).
6. **3CP seen order**: a pile is seen when its count stopped changing, not when it first appeared (the first run
   credited a pile's final split to its first batch).

Results: [reviews/booth-flow-projection-2026-12-02.md](../reviews/booth-flow-projection-2026-12-02.md).
