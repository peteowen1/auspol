#!/usr/bin/env bash
# ONE COMMAND that rebuilds the backtests the way production is built, end to
# end, in the only order that is not circular. Pete, 2026-09-18: the AEF-7
# ledger must be built by the production pipeline, not a parallel one, so a
# fix in either place always flows through to the other.
#
#   1. six harnesses at AUSPOL_XGB_PRIMARY=0  -> the TRUE shipped-model
#      base_pred per (pair, seat, class), no xgb layer (the non-circular
#      baseline; scripts/pool_sharedetail.R's header explains why this order)
#   2. pool_sharedetail.R                       -> pooled-sharedetail.csv
#   3. build_level_pred.R -> level-pred.csv (the level_pred feature: time-forward,
#      rebuilt every run -- it was frozen at 13 Sep and missed the v51 leak fix),
#      then fit_xgb_primary_v6.R                -> xgb-primary-features-v6.csv
#      (fresh base_pred + every feature; its leave-one-out OOF file is a
#      diagnostic now, not what ships)
#   4. fit_xgb_primary_asat.R                   -> one model per election, "as
#      at" the day before it, and the predictions file the harnesses read
#   4b. fit_xgb_flows_asat.R                 -> one flow model per election from earlier
#      elections only (read under AUSPOL_FLOW_ASAT=1; skips models already current)
#   4c. fit_xgb_flows_tf.R                   -> the same, on time-forward rate features, at
#      the shipped AUSPOL_FLOW_MODEL_TAG (read under AUSPOL_FLOW_TF=1)
#   5. fit_xgb_primary_v6_final.R               -> the PRODUCTION model, same
#      recipe, cutoff = now, same features vintage
#   6. six harnesses at shipped flags (AUSPOL_XGB_PRIMARY=1 reading the as-at
#      file via published_flags.R)              -> seat probabilities
#   7. pool_backtests.R + build_forecasts_table.R -> forecasts.csv,
#      forecasts-seats.csv, and the pooled scoreboard
#   8. build_aef_comparison.R + build_aef7_tcp_actual.R + build_aef7_ledger_data.R + build_aef7_ledger_html.R
#      -> ledger JSON
#   9. (AUSPOL_PUBLISH=1) promote_rebuild.R + publish_shipped_release.R -> the
#      shipped-models release the daily forecast job downloads
#
# AUSPOL_N_SIMS defaults to 20000 -- the DECIDING run, because stage 3 trains
# on base_pred, which is a simulation mean, and pool_sharedetail.R refuses
# anything thinner (AUSPOL_POOL_MIN_SIMS). For a fast end-to-end proof of the
# chain, AUSPOL_N_SIMS=5000 also lowers that guard to match, so the run goes
# through -- but its models are exploratory and must not ship. Harness
# stages run in parallel -- ~12GB free RAM was enough at 5000 (measured
# 2026-09-18); check free memory before a 20000-sim run. Every stage is timed
# and the split printed at the end, because the bottleneck pass is part of
# the job (~/.claude/CLAUDE.md).
set -euo pipefail
cd "$(dirname "$0")/.."
export AUSPOL_N_SIMS="${AUSPOL_N_SIMS:-20000}"
export AUSPOL_POOL_MIN_SIMS="${AUSPOL_POOL_MIN_SIMS:-$AUSPOL_N_SIMS}"
# Pairs to skip on purpose. Default none since 2026-10-13: wa2021 fits with our own poll layers, and the NT pairs
# (and any cycle with too few polls for the trend) score through the thin-cycle estimate (AUSPOL_THIN_CYCLE,
# R/thin_cycle.R). Pete, 2026-10-13: every new election joins the scoreboard and the pooled fits.
export AUSPOL_SKIP_PAIRS="${AUSPOL_SKIP_PAIRS:-}"
# AUSPOL_REBUILD_FROM=<n> resumes at stage n (1-9), e.g. after a later stage failed
# with the harness outputs already fresh on disk. Default 1 = everything.
FROM="${AUSPOL_REBUILD_FROM:-1}"
at_least() { [ "$FROM" -le "$1" ]; }
# Pre-flight: build_seat_context.R (stage 3) requires retirements.csv. Fail in <1s
# before export_published_flags.R or stage 0 mutates output/mp-slope-*.csv.
if at_least 3 && [ ! -s "external/reference/retirements/retirements.csv" ]; then
  echo "!! pre-flight failed: external/reference/retirements/retirements.csv is missing or empty (required by scripts/build_seat_context.R when AUSPOL_REBUILD_FROM <= 3)." >&2
  echo "   Restore/rebuild it with: Rscript scripts/fetch_retirements.R" >&2
  exit 1
fi
# EVERY STAGE SEES THE PUBLISHED CONFIGURATION. Unset switches take their
# scripts/published_flags.R value here, once, so the fit scripts (which read only
# the environment) cannot fall back to a code default that differs from what
# ships (v57's x_notional_adj, 2026-10-02). A switch the caller set wins.
PUBFLAGS=$(Rscript scripts/export_published_flags.R) || { echo "!! export_published_flags.R failed"; exit 1; }
eval "$PUBFLAGS"
echo "   published switches exported for unset names: $(printf '%s
' "$PUBFLAGS" | grep -c '^export')"
if [ "$AUSPOL_N_SIMS" -lt 20000 ]; then echo "!! AUSPOL_N_SIMS=$AUSPOL_N_SIMS: exploratory run, its models must not ship"; fi
LOG="output/rebuild-forecasts-logs"; mkdir -p "$LOG"
# AUSPOL_REBUILD_ONLY=nsw,qld,sa,vic reruns only those backtests at stage 6
# and reuses the others' results -- for an arm whose change cannot reach them
# (the departed-member arms touched nsw/qld/sa/vic and still paid ~7 minutes
# for fed and wa). Stages 1-5 change every backtest's inputs, so it is only
# allowed from stage 6; each reused result is checked in reuse_check().
if [ -n "${AUSPOL_REBUILD_ONLY:-}" ] && [ "$FROM" -lt 6 ]; then
  echo "!! AUSPOL_REBUILD_ONLY needs AUSPOL_REBUILD_FROM >= 6: stages 1-5 change every backtest"; exit 1
