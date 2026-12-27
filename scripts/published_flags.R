# THE PUBLISHED CONFIGURATION, IN ONE PLACE.
#
# Every AUSPOL_* switch the forecast honours, with the value the published
# Victoria forecast runs at. Two things read this file:
#
#   scripts/fit_seats_full.R   applies it to every switch the caller left unset
#                              and refuses to write the published filename when
#                              any switch differs (its S6 check);
#   scripts/harness_defaults.R applies it to every switch the caller left unset
#                              in the five backtest harnesses, so an unadorned
#                              harness run measures what ships.
#
# WHY. On 2026-09-06 the "shipped config" harness runs behind a day of
# headline numbers turned out to have surge-v2 OFF (fit_seats_full.R has it
# ON) and the v1 national salience ratio ON (fit_seats_full.R never reads it).
# fed2025 read 0.2886 against AE Forecasts' 0.3025; what actually ships scores
# 0.3017. And fit_seats_full.R's own RUN_FLAGS list still said shrink 0.10 a
# day after the code default moved to 0.01, so a run with surge-v2 switched
# off would have overwritten the published file as a "default run". A list
# maintained in two places drifts in both; this is the only copy.
#
# RULE: a Sys.getenv("AUSPOL_...") default anywhere in scripts/ or R/ that
# disagrees with this file is a bug in whichever is wrong. When a new switch
# is added to fit_seats_full.R, add it here in the same commit.
PUBLISHED_FLAGS <- c(
  # the seat model
  AUSPOL_SHRINK              = "0.01",       # calibration coin toss; a CAP on every seat, lowest the evidence allows
  AUSPOL_COV_LOO             = "1",          # statewide correlation held out of its own target; 0 = the in-sample matrix
  AUSPOL_COV_TF              = "0",          # time-forward statewide correlation: only pairs strictly BEFORE the target, shrunk by w=LAMBDA*n/(n+K). Only read when AUSPOL_PARTY_COR is on, which it is not (2026-10-16). Leave-one-out (COV_LOO) still trains on LATER elections: nsw2019 got an ONP-LNP correlation (-0.38) learned mostly from sa2026. Reaches the vic/nsw/qld/sa harnesses via statewide_cor(); needs output/statewide-cov.rds rebuilt (by_target_tf).
  AUSPOL_LEVEL_SD            = "1.10,8.67",  # fallback level-dependent seat variance, a + b*sqrt(p(1-p))
  AUSPOL_LEVEL_SD_TF         = "1",          # SHIPPED 2026-12-19 (R/level_sd_tf.R, scripts/fit_level_sd_tf.R -> output/level-sd-tf.csv): strictly time-forward level_sd(target) fitted on prior size_f*comp_f-adjusted sharedetail residuals (HL=8y recency decay, netted by 1.5^2 for exact harness_sw_net_sd parity). Fixes post-Wave-10 under-confidence slope (All-20 Sl0 1.097 -> 1.006, Modern-14 1.182 -> 1.061, AEF-8 1.244 -> 1.107) while improving LL across all 3 cohorts (AEF-8 -0.0013, Modern-14 -0.0013, All-20 -0.0004), joint seat-total CRPS (AEF-8 3.614 -> 3.473), and Majority LL (0.271 -> 0.260). "0" = legacy 1.10,8.67.
  AUSPOL_DEV_SLOPE_MODE      = "screened",   # candidate-conditional slopes + salience screen (arm CS)
  AUSPOL_HONOUR_DEPARTED     = "1",          # a departed class leader's base decays toward the measured 0.38 retention rate, independent of whether the screen separately permits a new emergence (0.907/1.0 previously applied even when the "same" candidate was an unrelated minor figure, e.g. Morwell/Tracie Lund masking Russell Northe's real departure). 2026-09-06's refusal conflated "departure" with "no new emergence" as one mechanism; re-measured 2026-09-18 on the fuller 593-case corpus -- docs/reviews/departed-leader-retention-2026-09-15.md, docs/reviews/departed-leader-honour-fix-2026-09-18.md. Isolated in base_pred: pooled log loss 0.2810->0.2801 (5 harnesses, n=1751), vic2022 alone 0.2789->0.2587, Morwell 3.049->1.877.
  AUSPOL_DEPARTED_HOLD       = "0",          # REFUSED 2026-10-05 (docs/plans/prereg-departed-hold-fixed-2026-10-04.md, docs/reviews/departed-hold-sweep-2026-10-05.md): hold a departed leader's decayed cell fixed through renormalisation (the 0.38 was measured on final shares, applied before renormalising, effective 0.6-0.7). Both arms refused by the prereg; switch kept off, byte-identical when off.
  AUSPOL_DEPARTED_SUCCESSOR  = "1",          # SHIPPED 2026-10-07 (Pete overrode the two-seat clause, prereg-departed-successor-flag-2026-10-07.md Amendment 3): time-forward, held departed-IND rate replacing the leaked 0.38; ledger 0.2741 -> 0.2739, primary RMSE 5.121 -> 5.113. The hand-coded flag itself showed no signal (strong and weak shrink to one rate). "sitting" REFUSED (departed-rate-provenance-2026-10-07.md). REFIT on nomination day: scripts/build_departed_successors.R, build_successor_coding_input.R, the coding, fit_departed_successor_rates.R (docs/plans/prereg-departed-successor-flag-2026-10-07.md): departed-independent rate split by a hand-coded, pre-election successor flag, fitted time-forward with shrinkage (scripts/fit_departed_successor_rates.R), those cells held through renormalisation. WA not wired (no screened_slopes() call).
  AUSPOL_DEPARTED_HOLD_MIN_PRIOR = "0",     # arm B (post hoc): hold only classes with at least this prior seat share; 15 = the retention review's population. Refused too.
  AUSPOL_DEPARTED_ORIGIN     = "0",          # MEASURING 2026-09-18 (docs/plans/prereg-departed-origin-return-2026-09-18.md): when a departed
                                             # non-major class leader earlier stood for a major party in the seat, route a fitted share of
                                             # their prior vote back to that party in the prior matrix ("1" = leave-target-out median ~0.21,
                                             # "mean" ~0.36) before the departed decay applies to the rest. Morwell vic2022 (Northe, National ->
                                             # IND -> retired; Nationals 27.2 predicted vs 38.4). route_departed_origin(), all six harnesses +
                                             # fit_seats_full.R at the remove_transferred_votes() step. "0" = today's pro-rata release.
  AUSPOL_MAJOR_DEPARTED      = "1",          # SHIPPED 2026-09-18 (docs/plans/prereg-major-departed-slope-2026-09-18.md): ALP/LNP seats
                                             # whose sitting member did not re-stand get a fitted (leave-target-out) slope on their deviation
                                             # from the statewide level instead of 1.0 -- base_pred over-predicts them by 2.8 points on 361
                                             # cells, scaling with the vote. fit_major_departed_slope(), conditional_slopes(major_departed=).
                                             # Measured base_pred-only, 20k sims, all 23 pairs: departed-cell error 5.37 -> 4.66 points
                                             # (-0.71, SE 0.11), bias 2.7 -> 1.0; pooled seat log loss 0.2979 -> 0.2951, 14 of 23 pairs
                                             # better; other classes in those seats unchanged. Parramatta 2.20 -> 1.47, Monaro 2.66 -> 1.98.
  AUSPOL_MAJOR_SLOPE         = "1",          # SHIPPED 2026-09-18 (docs/plans/prereg-major-present-slope-2026-09-18.md): every OTHER ALP/LNP
                                             # cell (member stayed, or class never held the seat) gets a fitted leave-target-out slope on its
                                             # deviation too -- a major predicted under 15 lands +3.4 higher on average, one over 55 lands
                                             # -1.6 lower. fit_major_departed_slope()$slope_present (ALP ~0.95, LNP ~0.89), conditional_slopes(
                                             # major_present=). Measured on top of AUSPOL_MAJOR_DEPARTED, base_pred-only, 20k sims: non-departed
                                             # cell error 3.579 -> 3.530 (-0.049, SE 0.013), the 0-15 band -0.77; pooled log loss 0.2951 ->
                                             # 0.2957 (within 1 SE), accuracy 0.8878 -> 0.8902. New England ALP 12.7 -> 14.0 (actual 18.6).
  AUSPOL_NOTIONAL            = "2",          # redistribution-adjusted (notional) prior for EVERY seat build_notional_baselines.R covers, not just brand-new names; upgraded from "1" (missing-seat fallback only) 2026-09-13 -- Antony Green's own booth-respread method, leakage-free. Currently a no-op under AUSPOL_XGB_PRIMARY=1 (which overrides the table this feeds) except the few cells XGB has no prediction for; shipped anyway because it is the methodologically correct baseline, not because it moves the pooled number -- docs/reviews/notional-prior-redistribution-2026-09-13.md
  AUSPOL_STATE_NOTIONAL      = "1",          # SHIPPED v57 2026-10-01: state redistributions -- prior rebuilt on the target's boundaries from booth results (R/state_notional.R, scripts/build_state_notionals.py); also feeds x_notional_adj. plans/prereg-state-notional-2026-10-01.md
                                             # HOW FAR THIS ACTUALLY REACHES (2026-09-14, found by the review gate): the FEDERAL BACKTEST only. fit_seats_full.R -- the live Victorian forecast -- has no notional path at all, and build_notional_baselines.R reads the federal AEC polling-place download, so it cannot produce Victorian data. Nor does fit_xgb_primary_v6_final.R, which builds the model artifact xgb_primary_predict_live() serves, so output/xgb-primary-v6-final-cols.json carries no x_notional_adj either. Setting this flag does not change the published Victoria 2026 numbers; it changes what the federal backtest measures.
  AUSPOL_MP_SLOPE            = "1",          # sitting-member slope tier from output/mp-slope-by-*.csv
  AUSPOL_DEFECT_DISCOUNT     = "1",          # major-party defector carries a fitted fraction of their vote
  AUSPOL_SALIENCE_SURGE_V2   = "0",          # TURNED OFF 2026-10-31 (Pete: "turn off in its current state for sure"; plans/prereg-surge-off-2026-10-31.md, 35 elections +0.0002 SE 0.0028, every clause passed, 4 floor-pushed upsets listed and accepted). It added N(~36, ~12) points to a third of draws in high-salience seats, SITTING MPs included (Spender 2025: 34.2 -> 69.3 in 19% of draws), giving two-humped forecasts and the election-night Wentworth defect. Independents keep the 17 Oct spread (AUSPOL_COMPOSITION_SD + AUSPOL_ERROR_DIST). Was "1": per-seat emergence hazard from the salience corpus
  AUSPOL_SURGE_SCALE         = "1",          # multiplier on that hazard, capped at 1; docs/plans/prereg-surge-hazard-scale-2026-09-06.md
  AUSPOL_SURGE_RECIPIENT     = "1",          # the surge goes to the class the hazard was fitted for; shipped 2026-09-07 (prereg-surge-recipient-2026-09-06.md, stage 2)
  AUSPOL_SURGE_SOURCE        = "none",       # which swing makes a class "surging" in the salience screen (and the xgb permit/governed features). "none" = no class is ever surging; chosen 2026-10-16 by plans/prereg-surge-flag-time-forward-2026-10-15.md (reviews/surge-flag-arms-2026-10-16.md: T within 1 SE on the targeted 15 and refused by the one-election clause, qld2017 102% of its gain). "actual" LEAKS (abs() of the target's own result, reviews/surge-flag-leak-2026-10-15.md); "forecast" rises in the time-forward statewide forecast.
  AUSPOL_SURGE_FROM_ZERO     = "0",         # 1 = a named recipient surges from zero share; docs/plans/prereg-recipient-at-zero-2026-09-07.md
  AUSPOL_SALIENCE_SMOOTH     = "1",          # exp_pcv/exp_sd from a monotone cubic on log(1-pctile), not six unequal bins; 0 = the old bands
  AUSPOL_SALIENCE_EXP_SD     = "0",          # 1 = a governed candidate's deviation sd is their salience band's, not level_sd; prereg-salience-expected-and-variance-2026-09-07.md
                                             # (both switches run at 0 in every harness; see the note below.)
  AUSPOL_SALIENCE_EXPECTED   = "0",          # 1 = a governed candidate polls their salience band's expected vote; docs/plans/prereg-salience-expected-primary-2026-09-07.md
                                             #
                                             # NOTE (2026-10-03): all harnesses now run both salience switches at the
                                             # published 0, as does fit_seats_full.R. The "arm C" scoping of 2026-09-09
                                             # (commit 01c8e1c: backtest_candidate_fed.R and backtest_candidate_nsw.R
                                             # defaulted both to 1) was removed because a rebuild exports the published
                                             # flags first, so the scoping never fired in the rebuild/ledger and hand
                                             # runs differed from what was scored. See
                                             # docs/reviews/fed-nsw-snapshot-gap-2026-10-03.md and
                                             # docs/plans/prereg-salience-fed-nsw-onoff-2026-10-03.md. An explicit
                                             # AUSPOL_SALIENCE_EXPECTED=1 AUSPOL_SALIENCE_EXP_SD=1 still selects arm C
                                             # in any harness.
  AUSPOL_PARTY_COR           = "off",        # independent statewide deviations. OFF 2026-10-16 (prereg-party-cor-time-forward): the time-forward correlation scored 0.2963 -> 0.2960 on 18 elections at 20k sims (SE 0.0003, within 1 SE) and qld2017 alone was more than its gain; vic2026 medians identical either way. "shrunk"/"raw" restore it.
  AUSPOL_LEVEL_MULT_IND      = "1",          # per-class multiplier on level_sd (IND); prereg-class-specific-variance, refused, stays 1
  AUSPOL_LEVEL_MULT_OTH      = "1",          # per-class multiplier on level_sd (other non-majors)
  AUSPOL_DEV_SLOPE           = "",           # explicit per-class slope table; empty = uniform swing, the base under screened mode
  AUSPOL_SPLIT_SLOPE         = "0",          # 1 = returning/departed portions get separate fitted slopes -- built, measured, REFUSED 2026-09-09; docs/plans/prereg-partial-return-split-slope-2026-09-09.md
  AUSPOL_FIT_SLOPES          = "0",          # 1 = conditional same/new slopes fitted leave-one-election-out -- built, measured, REFUSED 2026-09-09 (pooled log loss FAIL, panel FAIL); docs/plans/prereg-fit-conditional-slopes-2026-09-09.md
  AUSPOL_DISPERSION_SLOPE    = "0",          # 1 = flat "new"-candidate slope (GRN/ONP only -- IND/OTH_RIGHT are not real parties) replaced by corr(class) x sd-ratio(class, level), leave-target-out -- built, measured TWICE, REFUSED both times 2026-09-09. Round 1 (4 classes) FAILED (t=-0.35); round 2 (GRN/ONP only, Pete's correction) still FAILED (t=0.06, ~zero pooled effect) -- fed2013 genuinely regresses since OTH_RIGHT is correctly left untouched. docs/plans/prereg-dispersion-slope-2026-09-09.md
  AUSPOL_XGB_PRIMARY_LIVE    = "1",          # 1 = every seat's primary share replaced by the XGBoost challenger,
                                             # v6 (scripts/fit_xgb_primary_v6_final.R, trained on all 22 historical
                                             # pairs; output/xgb-primary-v6-final.model).
                                             #
                                             # SHIPPED 2026-09-11 ON PETE'S REPEATED, EXPLICIT INSTRUCTION. He asked
                                             # for the best pooled seat log loss to go live and to iterate on
                                             # regressions afterwards, said so more than once, and the flag was not
                                             # flipped -- that was my error, not a decision he changed.
                                             #
                                             # THE TRADEOFF, ACCEPTED IN WRITING, NOT HIDDEN. Pooled seat log loss
                                             # 0.3403 -> ~0.3071 leave-one-pair-out, the best of v1-v6. But the last
                                             # live smoke test showed 65 of Victoria's 87 seats predicting IND and
                                             # OTH_RIGHT at ~zero, because the salience features that would carry a
                                             # genuine independent/One Nation emergence only have data for 46 of 88
                                             # seats until vic2026 nominations close (12 noon, 9 Nov 2026). Pete's
                                             # call: the pooled gain is worth having now, the emergence weakness is
                                             # tracked as follow-up work rather than a blocker, and the simulations
                                             # are not yet published to the site.
                                             #
                                             # RE-CHECK AFTER 9 NOV. Re-run scripts/fetch_candidates_vic2026_prenomination.R,
                                             # fetch_seat_salience_vic2026_live.R and build_vic2026_salience_corpus.R
                                             # (that builder RETIRED 2026-10-27, wrong scale; use build_vic2026_salience_jump.R)
                                             # once the full candidate list exists, then re-measure the statewide
                                             # IND/OTH_RIGHT sums -- that is when this weakness should actually
                                             # resolve. Set back to "0" to revert, no other change needed.
                                             # docs/reviews/xgb-primary-v5-seat-features-2026-09-10.md
  AUSPOL_XGB_FLOWS           = "1",          # 1 = per-seat conditional preference flows from the XGBoost flow
                                             # model (R/xgb_flow_override.R), consulted BEFORE the lookup table
                                             # rather than instead of it -- a key the model does not supply falls
                                             # back exactly as before.
                                             #
                                             # SHIPPED 2026-09-11. Worth -0.0068 pooled seat log loss on top of
                                             # the xgb primary (0.3069 -> 0.3001), all 22 pairs, 3 seeds, better
                                             # in 12 of 22. The flow model beats the table the harness actually
                                             # builds in 7 of 8 elections tested head to head.
                                             #
                                             # THE HEADLINE IS NOT SIGNIFICANT: t = -1.67, p = 0.111 clustered on
                                             # pairs. Shipped on Pete's standing rule -- overall better, one or
                                             # two regressions acceptable -- not because it cleared a bar. Say
                                             # "not significant" when quoting it.
                                             #
                                             # TWO KNOWN REGRESSIONS, both diagnosed, neither a blocker:
                                             #   wa2001 +0.048 -- EXPECTED. No transfer file of its own, so it
                                             #     never enters the flow training corpus. Do not re-investigate.
                                             #   fed2016 +0.035 -- VARIANCE, not a defect. A per-class bias
                                             #     correction was proposed, dry-run and REFUSED: it zeroed the
                                             #     global bias and made the per-election two-party bias worse
                                             #     (shrank in 4 of 25, mean |bias| 0.0275 -> 0.0302), because
                                             #     that bias swings sign and is unpredictable from history
                                             #     (r = 0.282, p = 0.242 against the previous election).
                                             #
                                             # LIVE LIMITATION, RESOLVED 2026-09-15 -- left here because the
                                             # old note said the opposite and a reader needs to know it moved.
                                             # It read: dest_same / dest_same_mp populated on 0.0% of 42,108
                                             # vic2026 rows, because output/candidacies.csv had ZERO vic2026
                                             # rows. It now has 379, from the announced-candidates list
                                             # scripts/build_candidacies.R:879 reads out of Wikipedia, and the
                                             # smoke test measures dest_same at 19.6% / dest_same_mp at 15.5%.
                                             # Those rows carry names and no votes, which is correct: a
                                             # preselection is public long before nominations close, so this is
                                             # knowable now and is not a leak. Expect the rate to rise again at
                                             # the close of nominations (12 noon, 9 Nov 2026), when the full
                                             # field replaces the announced one -- still on the
                                             # AUSPOL_XGB_PRIMARY_LIVE re-check above, same trip.
                                             #
                                             # Costs ~3x runtime per pair. Set to "0" to revert; no other change
                                             # needed. docs/reviews/xgb-primary-x-flows-2x2-2026-09-11.md
  AUSPOL_FLOW_ASAT           = "1",          # SHIPPED 2026-09-18: the per-election flow model the harnesses read is trained on EARLIER
                                             # elections only (scripts/fit_xgb_flows_asat.R, output/xgb-flows-v1-asat-<election>.model),
                                             # not the leave-one-election-out model that sees later elections. Same leak, same fix as
                                             # AUSPOL_XGB_PRIMARY_OOF. Not a scored change: an honest number replacing a leaked one.
  AUSPOL_HTV_RECENCY_HL      = "8",          # SHIPPED 2026-11-01 (plans/prereg-htv-recency-2026-10-31.md RESULT: 35 elections at 20k -0.0001 SE 0.0000, moved seats -0.0053 SE 0.0042, no election worse; only card elections move). Was "0". Half-life in years for the how-to-vote flow rows' recency weight; "0" = the plain seat-weighted mean.
  AUSPOL_HTV_TABLE           = "researched", # SHIPPED 2026-11-06 (Pete: correctness fix on a tie, -0.0012 SE 0.0029 over the 11 affected elections; NSW rows were wrong). Was EXPERIMENT: "researched" reads the Liberal card order from external/reference/htv/coalition-card-order-researched.csv (36 elections, pre-election sources, HIGH/MED only; OPEN cards give no override). R/htv_flow.R htv_order_table(). plans/prereg-htv-researched-2026-11-06.md.
  AUSPOL_HTV_CARD_P          = "vic=0.67",   # LIVE ONLY, per region (a region with no entry gets no mix: nsw2027 has none), Pete 31 Oct ("put a probability on it"): P(Liberal card puts Labor above the Greens) for an election with no row in external/reference/htv/liberal-alp-grn-order.csv; fit_seats_full.R mixes the two card runs (HTV2). 0.67 = (3 + 1) / (4 + 2): Victorian Liberal cards were Labor-above in 2010, 2014, 2018 and Greens-above in 2022 (flat prior). Claude's estimate. vic2026 row ADDED 15 Nov (registered Liberal cards, Labor above the Greens; Brunswick open), so this mixes nothing for vic2026 now; kept for the next election without a card. "" = off.
  AUSPOL_HTV_FINAL3          = "1",          # SHIPPED 2026-11-27 on Pete's override of a failed seat guard (Victorian seat log loss +0.0042 SE 0.0038; transfers -0.0104 SE 0.0030; DECISIONS 27 Nov). Was EXPERIMENT: the exact LNP|ALP+GRN key takes card shares fitted from final-three Liberal exclusions only (vic2026 Labor-above 61.7 -> 67.1). R/htv_flow.R htv_final3_on(), HTV16. plans/prereg-htv-final3-2026-11-27.md.
  AUSPOL_HTV_JUR_SHRINK      = "0",        # REFUSED 2026-11-17 (35 elections +0.0002 SE 0.0002; vic2014 +0.0044, vic2022 +0.0023). Was an EXPERIMENT (Pete chose "Prereg + screen it"): a per-state level in the card shares (vic2026 Labor-above 61.7 -> 64.0). R/htv_flow.R htv_jur_adjust(), HTV15. plans/prereg-htv-jur-shrink-2026-11-17.md.
  AUSPOL_HTV_LABELS          = "hybrid",     # SHIPPED 2026-11-15 (Pete: correctness fix on a tie; amendment 1 RESULT -0.0001 SE 0.0002 over the 18 elections with a card row, no election moved more than 0.003; the "card" arm tied +0.0014 and failed its guard on vic2010). Was "outcome". EXPERIMENT 2026-11-15 (Pete: "how do we model this without leakage?"): "card" trains the card shares on labels from the card table (election and seat; a third, open, share; partial-pooled) instead of each earlier election's own result. R/htv_flow.R htv_card_label_shares(), HTV14. plans/prereg-htv-card-labels-2026-11-15.md.
  AUSPOL_HTV_FLOW            = "1",          # SHIPPED 2026-09-18 (docs/plans/prereg-htv-flow-2026-09-18.md): the Liberal how-to-vote card
                                             # order for ALP-v-GRN seats (external/reference/htv/liberal-alp-grn-order.csv) selects the
                                             # Liberal-excluded, ALP+GRN-alive flow row -- 35% to ALP when the card puts Greens above Labor,
                                             # ~61% otherwise, both fitted leave-target-out from the transfer files. R/htv_flow.R. Measured
                                             # base_pred-only, 20k sims: real-pairing 2CP error on ALP-v-GRN seats 6.19 -> 5.08 (n=26, SE
                                             # 0.32), other pairings unchanged, pooled log loss 0.2945 -> 0.2938. No entry for an election
                                             # (wa, sa, vic2026 until the cards are out) = unchanged.
  AUSPOL_BYELECTION_PRIOR    = "blend",      # SHIPPED 2026-09-18 as a HALF BLEND (docs/plans/prereg-byelection-prior-2026-09-18.md): a by-election held
                                             # between the two general elections, where both majors stood, replaces that seat's prior row
                                             # (external/reference/byelections/byelection-results.csv, R/byelection_prior.R). Black sa2026,
                                             # Werribee/Mulgrave for the live vic2026 run. A by-election a major skipped is not used. Full
                                             # replacement ("1") was REFUSED: protest swings revert (Inala, Ipswich West, Upper Hunter), error
                                             # +0.59 on 17 seats. "blend" = half by-election, half general election: error 2.78 -> 2.44 (SE
                                             # 0.24), pooled log loss 0.2945 -> 0.2936. Black 34.2 -> ~38 on ALP (actual 43.0).
  AUSPOL_BYELECTION_PERSON   = "1",          # SHIPPED 2026-11-23 (rebuild pair passed all four checks; Pete pre-agreed). Was "0". (docs/plans/prereg-byelection-person-2026-11-22.md):
                                             # a non-major lead candidate who stood at the seat's by-election and lost keeps
                                             # half that share plus half their own previous general-election vote, instead of
                                             # the general-election vote alone overwriting the half blend (Murray nsw2019:
                                             # Dalton 31.5 at the by-election, 4.2 used, 38.8 polled). Pair: by-election seats -1463.9 (SE 1395.9), pooled 0.3164 -> 0.3125.
  AUSPOL_BYELECTION_DESWING  = "1",          # SHIPPED 2026-11-19 on Pete's override ("Let's fix it now, please. This is urgent"), BEFORE its
                                             # pre-registered rebuild pair was scored (that pair still runs and is reported; prereg Amendment 2).
                                             # docs/plans/prereg-byelection-deswing-2026-11-19.md: before the half blend,
                                             # move the by-election back to the previous general election's terms by the statewide poll
                                             # swing to its date, because the base then applies the FULL statewide change to the blended row
                                             # (fit_seats_full.R dev_slope from a22). Werribee 2025: ALP -10.7 / LNP +8.0 counted twice at half weight.
  AUSPOL_BYELECTION_FILL     = "flip",       # SHIPPED 2026-12-17 ("flip" mode; R/byelection_prior.R): "1" (all skipped-major by-elections) was refused 2026-09-30 because 34/39 safe holds regressed (-1.25pp base / -2.31pp xgb), while the 5 historical seat flips (Lyne, Charlestown, Newcastle, Northcote, Fremantle) missed by +9.66pp mean. "flip" fills ONLY skipped-major by-elections where classify_party(winner_party_raw) != classify_party(prev_party_raw) in byelection-winners.csv: cuts 5-seat wRMSE 8.837 -> 7.234 (-1.60pp), RMSE 7.411 -> 7.096, leaves all 34 safe holds untouched, narrows vic2026 Prahran LNP-GRN gap +3.9pp, and activates for live nsw2027 Pittwater (Jacqui Scruby IND) & fed2028 Farrer (ONP). "0" = off.
  AUSPOL_BYELECTION_MP       = "1",         # SHIPPED 2026-09-19: the by-election WINNER is the seat's sitting member for every
                                             # candidate-identity test (same_mp, mp_departed, historic_elected), not the previous general
                                             # election's member. Black sa2026: Speirs read as the returning member of the IND class (+5 pts
                                             # from the xgb layer), Dighton as a newcomer. byelection_winner_rows(), candidate_returns().
                                             # Measured base_pred-only, 20k sims: the 12 changed-member seats' cell error 5.39 -> 4.87 (SE
                                             # 0.27); pooled log loss 0.2920 -> 0.2906, 15 of 22 pairs better; other cells unchanged.
  AUSPOL_MINOR_DEFECT_CONSERVE = "1",        # SHIPPED 2026-09-19 (docs/plans/prereg-minor-defector-conserve-2026-09-19.md): a minor-to-
                                             # minor defector's ORIGIN class keeps a fitted leave-target-out share (median ~0.38, n=26) of
                                             # their prior vote; the shipped path removed all of it (Mirani: One Nation 0.9 predicted, 11.9
                                             # actual). fit_minor_defector_conserve(), applied inside personal_prior_vote() for every caller.
                                             # Measured base_pred-only, 20k sims, 26 origin cells: error 3.98 -> 2.56 (SE 0.69); the
                                             # defector's new class +0.10 (SE 0.18); pooled log loss -0.0003 (SE 0.0004). Mirani ONP 0.9
                                             # -> 11.4 (11.9), Lockyer 0 -> 9.5 (13.3), Hunter 5.0 -> 11.2 (10.0); Orange/Miranda worse.
  AUSPOL_FLOW_FRAG           = "1",          # 1 = the flow model also sees lead_primary, the seat's LEADING
                                             # first-preference share. Flows track how fragmented the field is,
                                             # not how close the contest is: the 2CP margin's slope collapses
                                             # from +0.357 to +0.003 once this term enters (872 observations),
                                             # and the leader's own share carries all of it at t = +3.69.
                                             #
                                             # SHIPPED 2026-09-15 ON PETE'S CALL, over my recommendation. The
                                             # pre-registered criterion said adopt if out-of-fold RMSE improves,
                                             # and it did -- 0.098070 -> 0.097987 over 36,064 transfer rows,
                                             # deterministic (the baseline ran three times to 0.0981). I argued
                                             # -0.084% is too small to earn a column and wanted the criterion
                                             # rewritten with a size threshold; he shipped it on the criterion as
                                             # written, which is the right reading of a pre-registration. The
                                             # threshold belongs in the NEXT plan, not in a re-reading of this one.
                                             #
                                             # NOT MEASURED: pooled seat log loss, the plan's own confirming
                                             # guard. Its MDE is near 0.003 and a 0.084% flow change cannot reach
                                             # that, so the number would be simulation variance. Reported as
                                             # unmeasured rather than run to produce a believable-looking figure.
                                             #
                                             # TRAIN/SERVE: training reads the seat's ACTUAL leading share;
                                             # R/xgb_flow_override.R's per-seat path reads the simulation's
                                             # PREDICTED one from the same `shares` row that already supplies
                                             # to_primary/from_primary. Same substitution those two make, not a
                                             # new one. The retired statewide path takes the statewide maximum
                                             # and says so. docs/plans/prereg-flow-fragmentation-2026-09-15.md
  AUSPOL_DEFECT_POOLED       = "2",          # 2 = separate member (0.282) / losing-candidate (0.142) defector rates.
  AUSPOL_BYELEC_LEVEL        = "1",          # SHIPPED 2026-10-05 (Pete override of the 2-SE clause; -72% on the winners) (docs/plans/prereg-byelection-level-2026-10-05.md): a non-major by-election winner is credited the median next-election share of sitting non-major members (~41), fitted time-forward, instead of no own vote.
  AUSPOL_BYELEC_DEPARTED     = "1",          # SHIPPED 2026-10-05 (same plan): a major that lost the seat at a by-election keeps its 'member departed' flag at the next general election.
  AUSPOL_CROSS_SEAT_VOTE     = "1",          # SHIPPED 2026-10-06 (Amendment A1 PASS: -34% on its cells, ledger 0.2822 -> 0.2809). Was: PREREG PENDING, OFF (built 2026-10-05, Pete: "sounds good fix"; R/cross_seat_vote.R): a class leader with no same-seat history is credited carry x their best earlier NON-MAJOR result in another seat / jurisdiction / skipped cycle (time-forward, surname + full first name, same state; carry fitted on the cross-seat cases, shrunk toward the same-seat ratio). Fowler/Dai Le, Cowper/Oakeshott, Stuart/Brock.
  AUSPOL_DEFECTOR_STATE      = "0",          # PREREG PENDING, OFF (built 2026-10-06, docs/reviews/state-defectors-2026-10-06.md; R/defector_state.R): 1 = (a) no min_n cliff: the sitting-member carry is the target level's median (state for a state target) shrunk toward the all-level median with 3 pseudo-cases, w = n/(n+3), NULL only with no earlier sitting-member case at all (Pilbara wa2001); (b) a major-party candidate of another seat of the same jurisdiction who now stands non-major is a defector into that seat (Bowler Kalgoorlie, D'Orazio Morley); (c) the old seat's old class gives up what the defector carries. Supersedes AUSPOL_DEFECT_BY_LEVEL when on.
  AUSPOL_CONSERVE_TF          = "1",         # SHIPPED 2026-10-14 (Pete; screen on 35 elections: seat log loss 0.3262 -> 0.3264 within noise, share sq. error +3% beyond 2 SE = the leak removed): "1" = fit_minor_defector_conserve() trains on elections BEFORE the target (was leave-target-out despite its comment). Measured with AUSPOL_MP_SLOPE_FILE=output/mp-slope-by-target-tf.csv (scripts/fit_mp_slope.R AUSPOL_MP_SLOPE_TF=1).
  AUSPOL_CONSERVE_SHRINK_K    = "3",         # SHIPPED 2026-10-16 (Pete: "ship it"): fit_minor_defector_conserve() shrinks its median toward 0 by n / (n + 3) instead of the min_n = 8 cliff ("off" restores the cliff). Screen, 35 elections at 1,000 sims (deciding-runs/quickarm-20261016-conserve-k3.log): seat log loss 0.3156 -> 0.3156 (+0.0001, SE 0.0001), share sq. error on 77 changed cells -4% (SE 4%), AEF-7 -0.0001. Shipped on the no-cliff rule, not on a gain.
  AUSPOL_DEPARTED_ORIGIN_SHRINK_K = "3",     # 2026-10-24: fit_departed_origin_return() shrinks the go-home share toward 0 by n / (n + 3), replacing a min_n = 5 cliff; the same commit made that fit time-forward (it was leave-target-out). Inert while AUSPOL_DEPARTED_ORIGIN = "0". docs/plans/prereg-departed-origin-tf-2026-10-24.md.
  AUSPOL_MP_SLOPE_TF          = "1",         # SHIPPED 2026-10-14 (Pete), with AUSPOL_CONSERVE_TF: fit_mp_slope.R writes the time-forward, shrunk table to output/mp-slope-by-target.csv; rebuild stage 0 refits it.
  AUSPOL_MP_SLOPE_POOL        = "1",         # SHIPPED 2026-10-30 (Pete, over clause 3's leave-one-out: dropping wa2008 1.25 SE vs the 1 SE limit; all 35 seat log loss +0.00014, SE 0.00020; DECISIONS). Rule chosen 2026-10-25; plans/prereg-mp-slope-pool-2026-10-25.md: "1" = live fit_seats_full.R AND the seven harnesses read output/mp-slope-pooled.csv (scripts/fit_mp_slope.R, --pool-only writes just it): each class's member slope partially pooled toward the all-class slope, w = tau^2/(tau^2+se^2), no n floor (R/mp_slope_pool.R). Removes the live n_member >= 8 cliff the harnesses never had. "0" = live by-class table with the >= 8 floor, harnesses mp-slope-by-target.csv, exactly as before. MPP1.
  AUSPOL_POOL_BY_JURISDICTION = "0",         # BUILT 2026-10-13, NOT MEASURED ACROSS ALL PAIRS, OFF: 1 = pooled fits that mix jurisdictions partially pool each jurisdiction's estimate toward the precision-weighted mean of the jurisdiction estimates (R/pool_hierarchical.R pool_by_group(); DerSimonian-Laird tau^2), so one jurisdiction's many cases cannot set another's number. Measured 2026-10-13: does not help (between-jurisdiction variance estimates at ~0; wa2017 0.3976 -> 0.3968; raises federal carry fed2025 0.181 -> 0.283, undoing the federal-only rate), and the NT was NOT the cause of wa2017's carry (NT median 0.566 < WA's own 0.693). Kept OFF. Wired: fit_defector_discount() sitting-member, losing-candidate and all-case rates (supersedes AUSPOL_DEFECT_BY_LEVEL when on). Inventory and what is not wired: docs/reviews/pooled-fits-inventory-2026-10-13.md.
  AUSPOL_DEFECT_BY_LEVEL     = "2",       # SHIPPED 2026-10-05: 2 = federal targets get their own shrunk sitting-member defector carry (~0.16-0.23), states keep the pooled rate; 1 = federal and state rates (REFUSED); 0 = one all-level median. PREREG (docs/plans/prereg-defector-by-level-2026-10-05.md): sitting-member defector carry pooled by federal vs state with shrinkage (federal ~0.2, state ~0.4-0.6) instead of one all-level median.
                                             # ADOPTED BY PETE ON MECHANISM 2026-09-09, not on the criterion: the arm
                                             # missed its own primary bar (t -2.04 vs 2.08) but passed R1 in both arms,
                                             # breached no floor, improved pooled log loss / Victoria / WA, and made only
                                             # ONE panel metric worse. Recorded as a JUDGEMENT, not a measurement.
                                             # docs/plans/prereg-defector-two-rate-2026-09-09.md
  AUSPOL_DEFECT_CONSERVE     = "1",          # 1 (shipped) = a major-party defector's UNCLAIMED vote stays with
                                             # their old party (conserving); 0 = it evaporates instead, matching
                                             # AUSPOL_MINOR_DEFECT's own non-conserving treatment. Measured and
                                             # REFUSED 2026-09-17: non-conserving is 209% worse RMSE on the fixed
                                             # 33-case set (8.5878 -> 26.5369), worse in every jurisdiction except
                                             # NSW, only 1 of 33 cases improved. Most major-party defector seats
                                             # retain 70-97% of their vote, so full removal massively under-predicts
                                             # almost everywhere -- kept inert for reuse, not because the question
                                             # is still open. docs/plans/prereg-major-defector-conserve-2026-09-17.md
  AUSPOL_ASAT_MIN_PAIRS      = "4",          # fit_xgb_primary_asat.R: a target election gets its own point-in-time
                                             # model only if at least this many earlier pairs exist to train it on;
                                             # below that it keeps base_pred and the log says so. Added 2026-09-18
                                             # with the as-at models (see AUSPOL_XGB_PRIMARY_OOF below).
  AUSPOL_XGB_BASE_MARGIN     = "2",          # fit_xgb_primary_v6.R: 2 = base_pred set as the training DMatrix's
                                             # base_margin AND kept as an ordinary feature -- forces every tree to
                                             # boost on the residual to base_pred while still letting the tree use
                                             # base_pred's own value to size the correction. (1 = margin-only,
                                             # base_pred removed as a feature -- measured WORSE than plain-feature,
                                             # 3.8563 vs 3.8012 pooled all-23 RMSE; not shipped.)
                                             # SHIPPED 2026-09-17, decided against AEF7 (fed2022/fed2025/nsw2023/
                                             # qld2024/sa2026/vic2022/wa2025) as the working criterion, per Pete's
                                             # call that day: faster to iterate on than the full 23-pair pooled bar.
                                             # Pooled AEF7 primary RMSE: 3.6082 (base_margin) vs 3.6662 (plain
                                             # feature) vs 3.6715 (v7f, the mechanism this REPLACES -- see
                                             # AUSPOL_XGB_PRIMARY_OOF below). Also beats v7f pooled across all 23
                                             # pairs (3.7603 vs 3.7914). Driven mostly by sa2026 (One Nation, the
                                             # single pair the standing AEF gap analysis names as our biggest
                                             # deficit): 4.852 -> 4.219 vs v6-plain, 5.096 -> 4.219 vs v7f.
                                             # On the full 23-pair pooled SEAT log loss bar (the OTHER standing
                                             # criterion, CLAUDE.md's "THE OBJECTIVE"), this arm was measured
                                             # 2026-09-17 and REFUSED (0.2841 -> 0.2880, worse, concentrated in 2 of
                                             # 23 pairs) -- shipped anyway on the AEF7 decision, which is a policy
                                             # change from that standing rule, not a reversal of the seat-log-loss
                                             # measurement. docs/NEXT-STEPS.md carries both numbers.
  AUSPOL_MINOR_DEFECT        = "1",          # discount a candidate's own_prev_pcv when they switched between two
                                             # NON-major parties (Stephen Andrew, ONP -> KAP, Mirani qld2024) --
                                             # fit_minor_defector_discount(), leave-target-out median, same shape as
                                             # AUSPOL_DEFECT_POOLED but for the case MAJ <- c("ALP","LNP","NAT")
                                             # excludes by design. Sized on 33 corpus cases (geometric mean retention
                                             # 0.49, p=0.0003), measured: targeted RMSE 9.2363 -> 8.8813, pooled RMSE
                                             # 3.8161 -> 3.8178 (well within the ~0.014-per-column noise floor found
                                             # the same session). docs/reviews/minor-to-minor-defector-2026-09-16.md
  AUSPOL_MINOR_DEFECT_BASE_PRED = "1",       # SHIPPED 2026-09-18, reversing the 2026-09-16 refusal. Same
                                             # mechanism as AUSPOL_MINOR_DEFECT above but reaching base_pred
                                             # (dev_slope()), not just the xgb feature -- gated separately because
                                             # the single-rate version was refused here 2026-09-16 (helped Mirani,
                                             # targeted RMSE 8.8813 -> 11.4315, worse). Revised to a two-rate split
                                             # (personal_prior_vote()'s minor_discount/minor_discount_loser) after
                                             # finding Murray/Orange/Barwon (nsw2023, real sitting Shooters-
                                             # Fishers-and-Farmers-to-Independent departures, retention 108-136%)
                                             # were badly under-predicted by the single pooled rate. A CONFIRMED
                                             # SITTING MEMBER gets NO discount at all (not a fitted rate) --
                                             # leave-one-out cross-validated against all 5 sitting corpus cases,
                                             # flat 1.0 halves the squared error a fitted rate gets (0.405 vs
                                             # 0.782; n=5 is too thin to fit below 1 usefully). A confirmed
                                             # NON-sitting switcher still gets the fitted rate (median 0.276,
                                             # n=13, well-powered). Measured: pooled RMSE across the 14
                                             # affected pairs 4.0554 -> 4.0568 (n=8910, negligible), Murray/
                                             # Orange/Barwon move from ~14-18 to 52.44/39.78/37.25 (actual
                                             # 53.08/53.31/45.83) -- a large, correctly-directed improvement.
                                             # Honest trade-off: Mirani and Kennedy (the other 2 of 5 sitting
                                             # cases, both of whom actually LOST vote) also revert to NO
                                             # discount, undoing 2026-09-16's Mirani-specific improvement --
                                             # accepted because the aggregate evidence favours one rule over
                                             # cherry-picking per seat. docs/reviews/minor-defector-two-rate-
                                             # 2026-09-17.md.
  AUSPOL_XGB_SEATPREV_NAFILL = "1",          # fit_xgb_primary_v6.R (build-time) AND xgb_primary_predict_live()
                                             # (live serving, R/xgb_primary_override.R) -- both must read the same
                                             # default or a retrain reintroduces a train/serve mismatch (found by
                                             # review 2026-09-17, f3bd280). NA-fill seat_prev_pcv instead of
                                             # 0-fill when a party did not contest that seat last time (16.7% of
                                             # rows, concentrated in ONP/IND/OTH_RIGHT -- 24.2% of minor-party rows
                                             # vs 4.5% major). Same shape as seat_outperf's NA-fill fix. SHIPPED
                                             # 2026-09-17. Measured through the real v6->v7(v7f)->shipped-snapshot
                                             # pipeline, not v6 alone -- a first pass on v6 in isolation overstated
                                             # the gain 5-6x (sa2026 claimed -0.0242, real -0.0044). Real result,
                                             # all 23 pairs: pooled seat log loss 0.2817 -> 0.2811, Brier -0.0005,
                                             # FED/NSW/QLD/SA/VIC better, WA +0.0039 worse. docs/NEXT-STEPS.md.
  # the statewide input and the simulation
  AUSPOL_N_SIMS              = "20000",
  AUSPOL_SIM_ENGINE          = "cpp",        # compiled core; proven byte-identical to the R engine on a full fed2022 run 2026-09-07 (45 s vs ~11 min)
  AUSPOL_SEED                = "42",
  AUSPOL_XGB_SEED            = "42",         # xgb training seed (fit_xgb_*); varied only to MEASURE how much an equally valid refit moves the metrics (plans/noise-floor-2026-10-02.md)
  AUSPOL_XGB_ENSEMBLE        = "3",          # SHIPPED v58 2026-10-02: average K seed-varied xgb fits (as-at and production; one CV, K trainings). plans/prereg-seed-ensemble-2026-10-02.md
  AUSPOL_FP_SD_MODE          = "additive",
  AUSPOL_XGB_SENATE          = "0",          # "1", "minor", "dev" all REFUSED 2026-10-01 (each costs Victorian Labor or loses the gains); parked. TESTED (plans/prereg-xgb-senate-2026-10-01.md): each party's federal Senate share in the seat (and its deviation from the class mean) as xgb features, time-forward, R/senate_features.R.
  AUSPOL_XGB_COUNCIL         = "1",          # SHIPPED v58 2026-10-02: council history (mayor / councillor / stood and lost / council share) as xgb features, every state and federal row (R/council_features.R). plans/prereg-council-2026-10-02.md
  AUSPOL_XGB_BOOTH           = "0",          # TESTING 2026-10-02: booth spread and early-vote gap from the previous election (R/booth_features.R). plans/prereg-booth-features-2026-10-02.md
  AUSPOL_XGB_ENDORSE         = "1",          # SHIPPED v59 2026-10-02: Climate 200 / Voices endorsement as xgb features (R/endorsement_features.R). plans/prereg-endorsement-2026-10-02.md
  AUSPOL_UPSET_FLOOR         = "0",          # TESTING 2026-10-02: time-forward upset insurance for minor contenders (R/upset_floor.R, stage 6b). plans/prereg-upset-floor-2026-10-02.md
  AUSPOL_ONP_ORDER           = "senate_rank", # SHIPPED 2026-10-26 on Pete's call (prereg-onp-newseat-rule-2026-10-25.md, arm B with AUSPOL_ONP_NEWSEAT_RULE=1; B v A not worse by 1 SE; his override of the leave-one-out clause): order One Nation by the earlier federal Senate vote. POST-XGB (post_xgb_switches()): stage 1 runs "federal". Was "federal". "senate" REFUSED 2026-10-01 (plans/prereg-onp-senate-2026-10-01.md): SA 2026 seat log loss +1.7 SE.
                                             # "senate_rank" built 2026-10-25 (plans/prereg-onp-senate-rank-2026-10-25.md): ordering only, spread kept; live + sa/qld/nsw/wa harnesses (R/onp_order.R).
  AUSPOL_ONP_ALLOC           = "model",      # SHIPPED 2026-11-23 on Pete's override of its refusal ("cool lets ship this"; fair test: cells -1.4%, SE 2.7%, leave-one-out fails). Was "rank". Built 2026-11-22 (Pete: "forcing the spread is way more hacky than just modelling";
                                             # docs/plans/prereg-onp-direct-model-2026-11-22.md). "model" = a no-history seat's One Nation
                                             # relativity comes from its Senate share and Year 12 completion, fitted on earlier elections
                                             # (onp_model_ratio(), R/onp_newseat.R), instead of a fixed shape handed out by rank and forced
                                             # to a spread; AUSPOL_ONP_CV is then ignored. Acts only inside the AUSPOL_ONP_NEWSEAT_RULE
                                             # step; with AUSPOL_ONP_IN_TRAINING=1 the trees train on it. Fair test RESULT in the plan.
  AUSPOL_ONP_IN_TRAINING     = "1",          # SHIPPED 2026-11-23 with AUSPOL_ONP_ALLOC=model (Pete's override). Was "0". Built 2026-11-22 (prereg-onp-direct-model-2026-11-22.md, Amendment 1): "1" = stage 1 of a
                                             # rebuild runs One Nation's allocation, so the as-at trees TRAIN on a base that carries it, and
                                             # post_xgb_switches() drops the two One Nation switches. Needs a full rebuild from stage 1.
  AUSPOL_ONP_NEWSEAT_RULE    = "1",          # SHIPPED 2026-10-26 with AUSPOL_ONP_ORDER=senate_rank (arm B, Pete's call; all 35: -0.0014 SE 0.0015). POST-XGB: stage 1 runs "0". Built 2026-10-25 (plans/prereg-onp-newseat-rule-2026-10-25.md; reviews/onp-newseat-parity-2026-10-25.md): "1" = in seats where One Nation had NO vote at the previous state election, its share is allocated by rank on the earlier federal House (AUSPOL_ONP_ORDER=federal) or Senate (senate_rank) One Nation vote with a time-forward CV, mean kept -- the live forecast's method, now in all seven harnesses (R/onp_newseat.R). Live unchanged at both values (every Victorian seat is such a seat already).
  AUSPOL_ONP_FIX             = "1",
  AUSPOL_ONP_FILL            = "prop",       # TESTING 2026-10-25 "uniform_major" (plans/prereg-onp-fill-uniform-2026-10-25.md): One Nation's seat gap filled by the statewide draw betas, not by size. LIVE ONLY (fit_seats_full.R); no harness has the fill.
  AUSPOL_QLD_FLOWS           = "1",
  AUSPOL_WA_FLOWS            = "0",
  # Added 2026-10-08 (Haiku audit of every Sys.getenv("AUSPOL_ read on the published
  # path): each was read by fit_seats_full.R or R/ with no entry here, breaking this
  # file's rule. Values are the code defaults, so nothing that runs changes.
  AUSPOL_SA_FLOWS            = "0",          # R/external_flows.R:150 (per-source switch, as QLD/WA above)
  AUSPOL_QLD_CUTOFF          = "",           # R/external_flows.R:156: per-source date cap, empty = none
  AUSPOL_WA_CUTOFF           = "",
  AUSPOL_SA_CUTOFF           = "",
  AUSPOL_WA_DROP_3C          = "0",          # R/external_flows.R:170, prereg-wa-three-cornered arm
  AUSPOL_WA_DROP_LNP         = "0",          # R/external_flows.R:187, prereg-wa-flows refusal W2 arm
  AUSPOL_FLOW_CELL_SD        = "0",          # R/xgb_flow_override.R:377
  AUSPOL_FLOW_TF             = "1",          # SHIPPED 2026-10-12 (Pete; docs/reviews/lnp-onp-flows-by-election-2026-10-11.md): "1" feeds the flow trees time-forward rate features from .flow_rates_tf() (R/xgb_flow_override.R), the definition scripts/fit_xgb_flows_tf.R trains on (rebuild stage 4c); needs AUSPOL_FLOW_MODEL_TAG naming those models. Flow-only split error 14.21 -> 11.89, all-22 seat log loss 0.3110 -> 0.3095 (SE 0.0033). "0" = the leave-one-out-trained trees.
  AUSPOL_ONP_FLOW_CAL        = "1",          # SHIPPED 2026-11-27 at k = 20 (Pete; prereg amendment 2: actual-transfer log loss -0.0013 SE 0.0008, 11 of 15 elections better; seat log loss +0.0001 SE 0.0001 over 779 seats). Was "0". k = 3 was NOT shipped (transfers a wash). ARM 2026-11-26 (docs/plans/prereg-onp-flow-calibration-2026-11-26.md): "1" = every per-seat key with One Nation and Labor/Coalition among the survivors has its X : One Nation split shrunk toward the measured history rate for that excluded class (R/onp_flow_cal.R); "0" = trees unchanged.
  AUSPOL_ONP_FLOW_SENATE     = "1",          # SHIPPED 1 Dec 2026, PETE'S CALL (AskUserQuestion 8:30am; reviewed, 0 Important; AEF-7 +0.0010 SE 0.0013 from sa2026 One Nation PRIMARY misses the old flow hid; flow-only 4.82 -> 4.35 on 28 seats; vic2026 Labor-excluded cell 56.4% -> 72.0%, count ~80%) (docs/plans/prereg-flow-carry-2026-12-01.md amendment 4; R/onp_flow_senate.R): "1" starts every per-seat Coalition (LNP/NAT) v One Nation split, by excluded class, from the Senate ballots of the latest federal election before the target (target state; all states for federal), share ranking the Coalition above One Nation, then moves it toward past contests by the calibration's E/(E+k). Acts inside onp_flow_cal(), so every harness and fit_seats_full.R. No Senate ballot file before the target (on or before 2 Jul 2016), or One Nation had no Senate group in the state (ACT; NT to 2022): unchanged. Prints OFS1. "0" = byte-identical.
  AUSPOL_ONP_FLOW_SENATE_GAP = "0",          # ARM 2026-12-01 (docs/plans/prereg-onp-senate-house-gap-2026-12-01.md; R/onp_flow_senate.R): shifts each anchored Coalition v One Nation Senate rate by the Senate-to-House logit gap fitted, time-forward, from earlier elections' House counts against their own prior Senate files, partial-pooled across classes within a cell type. "1" = every anchored cell; "final2" = cells with exactly the Coalition and One Nation left; "multi" = the rest. Needs AUSPOL_ONP_FLOW_SENATE=1 (startup check). Prints OSG1. "0" = byte-identical.
  AUSPOL_ONP_FLOW_SENATE_COND = "1",         # SHIPPED 1 Dec 2026, PETE'S CALL (AskUserQuestion ~8:45pm). Was ARM 2026-12-01 (docs/plans/prereg-onp-flow-vic-conditioned-2026-12-01.md; R/onp_flow_senate.R senate_cond_rates()): in an anchored Coalition v One Nation cell where Labor and/or the Greens also survive, start from the Senate rate among papers whose top of the same survivors is the Coalition or One Nation, not the pairwise rate. Independents and others cannot be conditioned on (the four-order files rank only COAL, ALP, GRN, ONP). With the gap on, the gap is measured against the same conditioned rate. Needs AUSPOL_ONP_FLOW_SENATE=1 (startup check). Prints OSC0/OSC1. "0" = byte-identical.
  AUSPOL_ONP_FLOW_TCP_HIST = "1",            # SHIPPED 1 Dec 2026, PETE'S CALL (AskUserQuestion ~8:45pm). Was ARM 2026-12-01 (same prereg; R/onp_flow_cal.R onp_tcp_hist_add(), scripts/build_tcp_composite_flows.R): adds each counted election that has no distribution of preferences in the flow file yet (vic2026) to the One Nation calibration's history (and the Senate-to-House gap's), from its two-candidate counts: per seat, everyone else's share to the final-two party, split by class with one common logit shift on the Senate rates. Elections strictly before the target only (OTC9! guard); never the trees. Reads external/elections/tcp-composite-flows.csv (startup check). Prints OTC1. "0" = byte-identical.
  AUSPOL_ONP_FLOW_SENATE_SHARED = "1",       # SHIPPED 1 Dec 2026, PETE'S CALL (AskUserQuestion ~8:45pm). Was ARM 2026-12-01 (prereg-onp-flow-vic-conditioned-2026-12-01.md amendment 1; R/onp_flow_shared.R): BUG FIX for AUSPOL_ONP_FLOW_SENATE, which moves only per-seat override cells; seats with no cell of their own read the shared conditional / superset tables or the pooled row, never anchored (vic2026: GRN|LNP+ONP stayed 50.8% to the Coalition against a Senate 84.6%). "1" applies the same anchored split to every Coalition-and-One-Nation key of the shared tables and writes the pooled fallback rows into the superset table, anchored; re-anchors per-seat overrides after the how-to-vote step; anchors Liberals + Nationals jointly when both are alive. Applied in seat_state_sim() (every harness) and fit_seats_full.R. Needs AUSPOL_ONP_FLOW_SENATE=1 (startup check). Prints OSH2/OSH3. "0" = byte-identical.
  AUSPOL_ONP_FLOW_CAL_NEFF   = "0",         # ARM 2026-12-01 (prereg-flow-carry-2026-12-01.md amendment 6, Pete: "SA26 is really relevant ... some form of decay"): "1" counts elections in the One Nation calibration's shrink weight E/(E+k) at their recency weight 0.5^(age/AUSPOL_FLOW_RATE_HL), the weight r_hist already uses. Kept OFF 2026-12-08 after 35-election 20k deciding run: stacking NEFF=1 on PER_CLASS=1+HL10+FC2 was slightly worse out of sample on both All-35 (-0.0012 vs -0.0013) and AEF-7 (-0.0023 vs -0.0028, sa2026 +0.0055). R/onp_flow_cal.R; prints ONC2. "0" = byte-identical.
  AUSPOL_ONP_FLOW_CAL_K      = "20",         # SHIPPED 2026-11-27 (was "3", the 26 Nov arm). Shrinkage k for AUSPOL_ONP_FLOW_CAL: weight E/(E+k) on the history rate, E = earlier elections measured. Inert at AUSPOL_ONP_FLOW_CAL=0.
  AUSPOL_FLOW_HTV            = "0",         # NOT SHIPPED 2026-12-01 (lane A, docs/plans/prereg-flow-htv-2026-12-01.md): every candidate's how-to-vote card as a centred flow effect (R/flow_htv.R). Testable time-forward on one election only (vic2022 has no earlier card data); pooled -0.0004 (SE 0.0003), all from 5 sa2026 rows. Waits for a second election with every card plus a full distribution.
  AUSPOL_ONP_FLOW_KEYS       = "0",        # ARM 2026-11-24 (docs/plans/prereg-onp-flow-keys-2026-11-24.md): "cond" = every per-seat flow key with One Nation among the survivors takes the time-forward history rate instead of the trees; "cond2" = two-survivor One Nation keys only; "0" = trees everywhere (R/xgb_flow_override.R).
  AUSPOL_FLOW_CARRY          = "2",          # SHIPPED 2026-12-08 (Pete's call, with AUSPOL_LEVEL_RECENT_PER_CLASS=1 + HALFLIFE=10; 35-election 20k deciding run: All-35 LL 0.2978 -> 0.2965 [-0.0013, SE 0.0017, 20/35 better], AEF-7 0.2348 -> 0.2321 [-0.0028, SE 0.0018, >1 SE better], sa2026 -0.0152, vic2026 diag 61->65/88 LL 0.6581->0.5932). Was ARM 2026-12-01 (docs/plans/prereg-flow-carry-2026-12-01.md; R/flow_carry.R): "1" carries each preference pair's shift (logit; same place's previous election x b_same + elsewhere in the 3 years before x b_recent, weights fitted time-forward) into every flow cell where both of the pair survive, shifts measured against the pooled earlier-elections baseline; "2" the same with the baseline recency-weighted at AUSPOL_FLOW_RATE_HL. Applied in seat_state_sim() (all seven harnesses) and fit_seats_full.R (before the night-state save). Prints FCA1/FCA2. "0" = byte-identical.
  AUSPOL_FLOW_RANKING        = "0",          # ARM 2026-12-01 (Pete: "one model of each party's voters' full ranking"; docs/plans/prereg-flow-ranking-model-2026-12-01.md; R/flow_ranking.R): a mixture-of-rankings model per excluded class, fitted time-forward at every target from every earlier exclusion at every stage plus the Senate ballot orders. "fill" = its cells replace the lookup table's fallback (superset, pairwise, pooled rows); trees, how-to-vote, calibration and Senate anchor untouched. "all" = its cells replace every shared-table cell; needs AUSPOL_XGB_FLOWS=0 AUSPOL_FLOW_TF=0 AUSPOL_FLOW_MODEL_TAG=none (startup check), so the trees, the One Nation calibration and the Senate anchor do not act; a per-seat cell another step changed (the Liberal card cell; federal seat-flow persistence, about 55 cells a seat) keeps its old-table value (FRK3 counts them). AEF-7 screens 1 Dec: fill +0.0009 (SE 0.0011, vic2022 worse), all -0.0003 (SE 0.0020). Applied in seat_state_sim() (all seven harnesses) and fit_seats_full.R. Prints FRK1/FRK2. "0" = byte-identical.
  AUSPOL_FLOW_RANKING_SET    = "c11",        # ARM 2026-12-01 with AUSPOL_FLOW_RANKING (prereg amendment 1, Pete's call 8:10pm; R/flow_ranking.R flow_ranking_setting()): which ranking setting the switch fits. "c11" = the base (three groups, full Senate orders with a free offset). "d2" = the Senate SETS each excluded class's One Nation level: the latest earlier Senate election's share ranking the Coalition / Labor / the Greens above One Nation (target state; every state for federal) enters as an observed two-way split with no offset, weight 4. "d5" = d2 with a 2-year half-life on One Nation evidence. Inert at AUSPOL_FLOW_RANKING=0. FRK1 prints the setting.
  AUSPOL_FLOW_CARRY_PRIOR    = "",           # ARM 2026-12-01 with AUSPOL_FLOW_CARRY (Pete's call, 1 Dec: Coalition v One Nation 0.65 before vic2026): "LNP|ONP=0.65" = a stated starting level for a pair (share to the first-named), as a prior on its shift centred where the history share reaches that level, sd AUSPOL_FLOW_CARRY_PRIOR_SD, combined with the carried shift by precision. Inert at AUSPOL_FLOW_CARRY=0. "" = none.
  AUSPOL_FLOW_CARRY_PRIOR_SD = "0.33",       # with AUSPOL_FLOW_CARRY_PRIOR: prior sd on the logit scale (0.33 = the Coalition v One Nation pair's spread of past shifts, docs/plans/flows-baseline-shift-2026-11-30.md).
  AUSPOL_FLOW_RATE_HL        = "2",          # SHIPPED 2026-10-12 with AUSPOL_FLOW_TF: half-life in years for the historical flow rate fed to the per-seat flow model (R/xgb_flow_override.R, key_rates); "0" weights every earlier election equally. Must equal the half-life the tagged models were trained at (validate_flow_arm()).
  AUSPOL_FLOW_MODEL_TAG      = "tf2",        # SHIPPED 2026-10-12: R/xgb_flow_override.R:42 suffixes the flow model filename; "tf2" = scripts/fit_xgb_flows_tf.R at half-life 2; "none" = the untagged leave-one-out-trained models (with AUSPOL_FLOW_TF=0)
  AUSPOL_REENTRY_SPLIT       = "1",          # R/reentry_prior.R:129, reached via reentry_mode() at fit_seats_full.R:1150
  AUSPOL_REENTRY_GAP         = "",           # R/reentry_prior.R:135
  AUSPOL_REENTRY_LINK        = "log",        # R/reentry_prior.R:149
  AUSPOL_REENTRY_WINSOR      = "0",          # R/reentry_prior.R:409
  AUSPOL_FLOW_SHIFT          = "0",
  AUSPOL_STATE_FLOWS_AEC     = "0",          # state statewide flows from the AEC's same-state figure at the latest federal election (R/flow_model.R state_flows_aec); SCREENING, docs/plans/prereg-state-flows-aec-2026-10-30.md
  AUSPOL_STATE_FLOWS_AEC_CLASSES = "all",      # which classes AUSPOL_STATE_FLOWS_AEC replaces; "GRN,ONP" = arm B (named parties only)
  AUSPOL_FORCE_FP            = "",
  AUSPOL_FORCE_FP_RULE       = "draws",      # Only read when AUSPOL_FORCE_FP is set (the what-if slider, Pete 2026-10-04): others give way by the published run's statewide-draw regression and the forced party is held exactly at X; "draws-polled" = same regression, usual spread kept around X; "sa" = the older SA 2026 response with spread kept.
  AUSPOL_ONP_CONC_SD         = "auto",      # BACKTEST-side One Nation seat concentration, SHIPPED 2026-09-14 on
                                             # Pete's call. Orders a state's seats by their own transposed FEDERAL
                                             # One Nation vote -- a fresher, independent signal than the seat's own
                                             # stale prior state result -- and quantile-maps the statewide total onto
                                             # a target SD. Worth a lot where it applies: sa2026 seat log loss
                                             # 0.4339 -> 0.3577 and 39/47 -> 41/47 seats, replicated at two seeds,
                                             # and it survives a full retrain through the xgb primary layer.
                                             # It COSTS vic2022 (72/78 -> 69/78) via a pre-existing IND weakness it
                                             # amplifies rather than creates; pooled over 738 seat-elections it is
                                             # still a clear gain (0.2452 -> 0.2403). The argument that settled it:
                                             # fit_seats_full.R ALREADY concentrates ONP for the live forecast
                                             # (AUSPOL_ONP_ORDER/AUSPOL_ONP_CV below), so without this the backtest
                                             # was scoring a different model than the one that ships.
                                             # "auto" and not a number ON PURPOSE. SD = a * statewide^k with k about
                                             # 0.5, so one frozen scalar is only right for the election it was fitted
                                             # against -- sa2026 wants 9.18, sa2022 wants 2.97. scripts/
                                             # estimate_onp_concentration.R writes output/onp-concentration-curve.csv
                                             # with each election held out of its own fit, so every row is
                                             # leakage-free for the election it describes. A pair whose ordering
                                             # signal does not exist (sa2022: ONP in 5 of 47 seats) is reported and
                                             # skipped, not silently zeroed and not fatal.
                                             # docs/reviews/sa2026-onp-base-pred-diagnosis-2026-09-14.md
  AUSPOL_ONP_CV              = "0.365",     # One Nation seat-concentration target -- partially pooled 2026-09-09
                                             # (SA 2026's own 0.346, weight 0.83, vs corpus-typical 0.479 at
                                             # Victoria's ~21% level). Was unset (SA's raw 0.327). Moves ONP
                                             # median seats 9 -> 10 (90%: 3-18 -> 4-20). Pete's call: publish
                                             # the pooled estimate, not SA's point value alone.
                                             # docs/reviews/onp-concentration-validated-2026-09-09.md
  AUSPOL_FORECAST_MODE       = "1",          # harness-only: 1 = the statewide the seats swing toward is PREDICTED
                                             # from the poll trend plus leave-one-out fundamentals as at the day
                                             # before, instead of read off the election being scored (the oracle).
                                             # FLIPPED TO 1 ON 2026-09-19: Pete's ruling of 2026-09-11 is that a
                                             # forecast must be predictive throughout; the default stayed 0 only
                                             # while four harnesses could not honour it. All six now share one
                                             # block, R/forecast_statewide.R forecast_statewide_or_oracle(); a cycle
                                             # too thin to fit a trend (wa2021) is SKIPPED loudly, never scored
                                             # on the oracle. This matters in the production pipeline because
                                             # base_pred carries the statewide into the xgb layer via base_margin;
                                             # the old static-OOF override path hid it. The ledger rebuilt under
                                             # this flag is v39; expect it to read WORSE than v38 and be honest.
  # AUSPOL_NSW_THIN_WALK is deliberately NOT registered here. scripts/fit_nsw.R
  # does not source this file -- only fit_seats_full.R and the six backtest
  # harnesses (via harness_defaults.R) do -- so an entry here would be
  # documentation masquerading as behaviour, which is the exact drift this
  # registry exists to prevent and which CLAUDE.md records happening twice
  # before (AUSPOL_SEAT_SD_MULT never reaching fit_seats_full.R). Its shipped
  # default lives in fit_nsw.R itself, next to the code that reads it.
  AUSPOL_SALIENCE_LIVE_VIC   = "0",         # SHIPPED OFF 2026-11-19 (Pete: "Turn it off"): "0" drops the vic2026 rows of salience-v6.csv at read (salience_live_filter(), R/salience_screen.R; prints SLF1), so the live forecast runs without Victorian search interest (XG5!). Three challenger independents sat at 0.32-0.65 where past challengers with the same rise won 2 of 23 (reviews/market-gaps-vic2026-2026-11-19/README.md). "1" restores them, e.g. after the 25 Nov snapshot. Other elections untouched.
  AUSPOL_SALIENCE_PCTILE_NZ  = "1",         # 1 = jump_pctile is ranked among NON-ZERO jumps only
                                             # (R/salience_surge.R). `jump` is 51-81% exactly zero in
                                             # every governed field, so ranking over all of it put the tied
                                             # zero block mid-scale and handed any non-zero value a high
                                             # percentile: Tony Backhouse (Warringah 2016) has a jump of
                                             # EXACTLY 0.000 and scored the 41st percentile.
                                             #
                                             # This percentile feeds salience_expected(), whose top band
                                             # assigns ~14 points of expected primary, which flows into
                                             # pred_share, which the xgb primary tracks at r = 0.991. 34
                                             # fed2016 IND cells were predicted 16.3 against an actual 10.2.
                                             # Set to 0 only to reproduce pre-2026-09-12 numbers.
  AUSPOL_XGB_PRIMARY_SD      = "0",          # 1 = per-cell primary SD comes from the XGBoost spread model
                                             # (R/xgb_primary_sd_override.R, scripts/fit_xgb_primary_sd.R)
                                             # instead of only the salience-derived sd matrix. This is the
                                             # REPLACEMENT for the surge mechanism binned 2026-09-12: honest
                                             # width on cells that could emerge, rather than a coin-flip jump.
                                             # Gaussian log score on 13,352 held-out cells 1.8661 -> 1.2863,
                                             # with the gain on IND (1.50), OTH (0.95) and ONP (0.91) rather
                                             # than the majors (ALP 0.03, LNP 0.09).
  AUSPOL_XGB_PRIMARY_SD_SRC  = "output/xgb-primary-sd-oof.csv",
  AUSPOL_XGB_PRIMARY_SD_CLASSES = "IND,OTH,OTH_RIGHT,ONP",
                                             # which classes AUSPOL_XGB_PRIMARY_SD widens. NOT every class:
                                             # setting all 1,050 fed2022 cells replaced the tuned seat_sd
                                             # machinery for the majors and cost the 144 non-teal seats
                                             # 0.267 -> 0.278 of log loss, because the sd model has nothing
                                             # to offer them (Gaussian log-score gain ALP 0.03, LNP 0.09
                                             # against IND 1.50).
                                             #
                                             # REGISTERED HERE SO THE ARM FINGERPRINT SEES IT. The
                                             # fingerprint hashes every AUSPOL_* variable that is SET, and
                                             # harness_defaults.R only exports what this list names. A
                                             # Sys.getenv("AUSPOL_...", default) read inside a function is
                                             # invisible to it, so two runs differing only in that value
                                             # write the SAME filename and the second silently overwrites
                                             # the first. That happened on 2026-09-12 while measuring this
                                             # very switch.
  AUSPOL_SD_DEPARTED         = "0",          # 1 = extend the per-cell sd override to ALP/LNP cells in seats
                                             # whose previous GENERAL-election winner is not on the ballot.
                                             # UNDER TEST 2026-09-16, not adopted.
                                             # docs/plans/prereg-departed-member-width-2026-09-16.md
                                             #
                                             # Measured motivation: in NSW the held party's own primary error
                                             # spreads from sd 5.17 when their member stands to 8.81 when they
                                             # go (federal 1.06x, other states 1.22x), while
                                             # simulate_seat_contests() gives every seat in the chamber ONE
                                             # seat_sd. A NSW seat held by 5+ points whose member has gone is
                                             # called wrong 26.2% of the time against 1.8% otherwise.
                                             #
                                             # Requires AUSPOL_XGB_PRIMARY_SD=1 to have any effect, since it
                                             # widens the `keep` mask inside the same override. To test it
                                             # ALONE, set AUSPOL_XGB_PRIMARY_SD_CLASSES to a sentinel that
                                             # matches no class -- otherwise the minor classes switch on too
                                             # and the arm measures two changes at once.
                                             #
                                             # CANNOT REACH vic2026 THIS YEAR: nominations close 12 noon,
                                             # 9 Nov 2026, so which members are standing is unknown until
                                             # then and output/retirement-derived.csv has no vic2026 rows.
  AUSPOL_XGB_SURGE_SRC       = "output/xgb-emergence-v5-seat.csv",
                                             # which emergence model AUSPOL_XGB_SURGE reads. v5 is candidate-level
                                             # (scripts/fit_xgb_emergence_v5.R); v4 was party-class level and gave
                                             # Wentworth a 1.1% hazard because Allegra Spender's 0 -> 35.8 showed up
                                             # as the IND class moving 33.0 -> 35.8. Point this at
                                             # output/xgb-emergence-v4-oof.csv only to reproduce the old arm --
                                             # note v4 writes one row per (seat, class) and v5 one per seat, so the
                                             # override's duplicate-seat guard will reject the v4 file as-is.
  AUSPOL_XGB_SURGE           = "0",          # harness-only: 1 = surge_h/surge_party/surge_mu/surge_sd come from the
                                             # XGBoost emergence model (R/xgb_surge_override.R) instead of the
                                             # salience hazard. BUILT, NOT SHIPPED.
                                             #
                                             # The hazard itself is good -- out-of-fold AUC 0.936 against the
                                             # salience version's 0.751, and ONP goes from 0.201 (actively inverted)
                                             # to 0.862 -- and on sa2026 it moves seat log loss 0.6362 -> 0.5891.
                                             # It is not shipped because it FAILED its own pre-registered bar
                                             # (rms_z 3.93 -> 2.83 against 2.50) and because a calibration check
                                             # says it is now OVER-dispersed: it scores 2.83 on reality against
                                             # 3.48 on data generated from its own predicted distributions.
                                             # The deciding test is a seat COUNT -- 26 of 2,050 historical
                                             # seat-elections were won by an emerging non-major -- and that has not
                                             # been run. Wired into backtest_candidate_sa.R only; the live path is
                                             # an unimplemented stub. docs/plans/prereg-xgb-surge-parameters-2026-09-11.md
  AUSPOL_SALIENCE_BLEND      = "1",          # 1 = the salience hazard also moves the POINT ESTIMATE toward surge_mu
                                             # (blend_salience_shares), on top of the stochastic surge in the draw.
                                             # Shipped value is 1 = the behaviour that has always run. Set to "0" to
                                             # measure the suspected double count: both are driven by the same hazard
                                             # fit, so the lift may be ~1.7x intended wherever a corpus exists.
                                             # Added 2026-09-11; docs/ARCHITECTURE.md "What the simulator actually does".
  AUSPOL_SURGE_H             = "0",          # flat hazard: the live value whenever surge-v2 is off (since 2026-10-31) or has no corpus
  # switches the harnesses know and the forecast does not: listed so a harness
  # run at "published defaults" has them OFF explicitly, not by accident
  AUSPOL_IND_SALIENCE        = "0",          # v1 national salience ratio -- NOT shipped
  AUSPOL_INSURGENCY_SHRINK   = "0",          # per-seat shrink -- measured and refused 2026-09-06
  AUSPOL_SEAT_SD_MULT        = "1",
  AUSPOL_SEAT_SPREAD_SRC     = "derived",   # harness-only: where seat_sd comes from. "derived" = the seat-level swing AT the
                                             # pair's PREVIOUS election, from our archived results (R/prev_seat_swing.R).
                                             # "anchor" = the old anchor seat file for the target election or a LATER one,
                                             # which leaked (nsw2011/15, sa2010/14/18, qld2012-20, vic all, fed2010-16;
                                             # vic2022 and sa2018 read their own result). Fixed 2026-10-16; "anchor" only
                                             # reproduces old numbers. fit_seats_full.R uses a flat 3.5 and ignores it.
  AUSPOL_FLOW_SD             = "0",
  AUSPOL_FALLBACK_SMOOTH     = "0",
  AUSPOL_XGB_PRIMARY         = "1",          # harness-only: 1 = replace every seat's primaries with the challenger's
                                             # predictions from the file AUSPOL_XGB_PRIMARY_OOF names -- since
                                             # 2026-09-18 the POINT-IN-TIME ("as at") models, one per election,
                                             # trained only on earlier elections; before that, leave-one-pair-out.
                                             # This is the backtest counterpart of AUSPOL_XGB_PRIMARY_LIVE and is
                                             # leakage-free by construction; the live flag above is the one that ships.
                                             #
                                             # SET TO "1" 2026-09-11, in the same commit that shipped the flows.
                                             # It was "0" while AUSPOL_XGB_PRIMARY_LIVE was "1", which broke this
                                             # file's whole contract: an unadorned harness run is supposed to
                                             # measure WHAT SHIPS, and it was measuring the pre-xgb primary while
                                             # the published forecast ran v6. That is the exact 2026-09-06
                                             # incident this registry exists to prevent, in a new costume.
                                             #
                                             # It moves the harness baseline: pooled seat log loss at published
                                             # defaults goes 0.3332 -> ~0.3001 (with the flows below). Comparisons
                                             # against pre-2026-09-11 numbers must say which baseline they used.
  AUSPOL_LEVEL_MODE          = "pred",       # where the xgb primary's statewide feature comes from when the
                                             # model is FITTED (scripts/fit_xgb_primary_v6.R).
                                             #   pred = output/level-pred.csv, the poll trend plus leave-one-out
                                             #          fundamentals as at the day BEFORE polling day. Mean
                                             #          absolute error 2.06 points per class over 153 cells.
                                             #   now  = the ACTUAL statewide result. LEAKAGE. Kept only so the
                                             #          cost stays measurable; never a default.
                                             #   none = no statewide feature. Measured and REJECTED -- it removes
                                             #          the model's only route to knowing what is happening
                                             #          nationally and cost sa2026 0.4200 -> 0.6309.
                                             #
                                             # SET TO "pred" 2026-09-11 on Pete's ruling: "everything for an
                                             # election forecast shold be predictive". The previous behaviour read
                                             # the target election's own result, which I had described as the
                                             # harness's deliberate design -- it was deliberately coded and never
                                             # put to him.
                                             #
                                             # IT ALSO FIXED A TRAIN/SERVE MISMATCH. The LIVE path always used the
                                             # predicted statewide (R/xgb_primary_override.R:184 fills level_now
                                             # from state_mean, since vic2026 has no result to read), so the
                                             # published forecast never leaked -- it was trained on the actual and
                                             # served the predicted. Training on the prediction makes them agree.
                                             #
                                             # THE COST, MEASURED, 22 pairs / 2,050 seat-elections, 3 seeds:
                                             # pooled seat log loss 0.3001 leaked -> 0.3117 honest, +0.0116
                                             # (seed sd 0.0015 either side, so the gap is ~8x the noise).
                                             # Concentrated where you would expect: sa2026, the One Nation surge
                                             # election, 0.4200 -> 0.5564. Every headline number quoted before
                                             # 2026-09-11 was the leaked one.
  AUSPOL_EDU_RESID           = "0",          # 1 = correct each seat's minor-party primary by what Year 12
                                             # completion explains about the model's RESIDUAL, one coefficient
                                             # per class fitted leave-one-pair-out (R/education_residual.R).
                                             # UNDER TEST, not adopted: pre-registered in
                                             # docs/plans/prereg-education-residual-correction-2026-09-15.md
                                             # against pooled SEAT LOG LOSS, which is not yet measured. What IS
                                             # measured is per-seat primary RMSE, where it improves all six arms
                                             # (ONP on the shipped arm 3.1000 -> 3.0086) but WORSENS the two
                                             # elections where One Nation is largest -- sa2026 +0.636 and
                                             # qld2020 +0.203 -- which is a named refusal condition.
  AUSPOL_EDU_RESID_FEATURE   = "yr12_pct",   # which census column. "born_aus_pct" was pre-registered as the
                                             # PLACEBO and was NOT one -- r(yr12_pct, born_aus_pct) = -0.706 over
                                             # 1,989 seats, so both read one class-and-urbanity axis from opposite
                                             # ends. It recovered 71% of the gain and refused the mechanism
                                             # (prereg-education-residual-correction-2026-09-15.md, RESULT).
  AUSPOL_STATE_DEV           = "1",          # "2" = v2 arm (plans/prereg-state-deviation-v2-2026-09-19.md), NOT shipped. ADOPTED 2026-09-15. Corrects a federal seat's primaries for how its STATE
                                             # is moving against the national swing. Pete's diagnosis: WA 2022 swung to
                                             # Labor far harder than the country, mean ALP per-seat primary error +6.43
                                             # over 15 seats, positive in 14 of them.
                                             # Federal pooled seat log loss 0.2584 -> 0.2539 over 1,052 seat-elections,
                                             # 0 of 10 permutation-control draws beating it, control mean landing on the
                                             # baseline (+0.0001). All five refusal conditions checked and none fired.
                                             # docs/plans/prereg-state-deviation-2026-09-15.md
                                             # FEDERAL ONLY by construction, and that is not a parity gap -- a state
                                             # election has no deviation-from-national to correct.
                                             # NO EFFECT ON THE PUBLISHED VICTORIAN FORECAST: fit_seats_full.R has no
                                             # call site, so this changes what the federal backtest measures and
                                             # nothing else. fed2019 REGRESSES (+0.0110) because state polls failed the
                                             # same way national polls did that year -- an inherent property.
  AUSPOL_STATE_POLL_EXTRA    = "0",          # TESTING 2026-10-02: every pollster's state crosstabs into the state-deviation features (scripts/build_state_deviation_features.R). plans/prereg-state-polls-extra-2026-10-02.md
  AUSPOL_NOM_ZERO            = "2",          # SHIPPED v61 2026-10-03 (mode 2, freed share by flows): zero every class with no candidate standing, after the xgb override, all six harnesses (R/nomination_zero.R). plans/prereg-nomination-zero-2026-10-03.md
  AUSPOL_NOM_ZERO_ORDER      = "late",       # SHIPPED 2026-10-04 (Pete, overriding the R2 refusal: ALP +0.0045 / GRN +0.0020 points of bias on a paired SE of ~0.002; all 22 pairs, every other clause passed; docs/reviews/zero-order-22pair-2026-10-04.md): where the six harnesses run the v61 zeroing. "early" (the v61 measurement order) = right after the xgb override; "late" = after the last step that can write a share back into a zeroed cell (seat-swing port, demographic, leader, salience blend), as fit_seats_full.R already does. Harnesses only. plans/prereg-zero-order-2026-10-03.md
  AUSPOL_NOM_LIVE            = "vic2026",    # OPENED 9 Nov 2026 10:50pm (Pete: "Open it tonight"): the VEC final list, loaded from its district pages (scripts/fetch_vec_candidates_web.R, 734 candidates); election-scoped so nsw2027 stays on its provisional list (R/nomination_zero.R nom_live_on()). Was "auto". v61 in the PUBLISHED Victorian forecast (fit_seats_full.R): zero non-standing parties ONLY when set to "1" or an election label (here "vic2026") by hand after the VEC final vic2026 list is loaded into candidacies.csv ("auto"/"0" stay shut; under "1" any failure to apply, or an unrecognised value, STOPS the run; needs >=85% of vic2022 candidacies; absent ALP/LNP seats are warned, not blocked). Runs after the last step that can add share to a cell. Logged as NZL. November procedure: docs/PIPELINE.md section E.
  AUSPOL_NOM_ZERO_PRE_XGB    = "1",          # SHIPPED 10 Nov 2026 (Pete: "Switch it on", after walk 2 on the VEC final list: predictions 1, 2, 4 pass; Mildura LNP 46.3 -> 50.2 walked). Was "0". (audit F18, plans/prereg-nom-zero-pre-xgb-2026-10-25.md): "1" also runs zero_unnominated_live() on the base just BEFORE xgb_primary_predict_live() in fit_seats_full.R, so the live base_margin/base_pred carries the same zeros and flow-redistributed share the training base has (stage 1 sharedetail is written after the harness zero); the post-xgb zero stays as the final guard. Live only; a no-op until AUSPOL_NOM_LIVE=1. Logged NZP1.
  AUSPOL_NOM_LIVE_FILE       = "",           # TEST ONLY (F18 walk, prereg Amendment 1, 2026-10-29): a path that live_nominations() reads instead of output/candidacies.csv, so a synthetic list can be walked without copying output/. "" = that path. Printed as NZL! when set. Listed here so setting it counts as a changed switch and forces AUSPOL_OUT_SUFFIX.
  AUSPOL_UPPER_HOUSE_VS_POLL = "1",          # SHIPPED 25 Nov 2026 (Pete: "Go"): upper-house forecast (scripts/build_upper_house_forecast.R) takes the Victorian Socialists' share of each region's minor pool from YouGov's Megapoll regional crosstab, shrunk toward statewide, not their 2022 share. Upper house only; no lower-house number moves. Logged UHF2.
  AUSPOL_UPPER_HOUSE_VOTE_MODEL = "2",       # SHIPPED 26 Nov 2026 (Pete chose "version D": vote model 2 + count model 1 + absent "bloc"). Was "0". Upper-house forecast (scripts/build_upper_house_forecast.R) vote shares from the fitted model in R/upper_house_vote.R (majors' ratio fitted on Victoria 2010/2018/2022 with drift and ticket-abolition variance; One Nation ratio pooled over federal, other-state, Victorian and DemosAU evidence; DemosAU-polled minors held at their levels). "0" = the hand-set ratios; "2" = "1" with the majors from the ballot-crowding model (groups per seat + tickets, Victoria 2010-22 and six other states; prereg addition 9). Upper house only. Logged UHV0-4. docs/plans/upper-house-vote-model-2026-11-26.md
  AUSPOL_UPPER_HOUSE_COUNT_MODEL = "1",      # SHIPPED 26 Nov 2026 (Pete chose "version D"). Was "0". "1" counts each Legislative Council region with preferences measured from the 2025 Victorian Senate ballots (R/upper_house_count.R, flows external/reference/aec/senate-flows/vic-senate-2025-flows.csv.gz) instead of count()'s assumed bloc weighting and exhaustion. Upper house only. plans/upper-house-count-model-2026-11-26.md. Logged UHF3.
  AUSPOL_UPPER_HOUSE_ABSENT  = "bloc",       # SHIPPED 26 Nov 2026 (Pete chose "version D": "bloc"). Was "pool". Only read under AUSPOL_UPPER_HOUSE_COUNT_MODEL=1: how a party a Senate voter numbered but not standing in the region is substituted ("pool" region's same-bloc pool group first, as pre-registered; "bloc" any same-bloc group; "skip" drop the mark). Moves Coalition + One Nation majority 46% / 65% / 57% on the 16 Nov inputs (reviews/upper-house-count-validation-2026-11-26.md). Pete's call: "bloc".
  AUSPOL_COUNCIL_EXTRA       = "0",         # TESTING 2026-10-02: NSW councils that ran their own elections + mayors chosen by councillors (scripts/build_council_history.py). plans/prereg-council-extra-2026-10-02.md
  AUSPOL_STATE_POLL_POOL     = "1",          # SHIPPED v60 2026-10-02 (Pete overrode the prereg clause): state signal pooled from seat polls, federal harness only, before the seat-poll blend (R/state_poll_pool.R). plans/prereg-state-poll-pool-2026-10-02.md
  AUSPOL_STATE_DEV_SHUFFLE   = "0",          # control: permutes which state each seat sits in, within its election.
  AUSPOL_DEMO_RESID          = "2",          # SHIPPED 2026-09-29 (rebuilds V/W passed). 2 = Labor + Greens on the current model's time-forward misses (2026-09-29, plans/prereg-demographic-labor-greens-2026-09-29.md); 1 = Arm A of docs/plans/prereg-demographic-axis-2026-09-15.md:
                                             # correct each seat's minor-party primary using ALL SEVEN census
                                             # columns under a leave-one-pair-out elastic net, instead of the one
                                             # hand-picked column the refused AUSPOL_EDU_RESID used. No intercept,
                                             # so corrections sum to zero within a pair and statewide class totals
                                             # are untouched. UNDER TEST -- do not turn on without the plan's
                                             # criterion being met.
  AUSPOL_DEMO_RESID_SHUFFLE  = "0",          # control for the above; same permutation as AUSPOL_EDU_RESID_SHUFFLE.
  AUSPOL_VOTE_TYPE_FEAT      = "1",          # SHIPPED 2 Dec 2026, PETE'S CALL over a not-clear screen (35-election run: share error on changed cells -1% SE 225, seat log loss 0.3068 -> 0.3068 SE 0.0002, AEF-7 +0.0004 SE 0.0005; deciding-runs/20261201-1350-vote-type-ind). Was ARM (plans/prereg-vote-type-followup-2026-12-01.md, lane F): independents' primary shifted by a time-forward shrunk slope on LAST election's postal and absent share by seat; AEF-7 screen passed for independents, OTH_RIGHT refused and not read (R/vote_type_adjust.R, beside the Labor early-share shift). "1" on; "shuffle" = the placebo (columns permuted within election).
  AUSPOL_VOTE_TYPE_FILE      = "",           # path of the table the above reads; "" = external/reference/vote-type/prev-vote-type-share.csv (scripts/build_prev_vote_type_share.R). Set only to screen a table written elsewhere.
  AUSPOL_DEMO_RESID_EARLY    = "1",          # SHIPPED 2026-11-24 (Pete chose "Ship for Saturday"; plans/prereg-early-share-labor-2026-11-24.md passed on 16 elections against the placebo: Labor squared error -0.258, SE 0.096; seat log loss -0.0009, SE 0.0006): Labor shifted by a time-forward slope on the PREVIOUS election's early in-person vote share by seat (output/prev-early-share.csv), beside the census correction. "1" on; "shuffle" = the placebo (that column permuted between seats within each election).
  AUSPOL_EDU_RESID_SHUFFLE   = "0",          # the real control. 0 = off; any other integer is an RNG seed that
                                             # PERMUTES each census column across seats WITHIN each election, at
                                             # fit and at apply both. Breaks the seat-to-demographics link while
                                             # leaving every marginal and the whole procedure intact, so whatever
                                             # still "improves" is the procedure's own flexibility. With seven
                                             # mutually correlated census columns there is no other-column
                                             # placebo that works, which is the lesson born_aus_pct cost.
  AUSPOL_HISTORIC_ELECTED_BACKFILL = "1",
                                             # build-time: 1 = derive historic_elected for STATE elections from our
                                             # own prior winners (scripts/build_candidacies.R, BC9). The AEC ships
                                             # HistoricElected only in federal files, so all 21 state elections
                                             # record ZERO returning members -- false about the world, and it makes
                                             # the column a federal/state label inside the model.
                                             # ON since 2026-09-15, when the Victorian candidate list arrived
                                             # (e8c5eab) and made the precondition true: Victoria now carries real
                                             # values like every other state, so the live path reads 62 returning
                                             # members instead of a default.
                                             #
                                             # SHIPPED AGAINST A SLIGHTLY WORSE BACKTEST, deliberately, and the
                                             # number is here so the trade is visible: isolated A/B, same code,
                                             # pooled primary RMSE 3.8078 -> 3.8219, worse in 5 of 6 jurisdictions;
                                             # on seat log loss sa2026 moved 0.3260 -> 0.3256, which is nothing.
                                             # The backtest CANNOT see the gain: vic2026 is the target, never a
                                             # training pair, so the 62 returning members can only move the live
                                             # forecast and never the RMSE. Turning it off now would mean holding
                                             # real information out of the only election being forecast in order to
                                             # protect a 0.014 number on elections already decided.
                                             # Was OFF from b2c5572 to e8c5eab, when the live path had no Victorian
                                             # candidate data and this would have made the 0-default a false claim.
  AUSPOL_RETURNING_MEMBER_RULE = "1",        # SHIPPED 2026-10-26 (Pete: GO after the by-election name checks, 106 of 108 MATCH; Marrickville 2005 and Northcote 2017 accepted on indirect commission evidence). Was "0".
                                             # build-time (scripts/build_candidacies.R, BC9), only read when the
                                             # backfill above is on. "0" = the legacy flag: SURNAME|first-initial
                                             # matches a winner at ANY earlier election (what the deployed XGBoost
                                             # trees were fitted on; candidacies.csv byte-identical to before).
                                             # "1" = the same PERSON as the member holding the seat when the
                                             # election was called: previous general election winner, or a later
                                             # by-election winner (R/returning_member.R). Built 2026-10-25 after the
                                             # vic2026 audit found Kennedy/Clark/Cupper wrongly flagged and seven
                                             # sitting members missed. The flag is a TRAINING feature too, so it was
                                             # flipped for training and live together: candidacies rebuilt and trees
                                             # retrained from stage 3, published 2026-10-26 22:06 (sequence:
                                             # docs/reviews/vic2026-sitting-member-audit-2026-10-25.md).
  AUSPOL_XGB_BASE_DELTA      = "1",          # SHIPPED 2026-10-06 with AUSPOL_REENTRY="majors": the post-xgb path for a base_pred fix the trees did not train on (what the live forecast does via base_margin). "1" (harnesses only, inside xgb_primary_override()): a cell whose base share at the override differs from the same point of the stage-1 run (output/xgb-base-ref/<pair>.csv, recorded under AUSPOL_XGB_BASE_RECORD) by more than AUSPOL_XGB_BASE_DELTA_TOL is re-predicted by the FROZEN as-at trees (cached base_pred + that change, as both base_margin and the base_pred feature) instead of keeping the cached prediction; no retrain, so unrelated elections do not move.
  AUSPOL_XGB_BASE_RECORD     = "0",          # measurement plumbing, not a model change: "1" makes the disabled override (stage 1, AUSPOL_XGB_PRIMARY=0) write its shares to output/xgb-base-ref/<pair>.csv, the reference AUSPOL_XGB_BASE_DELTA compares against. scripts/rebuild_forecasts.sh sets it for stage 1.
  AUSPOL_XGB_BASE_DELTA_TOL  = "0.05",      # percentage points; cells whose base differs by no more than this keep the cached as-at prediction (later harness steps move base by dust). Only read when AUSPOL_XGB_BASE_DELTA = "1".
  AUSPOL_XGB_PRIMARY_OOF     = "output/xgb-primary-asat-predictions.csv",
                                             # harness-only: which predictions file the line above reads.
                                             # REPOINTED 2026-09-18 to the POINT-IN-TIME models
                                             # (scripts/fit_xgb_primary_asat.R): one model per election, trained
                                             # only on pairs whose polling day precedes it, same recipe and
                                             # base_margin mode as the production model (fit_xgb_primary_v6_final.R,
                                             # cutoff = now). Pete's call: the AEF-7 ledger is the debugging surface
                                             # for PRODUCTION, so it must be produced by the production pipeline
                                             # frozen at an earlier date -- not by a leave-one-out cache that lets
                                             # fed2022's model learn from fed2025. The leave-one-out file
                                             # (xgb-primary-v6-oof-predictions.csv) is a diagnostic now, still
                                             # written by fit_xgb_primary_v6.R, never shipped. Rebuild everything
                                             # in the non-circular order with scripts/rebuild_forecasts.sh.
                                             # Previously REPOINTED
                                             # 2026-09-17 from v7's "v7f" arm straight to v6's own output -- v7
                                             # (fit_xgb_primary_v7.R) is BYPASSED for primary-vote shipping as of
                                             # this change, not because v7's own features (jump_pctile fix,
                                             # candidate-level features, the ret_exp IND-retention feature that
                                             # justified pointing here in the first place) stopped working, but
                                             # because v6 WITH base_margin (AUSPOL_XGB_BASE_MARGIN=2 above) measured
                                             # better than v7f, fresh, same day: pooled AEF7 primary RMSE 3.6082 vs
                                             # v7f's 3.6715, and 3.7603 vs 3.7914 pooled across all 23 pairs. v7's
                                             # own gains were real when measured (2026-09-13) but did not survive
                                             # being re-compared against a v6 that now also has base_margin -- v7
                                             # itself was never re-run WITH base_margin threaded through its own
                                             # separate training code (an "800+ line exploratory file" per its own
                                             # header, per Pete's call not attempted the same day). Re-integrating
                                             # v7's features on top of base_margin is the natural next arm, not
                                             # done here. docs/NEXT-STEPS.md carries the full trace.
                                             #
                                             # output/ is gitignored, so this filename is the ONLY durable record of
                                             # what ships -- regenerate it with:
                                             #   for y in 2010 2013 2016 2019 2022 2025; do  # prior is the election before
                                             #     AUSPOL_NB_TARGET=$y AUSPOL_NB_PRIOR=<prev> Rscript scripts/build_notional_baselines.R
                                             #   done
                                             #   Rscript scripts/fit_xgb_primary_v6.R
                                             # THE NOTIONAL-BASELINES STEP IS NOT OPTIONAL and was missing from this
                                             # recipe until 2026-09-14. build_notional_baselines.R does ONE pair per
                                             # invocation, and output/ is gitignored -- so on a fresh checkout the
                                             # file does not exist, v6 logs "XG6n! ... missing" and carries on, and
                                             # the "shipped" oof file comes out silently WITHOUT the notional prior
                                             # it is supposed to carry. v7 is NO LONGER PART OF THIS RECIPE -- do not
                                             # run fit_xgb_primary_v7.R to regenerate this file; that would silently
                                             # re-point at the mechanism this change moved away from.
                                             # v6 must run before v7: v7 loads its persisted feature matrix as its base,
                                             # including the notional-prior x_notional_adj column. Set to "" to fall
                                             # back to plain v6 (output/xgb-primary-v6-oof-predictions.csv).
  AUSPOL_FLOW_SHRINK_K       = "0",          # data-weighted flow-cell smoothing -- REFUSED 2026-09-10, worse pooled at every tested k (0.339-0.354 vs baseline 0.339); helps Ballarat's own cell exactly as designed but federal/WA dominate the aggregate. docs/reviews/flow-cell-shrinkage-REFUSED-2026-09-10.md
  AUSPOL_LIVE_LEVEL_ANCHOR   = "0",          # TURNED OFF 2026-09-30 with AUSPOL_LEVEL_RECIPE="live" (v56): over all 22 elections the un-anchored level scores better, and the live forecast must use the level the backtests score. Was: SHIPPED 2026-09-28 (Pete: "use the method that performs best"; anchored 0.2951 vs live 0.2966, plans/prereg-level-recipe-2026-09-28.md). Moves live ALP ~34.9 -> ~31.1 seats. PARITY FIX (plans/prereg-live-level-anchor-2026-09-28.md): live fit_seats_full.R shifts ALP/LNP in state_mean so the statewide LEVEL implies the projected two-party, as the backtests' anchored level always has. "0" = the old live behaviour (raw trend level; anchoring reached only the draws, whose mean the seat sim subtracts). Live-only: the backtests already do this.
  AUSPOL_LIVE_DEFECT_FIT     = "1",          # TRAIN/SERVE FIX 2026-10-18 (pipeline-overwrite-audit F3): live fits the major-defector discount (fit_defector_discount) as every harness does, not the frozen 0.282. Live-only by design.
  AUSPOL_LIVE_SEATPREV_RAW   = "1",          # TRAIN/SERVE FIX 2026-10-19 (pipeline-overwrite-audit F11): the live xgb feature seat_prev_pcv reads the raw prior-election matrix it was trained on, not the by-election-blended / transfer-removed one (XG0p). Live-only by design.
  AUSPOL_LIVE_LEVEL_SPLIT    = "1",          # TRAIN/SERVE FIX 2026-10-18 (reviews/pipeline-overwrite-audit-2026-10-18.md F1): the live xgb layer's level_pred splits the others bucket by bucket_split_ratio(), as its training rows do (was IND 0, OTH_RIGHT 0, OTH the whole bucket). Live-only by design.
  AUSPOL_LIVE_LEVEL_PRED_TREND = "0",        # SHIPPED 2026-12-19 (Wave 9 train/serve parity with AUSPOL_LEVEL_PRED_RECENT=1, HL=7; closes vic2026-learnings-2026-11-29.md LLP1 seat-step drift): live xgb trees now receive the same HL=7 recent-poll blended statewide level that seats and level-pred.csv use.
  AUSPOL_LEVEL_PRED_RECENT   = "1",          # SHIPPED 2026-12-19 (Wave 9, HL=7): applies the same time-forward recent-poll blend inside scripts/build_level_pred.R so training level_pred matches live. All-33 level RMSE 2.4514 -> 2.1220 (-0.3294pp); All-32 primary wRMSE 5.6514 -> 5.5914 (-0.0600pp); AEF-8 primary RMSE 3.6663 -> 3.6081 (-0.0582pp), wRMSE 4.9982 -> 4.9051 (-0.0931pp), ALP -0.2767pp.
  AUSPOL_LIVE_DRAW_BUCKET    = "1",          # PARITY FIX 2026-09-28 (same prereg, amendment 2): live statewide draws split the unpolled bucket (OTH/IND/OTH_RIGHT) by its 2022 ratio instead of taking the whole total for OTH and adding IND and OTH_RIGHT on top. "0" = the old double count. Live-only.
  AUSPOL_SHIP_TIME_FORWARD   = "1",          # LEAK FIX, ledger v51 2026-09-29 (0.2719 -> 0.2760, shipped as pre-registered; plans/prereg-ship-fallback-time-forward-2026-09-29.md): thin minor-slope cells fall back to the tier's pooled slope from earlier elections, not the SHIP_* constants fitted on every election. "0" = the old constants, comparison only.
  AUSPOL_SLOPE_SHRINK        = "0",          # ARM (plans/prereg-slope-shrinkage-2026-09-28.md): "1" shrinks the base_pred slopes toward 1 by cross-election precision (>= 3 elections) instead of the min_n cliff.
  AUSPOL_DEPARTED_POOL       = "1",          # SHIPPED 2026-11-06 (Pete, clause override: the "no election worse by 2 SE" guard tripped on nsw2015 +0.0011 / qld2024 +0.00004; all 35 -0.0020, SE 0.0015). Was ARM (plans/prereg-departed-slope-pool-2026-11-05.md, Pete 27 Oct / 5 Nov): "1" = fit_major_departed_slope()'s ALP/LNP departed slopes partially pooled toward the two-party departed slope, tau^2 from earlier elections' party gaps, no min_n = 40 cliff (which sets 1 below it). Present cells unchanged.
  AUSPOL_SEAT_CONTEXT_MARGIN = "0",         # ARM (plans/prereg-seat-context-complete-2026-09-28.md phase 2): "all" = our estimate everywhere incl. live (one source); "1" fills the seat file's missing two-party margin from our estimate (r 0.984 vs the seat file). Previous swing not filled (r 0.875).
  AUSPOL_SITTING_MEMBER_ADJ  = "0",          # ARM (plans/prereg-sitting-member-baseline-2026-09-28.md): "1" adds a time-forward, shrunk sitting-member shift to base_pred for the two majors (member stands / member gone / challenger where gone), training features and live.
  AUSPOL_FUND_TIME_FORWARD   = "1",          # LEAK FIX, ledger v51 2026-09-29 (0.2719 -> 0.2760, shipped as pre-registered; plans/prereg-statewide-time-forward-2026-09-29.md): backtest statewide fundamentals and trend mix fitted on earlier elections only; "0" = the old leave-one-out / all-elections tables.
  AUSPOL_SEAT_POLL_BLEND     = "1",          # SHIPPED 2026-09-29 as v50 ["3" TESTING 2026-09-30: primary and two-party seat-poll gaps with jointly fitted weights, plans/prereg-seat-poll-joint-fp-tpp-2026-09-30.md] (ledger 0.2812 -> 0.2719; "2" = separate partially pooled MRP and direct weights, plans/prereg-seat-poll-mrp-split-2026-09-29.md; plans/prereg-seat-poll-blend-2026-09-29.md): "1" pulls polled (seat, class) primaries toward seat polls by a time-forward shrunk weight, after the override and port; harnesses (xgb layer only) and live.
  AUSPOL_SEAT_POLL_SOURCES   = "all",        # TESTING 2026-09-29 (plans/prereg-seat-poll-public-only-2026-09-29.md): "public" = MRP releases plus direct polls by PUBLIC_SEAT_POLLSTERS with no recorded sponsor; read by seat_poll_shares(), so the weight fit and the blend see the same polls.
  AUSPOL_SEAT_POLL_MATCH     = "class",      # TESTING 2026-09-29 (plans/prereg-seat-poll-per-poll-match-2026-09-29.md): "perpoll" compares each poll only on the classes it names and its catch-all "Others" with the sum of ours (seat_poll_implied()); blend mode 1 only, backtests only until shipped.
  AUSPOL_SEAT_POLL_TPP_SOURCE = "all",        # TESTING 2026-09-30 (plans/prereg-seat-poll-tpp-direct-2026-09-30.md): "direct" = mode-3 two-party figures from direct polls only (no MRP releases).
  AUSPOL_SEAT_POLL_IND_MAP   = "1",          # SHIPPED 2026-10-06 (Pete override; credible-contender remap). Was: PREREG PENDING (built 2026-10-06, docs/reviews/seat-polls-independents-2026-10-06.md): "1" moves a poll's catch-all OTH figure to class IND when that poll leaves IND blank, OTH >= 10 and the seat has an IND candidate (fed2022 YouGov MRP files Daniel, Scamps, Priestly etc. under OTH); read by seat_poll_shares(), so the weight fit and the blend see the same polls. Every remapped cell is printed (SPIM).
  AUSPOL_SEAT_POLL_IND_WEIGHT = "1",         # SHIPPED 2026-10-06 (Pete override). Was: PREREG PENDING (built 2026-10-06): "1" gives IND cells that have a direct (non-MRP) poll and pred > 0 their own blend weight, fitted time-forward on earlier IND direct cells and partially pooled toward the class-blind weight; blend modes 1 and 2, class match only. Printed per target (SPIW).
  AUSPOL_SEAT_POLL_COALITION_DEDUP = "1",    # SHIPPED 2026-10-07 (Pete, data fix kept despite fed2025 share error +3%: the bug was holding the blend weight down; DECISIONS 2026-10-07): "1" drops a poll's Nat figure when it duplicates the Lib figure from a merged cell (poll total >105 with both, 95-105 without); fed2022 Nicholls YouGov Lib 41 + Nat 41 read as LNP 82 (published 55.3, actual 44.2). Read by .read_seat_polls_file(), so the weight fit and the blend see the same polls. Printed per drop (SPCD).
  AUSPOL_SEAT_POLL_PRIOR     = "0.75",       # SHIPPED 2026-10-09 (full 20k run, prior+decay+MRP name, 6 polled elections: seat log loss 0.2705 -> 0.2675, SE 0.0015, 5 of 6 better; Pete "go"). Was ARM 2026-10-09 (Pete: "a weak prior of 0.75 weight for a seat poll" from the very first election): "0" shrinks the fitted weight toward 0 (fed2016/fed2019 blend nothing); a number is the prior mean, combined by precision with the earlier elections' slope. 0.75 is hindsight-informed (fed2022 fit 0.751), recorded in docs/CONSTANTS.md. R/seat_poll_blend.R .seat_poll_prior().
  AUSPOL_SEAT_POLL_PRIOR_SD  = "0.25",       # sd of that prior ("weak"): one earlier election at se 0.35 moves the weight about a third of the way to its own slope.
  AUSPOL_SEAT_POLL_DECAY     = "1",          # SHIPPED 2026-10-09 with the prior (same run). Was ARM 2026-10-09 (Pete: "polls should just decay weight not hard cap at 90 days"; weight by sample size, sponsor, type): "1" drops the 90-day window and averages a seat's polls by 0.5^(days/H) / (sampling variance + group floor), H and the mrp/direct/sponsored floors fitted time-forward (seat_poll_decay_params(), SPD line). R/seat_poll_blend.R.
  AUSPOL_SEAT_POLL_MRP_NAME  = "1",          # SHIPPED 2026-10-09 with the prior (same run; alone: share error -20% on its 48 cells). Was ARM: "1" also counts a release as MRP when its pollster name says MRP (YouGov's final fed2025 MRP covered <20 seats and was filed as direct: Bradfield 47.8, 4 days out).
  AUSPOL_SEAT_POLL_PRECISION_BLEND = "1",    # SHIPPED 2026-10-18 as arm H (deciding run deciding-runs/20261018-2009-seatpoll-H: polled seats -0.0136, SE 0.0021; all seats -0.0015, SE 0.0008; AEF-7 -0.0055, SE 0.0026). Was ARM 2026-10-09 (Pete: a seat's total poll precision should scale the blend): needs AUSPOL_SEAT_POLL_DECAY=1. Each polled cell is pulled by v/(v + 1/P), P = summed decayed per-poll precision, v = our own error variance for that class on earlier elections' polled cells (seat_poll_model_var(), shrunk). Replaces the fitted w and the IND weight. SPPB line.
  AUSPOL_SEAT_POLL_FIRM_FLOOR = "0",         # ARM 2026-10-09 (Pete: pollster track record): with AUSPOL_SEAT_POLL_DECAY=1, each pollster's floor is its group's times a time-forward multiplier from its own errors, shrunk toward 1 (SPF line).
  AUSPOL_SEAT_POLL_GROUPS    = "method",        # SHIPPED 2026-10-18 as arm H (deciding run deciding-runs/20261018-2009-seatpoll-H: polled seats -0.0136, SE 0.0021; all seats -0.0015, SE 0.0008; AEF-7 -0.0055, SE 0.0026). Was ARM (prereg-seat-poll-method-weights-2026-10-18.md, Pete): "method" groups seat polls by how they were done and who paid (poll_methods.csv: mrp, direct_indep, direct_stake, optin), each floor fitted time-forward and shrunk to its own prior; opt-in prior 225 (sd 15, near-zero weight until proven). "method0" = no opt-in prior. R/seat_poll_blend.R (SPG1 line).
  AUSPOL_SEAT_POLL_PAID_LEAN = "1",        # SHIPPED 2026-11-14 as Pete's override (prereg-seat-paid-lean-2026-11-14.md amendment 3: "Build per-side, ship live"): paid seat polls lose a lean toward the sponsor's side, each side shrunk to zero on its own, fitted time-forward on seat results net of independent seat polls. Backtest neutral (fed2022/fed2025/nsw2023 seat log loss +0.0002, SE 0.0008; deciding-runs/20261114-1126-spl-screen3); placebo 18/20; live vic2026 today: no visible change (Hawthorn's paid poll is 15 months old). R/seat_paid_lean.R (SPQ1/SPQ2 lines).
  AUSPOL_SEAT_POLL_SIZEVAR   = "1",        # SHIPPED 2026-10-18 as arm H (deciding run deciding-runs/20261018-2009-seatpoll-H: polled seats -0.0136, SE 0.0021; all seats -0.0015, SE 0.0008; AEF-7 -0.0055, SE 0.0026). Was ARM (prereg-seat-poll-method-weights amendment 2): under the precision blend, the model's error variance for a cell scales with our predicted share ((pred+1)/(ref+1))^g, g fitted time-forward and shrunk by its SE (SPSV line).
  AUSPOL_SEAT_POLL_ALLPOLLS  = "1",        # SHIPPED 2026-10-18 as arm H (deciding run deciding-runs/20261018-2009-seatpoll-H: polled seats -0.0136, SE 0.0021; all seats -0.0015, SE 0.0008; AEF-7 -0.0055, SE 0.0026). Was ARM (same amendment): no direct-only override of the independent cell; every poll (MRP and direct) votes with its own weight (SPAP line).
  AUSPOL_SEAT_POLL_SPLIT_ALL = "1",        # SHIPPED 2026-10-18 as arm H (deciding run deciding-runs/20261018-2009-seatpoll-H: polled seats -0.0136, SE 0.0021; all seats -0.0015, SE 0.0008; AEF-7 -0.0055, SE 0.0026). Was ARM (same amendment): a poll's "others" is split over EVERY class standing that the poll does not name (independent and Greens included), in proportion to our as-at expectation.
  AUSPOL_SEAT_POLL_ELECTION_ERR = "1",     # SHIPPED 2026-10-18 as arm H (deciding run deciding-runs/20261018-2009-seatpoll-H: polled seats -0.0136, SE 0.0021; all seats -0.0015, SE 0.0008; AEF-7 -0.0055, SE 0.0026). Was ARM (amendment 8): every cell's poll variance gains an election-wide miss fitted on earlier elections (SPEE).
  AUSPOL_DEMO_RESID_FULL     = "0",        # ARM (plans/prereg-demo-resid-full-2026-10-19.md, audit F7): the demographic correction kept in full on ALP/GRN, the other classes absorb it (DRF1); default rescales the whole row (~60% delivered).
  AUSPOL_ROW_SHIFT_EXACT     = "0",        # ARM (plans/prereg-row-shift-exact-2026-10-25.md, audit F16): the salience blend and the seat-poll blend (modes 1-3) keep the cells they moved exact and scale only the other cells to 100, instead of rescaling the whole row (~78% of a lift kept on a One Nation cell near 22). R/row_shift_exact.R, RSX1 line.
  AUSPOL_SURGE_H_TF          = "1",        # LEAK FIX 2026-10-18 (plans/prereg-surge-h-time-forward-2026-10-18.md): the xgb feature surge_h fitted on earlier canon elections only, for every election with salience (was leave-one-out, fed2025 a filler 0). Read in scripts/fit_xgb_primary_v6.R (stage 3).
  AUSPOL_HARNESS_SW_DRAWS    = "net",      # SHIPPED 2026-10-19 on Pete's override ("Override and ship"; 20k deciding-runs/20261019-1414-f4-net: -0.0014 SE 0.0006 over 31 elections, AEF-7 -0.0021; clause 4 refused on sa2014/wa2021). Was ARM (plans/prereg-harness-sw-draws-2026-10-19.md, audit F4; screen of "1" REFUSED 2026-10-19; "net" = amendment 1, the seat sd re-derived net of the draws, BxWN1 lines, also reaches the federal harness): the vic/nsw/qld/sa/wa/nt harnesses pass the seat simulator the statewide draws forecast_statewide_or_oracle() built, the spread the live forecast ships, instead of a flat PARTY_SD with parties independent (BxW1 / BxW0! lines). Harness-only: fit_seats_full.R already passes its draws.
  AUSPOL_FP_EXTRA_SD         = "2.419",    # statewide first-preference widening added in quadrature to the trend band (adopted 2026-08-19, reviews/fp-widening-choice-2026-08-19.md). A switch since 2026-10-19 for the F4 width arms (prereg-harness-sw-draws amendment 1); read in R/forecast_statewide.R (forecast_statewide_for), backtest_candidate_fed.R and fit_seats_full.R.
  AUSPOL_SW_NET_LIVE         = "1",        # SHIPPED 2026-10-19 with AUSPOL_HARNESS_SW_DRAWS=net on Pete's override. Was ARM (prereg-harness-sw-draws-2026-10-19.md amendment 1, audit F4): the PUBLISHED forecast's seat sd re-derived net of its statewide draws (the harness arm is AUSPOL_HARNESS_SW_DRAWS=net). fit_seats_full.R only (SWLN1).
  AUSPOL_ERROR_DIST_COMP     = "0",        # ARM (plans/prereg-error-dist-composition-2026-10-19.md, audit F9): the error SHAPE standardised by the composition factor too, read from output/error-quantiles-comp.csv (fit_error_distribution.R with the switch on; ERC1/ERD2 lines).
  AUSPOL_CLASS_CONSERVE      = "0",        # ARM A (plans/prereg-partial-contest-2026-10-19.md): after nomination zeroing, a single-party class (ALP/LNP/GRN/ONP) keeps its seat-mean total in the seats it contests (class_conserve in R/nomination_zero.R, <code>C lines).
  AUSPOL_SALIENCE_BLEND_ONCE = "0",        # ARM (plans/prereg-salience-blend-once-2026-10-19.md, audit F5): the salience pull counts once, inside the trees' training base. Harnesses skip the post-tree blend at stage 6 (blend_salience_post_xgb, SB?1); fit_seats_full.R blends before the trees and not after (SBL1).
  AUSPOL_SEAT_POLL_MRP_PATTERN = "1",      # SHIPPED 2026-11-23 (Pete chose "ship now on the 7-election screen": AEF-7 seat log loss 0.2526 -> 0.2421, SE 0.0101; 35-election run NOT done). Was ARM (Pete: "test July as a seat pattern"; prereg-mrp-seat-pattern-2026-11-23.md): each MRP release re-centred on our level (SPM1), MRP polls on their own fitted half-life (SPM3), and mrp_extra.csv (YouGov Vic July MRP, scripts/parse_yougov_mrp_seats.R) appended (SPM2).
  AUSPOL_SEAT_POLL_HEAVY_TAIL = "0",       # ARM (prereg-seat-poll-heavy-tail-2026-10-18.md): the model's error is a two-part mixture per class, fitted on earlier elections, so several good polls far from the model win (SPHT).
  AUSPOL_SEAT_POLL_CORRECTIONS = "1",      # DATA FIX 2026-10-18: external/reference/polls/seat-polls/seat_poll_corrections.csv replaces figures the source page got wrong (published value + source per row; an unmatched correction stops the run, SPCX).
  AUSPOL_SEAT_POLL_FIRM_SHARED = "1",      # SHIPPED 2026-10-18 as arm H (deciding run deciding-runs/20261018-2009-seatpoll-H: polled seats -0.0136, SE 0.0021; all seats -0.0015, SE 0.0008; AEF-7 -0.0055, SE 0.0026). Was ARM (amendment 7): a firm's polls in a cell are one measurement; its floor counts once.
  AUSPOL_SEAT_POLL_IND_DIRECT = "ind",       # SHIPPED 2026-10-18 as arm H (deciding run deciding-runs/20261018-2009-seatpoll-H: polled seats -0.0136, SE 0.0021; all seats -0.0015, SE 0.0008; AEF-7 -0.0055, SE 0.0026). Was ARM (amendment 6): "listed" = an MRP votes on an independent only where mrp_candidates.csv says it modelled them; "ind" = an MRP never votes on an independent's cell, direct polls do by precision; "pooled" = nor on OTH_RIGHT / OTH (SPN2).
  AUSPOL_PAID_POLL_CORRECT = "1",          # SHIPPED 2026-11-13 (Pete, arm PPC, plans/prereg-paid-poll-correction-2026-11-13.md): party- and advocacy-paid statewide polls lose their shrunk lean toward the sponsor (live: ~0) and count x0.64 (noise factor 1.248), learned from same-time independent polls; placebo 18/20, 38 scored elections byte-identical (none has a paid poll before its cutoff).
  AUSPOL_SEAT_POLL_NAMED_ONLY = "1",       # SHIPPED 2026-10-18 as arm H (deciding run deciding-runs/20261018-2009-seatpoll-H: polled seats -0.0136, SE 0.0021; all seats -0.0015, SE 0.0008; AEF-7 -0.0055, SE 0.0026). Was ARM (prereg-seat-poll-method-weights amendment 3): a poll votes only on classes it names fully; cells built from its "others" never vote (SPN1).
  AUSPOL_SEAT_POLL_MODELVAR_ALL = "1",     # SHIPPED 2026-10-18 as arm H (deciding run deciding-runs/20261018-2009-seatpoll-H: polled seats -0.0136, SE 0.0021; all seats -0.0015, SE 0.0008; AEF-7 -0.0055, SE 0.0026). Was ARM (amendment 5): the precision blend's model variance from every earlier seat-class cell, not only polled ones.
  AUSPOL_SEAT_POLL_SALIENCE_VAR = "1",     # SHIPPED 2026-10-18 as arm H (deciding run deciding-runs/20261018-2009-seatpoll-H: polled seats -0.0136, SE 0.0021; all seats -0.0015, SE 0.0008; AEF-7 -0.0055, SE 0.0026). Was ARM (amendment 4): an independent's model variance x exp(b * log campaign rise in search interest), b fitted time-forward (SPSL).
  AUSPOL_SEAT_POLL_W_SINGLE_CLUSTER = "none", # BUG FIX 2026-10-07: a seat-poll weight fitted on ONE cluster gets SE Inf (weight 0) instead of ~0 (weight = raw slope); fed2019 used 1.000 from fed2016 Mayo alone (hindsight best 0.29). "legacy" = the old G/max(1,G-1) factor, for screening only. All three weight fits (pooled, MRP/direct split, IND).
  AUSPOL_SEAT_POLL_HANDKEYED = "1",          # SHIPPED 2026-10-06 (Pete override). Was: PREREG PENDING (built 2026-10-06): "1" appends external/reference/polls/seat-polls/hand_keyed_primaries.csv (Mayo fed2016 ReachTEL, Wakehurst nsw2023: primaries the Wikipedia tables lack) to the seat-poll table in seat_poll_shares().
  AUSPOL_LEADER_SEAT         = "1",       # SHIPPED 2026-09-29 (rebuild X passed) (plans/prereg-leader-seat-2026-09-29.md): "1" adds the time-forward leader-seat bonus (per role: head of government, opposition, minor-party leader, partially pooled) to each party in its own leader's seat; harnesses and live.
  AUSPOL_LEADER_BEFORE_BLEND = "1",       # SHIPPED 2026-11-07 (Pete; 20k on 35 elections -0.0002, SE 0.0002; AEF-7 -0.0010, SE 0.0010; fed2025 spillover traced to the state poll pool, prereg clause overridden visibly). "1" adds the leader-seat bonus BEFORE the seat-poll blend (it is fitted on the pre-blend tree residual; after the blend a polled leader seat counts the leader effect twice). R/leader_seat.R leader_seat_apply(stage=). plans/prereg-leader-before-blend-2026-11-06.md.
  AUSPOL_LEADER_FORMER       = "0",       # ARM 2026-11-25 (Pete: "Build it anyway"; plans/prereg-leader-former-2026-11-25.md): the previous leader's seat loses a time-forward, role-pooled share (sized -1.38 on 36 seats, SE 0.82), Mulgrave and Bulleen for vic2026
  AUSPOL_DEPARTED_FED        = "0",          # REFUSED 2026-09-30, both "1" (full size) and "gap" (plans/prereg-departed-fed-gap-2026-09-30.md): qld2020 and sa2026 worse. "1" pulls a departed member's party toward the same booths' federal vote plus a learned share of their old premium; state harnesses and live.
  AUSPOL_SEAT_SWING_PORT     = "2",          # SHIPPED 2026-09-29 as v48 (ledger 0.2840 -> 0.2756; plans/prereg-seat-swing-port-v2-2026-09-29.md): "2" moves each state seat's Labor-v-Coalition primaries by a time-forward, shrunk coefficient times its transposed federal swing deviation, after the xgb override, harnesses and live. "1" is the retired August port (fixed 0.7452, applied before the override, which erases it).
  AUSPOL_SEAT_SWING_PORT_WA  = "2",          # SHIPPED 2026-10-06 (Pete override; WA-only, cliff kept; wa2025 -0.0064 log loss, 0.55 SE, nothing else moves). Was: PREREG PENDING (built 2026-10-05, Pete: "why is WA special?"): "1" runs the seat-swing port in the WA harness and adds the five WA cycles (transposed federal swing, fed-swing-transposed-wa.csv) to EVERY target's pooled fit; "2" runs it in the WA harness and pools WA cycles only for WA targets, so vic/nsw/qld/sa are untouched. "3" (Pete 2026-10-05) pools WA like "1" and gives each state its own coefficient partially pooled toward the all-state one (b* = mu + w (b_state - mu)), for every state harness and live. WA harness only; live Victoria never reads it at "0".
  AUSPOL_COALITION_SPLIT     = "1",          # SHIPPED 2026-10-17 (Pete: "Ship now" over Victoria's +0.19 SE 0.12; 20k deciding run passed every clause, split seats -0.053 SE 0.027; reviews/lib-nat-plumbing-2026-10-16.md). Was: ARM (prereg-lib-nat-two-candidates-2026-10-16.md, Pete chose "two candidates"): "1" counts a Liberal and a National in the same seat as two candidates. The combined LNP share is divided per draw (junior fraction: the seat's previous split shrunk to the pooled mean, Beta spread, all time-forward); an excluded Coalition candidate sends f (pooled earlier Coalition-to-Coalition rate, 71.2% to date) to the other. R/coalition_split.R; simulate_seat_contests(coalition_split=); six harnesses, NT and live.
  AUSPOL_COALITION_SPLIT_F   = "state",      # SHIPPED 2026-10-17 with the split (arm S2). Was "pooled". Prereg amendment 2 (2026-10-17): "state" shrinks the Coalition-to-Coalition rate toward each jurisdiction's own (DerSimonian-Laird between-jurisdiction variance), earlier years only. Read only under AUSPOL_COALITION_SPLIT=1. R/coalition_split.R coalition_f().
  AUSPOL_CLASS_SPLIT         = "1",          # SHIPPED 2026-11-18 as arm K + the cred2 gate (Pete overrode guard 1, missed by 1.16 SE: "Ship it (override guard 1)"; prereg-ind-split-points Amendment 2). Was "0". EXPERIMENT 2026-11-06 (Pete walked it, chose "Split now"): two candidates of one minor class (IND, OTH, OTH_RIGHT) counted separately by the Coalition-split count. R/class_split.R, rides in coalition_split_args(). docs/plans/prereg-class-split-2026-11-06.md.
  AUSPOL_CLASS_SPLIT_SRC     = "minor-candidate-oof-resid-v2.csv",   # EXPERIMENT 2026-11-06: per-candidate predictions the class split reads; "...-v2-sal.csv" = with search interest and backing (AUSPOL_MC_EXTRA=sal). Read only under AUSPOL_CLASS_SPLIT=1. R/class_split.R class_split_src().
  AUSPOL_CLASS_SPLIT_MODE    = "pts_carry",  # SHIPPED 2026-11-18 with the gate below (arm K). Was "pred". EXPERIMENT 2026-11-18 (Pete: "lets design now", "try both"): how the class split sizes the junior. "pred" = the 6 Nov fraction; "pts_cred" / "pts_carry" = junior's expected points by credential (carry: an earlier non-major vote x a fitted carry) over the run's own class forecast, independents only. R/class_split.R class_split_fit_pts(); output/ind-split-candidates.csv (scripts/build_ind_split_inputs.R). docs/plans/prereg-ind-split-points-2026-11-18.md.
  AUSPOL_CLASS_SPLIT_SD      = "pooled",     # EXPERIMENT 2026-11-18, prereg-ind-split-points Amendment 1: "by_junior" fits the points split's spread by the junior's credential (none / any), weighted by class forecast. Read only in points mode.
  AUSPOL_CLASS_SPLIT_GATE    = "cred2",      # SHIPPED 2026-11-18 (prereg-ind-split-points Amendment 2, Pete's override of guard 1): "cred2" splits only seats where 2+ independents have a record (MP, councillor, earlier 5%+ non-major vote); "none" splits every 2+ independent seat. Points modes only. R/class_split.R class_split_gate(); needs n_cred in output/ind-split-fit-<election>.csv.
  AUSPOL_BREAKOUT_MIX        = "0",          # PREREG PENDING (built 2026-10-06, Pete approved working on it; docs/reviews/breakout-risk-design-2026-10-05.md, R/breakout_mix.R): "1" gives each non-major class predicted 0-15 in a seat a time-forward, calibrated probability p of breaking out (xgb classifier on 47 pre-election features, earlier elections only); in each draw, with probability p its share is drawn from earlier breakouts' shares and the rest of the seat scaled down. Inside simulate_seat_contests() (both engines); six harnesses and live via breakout_mix_args().
  AUSPOL_BREAKOUT_MIX_CLASSES = "IND,OTH,OTH_RIGHT,ONP", # ARM (prereg-new-ind-breakout-2026-11-01.md): classes that can break out; "IND" for Pete's new-independent scope.
  AUSPOL_BREAKOUT_MIX_NEW_ONLY = "0",        # ARM (same prereg): "1" never fires a breakout for a class with a candidate ever elected in the seat (sitting members, defectors).
  AUSPOL_BREAKOUT_MIX_MIN_P  = "0",          # PREREG PENDING (prereg-breakout-mix-gated-2026-10-06.md): only cells with breakout p >= this carry the mixture; "0" = all eligible cells.
  AUSPOL_SEAT_SWING_PORT_NOCLIFF = "0",      # PREREG PENDING (built 2026-10-05): "1" replaces the port's "fewer than 3 earlier cycles gives 0" cliff with pure shrinkage (se doubled, SEAT_SWING_NOCLIFF_SE_INFLATE). Moves vic2018, nsw2019, qld2020 and the early WA cycles off zero.
  AUSPOL_SEAT_SWING_PORT_RESID = "0",        # ARM (audit F8, built 2026-10-25; plans/prereg-postxgb-resid-net-2026-10-25.md): "1" fits the port coefficient on what the trees LEFT (the as-at xgb two-party residual, ((act ALP - xgb ALP) - (act LNP - xgb LNP)) / 2, demeaned per cycle) instead of the whole two-party swing, since the trees already have fed_swing. Same earlier-cycles-only rule. Dry run: vic2026 coef 0.424 -> 0.238. Read in R/seat_swing_port.R, so every state harness and live; prints PXR1.
  AUSPOL_SEAT_SWING_PORT_3C = "2",           # SHIPPED 2026-10-28 on Pete's call (prereg clause 1 not passed: a null, -0.0000 SE 0.0001 over 2,931 seats at 20k; controls 27/35 byte-identical; worst election sa2026 +1.3 SE; Bendigo West LNP 0.54 -> 0.19). POST-XGB (post_xgb_switches()): stage 1 runs "0". Was ARM (built 2026-10-25; plans/prereg-seat-swing-port-3c-2026-10-25.md): cleans the port's transposed federal swing where the Coalition's federal candidate line-up changed between the two federal elections it compares (Liberal <-> National, a three-cornered contest appearing or going), booth by booth from output/candidacies.csv. "1" removes the affected vote share of each seat's deviation (keeps AUSPOL_SEAT_SWING_PORT_3C_W of it); "2" fits that weight time-forward (affected vs unaffected slope, shrunk toward 0). Fit AND target cleaned. vic2026: 9 seats touched, Bendigo West adj -5.14 -> -0.21. Read in R/seat_swing_port.R, so every state harness and live; prints S3C1/S3C2.
  AUSPOL_NIGHT_REPLAY_FRAC   = "",           # REPLAY ONLY, never published (issue #153, R/night_update.R): a fraction 0-1 of the night vote counted; the vic harness updates its afternoon forecast with the booths counted by then (vic2022 against vic2018 booths). "" = off.
  AUSPOL_NIGHT_DUMP          = "",           # REPLAY TOOLING (issue #160): a file path; the vic harness saves its pre-simulation state per pair (<path>-vic<year>.rds) for scripts/night_replay.R. "" = off.
  AUSPOL_SEAT_STATE_DUMP     = "",           # SCREEN TOOLING (25 Nov 2026, R/seat_state.R): a file path; every harness's final simulate_seat_contests() call (seat_state_sim()) saves its exact arguments, AUSPOL_* environment and win probabilities per pair (<path>-<pair>.rds) for scripts/seat_quick.R. Set by quick_arm.R --dump. "" = off, and the call is unchanged.
  AUSPOL_NIGHT_TCP           = "0",         # REPLAY ONLY (issue #161, R/night_update.R): with AUSPOL_NIGHT_REPLAY_FRAC set, "1" conditions the simulated final-two contests on the VEC's two-candidate count in the counted units (output/booths/vic<year>-booth-tcp.csv); a pair in under 20% of draws is ignored and flagged.
  AUSPOL_SEAT_SWING_PORT_3C_W = "0",         # ARM (same prereg): the weight AUSPOL_SEAT_SWING_PORT_3C=1 keeps of an affected deviation; "0" excludes it, "0.5" is the sensitivity arm. Unused at 3C "0" or "2".
  AUSPOL_POSTXGB_RESID_NET = "0",            # ARM (audit F8, built 2026-10-25; plans/prereg-postxgb-resid-net-2026-10-25.md): "1" adds each state election's own time-forward seat-swing port adjustment into current_seat_predictions(), so the seat-poll blend, demographic, leader-seat and every other post-xgb table learn from residuals net of the port, which is applied before them. Federal rows never move (the federal harness has no port). Read in R/seat_predictions.R, so every harness and live; prints PXN1.
  AUSPOL_SEAT_CONTEXT_FILL   = "1",         # SHIPPED 2026-09-28 as v46 (Pete, over a +0.0003 log-loss tie; plans/prereg-seat-context-complete-2026-09-28.md): "1" fills incumbent party and retiring member from output/seat-context.csv where the seat file has none (13 of 22 training pairs). Blanks only.
  AUSPOL_SEAT_CONTEXT_SOPH   = "0",         # ARM (plans/prereg-first-term-fill-2026-10-20.md): "1" fills the first-term-member flag (soph_cand) from output/seat-context.csv where the seat file has none (25 of 35 elections); validated 96.8% against the seat file over 913 seats. Blanks only. Fitting-time; needs a rebuild from stage 3.
  AUSPOL_TIME_FORWARD_FITS   = "1",          # LEAK FIX 2026-09-28 (plans/prereg-time-forward-constants-2026-09-28.md): every constant fitted inside base_pred (slopes, discounts, htv flow, state deviation, flow-rate inputs) learns only from elections dated before the target. "0" = the old leave-target-out, comparison only.
  AUSPOL_REENTRY             = "majors",     # SHIPPED 2026-10-06 (Pete), prereg-reentry-majors-2026-10-06.md: measured post-xgb via AUSPOL_XGB_BASE_DELTA; stage 1 runs it OFF (rebuild_forecasts.sh) so the as-at trees never train on it. Values "0" off, "1" the general GLM prior (REFUSED 2026-10-06), "majors" (ALP/LNP/GRN only: own share at the last earlier election it contested that seat, swung by the statewide change; prereg pending, Pete decision 2026-10-06, reentry_majors_fill()). "1" fills a class that contests a seat now but not last time (else it swings 0 forward: vic2022 Richmond Liberals predicted 0.0, actual 18.8), fitted time-forward on earlier elections; all six harnesses via reentry_apply_harness() and live Victoria in fit_seats_full.R (needs AUSPOL_NOM_LIVE=1 for the standing list).
  AUSPOL_IND_TYPICAL         = "0",          # ARM 2026-10-09 (Pete, walked on four Victorian rows): "base"/"final" replaces every non-sitting independent cell with the time-forward typical vote for its signals (R/ind_typical.R), before / after the frozen xgb trees. Needs AUSPOL_NEW_IND_SHRINK=0. plans/prereg-ind-typical-2026-10-09.md.
  AUSPOL_IND_MIXTURE         = "0",          # ARM 2026-10-09 (Pete: model the SHAPE): "1" = non-sitting independents as a two-part mixture, typical vote as the share and a fitted surge chance/size through the seat surge (R/ind_mixture.R). Needs AUSPOL_NEW_IND_SHRINK=0. prereg-ind-typical-2026-10-09.md Amendment 1.
  AUSPOL_IND_TYPICAL_STAT    = "median",     # with AUSPOL_IND_TYPICAL: "median" = the typical member of the signal group, "mean" = its average (smearing factor).
  AUSPOL_LEVEL_RECENT_CLS    = "ALP,LNP,GRN", # ARM BLD (plans/prereg-poll-lean-2026-11-02.md Amendment 1): classes the recent-poll blend moves (R/level_recent.R lr_classes()). "ALP,LNP,GRN,ONP" adds One Nation, whose published level is otherwise the trend alone; OTH is not allowed (the polls' Others is not the result classes' OTH).
  AUSPOL_LEVEL_RECENT_HALFLIFE = "7",      # SHIPPED 2026-12-18 (was "10", previously "20"): strictly time-forward 33-election (2004-2026 incl. vic2026) statewide benchmark wins 23/33 (70%), RMSE 2.1805 -> 2.1363 (AEF-8 1.6224 -> 1.5778, max single-election loss +0.18pp sa2014), 20k-sim AEF-8 (n=768) LL -0.0031 (+3 seats, 6/8 wRMSE better, vic2026 -0.0248 LL), NSW 2027 live n_eff=0.91 (stable). HL=5/3 and damped-slope arms also tested (HL=5 larger nsw2015 +0.41pp regression; slope 17/33 wins, sa2022 +0.56pp blowup). With AUSPOL_LEVEL_RECENT=decay: "fit" = half-life fitted on earlier elections (refused, too jumpy), or a fixed number of days.
  AUSPOL_LEVEL_RECENT_PER_CLASS = "1",     # SHIPPED 2026-12-08 (with HALFLIFE=10 + FLOW_CARRY=2; 35-election poll RMSE 2.3267 -> 2.2517, All-35 20k LL 0.2978 -> 0.2965, AEF-7 0.2348 -> 0.2321 >1 SE better): "1" fits blend constant k separately per class (ALP/LNP/GRN[/ONP], allowing k=Inf when recent polls add noise to a class like GRN), strictly time-forward (R/level_recent.R). "0" = legacy pooled k.
  AUSPOL_LEVEL_RECENT_METHOD_W = "hier",   # SHIPPED 2026-12-27 (Pete's call, plans/prereg-poll-method-firm-hier-2026-12-26.md): time-forward hierarchical Method -> Firm inverse-variance precision weights (scoring ALP/LNP/GRN/ONP, 5y era decay x election similarity 3x/2x/1x, k_m=8, k_f=12, bounds [0.35, 2.0]) paired with smooth scale-invariant prior_n=3 per-class k shrinkage in level_recent_decay_fit() (R/poll_method.R, R/level_recent.R). AEF-8 (768 seats, 2k sims, incl. vic2026): seat LL 0.2665 -> 0.2647 (-0.0018, SE 0.0008, t=-2.25, > 2 SE, 6/8 wins incl. vic2026 -0.0051, sa2026 -0.0039, qld2024 -0.0035, fed2025 -0.0027, max loss +0.0005); All-36 statewide MAE 1.5493 -> 1.5317; live NSW 2027 ALP 44.61 -> 45.33. "1" = method-only weights (Wave 10); "0" = equal pollster/method weights.
  AUSPOL_TREND_SIGMAS        = "default",  # REFUSED 2026-10-12 (plans/prereg-responsive-trend-2026-10-12.md, all arms): trend noise and walk in the statewide forecast (R/forecast_mode.R). "pooled_tf" = time-forward marginal likelihood (arm T1).
  AUSPOL_TREND_RW_MULT       = "1",        # REFUSED 2026-10-12, same prereg: multiplier on the default daily random-walk sd in the statewide forecast trend (arm T2 grid 1,2,4,8,16).
  AUSPOL_TREND_SZC           = "polls",    # REFUSED 2026-10-12, same prereg (arm T3): "firms" = each pollster counts once in the house-effect sum-to-zero (R/trend.R trend_prior_system), not each poll. Reaches every trend fit, including the page.
  AUSPOL_LEVEL_FED_R         = "0.15",     # SHIPPED 2026-10-12 (Pete; deciding run seat log loss +0.0001, SE 0.0001; level screen ~1 SE worse at every r). ARM 2026-10-12 (plans/prereg-federal-breakdowns-in-blend-2026-10-12.md): weight r of a federal poll's state breakdown against a state poll in the recent-poll blend (R/level_recent.R), gap-corrected. "0" = off.
  AUSPOL_LEVEL_FED_GAP_HL    = "90",       # same prereg: half-life (days) of the state-minus-federal gap; fixed, not fitted (180 reported as sensitivity).
  AUSPOL_POLL_SOURCE         = "layered",  # SHIPPED 2026-10-13 (Pete; plans/prereg-own-poll-source-step2-2026-10-12.md): the trend reads our Wikipedia scrape layered over AE's file (R/poll_source.R). "ae" = AE's file alone. Deciding run all 22 +0.0002 (SE 0.0028); wa2008 guard explained.
  AUSPOL_THIN_CYCLE          = "1",        # CONFIRMED by Pete 2026-10-14. 2026-10-13 (coordinator round 2): a cycle the poll trend cannot fit (< 8 polls, or no anchor fundamentals/priors) gets thin_cycle_statewide() -- previous result moved by its polls, precision-weighted -- instead of being skipped (R/thin_cycle.R). Reached only where the published path errors, so fitted cycles are untouched; today that is wa2021 and nt2016/2020/2024. "0" = skip as before.
  AUSPOL_HC_DEFECTOR         = "1",        # SHIPPED 2026-10-14 (Pete: "Ship it"; Hare-Clark pooled 0.525 -> 0.496, act2024 worse; Hare-Clark only): "1" moves rate x a defecting sitting member's previous personal vote (rate = fit_defector_discount()$discount_mp, time-forward) from the old party's electorate prior to the new one's (R/hare_clark.R hc_defector_moves()). Off until the 10-election comparison is read; read by scripts/backtest_hare_clark.R only.
  AUSPOL_TRAIN_SKIP_PAIRS    = "",         # 2026-10-13 (Pete): was "vic2010" until P4 shipped the same evening (vic2010 back in training). Pairs scored but never training rows for the as-at and production vote-share models (fit_xgb_primary_asat.R, _v6_final.R); vic2010 as training data made later elections worse (per person, AEF-7 +0.0043 beyond 1 SE) until decay + completeness weights exist (plans/weighting-design-2026-10-13.md).
  AUSPOL_TRAIN_DECAY_H       = "8",        # SHIPPED 2026-10-13 as part of P4 (Pete; prereg P3 won by 0.0001 = noise, P4 chosen: AEF-7 -0.0116 beyond 1 SE, 7/7 better, 2010+ 13/19 better) (plans/prereg-training-weights-2026-10-13.md): half-life (years) of training-row weight by age before the target; "Inf" = off.
  AUSPOL_TRAIN_COMPLETENESS  = "0",        # ARM, same prereg: "1" scales training rows by their share of non-missing features.
  AUSPOL_TRAIN_DEMEAN        = "1",        # SHIPPED 2026-10-13 (P4, with decay 8), same prereg: "1" subtracts each training election's mean residual per party class from the label.
  AUSPOL_CENSUS_FILE         = "",         # DIAGNOSTIC 2026-10-13: path of an alternative census-features table (census_features_path()); "" = output/census-features.csv (published).
  AUSPOL_MP_SLOPE_FILE       = "output/mp-slope-by-target.csv",  # DIAGNOSTIC 2026-10-13: sitting-member slope table the harnesses read; point at an older copy to attribute a refit.
  AUSPOL_LEADERS_SUPPLEMENT  = "1",        # DIAGNOSTIC 2026-10-13: "0" = leaders.csv only (no pre-2019 supplement rows), to attribute the supplement.
  AUSPOL_HTV_EXCLUDE         = "",         # DIAGNOSTIC 2026-10-13: comma-separated *-transfers.csv files left out of the how-to-vote flow fit (R/htv_flow.R), to attribute a new file's effect. "" = all files (published).
  AUSPOL_SIZE_SD             = "1",        # SHIPPED 2026-10-14 (Pete: "Ship it"; 20k deciding run, 35 elections, 0.3319 -> 0.3249, -0.0070 SE 0.0039; AEF-7 +0.0005; reviews/seat-size-spread-2026-10-14.md). "1" widens each seat's per-cell sd by a seat-size factor fitted time-forward (scripts/fit_spread_by_size.R -> output/spread-by-size.csv; R/size_sd.R), only ever widening (factor >= 1, pmax-merged into the sd override). Motivation: NT favourites stated 0.945 won 8 of 19; share error / model sd ~2.0 under 15k formal votes, ~1.0 above 40k. "0" = byte-identical.
  AUSPOL_COMPOSITION_SD      = "1",        # SHIPPED 2026-10-17 with AUSPOL_ERROR_DIST on Pete's override of a clause refusal (prereg-error-distribution Override 1). Was: ARM (prereg-composition-spread-2026-10-17.md, Pete chose the general fix over a Victoria-only arm): "1" widens every class's per-cell sd in a seat by max(1, exp(sum_c w_c b_c s_c / 2)) on its predicted non-major shares (per 10 points), fitted time-forward per target and class (scripts/fit_spread_by_composition.R -> output/spread-by-composition.csv), multiplying the size factor. "own" (amendment 1, arm C2) widens only each non-major class's OWN cell on its own predicted share (output/spread-by-class-own.csv). R/size_sd.R size_sd_apply(); six harnesses, NT and live.
  AUSPOL_SEAT_CLUSTER_COR    = "both",     # SHIPPED 26 Nov 2026 on Pete's override of clause 1 ("let's implement region and seat type please it looks great!"; plans/prereg-seat-type-cor-2026-11-25.md, RESULT and Override 1): arm B seat-total log score -0.0159, SE 0.0172 (0.92 SE; clause 1 wanted 1 SE), clauses 2-5 passed. Inline default in seat_cluster_mode() flipped with it. Was "0". Was: ARM (built 2026-11-25, Pete: seats in one region / of one type move together; plans/prereg-seat-cluster-cor-2026-11-25.md): "1" splits each cell's noise into a part common to the seat's cluster (vic/nsw regions, federal state, qld/sa/wa/nt k-means on projected shares) and its own, rho per class = time-forward shrunk intraclass correlation of seat misses (inst/extdata/seat-cluster-icc.csv). Variance-preserving: seat win probabilities unchanged, seat-count ranges widen. R/seat_cluster.R; six harnesses, NT and live (SCC1/SCC2). "type" / "both" (plans/prereg-seat-type-cor-2026-11-25.md): clusters by seat TYPE in every jurisdiction (k-means on z-scored projected shares + census features before polling day; inst/extdata/seat-cluster-icc-type.csv), or region + type as two independent factors (crossed random-effects rho; SCT1).
  AUSPOL_ERROR_DIST          = "1",       # SHIPPED 2026-10-17 with AUSPOL_COMPOSITION_SD on Pete's override (every seat -0.0043 SE 0.0034; qld2017 65% of it). Was: ARM (prereg-error-distribution-2026-10-17.md; Pete: "Go to the skew/fat-tail fix"): "1" draws each cell's noise as sd_cell * z, z from earlier elections' standardised errors for its class (201 quantiles, shrunk to pooled by n/(n+200), RMS 1; scripts/fit_error_distribution.R -> output/error-quantiles.csv) instead of rnorm. Shape only, not width. R/error_dist.R error_dist_args(); simulate_seat_contests(error_q=); six harnesses, NT and live.
  AUSPOL_ZERO_ABSENT         = "0",        # ARM (prereg-zero-absent-2026-10-17.md): "1" sets a cell predicted at 0% (class not standing) back to 0 after its draw, so phantom votes do not flow on. Default of simulate_seat_contests(zero_absent=) via zero_absent_on() (R/zero_absent.R); every harness, NT and live.
  AUSPOL_SURGE_LEVEL         = "0",        # ARM (prereg-surge-level-2026-10-25.md; reviews/mildura-benambra-trace-2026-10-25.md cause 1): "1" reads a fired surge's N(surge_mu, surge_sd) draw as the LEVEL the recipient reaches, max(v, L), the difference taken pro rata from the others, instead of ADDING it (surge_mu is past winners' mean vote, from ~1% priors, so live One Nation at 33.9 got +34 on top). Same random number, so "0" = byte-identical. Default of simulate_seat_contests(surge_level=) via surge_level_on() (R/surge_level.R); every harness, NT and live. Refuses AUSPOL_IND_MIXTURE=1 / AUSPOL_XGB_SURGE=1, whose surge_mu is a gain. Prints SLV1.
  AUSPOL_LEVEL_CONSERVE      = "final",    # SHIPPED 2026-12-19 (Wave 10, with LAMBDA=0.5, HOLD=IND): post-XGB final iterative-proportional-fitting rake back to our statewide level forecast (R/level_conserve.R). 7-election AEF-8 2k-sim common-seed screen (n=709 seats): LL 0.2801 -> 0.2750 (-0.0051), half-Brier 0.0821 -> 0.0802, improves 4/5 election blocks (fed2022 -0.0021, vic2022 -0.0003, nsw23/qld24/sa26 -0.0005, vic2026 -0.0410 flipping vic2026 to 0.5469 vs AEF 0.5568 and cutting ONP over-calls 13 -> 4), keeps fed2025 (0.2968) ahead of AEF (0.3025). Stage 1 runs "0". Prints LCV1.
  AUSPOL_LEVEL_CONSERVE_LAMBDA = "0.5",    # SHIPPED 2026-12-19 (Wave 10): half-strength raking shares = 0.5 * current + 0.5 * raked (beats lambda=1.0 on fed2025 +0.0077 and nsw23/qld24/sa26 +0.0025 while capturing ~60% of the vic2026 ONP-drift fix).
  AUSPOL_LEVEL_CONSERVE_HOLD = "IND",      # SHIPPED 2026-12-19 (Wave 10): holds IND out of the rake so teal/independent candidate predictions are never compressed toward the statewide IND average. Read inside level_conserve_apply() across all harnesses and fit_seats_full.R.
  AUSPOL_XGB_CONTEST         = "0",        # ARM (prereg-contest-features-2026-10-20.md, Pete chose "Retrain trees" 20 Oct): "1" adds stands_i (the class has a candidacy in the seat) and level_contested = level_pred * n_seats / n_contesting to the xgb primary features, training (fit_xgb_primary_v6.R) and live (R/xgb_primary_override.R, from the AUSPOL_NOM_LIVE=1 list; before it, every class stands everywhere); columns exist only when on. Needs a retrain (rebuild from stage 3).
  AUSPOL_LIVE_N_CAND         = "1",        # SHIPPED 2026-11-15 (Pete: "Ship it", after a live walk: constant 1 against real counts, same polls and seed): the live trees' n_cand_now is the number of candidates of the class in the seat from the FINAL nomination list (nom_live_on()), as every training row carries it; "0" = the constant 1 the live path served until now. vic2026: 110 of 616 seat-classes have more than one candidate; expected seats ALP 24.53 -> 23.34, LNP 39.72 -> 39.03, ONP 14.90 -> 15.77, IND 1.48 -> 2.16; P(LNP majority) 30.1% -> 27.9%; Essendon IND 39.8% -> 84.7%. Live only (R/xgb_primary_override.R, XNC1); the backtests already use the real count, so no backtest number moves. docs/reviews/FABLE-FULL-REVIEW-2026-11-15.md, item A7.
  AUSPOL_CONTEST_BASE        = "0",        # ARM (prereg-contest-base-2026-10-20.md, Pete chose "Single-party classes" 20 Oct): "1" moves a new-to-seat One Nation base_pred toward the party's vote where it stands, (level_pred * n_seats - returning seats) / new seats, by a time-forward weight (output/contest-base-weight.csv). Training (fit_xgb_primary_v6.R) and live (R/xgb_primary_override.R, only from the AUSPOL_NOM_LIVE=1 list). Needs a retrain (rebuild from stage 3).
  AUSPOL_XGB_RATIO_FEATS     = "0",        # ARM (prereg-growth-ratio-features-2026-10-18.md, Pete: "this is big we need to fix this"): "1" adds growth_ratio = (level_pred + 0.5) / (level_prev + 0.5) and ratio_dev = (growth_ratio - 1) * dev_prev to the xgb primary features, training (fit_xgb_primary_v6.R) and live (R/xgb_primary_override.R); columns exist only when on. Needs a retrain (rebuild from stage 3).
  AUSPOL_DEFECT_SIZE         = "0",        # ARM 2026-10-14 (not shipped; reviews/defector-overcarry-2026-10-14.md): "1" scales a sitting-member defector's carry by electorate size, log(retention) ~ log(formal votes) on earlier cases, shrunk by w = max(0, 1 - se^2/b^2), rate capped at 1 (R/candidate_returns.R .defect_size_slope()). base_pred only. "0" = byte-identical.
  AUSPOL_PUBLISH_NSW2027     = "1",        # PUBLISH-TIME 2026-10-14: promote_rebuild.R writes and ships the nsw2027 per-target tables (seat-swing port, seat-poll blend, leader seat, demographic, council history, NSWEC files). Matches the repository variable of the same name (on since 2026-10-08), which gates the daily job's NSW step; "0" left that step on stale tables. Read by no model code.
  AUSPOL_PB_COALITION_COMBINED = "0",  # 2026-10-14: WA Poll Bludger rows with only a combined Coalition figure may confirm AE rows when Liberal+National is within 2 points (AE split kept; origin pollbludger+split). "0" = off, today exactly.
  AUSPOL_POLL_PB             = "1",        # 2026-10-13 (Pete: "go"): polls a model read from Poll Bludger posts (scripts/build_pb_llm_polls.R; stated figures only) replace AE's numbers where every major party agrees within 2 points; 232 rows (fed 173, nsw 24, vic 35), level screen unchanged (max cell 0.035). "0" = off. reviews/pb-llm-extraction-2026-10-13.md.
  AUSPOL_EVENTUAL_FIXES      = "1",        # 2026-11-12 data correction: load_eventual_results() fixes known errors in the anchor's eventual-results.csv (nsw2007 Labor/Coalition swapped; R/fundamentals.R EVENTUAL_RESULT_FIXES, prints EVR1). "0" reads the file as is, for measuring the fix.
  AUSPOL_POLL_SERIES_CLASS   = "code",    # REFUSED 2026-11-12 (Pete; all 35 log loss +0.0025, SE 0.0016; DECISIONS). "name" classifies a statewide poll column by its party's full name, as candidates are (R/forecast_mode.R statewide_draws_as_at(); prints PSC1). By code KAP, UAP, FF land in OTH and SAB in OTH; their candidates are OTH_RIGHT and IND. Backtests and level-pred only.
  AUSPOL_STATEWIDE_ENDPOINT  = "party",    # SHIPPED 2026-11-06 (Pete; 11 affected elections at 20k: -0.0009, SE 0.0004). Was ARM 2026-11-06 (overnight): "party" reads each party's statewide trend at its own last poll date instead of dropping parties absent from the newest poll (R/forecast_mode.R statewide_draws_as_at(); prints SWE1). 11 of 32 backtest targets lose a party today (nsw2023 One Nation 4.6 -> 0). Backtests and level-pred only; fit_seats_full.R reads trend_as_at() endpoints and already does this.
  AUSPOL_POLL_DATE_OURS      = "1",        # SHIPPED 2026-11-05 as a correctness fix (Pete; screen a tie: 38 elections, day-before FP MAE -0.003, SE 0.004, 19 better 16 worse; live vic2026 <= 0.01 pts; scripts/screen_poll_date_ours.R). "1" = a poll matched between AE's file and ours takes our fieldwork-midpoint date instead of AE's (R/poll_source.R poll_layer(); prints PZ5). 82 of 2,214 matched polls are >7 days off, mostly Resolve state polls dated ~2 weeks early.
  AUSPOL_POLL_BT             = "1",        # 2026-10-13 (Pete: "go"): The Poll Bludger's own poll tables (fed2025, fed2028, vic2026; scripts/build_bludgertrack_polls.R) join our Wikipedia rows in the layered source; a poll both have keeps BludgerTrack's row (undecided divided out on every poll). "0" = Wikipedia only. reviews/ae-dependence-audit-2026-10-13.md.
  AUSPOL_POLL_ARCHIVE        = "1",        # SHIPPED 2026-10-14 (Pete: "screen it first", then ship if no worse; quick_arm fed2007 seat log loss 0.3339 -> 0.3338, 201 cells moved, fed2010 untouched): the pollsters' own archives (Roy Morgan summary table, Newspoll PDFs; fed 2004-10..2007-11; scripts/poll_archive/build.py) join the layered source and win over AE's copy of the same poll. "0" = off, load_polls() byte-identical.
  AUSPOL_LEVEL_RECENT        = "decay",     # SHIPPED 2026-10-11 as "decay" (now a 20-day half-life, AUSPOL_LEVEL_RECENT_HALFLIFE, decided 2026-10-12; first shipped at 10 days, Pete's override of the ledger guard; prereg Amendment 3), replacing "1" (28-day window) SHIPPED earlier the same day on Pete's override (deciding run -0.0067, 1.7 SE; nsw2019 +0.045 fired clause 5; ledger 0.2732 -> 0.2682); stage 1 runs it off. ARM 2026-10-10 (plans/prereg-level-recent-blend-2026-10-10.md): "1" blends the day-before ALP/LNP/GRN level toward the mean of the last 28 days of polls, w = n/(n+k), k fitted on earlier elections (R/level_recent.R, output/level-recent.csv).
  AUSPOL_IND_PERSON_CARRY    = "linear",      # with AUSPOL_IND_PERSON: "ratio" = carry x record (the cross-seat carry); "linear" = a + b x record, OLS on earlier elections' person cells (prereg Amendment 1).
  AUSPOL_IND_PERSON_DIR      = "lower",       # with AUSPOL_IND_PERSON: "both" sets the cell up or down; "lower" lets a record only lower it (prereg Amendment 2).
  AUSPOL_IND_GAP_RESTAND     = "0",          # ARM 2026-10-25, REFUSED 30 Oct (DECISIONS 2026-10-30; reviews/ind-gap-carry-walk-2026-10-30.md) (Pete approved the fix 25 Oct; plans/prereg-ind-gap-restand-2026-10-25.md, walk reviews/overcalled-independents-walk-2026-10-03.md): "1" gives the IND class slope 0 on its old seat gap where the class had candidates last time and none of them stands for it again (candidate_returns()$class_gap_restand, matched on the person), so the cell starts from the statewide IND level (Pascoe Vale vic2022: Bolton 4.2 called 18.4 off 2018's Yildiz/Kavanagh/Timpano). A screen-permitted newcomer and a hand-coded successor (AUSPOL_DEPARTED_SUCCESSOR seats) are untouched. screened_slopes()/conditional_slopes() in all seven harnesses and fit_seats_full.R (base_pred; the xgb layer sees it via AUSPOL_XGB_BASE_DELTA in harnesses and base_margin live). POST-XGB (post_xgb_switches()): stage 1 must run "0". Prints IGR1. "0" = byte-identical.
  AUSPOL_SWING_FORM          = "points",     # ARM 2026-10-30, built not screened (Pete chose build + screen 30 Oct; plans/prereg-swing-form-hybrid-2026-10-30.md, reviews/small-share-swing-floor-2026-10-30.md): "hybrid" makes dev_slope() move a seat on the log-odds scale when its class level FALLS (points when it rises or holds), so small seats of a falling class shrink in proportion instead of flooring at 0 (Mildura vic2026 Labor 0.00 -> 5.16). Reaches every dev_slope() caller: the base in all seven harnesses and fit_seats_full.R. POST-XGB (post_xgb_switches()): stage 1 runs it "points". "points" = byte-identical.
  AUSPOL_IND_RETURN          = "0",          # ARM 2026-10-25 (Pete chose the fitted return rate; plans/prereg-ind-return-2026-10-25.md): "base"/"final" SETS a sole independent who stood in the SAME seat at the previous election to r x their own previous share (r by previous winner/loser, time-forward ratio shrunk to 1 with K=3), instead of the minor-field scale (x0.61 for vic2026). A-final (linear fit) REFUSED 2026-10-25; Amendment 1 screens "base". R/ind_return.R, called from ind_person_apply().
  AUSPOL_IND_PERSON          = "final",      # SHIPPED 2026-10-10 on Pete's override (unseen-election screen -73, SE 102, failed the 2-SE bar; guards held); post-xgb, stage 1 runs it off. ARM 2026-10-10 (Pete: "Person, not seat"; plans/prereg-ind-person-2026-10-10.md): "base"/"final" SETS a sole, non-sitting independent's cell to carry x their own best earlier personal record (cross-seat matching and carry, R/ind_person.R), up or down, before / after the frozen xgb trees.
  AUSPOL_NEW_IND_SHRINK      = "1",          # SHIPPED 2026-10-06, prereg-new-ind-shrink-2026-10-06.md (changed cells 1200 -> 1035, 4 SE; ledger 0.2742 -> 0.2741); post-xgb, stage 1 runs it off. (built 2026-10-06; docs/reviews/vic-ind-overcall-2026-10-06.md, R/new_ind_shrink.R): "1" multiplies the base share of a nameless first-time sole independent (one IND in the seat, no earlier row anywhere in the region, not a by-election candidate, class prior below 10) by a factor fitted time-forward on earlier elections (actual / base_pred, partially pooled by jurisdiction toward the all-jurisdiction ratio, bounded [0,1]) and returns the freed share to the seat's other classes pro rata. POST-XGB like AUSPOL_REENTRY: measured via AUSPOL_XGB_BASE_DELTA, stage 1 of rebuild_forecasts.sh runs it "0", and xgb_primary_override() refuses to record a reference with it on (post_xgb_switches()).
  AUSPOL_GRN_TREE_SHRINK     = "0",          # ARM 2026-10-24 (Pete: Greens over-called in Greens strongholds): "1" pulls the trees' Greens share toward base, w = 1/(1 + lambda*base), lambda fitted time-forward on forecasts.csv and shrunk G/(G+K); a number > 1 is a FIXED k for screening. Post-xgb. plans/prereg-grn-tree-shrink-2026-10-24.md, R/grn_tree_shrink.R.
  AUSPOL_GRN_TREE_SHRINK_K   = "3",          # with AUSPOL_GRN_TREE_SHRINK=1: prior strength in elections, lambda x G/(G+K).
  AUSPOL_NEW_IND_LIFT = "1",                 # SHIPPED 2026-11-09 (Pete: "Ship it"; deciding-runs/20261109-1858-newind-lift: sq err -790 SE 687, log loss +0.0000). ARM 2026-11-09 (Pete: "Go", lever 2 of reviews/newcomer-independents-walk-2026-11-09.md; plans/prereg-new-ind-lift-2026-11-09.md): "1" adds the time-forward lift (+2.4 to +5.1 points) fitted on earlier PUBLISHED shares to first-time sole independents with a pre-election signal; last share step, xgb layer only. R/new_ind_lift.R new_ind_lift_mode().
  AUSPOL_NEW_IND_SHRINK_SIGNAL = "0",       # ARM 2026-11-09 (Pete: "Go", lever 1 of reviews/newcomer-independents-walk-2026-11-09.md; plans/prereg-new-ind-shrink-signal-2026-11-09.md): "1" fits the new-independent factor separately for cells with a pre-election signal (Climate 200, Voices, elected councillor or mayor) and without; "0" one factor for all. Post-xgb like the shrink. R/new_ind_shrink.R new_ind_signal_mode().
  AUSPOL_NEW_IND_SHRINK_SIGNAL_CAP = "1",    # ARM 2026-11-09 (Pete: "Go"; prereg-new-ind-shrink-signal-2026-11-09.md Amendment 1): with AUSPOL_NEW_IND_SHRINK_SIGNAL=1, "0" lets the signal group rise to its own fitted factor (k 1.8-2.8); "1" caps it at 1. R/new_ind_shrink.R.
  AUSPOL_NEW_IND_SHRINK_CAP  = "1",          # "1" caps the new-independent factor at 1 (only lowers); "0" lets it rise where earlier elections under-called these candidates (federal, NSW). "0" REFUSED 2026-10-07 (squared error +538, SE 198, on 371 cells; plans/prereg-new-ind-shrink-2026-10-06.md amendment 1): one factor lifts weak and strong first-timers alike.
  AUSPOL_XGB_DEPARTED_SIDE   = "0",          # ARM (plans/prereg-departed-member-sides-2026-09-28.md): "1" adds own_departed_i / opp_departed_i (which side lost its sitting member) to the xgb seat model, training and live.
  AUSPOL_BUCKET_TOTAL        = "poll",       # ARM (plans/prereg-bucket-total-candidates-2026-09-28.md): "cand" sets the unpolled bucket's total from the per-candidate model before the two-party anchoring.
  AUSPOL_BUCKET_SPLIT        = "cand_naive", # SHIPPED 2026-09-28 as ledger v44 (0.2963 -> 0.2881; plans/prereg-bucket-split-candidates-2026-09-28.md): "cand_resid"/"cand_naive" split the unpolled others bucket by the per-candidate model (scripts/fit_minor_candidates.R) instead of the previous election's mix. Backtests only until 9 Nov nominations.
  AUSPOL_LEVEL_RECIPE        = "live",       # SHIPPED 2026-09-30 as v56 WITH AUSPOL_LIVE_LEVEL_ANCHOR="0" (prereg-level-recipe-retest, RESULT ON v55): backtests and the live forecast both use the un-anchored level (trend endpoints rescaled to 100); 22 elections -0.0024, RMSE 4.2111 -> 4.1617, ledger 0.2761 -> 0.2741. Was "anchored". "unanchored" (TESTING 2026-09-30, plans/prereg-level-anchor-alone-2026-09-30.md) = anchor off, no rescale; "live" scores the live forecast's level recipe in the backtests (endpoints rescaled to 100, not anchored). plans/prereg-level-recipe-2026-09-28.md.
  AUSPOL_CLOSE_PROPORTIONAL  = "0",          # ARM (plans/prereg-close-proportional-2026-09-28.md): "1" closes the statewide total by rescaling every fitted class to 100 instead of making OTH the remainder. Both paths (R/forecast_mode.R; fit_seats_full.R LL1 when AUSPOL_LIVE_LEVEL_ANCHOR=1).
  AUSPOL_MINOR_ADDITIVE      = "1",          # SHIPPED 2026-10-25, LIVE ONLY (fit_seats_full.R), Pete's call on parity (Mildura: Cupper 33.9 -> 17.6 published): "1" moves the unpolled minor classes (IND, OTH_RIGHT, OTH) to their scaled level by POINTS through dev_slope(), not by multiplying every seat by forecast OTH / prior others (x0.61 for vic2026). The five state harnesses already move them additively, so the state backtests score this rule. Its federal screen did NOT pass its primary (-0.0014, SE 0.0015; fed2007 worse); vic2026 walk: IND +3 to +5 in seven seats, Hawthorn IND 0.17 -> 0.42. plans/prereg-minor-additive-2026-10-25.md.
  AUSPOL_MINOR_ADDITIVE_FED  = "0",          # backtest_candidate_fed.R's copy of AUSPOL_MINOR_ADDITIVE, kept OFF: measured neutral on the 7 federal pairs 2026-10-25 (same prereg), so the federal harness keeps multiplying. The one known gap: the live forecast and the federal harness now differ on this rule, deliberately.
  AUSPOL_OTHERS_SCALE        = "0",       # ARM, REFUSED 2026-09-28 (plans/prereg-others-bucket-size-2026-09-27.md): "1" shrinks the unpolled others bucket by its time-forward poll bias (R/others_bucket.R). Backtest path only; live fit_seats_full.R not wired because it did not pass. Needs output/others-bucket-history.csv.
  AUSPOL_ANCHOR_SD_MULT      = "1",          # ARM ANC (plans/prereg-poll-lean-2026-11-02.md): how hard the trend's day 0 is pinned to the previous result (R/trend.R trend_anchor()). "1" published; a number multiplies the anchor sd; "none" starts from the first poll; "gap:<g>" widens it with the distance between the first poll and the previous result. Vic One Nation: 19.52 at "1", 21.42 at "none" (reviews/s7-onp-anchor-2026-11-02.md).
  AUSPOL_ANCHOR_EXHAUST      = "0",          # ARM, not shipped (plans/prereg-anchor-exhaust-2026-09-27.md): "1" computes the anchoring's implied two-party NET OF EXHAUSTED BALLOTS (derive_tpp()'s basis), so NSW's OPV target is compared like with like. No effect where flows carry no exhaust (every non-NSW election, and live Victoria).
  AUSPOL_ANCHOR_IMPLIED      = "0",       # ARM, not shipped (plans/prereg-anchor-implied-tpp-2026-09-20.md): "1" feeds the two-party mix the draws' OWN flow-implied two-party instead of the trend's published TPP series, so the anchoring applies only the fundamentals' pull; in the backtests it also zeroes unpolled classes (the phantom vote). Live Victoria gets the first half only -- its unpolled classes draw from their seat mean, not from 0 +/- 2.85.

  # ---- REGISTERED 2026-10-30 at their existing inline defaults (MR4; Pete 2026-10-29) ----------------------------------
  # Model switches the code read with no row here (docs/reviews/unregistered-switches-2026-10-29.tsv). Each value is the
  # default every reader already used, so registering them changes no number; it makes them visible and fixed in one place.
  AUSPOL_BUCKET_SPLIT_SRC    = "minor-class-shares-resid-v2.csv", # R/forecast_statewide.R: the file that splits the unpolled bucket (AUSPOL_BUCKET_SPLIT=cand_naive). SHIPPED 2026-11-06 (Pete): the file rebuilt by fit_minor_candidates.R AUSPOL_MC_OWN_RULE=v2 (run in rebuild_forecasts.sh), replacing the frozen minor-class-shares-v2.csv; all 35 at 20k a tie (-0.0009, SE 0.0010), shares -3%.
  AUSPOL_BUCKET_TOTAL_SRC    = "minor-class-shares-v3.csv", # R/forecast_statewide.R: the bucket-total file; inert unless AUSPOL_BUCKET_TOTAL is cand/blend.
  AUSPOL_ELASTIC_FALL        = "2",          # nsw/qld/sa/vic harnesses: minimum statewide fall for the elastic floor; inert at AUSPOL_ELASTIC_OVER=0.
  AUSPOL_ELASTIC_OVER        = "0",          # nsw/qld/sa/vic harnesses: elastic-floor arm, off (fed reads it for the filename tag only).
  AUSPOL_FALLBACK_FLOW_SD    = "0",          # qld harness: fallback flow sd in the simulation, off.
  AUSPOL_FLOW_ON_PRIMARY     = "0",          # fed harness: flow step on the primary, off.
  AUSPOL_FLOW_POOL_VOLATILE  = "0",          # fed harness: per-class flow pooling, off.
  AUSPOL_FLOW_PRIORS         = "1",          # fed harness: number of prior elections the flows are built from.
  AUSPOL_FLOW_SD_BY_SOURCE   = "0",          # fed harness: per-source flow uncertainty, off (its loop leak is dormant at 0; NEXT-STEPS hygiene).
  AUSPOL_FLOW_TREND          = "0",          # fed harness: weight on trend-extrapolated flow cells, off.
  AUSPOL_FLOW_TREND_CLASSES  = "",           # fed harness: classes for AUSPOL_FLOW_TREND; empty, inert at FLOW_TREND=0.
  AUSPOL_FLOW_UNC            = "0",          # vic harness: 40-replicate flow uncertainty ensemble, off.
  AUSPOL_FLOW_VOL_THRESHOLD  = "10",         # fed harness: volatility cut for flow pooling; inert at FLOW_POOL_VOLATILE=0.
  AUSPOL_IND_TREND           = "0",          # fed harness: independent trend term, off.
  AUSPOL_MAJOR_SLOPES        = "0",          # nsw harness: major-party slopes arm, off.
  AUSPOL_MINOR_POLL_ADJ      = "0",          # fed harness: minor-party poll overstatement adjustment, off.
  AUSPOL_MP_SLOPE_GRN        = "0",          # all seven harnesses: "1" keeps a Greens member slope; off drops it, as live does.
  AUSPOL_NSW_EST_FLOOR       = "20",         # scripts/fit_nsw.R: NSW estimation floor (a min_n cliff; CONSTANTS).
  AUSPOL_NSW_EXHAUST         = "1",          # SHIPPED 7 Nov 2026 (plans/prereg-nsw-exhaust-tcp-2026-11-07.md): NSW optional-preferential exhaustion in the seat simulation (R engine). nsw2023 TCP MAE -0.345 (SE 0.171), seat log loss 0.2618 -> 0.2566 on both NSW pairs at 20k. NSW harness only.
  AUSPOL_NSW_EXHAUST_TF      = "1",          # SHIPPED 8 Nov 2026 (leak fix): NSW exhaust rates only from elections BEFORE the target (nsw2023 -> 2019 rates; nsw2019 -> none). "0" reads the target year's own row, as 7 Nov did.
  AUSPOL_NSW_EXHAUST_SRC     = "measured",   # SHIPPED 8 Nov 2026 (Pete, over a 1.4-SE nsw2023 TCP guard miss; plans/prereg-nsw-exhaust-measured-minors-2026-11-08.md): NSW exhaust rates from NSWEC's own DOP pages (output/nsw-exhaust-measured.csv, built in rebuild stage 6), latest election before the target. "anchor" is the old source.
  AUSPOL_NSW_EXHAUST_MEAS_MAJORS = "0",      # SHIPPED 8 Nov 2026 with the line above: Labor/Coalition exhaust stays 0 (measured majors' rates hurt nsw2023). "1" uses them.
  AUSPOL_SEAT_FLOW_PERSIST   = "1",          # SHIPPED 8 Nov 2026 (Pete, override of a screen refusal: pooled fed2013-25 -0.0004, SE 0.0026; AEF-7 -0.0061; fed2013/16/19 worse): federal harness, each seat's last flow miss x time-forward w (R/seat_flow_persist.R). Inputs FROZEN in git (output/seat-flow-persistence*.csv).
  AUSPOL_SEAT_FLOW_PERSIST_SHRINK = "0",     # variant B of the arm above (prereg amendment 2): per-seat precision shrinkage n/(n+k).
  AUSPOL_BYELECTION_RESULTS  = "",           # "" = external/reference/byelections/byelection-results.csv; a path screens another copy (R/byelection_prior.R, R/new_ind_shrink.R).
  AUSPOL_NT_TRANSFER         = "",           # nt harness: forces candidate transfer on/off; empty keeps it coupled to the slope mode.
  AUSPOL_PARTY_SD            = "1.5",        # every harness: flat party sd fed to the simulation (CONSTANTS, "flat statewide reference, harnesses").
  AUSPOL_REENTRY_SD_K        = "0",          # every harness: re-entry sd widening, off.
  AUSPOL_SA_FLOW_EST         = "1",          # sa harness: SA flow estimation, on.
  AUSPOL_SALIENCE_SURGE      = "0",          # fed harness: hazard-based surge (not surge-v2), off.
  AUSPOL_SMOOTH              = "0.15",       # fed/nt/wa harnesses: flow smoothing passed to the simulation.
  AUSPOL_WA_TRANSFER         = "",           # wa harness: forces candidate transfer on/off; empty keeps it coupled to the slope mode.
  AUSPOL_XGB_NOTIONAL        = "1",          # fit_xgb_primary_v6.R (rebuild stage 3): adds the x_notional_adj feature, on.
  AUSPOL_XGB_RAW_LEVEL       = "0",          # fit_xgb_primary_v6.R: raw level features instead of the blended level_pred, off.
  AUSPOL_XGB_RETIRING_MP     = "0",          # fit_xgb_primary_v6.R: adds the retiring_mp_tenure feature, off.
  AUSPOL_STANDING_FLOOR      = "0.002",      # standing-candidate tail floor replacing final-2-only SHRINK=0.01 (-0.0160 All-35 LL, t=-3.13, p=0.0017, 29/35 wins; 0 = legacy shrink)
  AUSPOL_OVERRIDE_SMOOTH     = "0",          # smoothing on per-seat conditional overrides (XGB/HTV/Senate); "0" removes +0.84pp SMOOTH=0.15 Final-2 distortion; "" = legacy smooth
  AUSPOL_FLOW_COR_RHO        = "0",          # election-wide correlation rho in [0, 1) on preference-flow shocks (0 = independent; inert while AUSPOL_FLOW_SD=0; wired and tested in C++/R seat_sim_core)
  AUSPOL_SIM_COPULA          = "1",          # SHIPPED 2026-12-17 (R/seat_sim.R, R/sim_copula.R): exact Gaussian copula combining cluster + own-seat shocks on the unit-variance Gaussian scale BEFORE applying empirical error_q via Q_k(pnorm(Z_tot)). Fixes CLT tail-dilution under AUSPOL_SEAT_CLUSTER_COR="both" (pure bugfix alone cuts All-26 LL -0.0009 and Non-Major LL -0.0580 while preserving exact joint cluster correlation and CRPS). "0" = legacy additive Gaussian+error_q.
  AUSPOL_SEAT_PARTY_COR      = "1",          # SHIPPED 2026-12-17 (R/sim_copula.R seat_party_cor_for()): strictly time-forward PD within-seat & cluster cross-party correlation matrix (shrink=0.15; captures empirical zero-sum seat residuals Cor(ALP,LNP)=-0.33, Cor(ALP,IND)=-0.33, Cor(LNP,IND)=-0.30). Combined with AUSPOL_SIM_COPULA=1 cuts All-26 LL 0.3237 -> 0.3202 (-0.0035, 15/26 wins) and Non-Major LL 1.4907 -> 1.3868 (-0.1039). "0" = independent parties.
  AUSPOL_PARTY_SD_CAL        = "damp",       # SHIPPED 2026-12-17 (R/sim_copula.R party_sd_cal_for()): strictly time-forward Empirical-Bayes per-party seat-SD calibration (50%-damped toward 1.0: GRN ~0.82, ALP/LNP ~0.94, IND ~1.13, OTH_RIGHT ~1.11). Combined with SIM_COPULA=1 + SEAT_PARTY_COR=1 across 26 elections: cuts All-26 LL 0.3237 -> 0.3185 (-0.0053, 14/26 wins), Non-Major LL 1.4907 -> 1.3548 (-0.1359), holds AEF-7 neutral (0.3059) and Joint Seat-Total CRPS identical (2.847), and achieves the best Majority-Probability LL (0.2589 vs 0.2595). "0" = off, "minor" = non-majors only (-0.0068 LL, CRPS 2.851), "full" = undamped.
  AUSPOL_PRIMARY_SIMPLEX_W   = "0.35",       # SHIPPED 2026-12-17 (tuned 0.25 -> 0.35 on 59-feat SEAT_CTX + CENSUS_Z corpus): blend weight in [0, 1] for compositional Simplex-MSE XGBoost (R/simplex_models.R; fit_xgb_primary_asat.R + fit_xgb_primary_v6_final.R + xgb_primary_predict_live()). Strictly time-forward 31-election OOS: cuts All-31 RMSE 4.0754 -> 4.0589 (-0.0165, winning 21/31 elections vs 0.25), wRMSE 5.5948 -> 5.5802 (-0.0146), AEF-7 3.5789 -> 3.5762, High-ONP 3.7537 -> 3.7380 (-0.0157), zero clipped cells.
  AUSPOL_PRIMARY_LNP_RIDGE_W = "0.25",       # SHIPPED 2026-12-18 (Wave 7, Section 11): blend weight in [0, 1] for Coalition-only L2 Ridge residual model (lambda=250; fit_primary_lnp_ridge() in R/xgb_primary_override.R; fit_xgb_primary_asat.R + fit_xgb_primary_v6_final.R + xgb_primary_predict_live()). Stacked on top of 9-col SEAT_CTX + Simplex-MSE 0.35 across All-32 & AEF-8 strictly time-forward: All-32 4.0539 -> 4.0182 (-0.0357pp, 21/32 wins), AEF-8 3.6987 -> 3.6306 (-0.0681pp, 6/8 wins), LNP 4.8508 -> 4.7517 (-0.0991pp), ALP 5.3021 -> 5.2480 (-0.0541pp), IND 4.3262 -> 4.1062 (-0.2200pp), vic2026 4.1195 -> 4.0359 (-0.0836pp). "0" = off.
  AUSPOL_FLOW_SIMPLEX_W      = "0.35",       # SHIPPED 2026-12-17: blend weight in [0, 1] for Event-Simplex CE XGBoost (R/simplex_models.R; fit_xgb_flows_tf.R + xgb_flow_override.R). Verified strictly time-forward (21 elections, 30,212 rows): cuts Final-2 TCP flow RMSE 0.1086 -> 0.1002 (-0.84pp), VoteW 0.1035 -> 0.0985, winning 18/21 elections.
  AUSPOL_FLOW_SIMPLEX_PL_W   = "0.50",       # SHIPPED 2026-12-17: weight in [0, 1] for strictly-causal Plackett-Luce e1 prior (compute_pl_flow_prior()) blended with eb_prior and added as pl_prior feature INSIDE Event-Simplex CE (stored in model .json manifest for 100% train/serve parity). Verified strictly time-forward across 12 modern elections (2018-2026, n=19,590): wins 12/12 All (0.0970 -> 0.0956, VoteW 0.1031 -> 0.1012), Final-2 0.0876 -> 0.0855, NSW OPV 0.0983 -> 0.0964, ONP 0.1099 -> 0.1072, sa2026 F2 0.1447 -> 0.1194 (-2.53pp!). "0" = eb_prior only.
  AUSPOL_FLOW_PL_W           = "0.10",       # SHIPPED 2026-12-17: blend weight in [0, 1] for strictly time-forward Plackett-Luce e1 (3-group House + Senate ranking mixture in R/flow_ranking.R) on top of the Event-Simplex CE flow blend in xgb_flow_override.R. Verified strictly time-forward across 12 modern elections (2018-2026, n=19,590 rows): wins 12/12 elections on All rows (0.0970 -> 0.0961, VoteW 0.1031 -> 0.1021), 9/12 Final-2 TCP (0.0876 -> 0.0859, VoteW 0.0869 -> 0.0855), 2/2 NSW OPV (0.0983 -> 0.0963), 9/11 ONP-involved (0.1099 -> 0.1084), and cuts sa2026 Final-2 RMSE 0.1447 -> 0.1314 (-1.33pp). "0" = off.
  AUSPOL_FLOW_COMPASS        = "0",          # Phase 1+2 political-compass spatial ideology features in preference flows (R/compass_features.R; docs/plans/prereg-candidate-compass-2026-12-07.md). "0" = byte-identical.
  AUSPOL_XGB_COMPASS         = "qual",       # SHIPPED 2026-12-08 (Pete's call; Addendum 3 of prereg-candidate-compass-2026-12-07.md): 2-col qual_pair (compass_qual_max, compass_qual_2nd) in primary XGBoost. 35-election 20k deciding run (20261208-1402-compass-qual-only): All-35 LL 0.3059 -> 0.3046 (-0.0013, SE 0.0023), AEF-7 0.2411 -> 0.2342 (-0.0069, SE 0.0044, t=-1.57), vic2022 +0.0015, fed2019 -0.0103. "0" = off (byte-identical), "1" = all 6 cols.
  AUSPOL_XGB_SEAT_CTX        = "1",          # SHIPPED 2026-12-17, EXTENDED 2026-12-18 (Wave 7): 9 zero-leakage cross-party seat-composition & statewide-swing features (SEAT_CTX_COLS via add_seat_context_features(): seat_onp_base, seat_onp_dev, state_onp_surge, seat_grn_base, seat_alp_base, state_alp_swing, state_lnp_swing, seat_ind_prev, seat_lnp_prev). Adding seat_ind_prev + seat_lnp_prev on top of Simplex-MSE 0.35 cuts All-32 4.0539 -> 4.0348 (-0.0191pp, 18/32 wins) and AEF-8 3.6987 -> 3.6491 (-0.0496pp, 6/8 wins; IND -0.2200pp, ALP -0.0541pp). "0" = off.
  AUSPOL_XGB_CENSUS_Z        = "top3",       # SHIPPED 2026-12-17: within-pair z-scored vintage Census demographics (CENSUS_Z_TOP3_COLS: z_yr12, z_over55, z_born_aus via add_census_z_features() from output/census-features.csv). Eliminates cross-year drift while letting trees interact demographics with swings/surges. Strictly time-forward 31-election OOS on top of SEAT_CTX + 25% Simplex-MSE: All-31 RMSE 4.0702 -> 4.0499 (-0.0203, 21/31 wins), wRMSE 5.6195 -> 5.5899 (-0.0296), AEF-7 3.5486 -> 3.5375, High-ONP 3.7415 -> 3.7152 (-0.0263). "0" = off, "all" = all 7 cols.
  AUSPOL_TREND_CAMP_MULT     = "3.0",        # SHIPPED 2026-12-17 (tuned 2.5 -> 3.0 optimal knee across 37 elections, 116 cells): 2-regime campaign-accelerating Kalman walk multiplier in R/trend.R applied ONLY when days_to_election <= AUSPOL_TREND_CAMP_DAYS (using preserved attr(polls, "election_date")). Strictly time-forward 37-election multi-horizon screen: h=90d guard byte-identical (0.0000), h=28d 2.7090 -> 2.6952, h=7d 2.3292 -> 2.2622 (exact convex minimum vs 2.5/3.5/4.0, 20/37 wins vs 2.5), h=1d 2.0002 -> 1.8195 (-0.1807 vs const, -0.0247 vs 2.5, 26/37 wins; ONP 2.0750 -> 1.8328). Dominates damped-velocity LLT. "1" = constant walk (byte-identical).
  AUSPOL_TREND_CAMP_DAYS     = "30",         # Final campaign window in days before election_date where AUSPOL_TREND_CAMP_MULT applies.
  AUSPOL_ONP_FLOW_SENATE_ALL = "1",          # SHIPPED 2026-12-27 (Pete's call, plans/prereg-onp-flow-senate-all-2026-12-27.md; R/onp_flow_senate.R + R/onp_flow_cal.R + R/onp_flow_shared.R): "1" extends the Senate ONP anchor from COAL v ONP to non-Coalition ALP v ONP and GRN v ONP contests (Coalition-alive cells stay 100% byte-identical via has_coal_anchor guard; ALP+GRN+ONP solved simultaneously on odds scale, idempotent; superset fallback keys populated). High-ONP 4-el screen (377 seats, 2k sims): -0.0002 LL (SE 0.0012, neutral), vic2026 -0.0037 (0.5346 -> 0.5309). Live NSW 2027 (ONP 24.8%): ONP median 12 -> 14, ALP 44.61 -> 43.06. "0" = Coalition-only anchor.
  AUSPOL_ONP_FLOW_SENATE_OWN = "0",          # REFUSED 2026-12-27 (plans/prereg-onp-flow-senate-own-2026-12-27.md; R/onp_flow_senate.R + R/onp_flow_cal.R + R/onp_flow_shared.R): "1" hard-anchors One Nation voters' own preference splits (ONP-excluded cells: COAL:ALP when both survive, else COAL:GRN, else ALP:GRN) to prior federal Senate ballots shrunk toward House ONP history. AEF-8 screen (768 seats, 2k sims): -0.0013 (SE 0.0024, within 1 SE), only 3/8 wins, breaches >+0.003 guard on sa2026 (+0.0079) and vic2026 (+0.0043) because FRK4 inside Event-Simplex + PL e1 already captures the Senate shift softly (live nsw2027 ONP|ALP+LNP = 78.0% COAL) without overriding seat covariates. Kept "0" (byte-identical).
  AUSPOL_AS_AT               = ""            # DIAGNOSTIC ONLY (scripts/fit_seats_full.R): ISO date YYYY-MM-DD to evaluate trend/fundamentals/recent-poll blend strictly as at that date ("" = Sys.Date()). Never set on published runs.
)

