# Use everything the VEC publishes, in the live model and on the site

Status as at 2 Dec 2026, 10:10am: live (started; Pete: "lets make sure we've got everything and should really be using everything in the
live model as well, with shrinkage; if its not useful shrinkage will shrink it out").

## Rules this work must never break
1. **Save every fetched file raw and timestamped** before parsing (repo rule: raw first, derive after). Never overwrite the latest copy with a partial one (temp + rename).
2. **Nothing gets in without a reader AND a test.** A file we fetch but nothing reads is the failure this plan exists to end (`never-ignore-commission-data` memory; sentinel `SRC2!`).
3. **Shrinkage, not switches.** Each new source enters the live model as evidence with a prior strength (kappa pseudo-votes, as `NIGHT_3CP_KAPPA`), so a weak source barely moves a seat. A one-night model cannot fit its own weights: weights are checked by REPLAY on the archived snapshots (`C:/night28/web/<stamp>/`, one every 5 min) against the final count, before they go live.
4. **A counted result outranks a projection** on the page and in the model.
5. **Never kill a process by name; never move HEAD from an agent; never write `output/`.**

## Inventory (2 Dec 2026, from `scripts/night_side/source_sentinel.py`; `C:/night28/source-sentinel.json`)
| VEC item | Where | Fetched | Read by live model | Site |
|---|---|---|---|---|
| 3CP results by voting centre (xlsx per three-candidate seat) | link on the seat page | by hand for 2 seats | **no** (reader `R/night_three_cp_booth.R` built, off) | no |
| Results by Voting Centre (xls per seat, 88; per region, 8) | downloads page `DownloadXls?fileName=...` | **404 to curl** (needs checking: Referer/cookie did not help) | no (HTML pages read instead) | no |
| Postal and early voting summary report (xls, 2,237 rows: postal applications, postal votes, early votes by seat and date; as at 8:20am) | downloads page `/-/media/<id>.xls` | yes (237 KB, probe copy) | **no** | no |
| Candidate information (xls, pdf) | downloads page | no | no (names come from results pages) | no |
| Voting locations spreadsheet | downloads page | yes | yes (booth table) | yes |
| Distribution of preferences | not published yet | | | |
| Seat page text: counted share, declaration, withdrawn 2CP notice | seat pages | yes | partly (`check_model_v_count.py` reads the withdrawal) | no |

## Order of work
1. **Voting-centre 3CP**: fetch each cycle, reader tolerant of the VEC's column gaps, replay booth ON v OFF, live, booth-level JSON for ITG (agent task, running).
2. **Postal and early voting summary**: parse; use as expected postal/early/absent volumes per seat (denominator of "counted of expected", and the vote-type models `night_booth_history.R` / `.night_type_offsets`). Replay: does it fix the seats whose counted share was wrong on the night?
3. **Per-seat Results by Voting Centre xls**: find out how to fetch it (browser-driven download if curl cannot), diff its content against what the HTML pages give us (informal counts, vote types, booth rows), keep what is extra.
4. **Candidate information**: cross-check against `output/candidacies.csv` / the candidate rows the loop reads; any disagreement (party label, order, independents) flagged.
5. **When distributions of preferences publish**: read them as the truth for every exclusion step (`NIGHT_DOP` is built, off): flow cells for NSW 2027 and the ranking model's training data.
6. Each step: sentinel entry's `read_by` updated in the same commit; site fields added to `night/vic2026.json` and announced to ITG with a spec (template: `git show c037a10b:docs/handoff-itg-vec-3cp-2026-12-02.md`).

## Done means
Every item in the inventory is fetched raw each cycle (or the cycle logs why not), read by named code with a test, replayed against the night's snapshots with the result recorded here, on the site where it is a count, and the sentinel prints no `SRC1!`/`SRC2!` line.