fi
# A typo ("nsw, qld", "vict") would otherwise quietly REUSE the harness it
# meant to run: every name must be one of the six, comma-separated, no spaces.
if [ -n "${AUSPOL_REBUILD_ONLY:-}" ]; then
  for _h in ${AUSPOL_REBUILD_ONLY//,/ }; do
    case "$_h" in fed|wa|vic|nsw|qld|sa|nt) ;; *) echo "!! AUSPOL_REBUILD_ONLY: '$_h' is not one of fed,wa,vic,nsw,qld,sa,nt"; exit 1 ;; esac
  done
  case "$AUSPOL_REBUILD_ONLY" in *" "*) echo "!! AUSPOL_REBUILD_ONLY: no spaces, e.g. nsw,qld"; exit 1 ;; esac
fi
# SNAPSHOT EVERYTHING THIS RUN WRITES (Pete, 2026-09-30: "shouldn't restoring be
# instant?"). A marker is touched now; at the end every file under output/ newer
# than it is copied to output/snapshots/<time>-<git>/, so switching back to an
# earlier run is scripts/restore_snapshot.sh (a copy), not a 10-minute rebuild.
SNAP_MARK="output/.rebuild-start"; touch "$SNAP_MARK"
declare -A T0 TT
stage() { T0[$1]=$(date +%s); echo "=== [$1] $(date +%H:%M:%S) ==="; }
done_stage() { TT[$1]=$(( $(date +%s) - T0[$1] )); echo "=== [$1] done in ${TT[$1]}s ==="; }
# EVERY PAIR, not every harness. fed/wa/vic score all their pairs in one
# run; nsw, qld and sa score ONE pair per run, selected by AUSPOL_NSW_PAIR /
# AUSPOL_QLD_PAIR / AUSPOL_SA_PAIR (defaults 2023 / 2024 / 2026). The first
# version of this script ran each harness once, and pool_sharedetail.R
# correctly refused to pool: nsw2019, qld2020 and sa2022 still had an older,
# contaminated file as their newest. Two waves, because the second-pair runs
# are small and the big three plus the flagship pairs already load the box.
run_wave() {  # $1 = XGB_PRIMARY value, $2 = log tag, then "harness:ENV=val" specs
  local xgb="$1" tag="$2"; shift 2
  local thr=2; if [ "$#" -ge 3 ]; then thr=1; fi
  local pids=()
  for spec in "$@"; do
    local h="${spec%%:*}" envs="${spec#*:}"; [ "$envs" = "$spec" ] && envs=""
    local name="$h"; [ -n "$envs" ] && name="${h}_${envs##*=}"
    ( [ -n "$envs" ] && export "$envs"
      export OMP_NUM_THREADS="${OMP_NUM_THREADS:-$thr}" \
             OPENBLAS_NUM_THREADS="${OPENBLAS_NUM_THREADS:-$thr}" \
             MKL_NUM_THREADS="${MKL_NUM_THREADS:-$thr}" \
             NUMEXPR_NUM_THREADS="${NUMEXPR_NUM_THREADS:-$thr}"
      AUSPOL_XGB_PRIMARY="$xgb" Rscript "scripts/backtest_candidate_${h}.R" ) \
      > "$LOG/${tag}_${name}.log" 2>&1 &
    pids+=($!)
  done
  local fail=0
  for p in "${pids[@]}"; do wait "$p" || fail=1; done
  if [ "$fail" -ne 0 ]; then echo "!! a harness failed -- see $LOG/${tag}_*.log"; exit 1; fi
}
free_gb() { local v; v=$(powershell.exe -Command "[int]((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory/1MB)" 2>/dev/null | tr -d '\r\n'); case "$v" in ""|*[!0-9]*) echo 0 ;; *) echo "$v" ;; esac; }
run6() {  # $1 = XGB_PRIMARY value, $2 = log tag -- all 23 pairs across the six harnesses
  # Six harnesses in parallel need ~10GB free at 20,000 sims (fed peaks ~2.3GB). On
  # 2026-09-18 23:40 a six-wide wave was killed by the memory watchdog with 4GB free
  # (Chrome + other Claude sessions held the rest); waves of two fit. Measured, not
  # guessed: the threshold is what the killed and the surviving runs had.
  local fg; fg=$(free_gb)
  # A QUEUE, not fixed waves (Pete, 2026-09-30, "any other bottlenecks?"): the
  # fixed pairs waited for their slower half, and the federal harness (7 pairs,
  # ~4.8 min) left its partner idle -- 9.4 min of wall-clock for 13.9 min of
  # work. Now the next harness starts as soon as a slot frees, longest first.
  # Slots by free memory: 6 at >= 10GB (as before), 3 at >= 6GB (fed peaks
  # ~2.3GB, the rest less), 2 at 5GB, 1 below 5GB. Two copies of one harness
  # never run at once (nsw/qld/sa run twice, and they have never been run concurrently).
  local slots=1
  if [ "${fg:-0}" -ge 10 ]; then slots=6; elif [ "${fg:-0}" -ge 6 ]; then slots=3; elif [ "${fg:-0}" -ge 5 ]; then slots=2; fi
  # AUSPOL_REBUILD_SLOTS caps the slots (2026-10-10: 3.9GB available, fed peaks
  # ~2.3GB, and two slots had been killed at 4GB free): 1 runs the harnesses serially.
  case "${AUSPOL_REBUILD_SLOTS:-}" in ""|*[!0-9]*|0) ;; *) [ "$AUSPOL_REBUILD_SLOTS" -lt "$slots" ] && slots=$AUSPOL_REBUILD_SLOTS ;; esac   # 0 or non-numeric: ignored (0 would hang run_queue)
  local thr=2; if [ "$slots" -ge 3 ]; then thr=1; fi
  echo "   ${fg}GB free -- ${slots} harness slots (threads/proc: OMP=${OMP_NUM_THREADS:-$thr} OPENBLAS=${OPENBLAS_NUM_THREADS:-$thr} MKL=${MKL_NUM_THREADS:-$thr} NUMEXPR=${NUMEXPR_NUM_THREADS:-$thr})"
  local specs=(fed wa vic nsw:AUSPOL_NSW_PAIR=2023 qld:AUSPOL_QLD_PAIR=2024 sa:AUSPOL_SA_PAIR=2026
               qld:AUSPOL_QLD_PAIR=2020 nsw:AUSPOL_NSW_PAIR=2019 sa:AUSPOL_SA_PAIR=2022
               sa:AUSPOL_SA_PAIR=2018 sa:AUSPOL_SA_PAIR=2014 sa:AUSPOL_SA_PAIR=2010
               nsw:AUSPOL_NSW_PAIR=2015 nsw:AUSPOL_NSW_PAIR=2011
               qld:AUSPOL_QLD_PAIR=2017 qld:AUSPOL_QLD_PAIR=2015 qld:AUSPOL_QLD_PAIR=2012
               nt)   # 2026-10-13 coverage program: sa2010-2018, nsw2011/2015, qld2012-2017, and nt (all three NT pairs in one run, like wa)
  local n_specs=${#specs[@]}
  if [ -n "${AUSPOL_REBUILD_ONLY:-}" ] && [ "$2" = "s6" ]; then
    local keep=() s
    for s in "${specs[@]}"; do
      if [[ ",${AUSPOL_REBUILD_ONLY}," == *",${s%%:*},"* ]]; then keep+=("$s"); else reuse_check "$s" "$1"; fi
    done
    specs=("${keep[@]}")
    echo "   AUSPOL_REBUILD_ONLY=${AUSPOL_REBUILD_ONLY}: running ${#specs[@]} of ${n_specs} backtest runs, reusing the rest"
  fi
  run_queue "$1" "$2" "$slots" "${specs[@]}"
}
# A SKIPPED backtest must already have a full-sims, xgb-layer result newer
# than this baseline's as-at predictions (stage 4), or stage 7 would pool a
# result from a different model with nothing to say so. Refuse instead.
# It must also carry the arm fingerprint THIS configuration would write: age alone
# let a result from before a published_flags.R switch flip be reused and pooled
# (review, 8 Nov 2026). scripts/expected_arm_tag.R evaluates the harness's own
# fingerprint block under the current environment.
reuse_check() {  # $1 = "harness[:ENV=year]", $2 = AUSPOL_XGB_PRIMARY for this pass
  local h="${1%%:*}" yr="" pat f envs="" tag
  if [[ "$1" == *=* ]]; then yr="${1##*=}"; envs="${1#*:}"; fi
  tag=$(AUSPOL_XGB_PRIMARY="$2" Rscript scripts/expected_arm_tag.R "$h" $envs) || { echo "!! AUSPOL_REBUILD_ONLY: expected_arm_tag.R failed for ${1}"; exit 1; }
  [ -n "$tag" ] || { echo "!! AUSPOL_REBUILD_ONLY: empty arm fingerprint for ${1} (no AUSPOL_* set?)"; exit 1; }
  case "$h" in nsw|qld) pat="backtest-${h}${yr}-sharedetail-" ;; *) pat="backtest-${h}-sharedetail-" ;; esac
  pat="${pat}*${tag}-g"
  # SA's file names carry no election, so sa2022 and sa2026 would both match
  # the newest SA file: take the newest whose own pair column is the one wanted.
  f=""
  local c
  for c in $(ls -t output/${pat}*.csv 2>/dev/null | grep -v -- '-n[0-9]*-'); do
    if [ -z "$yr" ] || [ "$(sed -n 2p "$c" | awk -F, '{print $5}' | tr -d '"\r')" = "${h}${yr}" ]; then f="$c"; break; fi
  done
  if [ -z "$f" ] || [ ! "$f" -nt output/xgb-primary-asat-predictions.csv ] || ! sed -n 2p "$f" | grep -qE ',1\s*$'; then
    echo "!! AUSPOL_REBUILD_ONLY: cannot reuse ${1}: newest result with this configuration's fingerprint (${tag}) '${f:-none}' is missing, older than this baseline's as-at predictions, or not an xgb-layer run -- run it too"
    exit 1
  fi
  echo "   reusing ${1}: $(basename "$f")"
}
run_queue() {  # $1 = XGB_PRIMARY, $2 = log tag, $3 = slots, then "harness:ENV=val" specs, longest first
  local xgb="$1" tag="$2" slots="$3"; shift 3
  local thr=2; if [ "$slots" -ge 3 ]; then thr=1; fi
  local pending=("$@") fail=0
  declare -A running=()   # pid -> harness
  while [ "${#pending[@]}" -gt 0 ] || [ "${#running[@]}" -gt 0 ]; do
    # Launch what fits: a free slot and no copy of that harness already running.
    local next=() launched=0
    for spec in "${pending[@]}"; do
      local h="${spec%%:*}" busy=0
      for p in "${!running[@]}"; do [ "${running[$p]}" = "$h" ] && busy=1; done
      if [ "${#running[@]}" -lt "$slots" ] && [ "$busy" -eq 0 ]; then
        local envs="${spec#*:}"; [ "$envs" = "$spec" ] && envs=""
        local name="$h"; [ -n "$envs" ] && name="${h}_${envs##*=}"
        ( [ -n "$envs" ] && export "$envs"
          export OMP_NUM_THREADS="${OMP_NUM_THREADS:-$thr}" \
                 OPENBLAS_NUM_THREADS="${OPENBLAS_NUM_THREADS:-$thr}" \
                 MKL_NUM_THREADS="${MKL_NUM_THREADS:-$thr}" \
                 NUMEXPR_NUM_THREADS="${NUMEXPR_NUM_THREADS:-$thr}"
          AUSPOL_XGB_PRIMARY="$xgb" Rscript "scripts/backtest_candidate_${h}.R" ) \
          > "$LOG/${tag}_${name}.log" 2>&1 &
        running[$!]="$h"; launched=1
      else
        next+=("$spec")
      fi
    done
    pending=("${next[@]}")
    [ "${#running[@]}" -eq 0 ] && break
    # Wait for any one harness; -p names the job reaped, so its slot is freed
    # exactly once and its own exit status is the one checked (a second `wait`
    # on a reaped pid would report "not a child" as a failure).
    local done_pid="" st=0
    wait -n -p done_pid "${!running[@]}" || st=$?
    [ "$st" -ne 0 ] && { fail=1; echo "!! harness ${running[$done_pid]:-?} exited $st"; }
    unset "running[$done_pid]"
  done
  if [ "$fail" -ne 0 ]; then echo "!! a harness failed -- see $LOG/${tag}_*.log"; exit 1; fi
}