# Apply to whatever the caller left unset. Returns the names it set.
apply_published_flags <- function(flags = PUBLISHED_FLAGS) {
  unset <- names(flags)[!nzchar(Sys.getenv(names(flags), unset = ""))]
  # AUSPOL_FORCE_FP's published value IS the empty string, so "unset" and
  # "published" coincide and nothing needs doing for it.
  unset <- setdiff(unset, names(flags)[!nzchar(flags)])
  if (length(unset)) do.call(Sys.setenv, as.list(flags[unset]))
  validate_flow_arm()
  unset
}

# AUSPOL_FLOW_TF arms must fail HERE, at startup: inside the harnesses the flow
# override sits in a tryCatch that turns any error into the pooled flow table,
# so a misconfigured arm would score as neither the arm nor the shipped model
# while its filename fingerprint says it is the arm (review 2026-10-12).
validate_flow_arm <- function() {
  # AUSPOL_FLOW_RANKING (R/flow_ranking.R): a bad value, or "all" with the per-seat trees still on (they take precedence
  # over the shared table, so the arm would be the trees under this name), must stop at startup.
  rk_m <- Sys.getenv("AUSPOL_FLOW_RANKING", PUBLISHED_FLAGS[["AUSPOL_FLOW_RANKING"]])
  if (!rk_m %in% c("0", "fill", "all")) stop("AUSPOL_FLOW_RANKING must be \"0\", \"fill\" or \"all\", not '", rk_m, "'", call. = FALSE)
  if (identical(rk_m, "all") && !identical(Sys.getenv("AUSPOL_XGB_FLOWS", PUBLISHED_FLAGS[["AUSPOL_XGB_FLOWS"]]), "0"))
    stop("AUSPOL_FLOW_RANKING=all needs AUSPOL_XGB_FLOWS=0 AUSPOL_FLOW_TF=0 AUSPOL_FLOW_MODEL_TAG=none", call. = FALSE)
  rs_m <- Sys.getenv("AUSPOL_FLOW_RANKING_SET", PUBLISHED_FLAGS[["AUSPOL_FLOW_RANKING_SET"]])
  if (!rs_m %in% c("c11", "d2", "d5", "e1")) stop("AUSPOL_FLOW_RANKING_SET must be \"c11\", \"d2\", \"d5\" or \"e1\", not '", rs_m, "'", call. = FALSE)   # e1 (amendment 2): d2 plus One Nation voters' own Labor / Greens v Coalition level from their Senate papers
  # AUSPOL_ONP_FLOW_SENATE=1 reads the tracked Senate files (external/reference/upper-house/derived/); a missing one
  # would surface inside the flow override's tryCatch and fall back silently to the lookup table (XF4!!), so stop HERE.
  sen_m <- Sys.getenv("AUSPOL_ONP_FLOW_SENATE", PUBLISHED_FLAGS[["AUSPOL_ONP_FLOW_SENATE"]])
  # any other value would stop later inside that same tryCatch and fall back silently (review 1 Dec), so stop HERE too
  if (!sen_m %in% c("0", "1")) stop("AUSPOL_ONP_FLOW_SENATE must be \"0\" or \"1\", not '", sen_m, "'", call. = FALSE)
  # AUSPOL_ONP_FLOW_SENATE_GAP shifts the Senate anchor, so it means nothing without it; both failures would otherwise
  # surface inside the same tryCatch and fall back silently
  gap_m <- Sys.getenv("AUSPOL_ONP_FLOW_SENATE_GAP", PUBLISHED_FLAGS[["AUSPOL_ONP_FLOW_SENATE_GAP"]])
  if (!gap_m %in% c("0", "1", "final2", "multi"))
    stop("AUSPOL_ONP_FLOW_SENATE_GAP must be \"0\", \"1\", \"final2\" or \"multi\", not '", gap_m, "'", call. = FALSE)
  if (!identical(gap_m, "0") && !identical(sen_m, "1"))
    stop("AUSPOL_ONP_FLOW_SENATE_GAP=", gap_m, " needs AUSPOL_ONP_FLOW_SENATE=1", call. = FALSE)
  cond_m <- Sys.getenv("AUSPOL_ONP_FLOW_SENATE_COND", PUBLISHED_FLAGS[["AUSPOL_ONP_FLOW_SENATE_COND"]])
  if (!cond_m %in% c("0", "1")) stop("AUSPOL_ONP_FLOW_SENATE_COND must be \"0\" or \"1\", not '", cond_m, "'", call. = FALSE)
  if (identical(cond_m, "1") && !identical(sen_m, "1"))
    stop("AUSPOL_ONP_FLOW_SENATE_COND=1 needs AUSPOL_ONP_FLOW_SENATE=1", call. = FALSE)
  sh_m <- Sys.getenv("AUSPOL_ONP_FLOW_SENATE_SHARED", PUBLISHED_FLAGS[["AUSPOL_ONP_FLOW_SENATE_SHARED"]])
  if (!sh_m %in% c("0", "1")) stop("AUSPOL_ONP_FLOW_SENATE_SHARED must be \"0\" or \"1\", not '", sh_m, "'", call. = FALSE)
  if (identical(sh_m, "1") && !identical(sen_m, "1"))
    stop("AUSPOL_ONP_FLOW_SENATE_SHARED=1 needs AUSPOL_ONP_FLOW_SENATE=1", call. = FALSE)
  tcp_m <- Sys.getenv("AUSPOL_ONP_FLOW_TCP_HIST", PUBLISHED_FLAGS[["AUSPOL_ONP_FLOW_TCP_HIST"]])
  if (!tcp_m %in% c("0", "1")) stop("AUSPOL_ONP_FLOW_TCP_HIST must be \"0\" or \"1\", not '", tcp_m, "'", call. = FALSE)
  cmp_m <- Sys.getenv("AUSPOL_FLOW_COMPASS", PUBLISHED_FLAGS[["AUSPOL_FLOW_COMPASS"]])
  if (!cmp_m %in% c("0", "1")) stop("AUSPOL_FLOW_COMPASS must be \"0\" or \"1\", not '", cmp_m, "'", call. = FALSE)
  if (identical(cmp_m, "1") && !file.exists(file.path("output", "party-compass.csv")))
    stop("AUSPOL_FLOW_COMPASS=1 but output/party-compass.csv is missing -- run scripts/score_party_compass.py", call. = FALSE)
  if (identical(tcp_m, "1") && !file.exists(file.path("external", "elections", "tcp-composite-flows.csv")))
    stop("AUSPOL_ONP_FLOW_TCP_HIST=1 but external/elections/tcp-composite-flows.csv is missing -- run scripts/build_tcp_composite_flows.R", call. = FALSE)
  if (identical(sen_m, "1")) {
    sen <- file.path("external", "reference", "upper-house", "derived",
                     sprintf("senate-four-order-%d-%s.csv", rep(c(2016L, 2019L, 2022L, 2025L), each = 8L),
                             rep(c("ACT", "NSW", "NT", "QLD", "SA", "TAS", "VIC", "WA"), 4L)))
    miss <- sen[!file.exists(sen)]
    if (length(miss)) stop("AUSPOL_ONP_FLOW_SENATE=1 but ", length(miss), " Senate file(s) are missing, e.g. ", miss[1],
                           " -- they are tracked in git; restore them or run scripts/senate_four_order_all.sh", call. = FALSE)
  }
  tag <- Sys.getenv("AUSPOL_FLOW_MODEL_TAG", PUBLISHED_FLAGS[["AUSPOL_FLOW_MODEL_TAG"]])
  if (identical(tag, "none")) tag <- ""   # the untagged family (R/xgb_flow_override.R .flow_model_tag())
  if (!identical(Sys.getenv("AUSPOL_FLOW_TF", PUBLISHED_FLAGS[["AUSPOL_FLOW_TF"]]), "1")) {
    # The reverse mismatch, possible once tf2 shipped: an "off" arm that sets
    # AUSPOL_FLOW_TF=0 but keeps the shipped tag would feed the leave-one-out
    # rate features to trees trained on time-forward ones, and still look like
    # the old model. The off arm must also set AUSPOL_FLOW_MODEL_TAG=none.
    if (nzchar(tag) && file.exists(file.path("output", sprintf("xgb-flows-%s-asat-manifest.csv", tag))))
      stop(sprintf("AUSPOL_FLOW_TF is off but AUSPOL_FLOW_MODEL_TAG=%s names time-forward models; set AUSPOL_FLOW_MODEL_TAG=none too", tag), call. = FALSE)
    return(invisible(TRUE))
  }
  if (!nzchar(tag)) stop("AUSPOL_FLOW_TF=1 needs AUSPOL_FLOW_MODEL_TAG (models from scripts/fit_xgb_flows_tf.R)", call. = FALSE)
  if (!identical(Sys.getenv("AUSPOL_XGB_FLOWS", "1"), "1"))
    stop("AUSPOL_FLOW_TF=1 has no effect with AUSPOL_XGB_FLOWS off", call. = FALSE)
  man <- file.path("output", sprintf("xgb-flows-%s-asat-manifest.csv", tag))
  if (!file.exists(man)) stop("AUSPOL_FLOW_TF=1: no ", man, "; run scripts/fit_xgb_flows_tf.R ", tag, " <half-life>", call. = FALSE)
  hl_trained <- unique(utils::read.csv(man)$half_life)
  hl_now <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_FLOW_RATE_HL", PUBLISHED_FLAGS[["AUSPOL_FLOW_RATE_HL"]])))
  if (length(hl_trained) != 1L || !isTRUE(all.equal(hl_trained, hl_now)))
    stop(sprintf("AUSPOL_FLOW_TF=1: tag %s was trained at half-life %s but AUSPOL_FLOW_RATE_HL is %s",
                 tag, paste(hl_trained, collapse = "/"), hl_now), call. = FALSE)
  invisible(TRUE)
}
