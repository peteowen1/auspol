# For ITG: the VEC's counted three-candidate sample, now in `night/vic2026.json`

Status as at 2 Dec 2026, 8:45am: live (field on the feed from the 8:40am cycle).

**What changed.** Seats where the VEC publishes a three-candidate-preferred indicative count (Ivanhoe and Williamstown today) now carry
`seats[].vec_3cp`. It is the commission's own count, NOT a model output, so the page can show it as "the VEC's count" beside the
projections. Seats without one have no `vec_3cp` key. `kind: "count"` separates it from `counted_est` (`kind: "estimate"`: our flows
applied to the votes counted so far) and from every projection.

| Field | Meaning |
|---|---|
| `kind` | always `"count"` |
| `built_at` | when we read the VEC page (Sydney time) |
| `votes` | sample size: the sum of the three totals |
| `candidates` | sorted by total, highest first; each: `party` (class code: ALP, LNP, GRN ...), `label` (reader name, may be null), `candidate` (ballot name), `fp` (first preferences in the sample), `flow` (votes received from excluded candidates), `total`, `share` (percent of `votes`, 2 dp) |
| `third_out` | class code of the lowest total: the party the count has going out third |
| `margin_second_third` | points between second and third |
| `counted_pct_of_seat` | the sample as a percent of the seat's counted formal first preferences, or null |

**What the page should do** (Pete, 7:50am 2 Dec: "we need to add 3cp data to the site as well, for all seats that have it"):
1. Show the counted sample in its own block labelled as the VEC's count, with the votes and the margin, e.g. "VEC count (30,599 votes, 87% of counted): Liberal 48.1, Greens 27.3, Labor 24.6; Labor 2.7 points behind for second".
2. When a count exists, the "Race for second" line should quote the count, not the projection. (Ivanhoe showed "Labor ahead of Greens by 2.8 points" while the count had the Greens ahead by 2.7.)
3. Label projections as projections. A counted result outranks a projection wherever both appear.

**Related model fix (already live).** Ivanhoe's final-two odds were wrong for ~9 hours (Liberal v Labor 70%) because a stale two-candidate
page was still being used as pair evidence. Now Liberal v Greens 90%. Williamstown's count had been dropped by our parser from 10pm on
1 Dec; fixed. A guard (`scripts/night_side/check_model_v_count.py`, log `C:/night28/guards.log`) now flags any seat where the commission's
counted result contradicts our final-two odds.

**Still open on our side:** Evelyn, Greenvale, Ripon and Sunbury (the commission counts one final two, our model gives that pair
under 3%): not yet diagnosed; their "How the count could finish" panels may show the wrong pair until fixed.