# STAGE 1 AT REDUCED SIMS. The sharedetail point estimate (base_pred) is
# deterministic -- seat_share_rmse(shares, fb) on the pre-simulation matrix --
# so 20,000 draws buy nothing here; the draws matter at stage 6. 2,000 keeps
# the totals/allprobs files it also writes sane and cuts stage 1 by ~80%.
# pool_sharedetail's sims floor follows it for this stage only.
# STATE NOTIONALS first (AUSPOL_STATE_NOTIONAL, v57): the harnesses read them as
# the prior on redistribution pairs and stage 3 reads them for x_notional_adj.
# Rebuilt every run from output/booths/ so they can never lag the booth data
# (an input built outside this script goes stale: level-pred.csv, 2026-09-28).
# Its own checks (class shares equal the district files; unchanged-boundary
# pairs reproduce the actual result) fail the rebuild rather than warn.
if at_least 1; then
  python scripts/build_state_notionals.py > "$LOG/s1_notionals.log" 2>&1 || { echo "!! build_state_notionals.py failed its checks -- see $LOG/s1_notionals.log"; exit 1; }
fi
# BLUDGERTRACK POLL TABLES (AUSPOL_POLL_BT, 2026-10-13): every stage reads polls through load_polls(), so the
# table is parsed from the raw XML on disk before anything else (no fetch; refetch by hand with --fetch=).
if [ "${AUSPOL_POLL_BT:-1}" = "1" ]; then
  Rscript scripts/build_bludgertrack_polls.R > "$LOG/s0_bludgertrack.log" 2>&1 || { echo "!! build_bludgertrack_polls.R failed -- see $LOG/s0_bludgertrack.log"; exit 1; }
