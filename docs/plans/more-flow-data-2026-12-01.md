# More data for preference flows (Pete, 1 Dec 2026)

Pete: "let's test these while we do it -- let's make the model better in general by using more data!!! Not just hacking
to improve for this election."

## The goal (Pete, 7:30am)

"By the end of this we should have an improved pre election model AND an improved live model by using all the data we
have available to us, all flows, all booth level info all vote type info, all demographic info, all 4cp and 3cp and 2cp
and flows in between, all senate level and council level info, all by election info anything else I've missed here."

So the first deliverable is a **coverage map**: every source we hold (docs/DATA-REGISTRY.md, DATA-DICTIONARY.md) against
the pre-election model and the night model, each cell used / partly / not, and why. Every "not" becomes a lane or a
written reason sent to Pete. ("Council" in Pete's message: confirm whether he means local-government elections,
`external/reference/council/`, or the upper house; both are on the map.)

**Pete, 10:20am: "something might not be useful for the pre-election model but might be useful for the live model."**
So every source gets TWO verdicts, pre-election and live, and a refusal for one is not a refusal for the other.
Re-read of the lanes already refused before the election, for live use:

| Source | Pre-election | Live model: what it could do | Status |
|---|---|---|---|
| Vote-type leans (lane F) | small (IND/OTH_RIGHT lead only) | each party's seat lean by vote type carries over 0.6-0.8: projects the declaration votes still to count | passed to lane E |
| Booth x Census flows (lane B) | refused at seat level | a booth's flow for booths not yet in the two-candidate count, from its Census profile and the counted booths' flows | to test in lane E |
| Senate ballots, all flows (lane C) | refused | a prior for night flow pooling in pairs with few counted seats (as for One Nation) | to test after the One Nation ship |
| How-to-vote cards (lane A) | untestable time-forward | the counted seats' flows by card: cards explain part of seat-to-seat flow variation on the night | to test once 2026 distributions publish |
| Respondent-allocated polls (lane C) | no | none seen | dropped |

## Rules every lane keeps (read before anything else)

1. **General, not Victoria-2026.** Every feature is built for every election that has the data, and is judged on past
   elections only (time-forward: fitted on earlier elections, scored on the later one). Victoria 2026 is reported only
   as an after-the-fact check, never used to fit or choose.
2. **One heavy R job on this machine at a time.** Before any harness screen: no other `quick_arm.R` / harness Rscript
   running (read the process list; never kill anything), and at least 3 GB free. Otherwise wait.
3. **Never write under `output/`, never move git HEAD, never kill a process.** Everything behind an `AUSPOL_*` switch,
   default off, added to `scripts/published_flags.R` (still off) and read by `fit_seats_full.R` and all six harnesses.
4. **A pre-registration is committed before the first measurement** (`docs/plans/prereg-<name>-2026-12-01.md`), with the
   metric order from `docs/PRE-REGISTRATION-RULES.md`. A negative result is only reportable from the strongest version
   (CLAUDE.md), with the feature count named.

## Lanes

| # | Source | Where it acts | Lane |
|---|---|---|---|
| 0 | Carry-over starting flows (history + recent shifts) | pre-election | agent, started 1:45am |
| 2 | Registered how-to-vote cards, every candidate | pre-election starting flows | agent A |
| 3 | Booth two-candidate counts x Census profile | pre-election and night: seat-specific flows | agent B |
| 5 | Pollsters' preference questions (respondent-allocated two-party) | pre-election starting flows | agent C |
| 6 | Upper-house ballots by booth (how voters rank parties) | pre-election starting flows | agent C |
| 1 | The Commission's full distributions of preferences | night: exact flows per seat as published | agent D |
| 4 | The Commission's three-candidate counts by booth | night: reweight a partial three-candidate sample | agent D |

## Queued from the coverage map (docs/reviews/data-coverage-map-2026-12-01.md), start when a lane frees memory

| # | Source | Where it acts | Why |
|---|---|---|---|
| E | Booth history, all ~30 booth sets we hold | night projection (which booths are in, how they swung last time) | ranked first by likely gain; night reads only vic2022's booths today |
| F | Vote-type splits (early, postal, absent) by seat, incl. vec-early-vote-2026/ and antonygreen-vic2022-early/ | pre-election | only the Labor early-share shift reads them; the two 2026/2022 early-vote sets have no reader |
| G | Local-government vote totals and preferences | pre-election | council history is in as xgb features; the votes themselves are not read |
| H | By-election booth results and flows | pre-election flows | by-elections already feed the forecast (E8: prior, person, deswing, MP); their flows and booths do not. Low gain: only if lanes B and E show booth-level lift |

## Status

Live in this table; each lane writes its result into its prereg's RESULT section.
