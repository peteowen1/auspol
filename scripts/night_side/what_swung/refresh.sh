#!/usr/bin/env bash
# Rebuild and re-upload every what-swung data file from the newest VEC fetch (Victoria 2026). Run from the repo root:
#   bash scripts/night_side/what_swung/refresh.sh <frozen forecast json> <final polls csv>
# The story file's numbers are rebuilt at the end: build_story.py (facts 1 to 12 and the sections), facts_later.py (the rest).
set -u
D=scripts/night_side/what_swung; P=$D/publish.py; OUT=C:/night28/swung
FZ="$1"; POLLS="$2"
run() { Rscript "$@" 2>&1 | grep -E "^W[SCBL][0-9]|^F[0-9]+ |Error|halted" | cut -c1-200; }
run $D/build_seats.R | grep -E "^WS[136]|Error|halted"
run $D/build_cuts_booths.R | grep -E "^WC1|^WB1|Error|halted"
run $D/fit_lasso.R | grep -E "^WL2|Error|halted"
run $D/fit_lasso.R primary | grep -E "^WL2|Error|halted"   # each party's VOTE on the same Census measures; own two files, not uploaded
Rscript $D/facts.R > "$OUT/facts.log" 2>&1
Rscript $D/level_trace.R "$FZ" "$POLLS" > "$OUT/level-trace.log" 2>&1
printf '%s\n' 'suppressMessages(library(data.table)); S <- readRDS("C:/night28/swung/seats-with-resid.rds")' 'fwrite(S[order(-onp_resid), .(district, region, seat_type, fp_onp_2026, onp_result = round(onp_fit + onp_resid, 1), onp_expected = onp_fit, onp_minus_expected = onp_resid, occ_professionals, edu_year12, edu_cert_iii_iv, indigenous, ind_agriculture)], "C:/night28/swung/what-swung-onp-expected-vic2026.csv")' > "$OUT/onp_exp.R"
Rscript "$OUT/onp_exp.R" 2>&1 | grep -i error
python -I $D/chart_data.py "$FZ" | head -2
python -I $D/rival_primaries.py "$FZ" | grep "^rows"
STAMP=$(python -I -c "import re;print(re.search(r'snapshot (\\d+_\\d+)', open('$OUT/facts.log',encoding='utf-8',errors='replace').read()+' snapshot 0_0').group(1))" 2>/dev/null)
STAMP=$(ls C:/night28/web | tail -1 | tr -d '/')
V=$(python -I -c "import csv;r=list(csv.DictReader(open('$OUT/what-swung-seats-vic2026.csv',encoding='utf-8')));v=sum(int(float(x['formal_votes_2026'])) for x in r);e=sum(int(float(x['enrolment'])) for x in r);print('{:,} votes counted ({:.1f}% of enrolment)'.format(v,100*v/e))")
if [ "${WS_FINAL:-0}" = "1" ]; then
  N="FINAL VEC COUNT: $V; all 88 districts' official preference distributions and late votes are included."
else
  N="PROVISIONAL: $V; absent, provisional and late postal votes are still out and early-vote counts are incomplete in many seats."
fi
pub() { WS_STAMP=$STAMP WS_LABELS_FILE=$D/labels-$1.json python -I $P "$OUT/what-swung-$1-vic2026.csv" "$2" "vic2026-$1" "$3" "${4:-}" | grep -E "json|unlabelled columns: \[.+\]" | cut -c1-110; }
pub seats seats "One row per seat. winner_2022 is the declared 2022 result (Labor 56, Coalition 28, Greens 4). $N Use the mswing_ columns (same booths and vote types in both years) for swings. Party classes are the model's. One Nation stood in 4 seats in 2022 and all 88 in 2026. Census columns are 2021 Census." external/reference/benchmarks/vic2026-night/cuts/census-wide-dictionary.csv
pub cuts cuts "Swing by group, ready to chart: Statewide first, then upper-house region, seat type, 2022 margin band, party that held the seat, Melbourne v country, and quarters of 12 Census measures. Swings are like-for-like, the average of the seats' swings weighted by matched 2026 votes. $N"
cp $D/labels-ranking.json $D/labels-seat-ranking.json
pub seat-ranking seat_ranking "The 88 seats sorted by the like-for-like swing against Labor. $N"
pub booths booths "One row per voting centre or vote type with votes counted; voting centres carry coordinates; rows matched to 2022 carry swings. $N"
pub lasso-fit lasso_fit "How well 2021 Census measures explain each party's like-for-like seat swing (88 seats, 219 Census measures plus 21 nonsense columns as a noise yardstick). r2_held_out is the honest number. $N"
pub lasso-variables lasso_variables "The variables the lasso kept for each party, with a verdict and a plain sentence each. Associations across 88 seats, not causes, and not statements about individual voters. Only 'solid' rows are safe as headline findings. $N"
pub forecast-v-result forecast_v_result "Our final pre-election first-preference forecast against the result so far, per seat, for Labor, the Coalition, the Greens and One Nation. The result is the 2022 vote plus the like-for-like swing. $N"
pub preference-flows preference_flows "The seats where the VEC is counting the Coalition against One Nation (2,000+ votes in that count): the share of all other candidates' votes that reached the Coalition. Our pre-election forecast used 50%. $N"
pub onp-expected onp_expected "One Nation's vote in each seat against the vote its Census profile predicts (a plain regression on the solid lasso variables, fitted on these same 88 seats). An association across seats. $N"
pub level-trace level_trace "Statewide first-preference vote at each stage: the 2022 result, the final polls, our level, our seat forecasts added up, and the result so far. $N"
pub primary-scores primary_scores "Six seat-level first-preference forecasts scored the same way on all 88 seats (five classes; lower is better). The Swing Is On was read from its page on 29 Nov by running its own model on its saved 28 Nov poll average. $N"
pub rival-primaries rival_primaries "Each model's forecast first-preference vote per seat beside the result so far. $N"
# the written story: its numbers are rebuilt from the files above, then it is uploaded (ITG, 29 Nov: it sat on 9:48am)
python -I $D/build_story.py $D/story-vic2026.json "$FZ" C:/night28/forecast-night.json | head -1
# fun facts 13 on, on the same count (ITG, 30 Nov: they sat on Sunday's figures); they read raw booth votes, so refresh those first
Rscript $D/booth_raw.R 2>&1 | grep -E "^BR1 snap|Error" | head -2
python -I $D/facts_later.py $D/story-vic2026.json || { echo "STORY FACTS STALE: facts_later.py failed; story NOT uploaded (review, 30 Nov)"; STORY_SKIP=1; }
[ "${STORY_SKIP:-0}" = 1 ] || ( cd /c/night28 && timeout 90 wrangler r2 object put "inthegame-data/auspol/what-swung/vic2026-story.json" --file C:/dev/auspol/$D/story-vic2026.json --content-type application/json --cache-control "public, max-age=300" --remote 2>&1 | grep -qE "Upload complete" && echo "story uploaded" || echo "STORY UPLOAD FAILED" )
# the two swing videos on this count, for the top of the page (about 2 minutes; WS_NO_VIDEO=1 skips it)
[ "${WS_NO_VIDEO:-0}" = 1 ] || bash $D/video_publish.sh "$FZ" | tail -2
echo "REFRESH done: $STAMP | $V"