fi
# MP slopes (time-forward since 2026-10-14) were refitted only by hand, so a new pair or a fix left the table stale.
# Full rebuilds only: a resume (FROM >= 2) reuses stage 1-5 outputs built with the existing table, and refitting
# here would mix the two (review 2026-10-14); and it no longer depends on the Poll Bludger switch.
if at_least 1; then
  Rscript scripts/fit_mp_slope.R > "$LOG/s0_mp_slope.log" 2>&1 || { echo "!! fit_mp_slope.R failed -- see $LOG/s0_mp_slope.log"; exit 1; }
fi
# ENDORSEMENT FEATURES (AUSPOL_XGB_ENDORSE): only when the switch is on.
if at_least 3 && [ "${AUSPOL_XGB_ENDORSE:-0}" = "1" ]; then
  python scripts/build_endorsement_features.py > "$LOG/s3_endorse.log" 2>&1 || { echo "!! build_endorsement_features.py failed -- see $LOG/s3_endorse.log"; exit 1; }
fi
# BOOTH FEATURES (AUSPOL_XGB_BOOTH): read by stage 3 and the live forecast.
# Only when the switch is on: a refused feature must not be able to fail a
# production rebuild on a bad input (review, 2026-10-02).
if at_least 3 && [ "${AUSPOL_XGB_BOOTH:-0}" = "1" ]; then
  python scripts/build_booth_features.py > "$LOG/s3_booth.log" 2>&1 || { echo "!! build_booth_features.py failed -- see $LOG/s3_booth.log"; exit 1; }
fi
# SEAT CONTEXT (AUSPOL_SEAT_CONTEXT_FILL, shipped): incumbent party, retiring and first-term member from our own
# corpus, read by stage 3. It was outside the pipeline until 2026-10-20 and had gone stale at 24 of 35 elections,
# so the shipped fill reached none of nsw2011/15, nt, qld2012-17, sa2010-18. ~7 s.
if at_least 3; then
  Rscript scripts/build_seat_context.R > "$LOG/s3_seat_context.log" 2>&1 || { echo "!! build_seat_context.R failed -- see $LOG/s3_seat_context.log"; exit 1; }
fi
# COUNCIL HISTORY (AUSPOL_XGB_COUNCIL): read by stage 3 and the live forecast.
# Rebuilt whenever stage 3 runs, from the parsed council results on disk.
# Its seat-to-council overlap table was outside the pipeline until 2026-11-12 and had gone stale: built 8 Oct, before
# nsw2007/11, qld2009/12/15, sa2006/10/14 and vic2006 joined the corpus, so no candidate there could match a council
# (71 nsw2011 elected councillors read as "never stood"). Rebuilt here when candidacies.csv or the script is newer.
if at_least 3; then
  if [ ! -s output/lga-district-overlap.csv ] || [ output/candidacies.csv -nt output/lga-district-overlap.csv ] || [ scripts/build_lga_district_overlap.R -nt output/lga-district-overlap.csv ]; then
    echo "-- LGA overlap: rebuilding (missing, or older than candidacies.csv or its script)"
    Rscript scripts/build_lga_district_overlap.R > "$LOG/s3_lga_overlap.log" 2>&1 || { echo "!! build_lga_district_overlap.R failed -- see $LOG/s3_lga_overlap.log"; exit 1; }
  else
    echo "-- LGA overlap: up to date, kept"
  fi
  python scripts/build_council_history.py > "$LOG/s3_council.log" 2>&1 || { echo "!! build_council_history.py failed -- see $LOG/s3_council.log"; exit 1; }
fi
# BUCKET SPLIT FILE (AUSPOL_BUCKET_SPLIT_SRC, shipped 2026-11-06): output/minor-class-shares-resid-v2.csv is rebuilt
# from candidacies.csv, so the file the harnesses split the unpolled bucket with comes from committed code.
# 6.4 min, so it is skipped when the file is newer than everything it reads (6 Nov: a rerun was byte-identical):
# candidacies.csv, the audit file, the script, DESCRIPTION and every R/ file it load_all()s. A non-default
# AUSPOL_SEED or AUSPOL_MC_ARM, or AUSPOL_MC_FORCE=1, always rebuilds. The decision and its reason are printed.
# Not tracked: the seed a file was BUILT with. After a hand run at a non-default seed, rebuild with AUSPOL_MC_FORCE=1.
if at_least 1; then
  MC_OUT=output/minor-class-shares-resid-v2.csv; mc_why=""
  if [ ! -f "$MC_OUT" ]; then mc_why="file missing"; fi
  for f in output/candidacies.csv output/statewide-forecast-audit-base27sepB.csv scripts/fit_minor_candidates.R DESCRIPTION R/*.R; do
    if [ -z "$mc_why" ] && [ ! -e "$f" ]; then mc_why="$f missing (the build will say why)"; fi
    if [ -z "$mc_why" ] && [ "$f" -nt "$MC_OUT" ]; then mc_why="$f is newer"; fi
  done
  if [ -z "$mc_why" ] && { [ "${AUSPOL_SEED:-42}" != "42" ] || [ -n "${AUSPOL_MC_ARM:-}" ] || [ "${AUSPOL_MC_FORCE:-0}" = "1" ]; }; then
    mc_why="AUSPOL_SEED/AUSPOL_MC_ARM/AUSPOL_MC_FORCE set"
  fi
  # LIVE ELECTION ROW (Pete, 10 Nov 2026, walked on the VEC final list: no favourite changed, max win-probability move
  # 0.4 points). The file also predicts vic2026 from its nominated candidates, so the live forecast splits the unpolled
  # bucket by the 2026 field instead of falling back to vic2022's mix (FST1!). Every earlier election's rows are
  # byte-identical to an ordinary run (checked 10 Nov). Set inline here, not in published_flags.R: only this script
  # reads it, and a published value would enter every harness's arm fingerprint. After 28 Nov, once vic2026 has votes in
  # candidacies.csv, fit_minor_candidates.R stops with MC0! "already has votes": set MC_LIVE_EL to "" (or the next
  # election) then. Only the class-shares file is promoted; the -live oof file stays suffixed (its reader,
  # AUSPOL_CLASS_SPLIT, is off).
  MC_LIVE_EL="nsw2027"
  if [ -z "$mc_why" ] && [ -n "$MC_LIVE_EL" ] && ! grep -q "^$MC_LIVE_EL," "$MC_OUT"; then
    mc_why="no $MC_LIVE_EL row in $MC_OUT"
  fi
  if [ -n "$mc_why" ]; then
    echo "   bucket split file: rebuilding ($mc_why)"
    if [ -n "$MC_LIVE_EL" ]; then
      AUSPOL_MC_OWN_RULE=v2 AUSPOL_MC_LIVE="$MC_LIVE_EL" Rscript scripts/fit_minor_candidates.R > "$LOG/s0_minor_cand.log" 2>&1 || { echo "!! fit_minor_candidates.R (v2, live $MC_LIVE_EL) failed -- see $LOG/s0_minor_cand.log"; exit 1; }
      MC_LIVE_OUT=output/minor-class-shares-resid-v2-live.csv
      grep -q "^$MC_LIVE_EL," "$MC_LIVE_OUT" || { echo "!! $MC_LIVE_OUT has no $MC_LIVE_EL row"; exit 1; }
      cp "$MC_LIVE_OUT" "$MC_OUT" && echo "   bucket split file: promoted $MC_LIVE_OUT (with $MC_LIVE_EL) to $MC_OUT"
    else
      AUSPOL_MC_OWN_RULE=v2 Rscript scripts/fit_minor_candidates.R > "$LOG/s0_minor_cand.log" 2>&1 || { echo "!! fit_minor_candidates.R (v2) failed -- see $LOG/s0_minor_cand.log"; exit 1; }
    fi
  else
    echo "   bucket split file: current, not rebuilt (newer than everything it reads)"
  fi
fi
# AUSPOL_ONP_IN_TRAINING=1 (default 1 since 23 Nov 2026; docs/plans/prereg-onp-direct-model-2026-11-22.md, Amendment 1): One Nation's
# no-history allocation is part of the base the as-at trees TRAIN on, so stage 1 runs it at its published values
# instead of pinning it off. post_xgb_switches() drops the two One Nation switches under the same setting.
if [ "${AUSPOL_ONP_IN_TRAINING:-1}" = "1" ]; then S1_ONP_RULE=1; S1_ONP_ORDER=senate_rank; echo "   ONT1  stage 1 runs One Nation's allocation (AUSPOL_ONP_IN_TRAINING=1, AUSPOL_ONP_ALLOC=${AUSPOL_ONP_ALLOC:-model}): the trees train on it";
else S1_ONP_RULE=0; S1_ONP_ORDER=federal; fi
if at_least 1; then stage "1-harnesses-base_pred"; AUSPOL_XGB_BASE_RECORD=1 AUSPOL_REENTRY=0 AUSPOL_NEW_IND_SHRINK=0 AUSPOL_DEPARTED_SUCCESSOR=0 AUSPOL_IND_PERSON=0 AUSPOL_GRN_TREE_SHRINK=0 AUSPOL_LEVEL_RECENT=0 AUSPOL_IND_TYPICAL=0 AUSPOL_IND_MIXTURE=0 AUSPOL_IND_RETURN=0 AUSPOL_LEVEL_CONSERVE=0 AUSPOL_ONP_NEWSEAT_RULE=$S1_ONP_RULE AUSPOL_ONP_ORDER=$S1_ONP_ORDER AUSPOL_SEAT_SWING_PORT_3C=0 AUSPOL_IND_GAP_RESTAND=0 AUSPOL_SWING_FORM=points AUSPOL_N_SIMS="${AUSPOL_STAGE1_SIMS:-2000}" run6 0 s1; done_stage "1-harnesses-base_pred"; fi
if at_least 2; then stage "2-pool-sharedetail";    AUSPOL_POOL_MIN_SIMS="${AUSPOL_STAGE1_SIMS:-2000}" Rscript scripts/pool_sharedetail.R      > "$LOG/s2_pool.log" 2>&1; done_stage "2-pool-sharedetail"; fi
# AUSPOL_LEVEL_PRED_RECENT=1 (audit F12, plans/prereg-live-level-pred-2026-10-25.md): build_level_pred.R blends
# level_pred with the stage-5b tables, so build those two first (poll and candidacy inputs only; stage 5b
# rebuilds them again, identically). Off (published "0"), these two builders do not run here.
if at_least 3 && [ "${AUSPOL_LEVEL_PRED_RECENT:-0}" = "1" ]; then
  Rscript scripts/build_fed_state_breakdowns.R > "$LOG/s3_fed_breakdowns.log" 2>&1 || { echo "!! build_fed_state_breakdowns.R failed -- see $LOG/s3_fed_breakdowns.log"; exit 1; }
  Rscript scripts/build_level_recent_table.R > "$LOG/s3_level_recent.log" 2>&1 || { echo "!! build_level_recent_table.R failed -- see $LOG/s3_level_recent.log"; exit 1; }
fi
# A failed build_level_pred.R stops the rebuild WITH A MESSAGE, at every setting: the trees must never train on
# the previous run's level-pred.csv. (set -e already stopped here, silently; the message is what is new.)
if at_least 3; then stage "3-features";            Rscript scripts/build_level_pred.R > "$LOG/s3_level.log" 2>&1 || { echo "!! build_level_pred.R failed -- see $LOG/s3_level.log (the trees would otherwise train on the old level-pred.csv)"; exit 1; }; Rscript scripts/fit_xgb_primary_v6.R    > "$LOG/s3_v6.log"   2>&1; done_stage "3-features"; fi
if at_least 4; then stage "4-asat-models";         Rscript scripts/fit_xgb_primary_asat.R  > "$LOG/s4_asat.log" 2>&1; done_stage "4-asat-models"; fi
if at_least 4; then stage "4b-asat-flow-models";   Rscript scripts/fit_xgb_flows_asat.R    > "$LOG/s4b_flows.log" 2>&1; done_stage "4b-asat-flow-models"; fi
# 4c TIME-FORWARD FLOW MODELS (AUSPOL_FLOW_TF, shipped 2026-10-12): the tagged as-at models, vic2026's
# included, at the shipped tag and half-life. After 4b, whose manifest gives nrounds.
if at_least 4; then stage "4c-tf-flow-models";     Rscript scripts/fit_xgb_flows_tf.R      > "$LOG/s4c_flows_tf.log" 2>&1 || { echo "!! fit_xgb_flows_tf.R failed -- see $LOG/s4c_flows_tf.log"; exit 1; }; done_stage "4c-tf-flow-models"; fi
if at_least 5; then stage "5-production-model";    Rscript scripts/fit_xgb_primary_v6_final.R > "$LOG/s5_final.log" 2>&1; done_stage "5-production-model"; fi
# 5b the recent-poll level table (AUSPOL_LEVEL_RECENT): each election's UNBLENDED day-before trend, poll mean
# and result, which the harnesses fit their blend constant on. Before stage 6, which reads it.
# The federal polls' state breakdowns the blend adds at AUSPOL_LEVEL_FED_R (shipped 0.15), first: the table's k fit reads them.
if at_least 5; then Rscript scripts/build_fed_state_breakdowns.R > "$LOG/s5b_fed_breakdowns.log" 2>&1 || { echo "!! build_fed_state_breakdowns.R failed -- see $LOG/s5b_fed_breakdowns.log"; exit 1; }; fi
if at_least 5; then Rscript scripts/build_level_recent_table.R > "$LOG/s5b_level_recent.log" 2>&1 || { echo "!! build_level_recent_table.R failed -- see $LOG/s5b_level_recent.log"; exit 1; }; fi
# Leader ratings for the forecast pages (display only; published, downloaded by forecast.yaml).
if at_least 5; then Rscript scripts/build_leader_ratings.R > "$LOG/s5b_leader_ratings.log" 2>&1 || { echo "!! build_leader_ratings.R failed -- see $LOG/s5b_leader_ratings.log"; exit 1; }; fi
# PREVIOUS ELECTION'S EARLY-VOTE SHARE BY SEAT (AUSPOL_DEMO_RESID_EARLY, shipped 2026-11-24): read by the demographic
# correction in stage 6, the live forecast and the promote step. Built from the booth files and the candidate corpus
# on disk, ~3 s. In the pipeline from day one so it cannot go stale beside a rebuilt corpus.
# Gated on the switch (shell default = the shipped "1"), so turning the feature off also stops its builder being able
# to fail a rebuild. Skipped under AUSPOL_REBUILD_ONLY when the table exists: a partial stage 6 reuses the other
# harnesses' results, and they must all have read one vintage of it.
if at_least 6 && [ "${AUSPOL_DEMO_RESID_EARLY:-1}" != "0" ]; then
  if [ -n "${AUSPOL_REBUILD_ONLY:-}" ] && [ -f output/prev-early-share.csv ]; then
    echo "   PES0  AUSPOL_REBUILD_ONLY set: reusing output/prev-early-share.csv as it stands"
  else
    { Rscript scripts/early_vote_panel.R && Rscript scripts/build_prev_early_share.R; } > "$LOG/s5c_prev_early.log" 2>&1 || { echo "!! early_vote_panel.R / build_prev_early_share.R failed -- see $LOG/s5c_prev_early.log"; exit 1; }
  fi
fi
# PREVIOUS ELECTION'S POSTAL AND ABSENT SHARE BY SEAT (AUSPOL_VOTE_TYPE_FEAT, SHIPPED 2 Dec 2026, default "1";
# plans/prereg-vote-type-followup-2026-12-01.md): the independents' shift in the demographic correction. The table is
# TRACKED (external/reference/vote-type/), so rebuilding it here leaves a diff to commit if a count changed. The shell
# default here must flip with published_flags.R and vote_type_mode()'s inline default if the switch ever ships.
if at_least 6 && [ "${AUSPOL_VOTE_TYPE_FEAT:-1}" != "0" ]; then
  if [ -n "${AUSPOL_REBUILD_ONLY:-}" ] && [ -f external/reference/vote-type/prev-vote-type-share.csv ]; then
    echo "   VTB0  AUSPOL_REBUILD_ONLY set: reusing external/reference/vote-type/prev-vote-type-share.csv as it stands"
  else
    Rscript scripts/build_prev_vote_type_share.R > "$LOG/s5c_prev_vote_type.log" 2>&1 || { echo "!! build_prev_vote_type_share.R failed -- see $LOG/s5c_prev_vote_type.log"; exit 1; }
  fi
fi
run_stage6() {
  # the seat-size spread table this pass reads, kept so stage 7's refit can be compared against it
  [ -f output/spread-by-size.csv ] && cp output/spread-by-size.csv "$LOG/spread-by-size-read-by-s6.csv"
  # ...and the composition spread, time-forward level_sd (AUSPOL_LEVEL_SD_TF=1), and error quantiles, which have the same lag
  for _t in spread-by-composition level-sd-tf error-quantiles; do rm -f "$LOG/$_t-read-by-s6.csv"; [ -f "output/$_t.csv" ] && cp "output/$_t.csv" "$LOG/$_t-read-by-s6.csv"; done
  # NSW exhaust rates measured from NSWEC's DOP pages (AUSPOL_NSW_EXHAUST_SRC="measured", shipped 8 Nov 2026):
  # gitignored output, so it is built here, before the NSW harness reads it (~10 s).
  Rscript scripts/build_nsw_exhaust_measured.R > "$LOG/s6_nsw_exhaust_measured.log" 2>&1 || { echo "!! build_nsw_exhaust_measured.R failed -- see $LOG/s6_nsw_exhaust_measured.log"; exit 1; }
  export AUSPOL_STAGE6_START=$(date +%s); rm -rf output/upset-floor-raw; stage "6-harnesses-shipped";   run6 1 s6; done_stage "6-harnesses-shipped"
  # 6b UPSET INSURANCE (AUSPOL_UPSET_FLOOR=1, R/upset_floor.R): mixes THIS run's
  # stage-6 win probabilities with a time-forward-fitted floor for minor
  # contenders, in place (raw copies kept), before anything scores them.
  if [ "${AUSPOL_UPSET_FLOOR:-0}" = "1" ]; then
    Rscript scripts/apply_upset_floor.R > "$LOG/s6b_upset.log" 2>&1 || { echo "!! apply_upset_floor.R failed -- see $LOG/s6b_upset.log"; exit 1; }
    grep -E "^UF9" "$LOG/s6b_upset.log"
  fi
}
run_stage7() {
  stage "7-pool-and-forecasts";  Rscript scripts/pool_backtests.R        > "$LOG/s7_pool.log" 2>&1
                                 Rscript scripts/build_forecasts_table.R > "$LOG/s7_forecasts.log" 2>&1
                                 # seat-size spread table (AUSPOL_SIZE_SD): refitted from this run's published shares
                                 Rscript scripts/fit_spread_by_size.R    > "$LOG/s7_spread_size.log" 2>&1 || { echo "!! fit_spread_by_size.R failed -- see $LOG/s7_spread_size.log"; exit 1; }
                                 # seat-composition spread table (AUSPOL_COMPOSITION_SD): same inputs, same lag rule as the size table
                                 Rscript scripts/fit_spread_by_composition.R > "$LOG/s7_spread_comp.log" 2>&1 || { echo "!! fit_spread_by_composition.R failed -- see $LOG/s7_spread_comp.log"; exit 1; }
                                 # strictly time-forward level_sd table (AUSPOL_LEVEL_SD_TF): must run after spread_by_size & spread_by_composition, before fit_error_distribution.R
                                 if [ "${AUSPOL_LEVEL_SD_TF:-1}" = "1" ]; then Rscript scripts/fit_level_sd_tf.R > "$LOG/s7_level_sd_tf.log" 2>&1 || { echo "!! fit_level_sd_tf.R failed -- see $LOG/s7_level_sd_tf.log"; exit 1; }; fi
                                 # empirical error quantiles (AUSPOL_ERROR_DIST): same inputs, same lag rule as the spread tables
                                 Rscript scripts/fit_error_distribution.R > "$LOG/s7_error_dist.log" 2>&1 || { echo "!! fit_error_distribution.R failed -- see $LOG/s7_error_dist.log"; exit 1; }
                                 done_stage "7-pool-and-forecasts"
}
if at_least 6; then run_stage6; fi
if at_least 7; then run_stage7
  # SPREAD-TABLE LAG (Pete, 2026-10-14): the table is fitted on stage 6's own shares, so stage 6 read the previous
  # run's. The spread never moves a share, so if the refit matches what stage 6 read, stage 6 was exact; if it moved
  # (by more than AUSPOL_SPREAD_RERUN_TOL in any scored target's widening factor), stages 6-7 run once more on the
  # refitted table. The second refit sees the same shares, so it cannot move again. Costs ~57 min only when it moves.
  # The composition spread and error quantiles (2026-10-17) are compared byte for byte: a refit on the same
  # shares writes the same file, so any difference means stage 6 read a stale table.
  other_moved() {
    local _m=""
    for _t in spread-by-composition level-sd-tf error-quantiles; do
      if [ -f "$LOG/$_t-read-by-s6.csv" ] && ! cmp -s "$LOG/$_t-read-by-s6.csv" "output/$_t.csv"; then _m="$_m $_t"; fi
      if [ ! -f "$LOG/$_t-read-by-s6.csv" ] && [ -f "output/$_t.csv" ]; then _m="$_m $_t(new)"; fi
    done
    echo "$_m"
  }
  if at_least 6 && [ -f "$LOG/spread-by-size-read-by-s6.csv" ]; then
    rc=0; Rscript scripts/compare_spread_tables.R "$LOG/spread-by-size-read-by-s6.csv" output/spread-by-size.csv > "$LOG/s7_spread_compare.log" 2>&1 || rc=$?
    cat "$LOG/s7_spread_compare.log"
    om=$(other_moved); echo "   SPZ3  composition/error tables moved since stage 6 read them:${om:- none}"
    if [ "$rc" -eq 3 ] || [ -n "$om" ]; then
      echo "   spread table(s) moved -- rerunning stages 6-7 on the refitted tables"
      run_stage6; run_stage7
      rc=0; Rscript scripts/compare_spread_tables.R "$LOG/spread-by-size-read-by-s6.csv" output/spread-by-size.csv > "$LOG/s7_spread_compare2.log" 2>&1 || rc=$?
      cat "$LOG/s7_spread_compare2.log"
      om=$(other_moved); echo "   SPZ3  after the rerun, moved:${om:- none}"
      if [ -n "$om" ]; then echo "!! SPZ3! composition/error table moved again after the rerun:$om -- the fit is not share-only; nothing published"; exit 1; fi
      if [ "$rc" -eq 3 ]; then echo "!! SPZ2! spread table moved again after the rerun -- the fit is not share-only; nothing published"; exit 1; fi
      if [ "$rc" -ne 0 ]; then echo "!! compare_spread_tables.R failed -- see $LOG/s7_spread_compare2.log"; exit 1; fi
    elif [ "$rc" -ne 0 ]; then echo "!! compare_spread_tables.R failed -- see $LOG/s7_spread_compare.log"; exit 1; fi
  else
    echo "   SPZ2  spread-table comparison skipped: stage 6 did not run in this invocation (AUSPOL_REBUILD_FROM=$FROM)"
  fi
fi
if at_least 8; then stage "8-ledger";              Rscript scripts/build_aef_comparison.R  > "$LOG/s8_comp.log" 2>&1   # aef-comparison-full.csv, the ledger's seat-probability input -- was missing from the first draft, so the ledger's log loss came out identical to the run before (2026-09-18)
                               Rscript scripts/build_aef7_tcp_actual.R > "$LOG/s8_tcp.log" 2>&1
                               Rscript scripts/build_aef7_ledger_data.R > "$LOG/s8_ledger.log" 2>&1
                               Rscript scripts/build_published_predictions.R > "$LOG/s8_predictions.log" 2>&1 || { echo "!! build_published_predictions.R failed -- see $LOG/s8_predictions.log"; exit 1; }   # every published prediction, and the ledger's every-candidate view
                               Rscript scripts/build_aef7_ledger_html.R > "$LOG/s8_ledger_html.log" 2>&1; done_stage "8-ledger"; fi

# 9. PROMOTE AND PUBLISH (AUSPOL_PUBLISH=1). The daily forecast workflow downloads
# the `shipped-models` release; on 2026-09-19 it was found eight days behind the
# code. A rebuild that ships is not shipped until the release carries it, so the
# driver does it, gated so an exploratory run cannot publish by accident.
if [ "${AUSPOL_PUBLISH:-0}" = "1" ] && [ "$AUSPOL_N_SIMS" -ge 20000 ]; then
  # Old logs removed first: on 2026-09-28 a refused promote left the 20 Sep
  # publish log in place and the grep below printed its "uploaded" line.
  stage "9-promote-publish";  rm -f "$LOG/s9_promote.log" "$LOG/s9_publish.log"
  # The promote step writes seat-poll-blend-vic2026.csv from seat_polls.csv: refresh the live election's Wikipedia
  # page first, so a seat poll published since the last fetch ships (12 Nov 2026). A failure warns, never blocks.
  Rscript scripts/fetch_seat_polls.R --refresh-live > "$LOG/s9_seatpolls.log" 2>&1 || echo "!! fetch_seat_polls.R --refresh-live failed -- shipping the seat polls already on disk; see $LOG/s9_seatpolls.log"
  grep -hE "REFRESHED|SPF0!|SPF1" "$LOG/s9_seatpolls.log" || true
  if Rscript scripts/promote_rebuild.R > "$LOG/s9_promote.log" 2>&1 && Rscript scripts/publish_shipped_release.R > "$LOG/s9_publish.log" 2>&1; then
    grep -h "^PA0\|^PA5\|^PR4  uploaded\|^PR1!" "$LOG/s9_promote.log" "$LOG/s9_publish.log" || true
  else
    echo "!! stage 9 FAILED -- nothing published; see $LOG/s9_promote.log / s9_publish.log"; tail -3 "$LOG/s9_promote.log" "$LOG/s9_publish.log" 2>/dev/null
  fi
  done_stage "9-promote-publish"
elif [ "${AUSPOL_PUBLISH:-0}" = "1" ]; then
  echo "!! AUSPOL_PUBLISH=1 ignored: exploratory sims (AUSPOL_N_SIMS=$AUSPOL_N_SIMS) must not ship"
fi

echo; echo "=== stage split (seconds) ==="
total=0; for k in "${!TT[@]}"; do total=$(( total + TT[$k] )); done
for k in $(printf '%s\n' "${!TT[@]}" | sort); do printf '  %-26s %6ds  %3d%%\n' "$k" "${TT[$k]}" $(( 100 * TT[$k] / total )); done
echo "  total: ${total}s"
grep -h "^XA4  pooled\|^FT1\|^AEFL5" "$LOG/s4_asat.log" "$LOG/s7_forecasts.log" "$LOG/s8_ledger.log" 2>/dev/null || true
# THE INPUTS THAT CAN SILENTLY DO NOTHING, said out loud at the end: a missing how-to-vote or
# by-election table, a fit that could not be made, a seat that did not match. Review gate 2026-09-19.
echo; echo "=== input-switch coverage (stage 6 logs) ==="
grep -h "^HTV0!\|^HTV9!\|^BF0b!\|^BF0o!\|^BF0m!\|SKIPPED" "$LOG"/s6_*.log 2>/dev/null | sort | uniq -c | sort -rn | head -20 || true
grep -h "^HTV1\|^BF0b " "$LOG"/s6_*.log 2>/dev/null | sed "s/ (.*//" | sort | uniq -c | head -30 || true

# Snapshot: every file this run wrote (see SNAP_MARK above), logs included.
SNAP="output/snapshots/$(date +%Y%m%d-%H%M)-$(git rev-parse --short HEAD)-from${FROM}"
mkdir -p "$SNAP"
find output -type f -newer "$SNAP_MARK" -not -path "output/snapshots/*" -print0 |
  while IFS= read -r -d '' f; do mkdir -p "$SNAP/$(dirname "${f#output/}")"; cp -p "$f" "$SNAP/${f#output/}"; done
echo "SNAP1 wrote $(find "$SNAP" -type f | wc -l) files ($(du -sh "$SNAP" | cut -f1)) to $SNAP -- restore with: bash scripts/restore_snapshot.sh $SNAP"
