#' Which seats have the SAME candidate standing again for a class
#'
#' The seat model is party-class based, so a returning independent and a
#' stranger are projected identically. Measured across 17 election pairs that is
#' the largest single effect available: a seat polling 30% for an independent
#' projects to 30.3% if the same person stands and 12.1% if they do not.
#'
#' \tabular{lrrr}{
#'   class \tab same person \tab person gone \tab t \cr
#'   IND \tab 0.907 \tab 0.326 \tab 12.3 \cr
#'   OTH_RIGHT \tab 0.891 \tab 0.325 \tab 15.4 \cr
#'   GRN \tab 0.994 \tab 0.880 \tab 4.5 \cr
#'   ONP \tab 0.610 \tab 0.545 \tab 0.7
#' }
#'
#' Matching is on SURNAME plus first initial within the seat and class, via
#' [match_key()]. Surname alone wrongly joins two people sharing one; a full
#' first name wrongly splits Bob from Robert. Neither error is symmetric —
#' splitting turns a returning member into a fabricated emergence, which is what
#' four NSW seats did when the emergence definition keyed on party class.
#'
#' Western Australia publishes bare surnames with no given name, so matching
#' there falls back to surname within seat. That is stated rather than hidden:
#' two different candidates sharing a surname in one WA seat would read as
#' persistence, and WA is 7 of the 17 pairs.
#'
#' @param election_from,election_to Election labels as they appear in the
#'   corpus, e.g. `"fed2019"` and `"fed2022"`.
#' @param corpus Optional pre-read candidacy table; read from
#'   `output/candidacies.csv` when `NULL`.
#' @return A `data.table` of `seat`, `party`, `same`, `same_mp`,
#'   `prior_leader_returns`, `leader_same` covering every seat/class present
#'   at `election_to`. `same` is `FALSE` where nobody of that class stood
#'   before, which is the correct reading: there is no one to return.
#'   `leader_same` (added 2026-09-18) is TRUE only when the class's CURRENT
#'   leading candidate personally returns -- see [leading_candidate_returns()]
#'   for why `same`'s `any()`-across-the-class semantics wrongly attribute one
#'   candidate's history to an unrelated, genuinely new class-mate (New
#'   England fed2022: Natasha Ledger's personal return made `same = TRUE` for
#'   the whole IND class even though Matt Sharpham, the actual class leader,
#'   was new). `screened_slopes()`/`conditional_slopes()` key their same/new
#'   slope choice on `leader_same`, not `same`.
#'   `class_gap_restand` (added 2026-10-25) is FALSE only when the class had
#'   general-election candidates in this seat at `election_from`, none of them
#'   stands here again for the class, and the current leader has no record in
#'   the seat under any label: the class's earlier vote has nobody to carry it.
#'   Read by [screened_slopes()] under `AUSPOL_IND_GAP_RESTAND`.
#' @export
candidate_returns <- function(election_from, election_to, corpus = NULL) {
  C <- corpus
  if (is.null(C)) {
    f <- file.path("output", "candidacies.csv")
    if (!file.exists(f)) {
      stop("candidate_returns() needs output/candidacies.csv; run ",
           "scripts/build_candidacies.R", call. = FALSE)
    }
    C <- data.table::fread(f, showProgress = FALSE)
  }
  C <- data.table::as.data.table(C)
  need <- c("election", "seat", "party")
  miss <- setdiff(need, names(C))
  if (length(miss)) stop("corpus lacks: ", paste(miss, collapse = ", "), call. = FALSE)

  # NOT `now`/`prev` as names: those collide with columns built below, and a bare
  # symbol inside dt[...] binds to the column. Six instances in this repo.
  NOWT  <- C[C$election == election_to]
  PREVT <- C[C$election == election_from]
  if (!nrow(NOWT)) stop("no rows for election ", election_to, call. = FALSE)
  if (!nrow(PREVT)) stop("no rows for election ", election_from, call. = FALSE)
  # A BY-ELECTION WINNER IS THE SITTING MEMBER (AUSPOL_BYELECTION_MP=1). The
  # previous general election's `elected` flags are what every "same member"
  # test below reads, so Speirs (Liberal member at sa2022, resigned, lost
  # Black at the 2024 by-election, stood as IND in 2026) read as the RETURNING
  # SITTING MEMBER of the IND class and the as-at xgb model paid him +5 points
  # for it; Dighton, who actually held the seat, read as a newcomer. The
  # winner row replaces the seat's elected flags; nothing else in PREVT moves.
  .lost <- NULL
  if (identical(Sys.getenv("AUSPOL_BYELECTION_MP", "1"), "1")) {
    bw <- tryCatch(byelection_winner_rows(election_from, election_to),
                   error = function(e) { cat(sprintf("CDR1! by-election member override FAILED for %s -> %s, previous election's members kept: %s\n",
                                                     election_from, election_to, conditionMessage(e))); NULL })
    if (!is.null(bw) && nrow(bw)) {
      if ("elected" %in% names(PREVT)) {
        # THE MAJOR THAT LOST THE SEAT AT THE BY-ELECTION STILL LOST ITS MEMBER
        # (AUSPOL_BYELEC_DEPARTED, SHIPPED "1"; Pete 2026-10-05). Clearing the
        # seat's elected flags below hid that, so `mp_departed` never fired for
        # the Coalition in Orange 2019 (over-called 45.8 vs 25.8). Recorded here,
        # before the flags are cleared, and re-added to `held` further down.
        if (identical(Sys.getenv("AUSPOL_BYELEC_DEPARTED", "1"), "1")) {
          L <- PREVT[PREVT$elected %in% TRUE & normalise_seat(PREVT$seat) %in% normalise_seat(bw$seat) &
                       PREVT$party %in% c("ALP", "LNP", "NAT")]
          L <- L[!paste(normalise_seat(L$seat), L$party) %in% paste(normalise_seat(bw$seat), bw$party)]
          if (nrow(L)) .lost <- unique(L[, list(seat, party)])
        }
        PREVT <- data.table::copy(PREVT)
        PREVT[normalise_seat(PREVT$seat) %in% normalise_seat(bw$seat), elected := FALSE]   # normalised key, same as the joins below
        add <- data.table::copy(bw)[, election := election_from]
        add[, .byel := TRUE]   # marks rows that are not general-election candidates (class_gap_restand below)
        PREVT <- data.table::rbindlist(list(PREVT, add), fill = TRUE)
        cat(sprintf("CDR1 by-election member override %s -> %s: %d seat(s) (%s)\n", election_from, election_to, nrow(bw),
                    paste(sprintf("%s=%s", bw$seat, bw$party), collapse = ", ")))
      } else {
        cat(sprintf("CDR1! by-election winners exist for %s -> %s but the corpus has no `elected` column -- override skipped\n", election_from, election_to))
      }
    }
  }

  kf <- function(d) {
    sur <- surname_of(if ("surname" %in% names(d)) d$surname else NA_character_,
                      if ("name" %in% names(d)) d$name else NA_character_)
    giv <- given_of(if ("given" %in% names(d)) d$given else NA_character_,
                    if ("name" %in% names(d)) d$name else NA_character_)
    match_key(sur, giv, "person")
  }
  NOWT  <- data.table::copy(NOWT)[,  .k := kf(.SD), .SDcols = names(NOWT)]
  PREVT <- data.table::copy(PREVT)[, .k := kf(.SD), .SDcols = names(PREVT)]
  align_person_keys(NOWT, PREVT); align_person_keys(PREVT, NOWT)

  # JOIN ON A NORMALISED SEAT KEY. The corpus is not internally consistent:
  # vic2014 and vic2018 store seats as "albertpark" while vic2022 stores
  # "Albert Park", so an exact join between them matched ZERO of 508 seat-classes
  # and reported that no Victorian candidate had ever re-stood. That reads as a
  # real answer -- some elections genuinely have few returners -- and Victoria is
  # the live target. Caught only because every other pair ran 15-26%.
  #
  # Normalising here rather than in the corpus keeps this fix at the point of
  # use; the corpus inconsistency is a separate defect and is recorded as one.
  NOWT[,  .s := normalise_seat(seat)]
  PREVT[, .s := normalise_seat(seat)]
  # MATCH THE PERSON ACROSS THE SEAT, NOT WITHIN THE PARTY CLASS.
  #
  # Philip Donato held Orange with 49.1% as a Shooter in 2019 and 53.1% as an
  # independent in 2023. Matching within (seat, party) called him a NEW
  # independent, so a sitting member with a five-year incumbency counted as an
  # emergence -- and as the single failure of the salience screen in an election
  # where it otherwise had none. Every party-switcher had the same fault, which
  # is the NSW Shooters-to-independent trap CLAUDE.md already records in another
  # form.
  #
  # A returning candidate is the same PERSON in the same SEAT. Which label they
  # stand under is a separate question and belongs to the party swing.
  #
  # MATCH BOTH PRE- AND POST-RENAME SPELLING of PREVT's seat, not just the
  # renamed one -- found 2026-09-04 building a candidate-performance feature:
  # Andrew Wilkie's continuous Denison (2016) -> Clark (2019) hold read as a
  # brand-new candidate because `normalise_seat()` alone doesn't equate them.
  # seat_rename_map() was fixed for this exact fault in governed_population()
  # (R/salience_screen.R) five commits earlier the same day and not carried
  # here -- the identical "fixed once, not in its sibling" failure
  # [[normalise_name]]'s own docs record. Matching only the renamed spelling
  # would be wrong the other way, for any pair entirely BEFORE the rename (see
  # governed_population()'s own history of that exact second bug) -- both
  # PREVT keys are kept, matched against NOWT's own (already-current-era) seat
  # spelling, correct regardless of which side of a rename either election
  # falls on.
  rn <- seat_rename_map()
  PREVT[, .s_renamed := .s]
  PREVT[.s %in% names(rn), .s_renamed := rn[.s]]
  prev_keys <- unique(rbind(
    PREVT[nzchar(PREVT$.k), list(.s = .s,         .k)],
    PREVT[nzchar(PREVT$.k), list(.s = .s_renamed, .k)]))
  out <- unique(NOWT[nzchar(NOWT$.k), list(seat, .s, party, .k)])
  out <- merge(out, unique(prev_keys)[, `:=`(hit = TRUE)],
               by = c(".s", ".k"), all.x = TRUE)
  out[is.na(hit), hit := FALSE]
  # WAS THAT RETURNING PERSON THE SITTING MEMBER? A returning candidate and a
  # returning MEMBER behave measurably differently, and pooling them costs
  # real accuracy on exactly the seats this model is worst at. Regressing the
  # seat's deviation-from-statewide at the target election on the same
  # deviation at the previous one, over 531 returning non-major candidacies
  # across 10 election pairs:
  #
  #   returning, WAS the sitting MP   n= 52  slope 0.954 (se 0.026)
  #   returning, was NOT the MP       n=479  slope 0.800 (se 0.046)
  #   pooled (what conditional_slopes() used)  0.924
  #
  # The two differ by 0.154, about 2.9 SE. Pooling shrinks an entrenched
  # independent toward a ~5% statewide IND average every cycle: a teal on 36%
  # is projected at 5 + 0.907*(36-5) = 33.1 when the measured expectation is
  # flat (mean vote change -0.13 points across 52 sitting non-major MPs, who
  # hold their seat 82.7% of the time). That understatement is where nearly
  # all of the fed2025 seat log-loss gap to AE Forecasts sits.
  #
  # `elected` is optional in the corpus, so its absence degrades to same_mp =
  # FALSE (i.e. exactly the previous behaviour) rather than erroring.
  if ("elected" %in% names(PREVT)) {
    mp_keys <- unique(rbind(
      PREVT[nzchar(PREVT$.k) & PREVT$elected %in% TRUE, list(.s = .s,         .k)],
      PREVT[nzchar(PREVT$.k) & PREVT$elected %in% TRUE, list(.s = .s_renamed, .k)]))
    out <- merge(out, unique(mp_keys)[, `:=`(mp_hit = TRUE)],
                 by = c(".s", ".k"), all.x = TRUE)
    out[is.na(mp_hit), mp_hit := FALSE]
  } else {
    out[, mp_hit := FALSE]
  }
  res <- out[, list(same = any(hit), same_mp = any(mp_hit)),
             by = list(seat, party)]  # target's own names
  # Every seat/class at the target election, so a caller can index without
  # worrying about which ones had a match at all.
  full <- unique(NOWT[, list(seat, party)])
  res <- merge(full, res, by = c("seat", "party"), all.x = TRUE)
  res[is.na(same), same := FALSE]
  res[is.na(same_mp), same_mp := FALSE]
  # DID THIS CLASS HOLD THE SEAT, AND DID ITS MEMBER LEAVE? `mp_departed` is
  # TRUE when the class had the elected member at `election_from` (under the
  # target's seat name or its renamed form) and `same_mp` is FALSE -- a
  # retirement, a defection to another label, or a loss at a by-election.
  # Major parties lose a measured ~2.8 points of primary vote in exactly
  # this case (docs/plans/prereg-major-departed-slope-2026-09-18.md) and
  # had no tier for it. FALSE everywhere when the corpus has no `elected`.
  if ("elected" %in% names(PREVT)) {
    held <- unique(rbind(PREVT[PREVT$elected %in% TRUE, list(.s = .s,         party)],
                         PREVT[PREVT$elected %in% TRUE, list(.s = .s_renamed, party)]))
    if (!is.null(.lost)) {
      .rn <- seat_rename_map(); .ls <- normalise_seat(.lost$seat)
      held <- unique(rbind(held, data.table::data.table(.s = .ls, party = .lost$party),
                           data.table::data.table(.s = ifelse(.ls %in% names(.rn), unname(.rn[.ls]), .ls), party = .lost$party)))
      cat(sprintf("BYD1 %s -> %s: major(s) that lost the seat at a by-election keep their departed flag: %s\n",
                  election_from, election_to, paste(sprintf("%s=%s", .lost$seat, .lost$party), collapse = ", ")))
    }
    held[, had_mp := TRUE]
    smap <- unique(NOWT[, list(seat, .s)])
    held <- merge(held, smap, by = ".s", allow.cartesian = TRUE)[, list(seat, party, had_mp)]
    # Pre-nomination retiring major MPs (e.g. Dubbo/Oatley/Kellyville/Badgerys Creek in nsw2027):
    # if a major party held the seat and its sitting MP is not re-standing, keep that (seat, party)
    # row even before the party names a replacement candidate so `mp_departed = TRUE` fires immediately.
    held_maj <- unique(held)[party %in% c("ALP", "LNP", "NAT")]
    miss_maj <- held_maj[!paste(seat, party) %in% paste(res$seat, res$party)]
    if (nrow(miss_maj)) {
      res <- rbind(res, data.table::data.table(seat = miss_maj$seat, party = miss_maj$party,
                                               same = FALSE, same_mp = FALSE), fill = TRUE)
    }
    res <- merge(res, unique(held), by = c("seat", "party"), all.x = TRUE)
    res[is.na(had_mp), had_mp := FALSE]
    res[, mp_departed := had_mp & !same_mp]
    res[, had_mp := NULL]
  } else {
    res[, mp_departed := FALSE]
  }
  # DOES THE PRIOR ELECTION'S LEADING CANDIDATE OF THIS CLASS STAND HERE AGAIN,
  # under any label? `same` asks whether the TARGET's leading candidate has a
  # history; this asks the reverse -- whether the vote the class carries from
  # last time still has its owner on the ballot. New England 2013: Tony
  # Windsor's 61.9% was the IND class base, Windsor retired, a salient newcomer
  # was permitted and screened_slopes() carried the whole base at slope 1.0 to
  # a stranger (p(IND) 0.995; the class polled 20.4). See
  # docs/plans/prereg-vote-belongs-to-the-person-2026-09-06.md. TRUE when the
  # class had no prior candidate at all (nothing departed), and TRUE when the
  # corpus carries no `pcv` (no way to name a leader; old behaviour).
  if ("pcv" %in% names(PREVT)) {
    lp <- PREVT[nzchar(PREVT$.k) & is.finite(PREVT$pcv)]
    lp <- lp[order(-pcv), .SD[1L], by = list(.s, party)][, list(.s, party, .k_prev = .k)]
    lp <- rbind(lp, merge(lp, unique(PREVT[.s != .s_renamed, list(.s, .s_renamed)]),
                          by = ".s")[, list(.s = .s_renamed, party, .k_prev)])
    now_keys <- unique(NOWT[nzchar(NOWT$.k), list(.s, .k)])
    lp[, prior_leader_returns := paste(.s, .k_prev) %in% paste(now_keys$.s, now_keys$.k)]
    seat_key <- unique(NOWT[, list(seat, .s)])
    lp <- merge(lp[, list(.s, party, prior_leader_returns)], seat_key, by = ".s",
                allow.cartesian = TRUE)[, list(seat, party, prior_leader_returns)]
    lp <- lp[, list(prior_leader_returns = any(prior_leader_returns)), by = list(seat, party)]
    res <- merge(res, lp, by = c("seat", "party"), all.x = TRUE)
    res[is.na(prior_leader_returns), prior_leader_returns := TRUE]
    # LEADER_SAME: does the CURRENT leading candidate of this class personally
    # return, as opposed to `same` above (any() across every candidate of the
    # class). New England fed2022 is `same = TRUE` for IND because Natasha
    # Ledger personally stood there in both 2019 and 2022 -- but she polled
    # 2.8% in 2022, not the class's leader; Matt Sharpham, a genuinely new
    # candidate, led the class at 7.9% and is who the class's primary-vote
    # slope is actually applied to. Reusing `same` there projected him with
    # the RETURNING slope (0.907, near-full carryforward) instead of the new
    # one (~0.33), a ~2x over-prediction -- this repo's own docs on
    # leading_candidate_returns() (below) named this exact failure shape in
    # 2026, measured it against seat WINS (found none flipped, five
    # elections), and never checked it against primary-vote accuracy, which
    # is where the miss actually lands. Wired in here, 2026-09-18, so every
    # caller of candidate_returns() gets it for free instead of needing its
    # own call to leading_candidate_returns().
    leader <- leading_candidate_returns(election_from, election_to, corpus = C)
    res <- merge(res, leader, by = c("seat", "party"), all.x = TRUE)
    res[is.na(leader_same), leader_same := same]
  } else {
    res[, prior_leader_returns := TRUE]
    res[, leader_same := same]
  }
  # CLASS_GAP_RESTAND (read by screened_slopes()/conditional_slopes() under
  # AUSPOL_IND_GAP_RESTAND, docs/plans/prereg-ind-gap-restand-2026-10-25.md).
  # Is anyone who earned this class's vote in this seat last time on the ballot
  # for it again? Pascoe Vale vic2022: the 2018 IND class was Yildiz 23.5,
  # Kavanagh 7.7 and Timpano 1.7; none stood in 2022, and a new independent
  # (Bolton, 4.2) was called 18.4 because the class's gap above the statewide
  # level was carried onto her. TRUE when:
  #   - some candidate of this class here now stood for THIS CLASS in this seat
  #     at `election_from` (same person, same seat, same class; the person key
  #     and both spellings of a renamed seat, as `same` above uses), or
  #   - the class's current leader personally stood in this seat before under
  #     any label (`leader_same`): their own prior vote is what own_prev_substitute()
  #     puts in the base, so the gap is theirs, or
  #   - the class had no general-election candidate in this seat at
  #     `election_from` (there is no earlier candidate whose vote could have
  #     left), or one of them has no usable name key (cannot be checked, so
  #     the old behaviour is kept rather than a gap dropped on a missing name).
  # By-election rows appended above are excluded: the class base comes from the
  # general-election results.
  .pc <- if (".byel" %in% names(PREVT)) PREVT[is.na(PREVT$.byel)] else PREVT
  .pc_rows <- unique(rbind(.pc[, list(.s = .s,         party, .k)],
                           .pc[, list(.s = .s_renamed, party, .k)]))
  .pc_rows[, .ok_key := !is.na(.k) & nzchar(.k)]
  .had <- .pc_rows[, list(.had_prev = TRUE, .unkeyed = any(!.ok_key)), by = list(.s, party)]
  .gap_smap <- unique(NOWT[, list(seat, .s)])
  .had <- merge(.had, .gap_smap, by = ".s", allow.cartesian = TRUE)
  .had <- .had[, list(.had_prev = any(.had_prev), .unkeyed = any(.unkeyed)), by = list(seat, party)]
  .nk <- unique(NOWT[!is.na(NOWT$.k) & nzchar(NOWT$.k), list(seat, .s, party, .k)])
  .pk <- unique(.pc_rows[.pc_rows$.ok_key, list(.s, party, .k)])[, .rs_hit := TRUE]
  .rs <- merge(.nk, .pk, by = c(".s", "party", ".k"), all.x = TRUE)
  .rs <- .rs[, list(.restand = any(.rs_hit %in% TRUE)), by = list(seat, party)]
  res <- merge(res, .had, by = c("seat", "party"), all.x = TRUE)
  res <- merge(res, .rs,  by = c("seat", "party"), all.x = TRUE)
  res[is.na(.had_prev), .had_prev := FALSE]
  res[is.na(.unkeyed),  .unkeyed := FALSE]
  res[is.na(.restand),  .restand := FALSE]
  res[, class_gap_restand := !.had_prev | .unkeyed | .restand | (leader_same %in% TRUE)]
  res[, c(".had_prev", ".unkeyed", ".restand") := NULL]
  res[]
}

#' Pick ONE leading candidate per (seat, party class) from what was knowable
#' BEFORE the election being predicted
#'
#' Before 2026-10-05 the leader was the row with the highest `pcv` at the
#' TARGET election, i.e. the ACTUAL result: in a backtest the outcome chose
#' whose personal history counted, and live (target `pcv` NA) the choice was
#' arbitrary. Pete's rule (2026-10-05): the leader of a class in a seat is the
#' candidate with the highest PRIOR personal vote in that seat at the previous
#' election, under any party label. Ties, and classes where nobody has a
#' record, go to the sitting member (prior `elected` flag, with the
#' by-election winner override applied), then to name order, so the choice is
#' deterministic and never reads the target election's `pcv`.
#'
#' The discounts for a switched label (major/minor defector rates) are NOT
#' applied here; callers apply them afterwards to whoever leads.
#'
#' @param NOWT Target-election rows carrying `.k` (match key), `.s`
#'   (normalised seat), `seat`, `party`, `name`. Its `pcv` is never read.
#' @param PREVT Previous-election rows carrying `.k`, `.s`, `pcv`, optionally
#'   `elected` (already by-election adjusted by the caller).
#' @return The rows of `NOWT` with a non-empty `.k`, one per (seat, party),
#'   with added columns `.prior_pcv` (NA = no record) and `.sitting`.
#' @keywords internal
#' @noRd
.class_leader_rows <- function(NOWT, PREVT) {
  rn <- seat_rename_map()
  P <- data.table::copy(PREVT[nzchar(PREVT$.k) & is.finite(PREVT$pcv)])
  P[, .s_renamed := .s]
  P[.s %in% names(rn), .s_renamed := rn[.s]]
  pk <- unique(rbind(P[, list(.s = .s,         .k, pcv)],
                     P[, list(.s = .s_renamed, .k, pcv)]))
  pk <- pk[, list(.prior_pcv = if (.N) max(pcv) else NA_real_), by = list(.s, .k)]   # .N guard: data.table runs j once on an empty table
  sit <- if ("elected" %in% names(PREVT)) {
    S <- data.table::copy(PREVT[nzchar(PREVT$.k) & PREVT$elected %in% TRUE])
    S[, .s_renamed := .s]
    S[.s %in% names(rn), .s_renamed := rn[.s]]
    unique(rbind(S[, list(.s = .s, .k)], S[, list(.s = .s_renamed, .k)]))[, .sitting := TRUE]
  } else data.table::data.table(.s = character(0), .k = character(0), .sitting = logical(0))
  L <- data.table::copy(NOWT[nzchar(NOWT$.k)])
  L[, .row := .I]
  L <- merge(L, pk,  by = c(".s", ".k"), all.x = TRUE)
  L <- merge(L, sit, by = c(".s", ".k"), all.x = TRUE)
  L[is.na(.sitting), .sitting := FALSE]
  L[, .po := ifelse(is.na(.prior_pcv), -Inf, .prior_pcv)]
  L[, .sit_i := -as.integer(.sitting)]
  L[, .po := -.po]
  L[, .nm := if ("name" %in% names(L)) ifelse(is.na(name), "", as.character(name)) else ""]
  data.table::setorderv(L, c("seat", "party", ".po", ".sit_i", ".k", ".nm", ".row"))
  L <- L[, .SD[1L], by = list(seat, party)]
  L[, c(".po", ".sit_i", ".nm", ".row") := NULL]
  L[]
}

# The by-election-adjusted previous-election table, silently. `candidate_returns()`
# applies the same override inline (and logs it); `leading_candidate_returns()`
# and `personal_prior_vote()` need the same sitting-member flags to break leader
# ties and read PREVT otherwise unchanged.
.prev_with_byelection_mp <- function(PREVT, election_from, election_to) {
  if (!identical(Sys.getenv("AUSPOL_BYELECTION_MP", "1"), "1") ||
      !"elected" %in% names(PREVT)) return(PREVT)
  bw <- tryCatch(byelection_winner_rows(election_from, election_to), error = function(e) NULL)
  if (is.null(bw) || !nrow(bw)) return(PREVT)
  sur <- surname_of(bw$surname, bw$name)
  giv <- given_of(bw$given, bw$name)
  P <- data.table::copy(PREVT)
  P[normalise_seat(P$seat) %in% normalise_seat(bw$seat), elected := FALSE]
  add <- data.table::copy(bw)[, election := election_from]
  add[, `:=`(.k = match_key(sur, giv, "person"), .s = normalise_seat(seat))]
  data.table::rbindlist(list(P, add), fill = TRUE)
}

#' Does the LEADING candidate of a class personally return, not just anyone in it?
#'
#' `candidate_returns()` answers "does ANY candidate of this class in this seat
#' match a prior one" -- a class-level fact. In a multi-candidate seat that can
#' misattribute identity: if a minor candidate happens to match a prior name
#' while the actual front-runner is new, the class reads "returning" and a
#' slope meant for a specific person's history gets applied to a swing that is
#' mostly driven by someone else entirely.
#'
#' Measured across the five elections arm CS was scored on: 111 multi-candidate
#' class instances read "returning" at the class level; correcting for a seat-
#' naming mismatch in the FIRST attempt at this check (vic2018 stores seats
#' lower-case, vic2022 titlecase -- the exact fault [[candidate_returns]] was
#' built to fix, reintroduced by a verification script that did not reuse it)
#' found the true count. No misattributed leader won the seat in any of the
#' five, so nothing shipped changes -- but the leader-level fact is more
#' correct and is what a future slope-selection step should key on.
#'
#' @inheritParams candidate_returns
#' @return A `data.table` of `seat`, `party`, `leader_same` -- TRUE only when
#'   the candidate with the LARGEST current share of that class personally
#'   stood before, using the same seat-normalisation and name-matching as
#'   [candidate_returns()].
#' @export
leading_candidate_returns <- function(election_from, election_to, corpus = NULL) {
  C <- corpus
  if (is.null(C)) {
    f <- file.path("output", "candidacies.csv")
    if (!file.exists(f)) {
      stop("leading_candidate_returns() needs output/candidacies.csv; run ",
           "scripts/build_candidacies.R", call. = FALSE)
    }
    C <- data.table::fread(f, showProgress = FALSE)
  }
  C <- data.table::as.data.table(C)
  need <- c("election", "seat", "party", "pcv")
  miss <- setdiff(need, names(C))
  if (length(miss)) stop("corpus lacks: ", paste(miss, collapse = ", "), call. = FALSE)

  NOWT  <- C[C$election == election_to]
  PREVT <- C[C$election == election_from]
  if (!nrow(NOWT))  stop("no rows for election ", election_to, call. = FALSE)
  if (!nrow(PREVT)) stop("no rows for election ", election_from, call. = FALSE)

  kf <- function(d) {
    sur <- surname_of(if ("surname" %in% names(d)) d$surname else NA_character_,
                      if ("name" %in% names(d)) d$name else NA_character_)
    giv <- given_of(if ("given" %in% names(d)) d$given else NA_character_,
                    if ("name" %in% names(d)) d$name else NA_character_)
    match_key(sur, giv, "person")
  }
  NOWT  <- data.table::copy(NOWT)[,  .k := kf(.SD), .SDcols = names(NOWT)]
  PREVT <- data.table::copy(PREVT)[, .k := kf(.SD), .SDcols = names(PREVT)]
  NOWT[,  .s := normalise_seat(seat)]
  PREVT[, .s := normalise_seat(seat)]

  # The LEADING row per (seat, party): highest PRIOR personal vote in this seat,
  # then the sitting member, then name order. NEVER the target election's pcv --
  # that is the actual result (see .class_leader_rows()).
  PREVT <- .prev_with_byelection_mp(PREVT, election_from, election_to)
  # Align AFTER the by-election winner rows are appended, so a bare-initial
  # current row can meet them too.
  align_person_keys(NOWT, PREVT); align_person_keys(PREVT, NOWT)
  lead <- .class_leader_rows(NOWT, PREVT)

  # Match both spellings of a renamed seat -- see the matching comment in
  # candidate_returns() above; same fault, same fix, kept in sync because
  # both read the identical PREVT$seat/NOWT$seat shape.
  rn <- seat_rename_map()
  PREVT[, .s_renamed := .s]
  PREVT[.s %in% names(rn), .s_renamed := rn[.s]]
  prev_keys <- unique(rbind(
    PREVT[nzchar(PREVT$.k), list(.s = .s,         .k)],
    PREVT[nzchar(PREVT$.k), list(.s = .s_renamed, .k)]))
  out <- merge(lead[, list(seat, .s, party, .k)], prev_keys[, `:=`(hit = TRUE)],
               by = c(".s", ".k"), all.x = TRUE)
  out[is.na(hit), hit := FALSE]
  out[, list(seat, party, leader_same = hit)]
}

#' A personally-returning leading candidate's OWN prior vote, under whatever
#' party they ran as then
#'
#' [candidate_returns()] and [screened_slopes()] correctly identify a
#' returning candidate regardless of party -- Philip Donato held Orange with
#' 49.1% as a Shooter in 2019 and 53.1% as an independent in 2023 -- and use
#' that to pick a gentler SLOPE. But the slope multiplies the seat's
#' CLASS-level prior vote (`mat[, "IND"]`), which is 0% for Orange in 2019
#' since Donato was registered OTH_RIGHT then. A correct slope applied to a
#' near-zero base still projects him near zero: Dalton (Murray) and Butler
#' (Barwon) show the identical fault, all sitting members whose entire
#' personal incumbency vanished because their registered party changed
#' between elections. `candidate_returns()`'s own docs anticipated only half
#' of this -- "which label they stand under ... belongs to the party swing" --
#' and the party swing never picked it up, because it has no path from a
#' person's identity to their own history under a different label.
#'
#' This closes that gap directly: for each seat/class where the LEADING
#' candidate personally returns (same matching as
#' [leading_candidate_returns()]) AND their prior registration was NOT a
#' major party, their own `pcv` from whichever (non-major) party they
#' contested under at the prior election -- to be used as `x` in
#' [dev_slope()] in place of the class's seat-level prior vote. The
#' major-party exclusion is deliberate, not an oversight -- see the inline
#' comment above `MAJ` for the Ward/McBride case that motivates it.
#'
#' @inheritParams candidate_returns
#' @return A `data.table` of `seat`, `party`, `own_prev_pcv` (`NA_real_` where
#'   the leading candidate does not personally return).
#' @param major_discount Optional numeric. When set, a candidate who was the
#'   SITTING MEMBER for a major party and now stands for a non-major class
#'   carries that fraction of their major-party vote as a FLOOR on the
#'   class's seat base. `NULL` (the default) excludes prior major-party
#'   registrations entirely, which is the previous behaviour.
#'
#'   Measured over 12 sitting members who did this, retention is 0.284 of
#'   their major-party vote (sd 0.191). `major_discount` alone applies only to
#'   sitting members; a losing (non-member) defector's own median retention is
#'   0.142 over 12-13 corpus cases -- real and usable, not the "5 cases, mean
#'   2.32, noise" this docstring claimed before 2026-09-09 (that mean was
#'   distorted by one ratio taken on a ~2% denominator). See `pooled` below
#'   to extend the floor to them. It is a floor rather than a replacement
#'   because the class may already have a
#'   better base in that seat from a different candidate -- overwriting Kate
#'   Hook's 20% in Calare with Andrew Gee's discounted Nationals vote moved
#'   the seat the wrong way, 0.122 -> 0.040.
#' @param pooled Extend the defector floor to major-party candidates who were
#'   NOT the sitting member. `NULL` reads `AUSPOL_DEFECT_POOLED`. Before
#'   2026-09-09 they were excluded outright and received nothing, on a
#'   comment asserting their retention was unusable noise -- which was wrong:
#'   13 cases with a median of 0.142, not 5 with an outlier-driven mean.
#' @param loser_discount Rate applied to those non-member defectors, when it
#'   should differ from `major_discount`. `NULL` gives both groups the same
#'   rate. Under `AUSPOL_DEFECT_POOLED="2"` this is resolved automatically
#'   from [fit_defector_discount()] rather than threaded through six
#'   harnesses -- see docs/plans/prereg-defector-two-rate-2026-09-09.md.
#' @param minor_discount Optional numeric. When set, discounts `own_prev_pcv`
#'   for a candidate who switched between two NON-major classes (e.g. ONP to
#'   KAP/OTH_RIGHT) -- `prev_best` above matches on IDENTITY regardless of
#'   party, so without this the old class's full, undiscounted result carries
#'   forward as the new class's base. `NULL` (the default) leaves this
#'   byte-identical to before the parameter existed. When `minor_discount_loser`
#'   is also given (two-rate mode), this rate applies ONLY to a switcher whose
#'   sitting-member status at the prior election is UNKNOWN (no `elected`
#'   column) -- a confirmed sitting member gets NO discount at all (see
#'   `minor_discount_loser`'s own doc for why), so this becomes the fallback
#'   rate for the one case that is neither confirmed sitting nor confirmed
#'   non-sitting. Without `minor_discount_loser`, this applies to every
#'   switcher (the old, single-rate behaviour). The value the harnesses pass
#'   is [fit_minor_defector_discount()]'s own pooled `discount` field -- a
#'   MEDIAN over 18 corpus cases, 0.3255 for most targets. (The review's
#'   headline "49%" is a geometric mean at a lower `min_prior` and is NOT
#'   what ships; see that function's docstring.) See
#'   `docs/reviews/minor-to-minor-defector-2026-09-16.md`.
#' @param minor_discount_loser Optional numeric. Rate applied to a
#'   minor-to-minor (or minor-to-IND, IND-to-minor) switcher CONFIRMED NOT to
#'   be the sitting member at the prior election. `NULL` (the default) gives
#'   every switcher `minor_discount`'s single rate, byte-identical to before
#'   this parameter existed.
#'
#'   A CONFIRMED SITTING MEMBER gets NO discount when this is set -- not a
#'   fitted "sitting-member rate". Found 2026-09-17 tracing why Murray,
#'   Orange and Barwon's real sitting-member Shooters-Fishers-and-Farmers-to-
#'   Independent departures (retention 108-136%) were badly under-predicted
#'   by the single pooled rate, and revised 2026-09-18 after actually
#'   shipping a fitted sitting-member rate and finding it made those same
#'   three seats WORSE, not better: [fit_minor_defector_discount()]'s
#'   leave-target-out fit for nsw2023 draws only on the other two sitting
#'   cases (Mirani 0.79, Kennedy 0.63), giving 0.71 -- an underestimate for
#'   seats that actually retained 108-136%. Leave-one-out cross-validated
#'   against all 5 sitting-member corpus cases (Barwon 1.36, Murray 1.30,
#'   Orange 1.08, Mirani 0.79, Kennedy 0.63): predicting flat 1.0 (no
#'   discount) gives HALF the squared error (0.405) of predicting each case
#'   from the other four's median (0.782) -- n=5 is too thin to fit a rate
#'   below 1 usefully, and the corpus median/mean (1.08 / 1.03) both sit
#'   almost exactly on "keep it all" anyway. The 13-case non-sitting rate
#'   (median 0.276) has no such problem and is used as fitted.
#'
#'   A switcher whose prior status is unknown (`prev_was_mp` is NA -- older
#'   data with no `elected` column) gets `minor_discount`, not this rate --
#'   "unknown" is never read as "definitely not the sitting member".
#'   `docs/reviews/minor-defector-two-rate-2026-09-17.md`.
#' @export
personal_prior_vote <- function(election_from, election_to, corpus = NULL,
                               major_discount = NULL, pooled = NULL,
                               loser_discount = NULL, minor_discount = NULL,
                               minor_discount_loser = NULL) {
  # TWO-RATE MODE: `loser_discount` applies to a prior major-party candidate
  # who was NOT the sitting member; `major_discount` keeps applying to those
  # who were. NULL leaves one rate for both, which is the pooled arm.
  # docs/plans/prereg-defector-two-rate-2026-09-09.md
  # POOLED DEFECTOR MODE, docs/plans/prereg-defector-pooling-2026-09-09.md.
  # The rate is fitted in fit_defector_discount(); this is the APPLICATION
  # site that decides WHO receives it. Both ends must move together -- the
  # first attempt changed only the fitting end, so the pooled rate was applied
  # to the same sitting members as before and the 12 losing cells the arm
  # exists for did not move at all. Caught by the plan's own R1.
  .mode <- Sys.getenv("AUSPOL_DEFECT_POOLED", "2")
  if (is.null(pooled)) pooled <- .mode %in% c("1", "2")
  # MODE 2 resolves the losing-candidate rate itself rather than making every
  # harness thread a second argument through -- six call sites, and the last
  # time a two-ended mechanism was wired only at one end the arm ran void.
  if (is.null(loser_discount) && identical(.mode, "2") &&
      !is.null(major_discount) && is.finite(major_discount)) {
    .fd <- tryCatch(fit_defector_discount(election_to, corpus = corpus),
                    error = function(e) {
                      cat(sprintf("DF2! two-rate fit FAILED, single rate %.3f kept: %s\n",
                                  major_discount, conditionMessage(e)))
                      NULL
                    })
    # NEVER just `is.finite(.fd$discount_loser)` -- a list missing the field
    # entirely gives NULL, is.finite(NULL) is logical(0), and `TRUE &&
    # logical(0)` throws rather than evaluating. Every branch below now logs,
    # matching every other fallback in this file (BF1p!/BT1p!/BF0d! etc):
    # silence on a degraded path is the one thing this repo's CLAUDE.md
    # singles out as indistinguishable from an experiment that never ran.
    if (!is.null(.fd) && !is.null(.fd$discount_loser) && is.finite(.fd$discount_loser)) {
      loser_discount <- .fd$discount_loser
      if (!is.null(.fd$discount_mp) && is.finite(.fd$discount_mp)) major_discount <- .fd$discount_mp
      .size_fit <- .fd$size
      cat(sprintf("DF2  two-rate defector: member %.3f, loser %.3f
",
                  major_discount, loser_discount))
    } else if (!is.null(.fd)) {
      cat(sprintf("DF2! two-rate defector NOT applied (only %d case(s), need enough for a loser rate); single rate %.3f kept\n",
                  .fd$n, major_discount))
    }
  }
  C <- corpus
  if (is.null(C)) {
    f <- file.path("output", "candidacies.csv")
    if (!file.exists(f)) {
      stop("personal_prior_vote() needs output/candidacies.csv; run ",
           "scripts/build_candidacies.R", call. = FALSE)
    }
    C <- data.table::fread(f, showProgress = FALSE)
  }
  C <- data.table::as.data.table(C)
  need <- c("election", "seat", "party", "pcv")
  miss <- setdiff(need, names(C))
  if (length(miss)) stop("corpus lacks: ", paste(miss, collapse = ", "), call. = FALSE)

  NOWT  <- C[C$election == election_to]
  PREVT <- C[C$election == election_from]
  if (!nrow(NOWT))  stop("no rows for election ", election_to, call. = FALSE)
  if (!nrow(PREVT)) stop("no rows for election ", election_from, call. = FALSE)

  kf <- function(d) {
    sur <- surname_of(if ("surname" %in% names(d)) d$surname else NA_character_,
                      if ("name" %in% names(d)) d$name else NA_character_)
    giv <- given_of(if ("given" %in% names(d)) d$given else NA_character_,
                    if ("name" %in% names(d)) d$name else NA_character_)
    match_key(sur, giv, "person")
  }
  NOWT  <- data.table::copy(NOWT)[,  .k := kf(.SD), .SDcols = names(NOWT)]
  PREVT <- data.table::copy(PREVT)[, .k := kf(.SD), .SDcols = names(PREVT)]
  align_person_keys(NOWT, PREVT); align_person_keys(PREVT, NOWT)
  NOWT[,  .s := normalise_seat(seat)]
  PREVT[, .s := normalise_seat(seat)]

  # The LEADING row per (seat, party) at the TARGET election: the one whose
  # personal history actually drives this class's swing.
  #
  # NOT "sum every identity-matched returning candidate" -- tried 2026-09-09,
  # reverted the same day. Waite's hypothetical (both Duluk 19.7% and
  # Holmes-Ross 14.6% returning) is the only shape where summing is correct,
  # because IND had exactly those two candidates and nothing else. The far
  # more common REAL shape (40 cases across the corpus, checked 2026-09-09) is
  # a class with SEVERAL prior candidates where only ONE returns -- Rankin/
  # OTH_RIGHT fed2016->2019 had three candidates (Lawrie 5.9, Davies 4.1,
  # Holley 3.4); only Davies returned. Summing there means REPLACING the
  # class's true prior total (13.3, still real vote even though 9.2 points of
  # it belongs to people who left) with just Davies' own 4.1 -- understating
  # the base, not completing it. [[fit_defector_discount]]'s additive DEF
  # branch below gets this right (adds a floor ON TOP of the class base); this
  # branch does not, because own_prev_pcv here REPLACES `x` wholesale in every
  # harness's `.own_x()`, and replacing a multi-candidate class's total with
  # one returner's share is wrong whenever anyone else in that class did NOT
  # return. Measured: fed2019 pooled log loss 0.263 -> 0.383, fed2025 0.324 ->
  # 0.373, vic2022 improved slightly (0.249 -> 0.240) -- a real, mixed,
  # non-trivial effect, not a no-op. (An nsw2023 figure was cited here too
  # until the 2026-09-09 review gate found it did not trace to this arm's own
  # measurement -- likely cross-contaminated from a different same-day
  # comparison. Removed rather than left unverifiable.) The fix needs a design
  # that separates "identity-tracked personal vote" from "anonymous residual
  # class vote" rather than treating the match as a full substitute --
  # queued, not built. scripts/candidate_scenario.R still demonstrates the
  # underlying gap (Holmes-Ross's history is genuinely invisible under
  # leader-only matching); the fix for it just isn't this.
  # CHOSEN BY PRIOR PERSONAL VOTE, not the target election's pcv (the actual
  # result): see .class_leader_rows(). Only `lead`'s identity columns are used
  # below; the prior-record columns it also carries are ignored.
  PREVB <- .prev_with_byelection_mp(PREVT, election_from, election_to)
  align_person_keys(NOWT, PREVB); align_person_keys(PREVB, NOWT)   # AFTER the by-election rows are added
  lead <- .class_leader_rows(NOWT, PREVB)

  # EXCLUDE A PRIOR MAJOR-PARTY REGISTRATION by default. Nick McBride won
  # MacKillop as LNP with 62.3% in 2022, then re-contested as IND in 2026 and
  # got 14.8% -- using his LNP-era vote as the base badly overestimated him,
  # because most of it was the party's machine, not personal support. Gareth
  # Ward (Kiama) is the counter-case: LNP 53.6% -> IND 38.8%, still won, and
  # the override would have been correct there. [[fit_defector_discount]]
  # (14+ cases, pooled across jurisdictions) is what `major_discount` draws
  # on when a caller opts in below; without it this falls back to the
  # class-level base exactly as before this function existed. Switching FROM
  # an already-minor label (Shooters, Fishers and Farmers, One Nation, Green,
  # other independent) is a much smaller behavioural jump for voters and is
  # not excluded.
  MAJ <- c("ALP", "LNP", "NAT")
  .defstate_removals <- NULL   # AUSPOL_DEFECTOR_STATE cross-seat old-class removals (R/defector_state.R)
  # MAJOR-PARTY DEFECTORS, opt-in via `major_discount` (NULL = excluded, the
  # previous behaviour, byte-identical).
  #
  # [[fit_defector_discount]] (R/candidate_returns.R) is what a caller passes
  # here now -- pooled across all six jurisdictions, leave-target-out, 14+
  # cases, median ~0.28-0.29 depending on target.
  #
  # RESTRICTED TO SITTING MEMBERS (`elected %in% TRUE`) BY DEFAULT -- i.e.
  # when `pooled` is FALSE, which is the caller's choice, not a fact about the
  # data. An EARLIER version of this comment justified the restriction as
  # permanent, on a claim now known wrong: "the non-member analogue has 5
  # corpus cases, mean retention 2.32, sd 4.38 -- noise". Checked 2026-09-09:
  # it is 13 cases (12 with a usable prior vote), the mean was distorted by
  # one ratio taken on a ~2% denominator (Preece, Schubert sa2026, 2.1% ->
  # 21.7%), and the MEDIAN -- 0.142 -- is real and usable, about half a
  # sitting member's 0.284. `AUSPOL_DEFECT_POOLED="2"` (the PUBLISHED
  # default, docs/plans/prereg-defector-two-rate-2026-09-09.md) sets `pooled`
  # TRUE and gives losing defectors that 0.142 floor instead of nothing --
  # this restriction is the fallback for a caller who explicitly opts out,
  # not what ships. `same` always reports the identity match correctly
  # regardless of `pooled`; only whether `own_prev_pcv` gets filled changes.
  #
  # Discarding the history entirely is not the safe choice it looks like. It
  # leaves a defector with the CLASS-level base, which in a seat with no
  # prior independent is near zero: Andrew Gee held Calare for the Nationals
  # and took 39.5% as an independent in 2025, and the model gave that seat
  # 0.122 against AE Forecasts' 0.411. A discount that is merely
  # approximately right beats a base of zero.
  #
  # The spread is real and is not hidden: McBride collapsed (62.3 -> 14.8,
  # ratio 0.24) while Ward held (53.6 -> 38.8, 0.72). What separates them --
  # disendorsement and scandal versus a principled resignation -- is not in
  # any column this repo has.
  # BOTH SPELLINGS of a renamed seat, unioned onto PREVT before grouping --
  # not an unconditional rename. An unconditional rename reproduces the exact
  # bug governed_population() had BEFORE its own 2026-09-04 fix: Wilkie's
  # Denison -> Clark rename is applied even to a pair entirely BEFORE it took
  # effect (e.g. fed2010 -> fed2013, both still "Denison"), which then fails
  # to match `lead`'s own still-"denison" spelling and silently loses his
  # continuity. Every eligible PREVT row is duplicated under its renamed key
  # too, and `lead` matches whichever spelling its own era actually uses.
  rn <- seat_rename_map()
  PT <- PREVT[nzchar(PREVT$.k) & !PREVT$party %in% MAJ]
  PT[, .s_renamed := .s]
  PT[.s %in% names(rn), .s_renamed := rn[.s]]
  # `prev_was_mp`, carried alongside `prev_party`, is what lets the
  # minor-to-minor discount below distinguish a sitting member's switch
  # (Murray/Orange/Barwon's real Shooters-Fishers-and-Farmers-to-Independent
  # departures, median retention 1.08) from a losing candidate's (median
  # 0.276) -- same shape as major_discount/loser_discount. Absent entirely on
  # older data (no `elected` column) rather than 0-filled, so "unknown" is
  # never read as "definitely not the sitting member".
  .prev_was_mp <- if ("elected" %in% names(PT)) PT$elected %in% TRUE else NA
  PT[, .was_mp := .prev_was_mp]
  PTx <- rbind(PT[, .(.s, .k, pcv, party, .was_mp)],
               PT[.s != .s_renamed, .(.s = .s_renamed, .k, pcv, party, .was_mp)])
  # A NON-MAJOR BY-ELECTION WINNER IS A SITTING MEMBER WITH A VOTE
  # (AUSPOL_BYELEC_LEVEL, SHIPPED "1"; docs/plans/prereg-byelection-level-2026-10-05.md).
  # PT is the raw previous general election, so a by-election winner had no row
  # here and own_prev_pcv stayed NA (Donato, McGirr, Oakeshott). Credit them the
  # level sitting non-major members typically hold, fitted time-forward
  # (fit_sitting_minor_level()), NOT their by-election share.
  if (identical(Sys.getenv("AUSPOL_BYELEC_LEVEL", "1"), "1") &&
      identical(Sys.getenv("AUSPOL_BYELECTION_MP", "1"), "1")) {
    bw <- tryCatch(byelection_winner_rows(election_from, election_to), error = function(e) NULL)
    if (!is.null(bw) && nrow(bw)) {
      bw <- data.table::as.data.table(bw)[!party %in% MAJ]
      if (nrow(bw)) {
        lv <- fit_sitting_minor_level(election_to, corpus = C)
        if (is.finite(lv$level)) {
          B <- data.table::copy(bw)[, `:=`(.k = kf(.SD), .s = normalise_seat(seat))]
          B[, .s2 := ifelse(.s %in% names(rn), unname(rn[.s]), .s)]
          B <- B[nzchar(.k)]
          align_person_keys(B, NOWT)   # kf() is the "person" key; a bare-initial winner borrows its namesake's stem
          PTx <- rbind(PTx, B[, .(.s, .k, pcv = lv$level, party, .was_mp = TRUE)],
                       B[.s != .s2, .(.s = .s2, .k, pcv = lv$level, party, .was_mp = TRUE)])
          cat(sprintf("BYL1 %s -> %s: %d non-major by-election winner(s) credited the sitting non-major level %.1f (n=%d earlier cases): %s\n",
                      election_from, election_to, nrow(B), lv$level, lv$n, paste(sprintf("%s=%s", B$seat, B$party), collapse = ", ")))
        } else cat(sprintf("BYL1! %s: no earlier sitting non-major cases; by-election winners keep no own vote\n", election_to))
      }
    }
  }
  # if (.N) guards max(): when the ONLY prior row for a (.s, .k) group is a
  # major party, filtering it out can leave that group with zero rows, and
  # max() over nothing warns "no non-missing arguments" and returns -Inf.
  prev_best <- PTx[, .(own_prev_pcv = if (.N) max(pcv, na.rm = TRUE) else NA_real_,
                       prev_party   = if (.N) party[which.max(pcv)] else NA_character_,
                       prev_was_mp  = if (.N) .was_mp[which.max(pcv)] else NA),
                   by = .(.s, .k)]
  out <- merge(lead[, list(seat, .s, party, .k)], prev_best, by = c(".s", ".k"), all.x = TRUE)
  # A MINOR-TO-MAJOR SWITCHER CANNOT ERASE A MAJOR PARTY'S OWN SEAT HISTORY.
  # `prev_best` searches only non-major PRIOR rows (line ~485), but `lead`
  # covers every CURRENT party including majors -- so a candidate who ran as
  # a minor party last time and is a major party's new candidate this time
  # (the retiring incumbent's replacement, not a returning identity) gets
  # their own small minor-party history substituted as the ENTIRE major
  # class's base, discarding the seat's real major-party total outright.
  # Found 2026-09-17, docs/reviews/minor-to-major-personal-vote-substitution-
  # 2026-09-17.md: Howlett ran GRN 9.6% in Pilbara 2008, then stood as ALP in
  # 2013 after the real ALP incumbent (Stephens, 44.4%) retired -- own_x()
  # then substituted 9.6 for 44.4, understating the class by 34.7 points, and
  # the resulting seat row summed to 61.5 instead of 100, so renormalisation
  # inflated every OTHER class in that seat too (LNP: 50.4 -> 81.9). Rare (3
  # of ~11,500 (seat,party) rows in the whole corpus, all three understating
  # the true base by 35-37 points) but each occurrence is severe and corrupts
  # the whole seat's row, not just the one cell.
  #
  # A major party never lacks institutional history the way an independent or
  # minor class does -- that asymmetry is exactly why "EXCLUDE A PRIOR
  # MAJOR-PARTY REGISTRATION by default" above already protects the opposite
  # direction (a major-to-minor switch cannot use ITS OWN major-party history
  # without `major_discount` opting in). This is the missing other half: a
  # major TARGET should never receive this generic substitution at all, since
  # a returning MAJOR incumbent is handled by candidate_returns()/
  # conditional_slopes()'s own same/same_mp machinery, not by this function,
  # and `prev_best`'s exclusion of major PRIOR rows already means a
  # major-to-major identity never reaches here in the first place.
  out[party %in% MAJ, `:=`(own_prev_pcv = NA_real_, prev_party = NA_character_)]
  # MINOR-TO-MINOR DEFECTOR DISCOUNT, opt-in via `minor_discount`. `prev_best`
  # above finds the best prior NON-MAJOR result for this identity regardless
  # of whether the party matches -- so a candidate who switched from one
  # minor party to another (Stephen Andrew, ONP -> KAP, Mirani qld2024) gets
  # their OLD party's full undiscounted result as `own_prev_pcv`, on the
  # documented assumption a few lines up that switching between minor labels
  # "is a much smaller behavioural jump for voters and is not excluded". That
  # assumption doesn't hold. The effect is real: at prev_pcv >= 5 there are 34
  # corpus cases with a geometric mean retention of 0.50 (t-test on log-ratio
  # p = 0.00035). docs/reviews/minor-to-minor-defector-2026-09-16.md.
  #
  # BUT THAT IS NOT THE NUMBER THAT SHIPS, and this comment claimed it was
  # until the review gate checked it on 2026-09-16. Two gaps, both verified by
  # running the function:
  #   - the SIZING used prev_pcv >= 5; fit_minor_defector_discount()'s default
  #     is min_prior = 10 and no caller overrides it, which cuts the sample to
  #     18 cases.
  #   - the sizing quoted a GEOMETRIC MEAN; the function returns a MEDIAN.
  # Together: sized at 0.50, ships at 0.3255 (fed2025/sa2026/vic2022/wa2025;
  # 0.3103 qld2024, 0.2939 nsw2023). A defector keeps a third of their vote,
  # not half -- the shipped discount is materially harsher than its own
  # evidence, and it was the harsher value that the harnesses measured, so the
  # backtest numbers are honest even though the justification did not match.
  # Which of the two is right is a constants question for a pre-registered
  # grid, not something to settle by editing a comment; logged in
  # docs/NEXT-STEPS.md. NULL (default) leaves this byte-identical to before
  # the parameter existed.
  # `transfer` (below) must carry the FULL prior vote regardless of this
  # discount -- the old class genuinely lost the whole thing, discount or
  # not. Saved before the discount is applied so remove_transferred_votes()
  # still zeroes the old class's seat base correctly; without this, less
  # gets removed from the old class than actually left it, which inflates
  # ITS statewide average and leaks into every OTHER seat that class
  # contests via dev_slope()'s level_prev term -- not just this target row.
  # Found 2026-09-16 sizing why the base_pred version of this discount
  # helped Mirani but made the pooled aggregate worse: docs/reviews/
  # base-pred-blind-to-tonights-fixes-2026-09-16.md.
  out[, .own_prev_pcv_full := own_prev_pcv]
  if (!is.null(minor_discount) && is.finite(minor_discount)) {
    .switched <- !is.na(out$own_prev_pcv) & !out$prev_party %in% MAJ &
                 !out$party %in% MAJ & out$prev_party != out$party
    if (!is.null(minor_discount_loser) && is.finite(minor_discount_loser)) {
      # TWO-RATE, REVISED 2026-09-18: a confirmed SITTING-MEMBER switcher
      # gets NO discount at all (ratio 1, full retention) -- not
      # `minor_discount` applied as a multiplier. Found leave-one-out cross-
      # validating the fitted sitting-member rate against all 5 corpus
      # cases (Barwon 1.36, Murray 1.30, Orange 1.08, Mirani 0.79, Kennedy
      # 0.63): predicting flat 1.0 gives HALF the squared error (0.405) of
      # predicting each case from the other four's median (0.782) --
      # n=5 is too thin to fit a rate below 1 usefully, and the corpus
      # median/mean (1.08 / 1.03) both sit almost exactly on "keep it all"
      # anyway. `minor_discount` still applies to a switcher whose sitting
      # status is UNKNOWN (see below) -- it is the pooled rate for that
      # case, not the (now-unused-for-sitting-members) MP-specific rate.
      # docs/reviews/minor-defector-two-rate-2026-09-17.md.
      # A confirmed NON-sitting switcher gets `minor_discount_loser`. A
      # switcher whose prior status is unknown (`prev_was_mp` is NA -- older
      # data with no `elected` column) falls back to `minor_discount`, the
      # single-rate behaviour, rather than being guessed into either bucket.
      # prev_was_mp %in% TRUE: no line needed -- own_prev_pcv is left exactly
      # as prev_best found it, i.e. full retention.
      out[.switched & out$prev_was_mp %in% FALSE, own_prev_pcv := own_prev_pcv * minor_discount_loser]
      out[.switched & is.na(out$prev_was_mp),     own_prev_pcv := own_prev_pcv * minor_discount]
    } else {
      out[.switched, own_prev_pcv := own_prev_pcv * minor_discount]
    }
  }
  # DEFECTOR FALLBACK, applied only where this candidate now stands for a
  # NON-major class and has no non-major history to draw on. Adding the
  # discounted rows to `prev_best` instead would match a returning ALP member
  # against THEMSELVES and crush every major-party incumbent to a fraction of
  # its own prior vote -- measured, that took fed2025 accuracy to 25.3%.
  if (!is.null(major_discount) && is.finite(major_discount) && major_discount > 0 &&
      "elected" %in% names(PREVT)) {
    DEF <- PREVT[nzchar(PREVT$.k) & PREVT$party %in% MAJ &
                   (pooled | PREVT$elected %in% TRUE),
                 .(def_pcv    = if (.N) max(pcv, na.rm = TRUE) else NA_real_,
                   def_party  = if (.N) party[which.max(pcv)] else NA_character_,
                   def_was_mp = if (.N) (elected %in% TRUE)[which.max(pcv)] else NA),
                 by = .(.s, .k)]
    if (nrow(DEF)) {
      # A FLOOR, NOT A REPLACEMENT. The class may already have a real base in
      # that seat from a DIFFERENT candidate, and it can be the better
      # number: Kate Hook took about 20% as an independent in Calare in 2022,
      # so overwriting that with Andrew Gee's discounted Nationals vote (~13)
      # moved the seat the wrong way -- measured, 0.122 -> 0.040. Only apply
      # the defector estimate where it EXCEEDS what that class already polled
      # in the seat.
      cls_base <- PREVT[, .(cls_pcv = if (.N) max(pcv, na.rm = TRUE) else NA_real_),
                        by = .(.s, party)]
      out <- merge(out, DEF, by = c(".s", ".k"), all.x = TRUE)
      out <- merge(out, cls_base, by = c(".s", "party"), all.x = TRUE)
      out[is.na(cls_pcv), cls_pcv := 0]
      # ADDITIVE, not a maximum. A defector JOINS their new class; they do not
      # replace whoever was already in it. Calare 2025 is the case: the
      # independent class went from about 20% (2022) to 39.5%, because Andrew
      # Gee's Nationals vote arrived ON TOP of the independent who was
      # already standing there -- and in the event the class ran two
      # independents, 23.7% and 15.8%. Taking a maximum returned the 20% base
      # and left the seat projected at 17.7 against an actual 39.5.
      # PER-GROUP RATE. def_was_mp comes from the same PREVT row def_pcv does,
      # so a losing defector is charged the loser rate and a member the member
      # rate -- the two-rate arm. With loser_discount NULL both collapse to
      # major_discount, reproducing the single-rate behaviour exactly.
      out[, .rate := major_discount]
      if (!is.null(loser_discount) && is.finite(loser_discount) && "def_was_mp" %in% names(out)) {
        out[def_was_mp %in% FALSE, .rate := loser_discount]
      }
      # AUSPOL_DEFECT_SIZE: a sitting member's rate scaled by electorate size (slope fitted and shrunk in
      # .defect_size_slope()); capped at 1 so no member carries more than they had. Off: nothing changes.
      .sf <- if (exists(".size_fit", inherits = FALSE)) .size_fit else NULL
      if (.defect_size_on() && !is.null(.sf) && is.finite(.sf$slope) && .sf$slope != 0 && is.finite(.sf$center)) {
        .fm_now <- PREVT[, list(.formal = if ("votes" %in% names(PREVT)) sum(as.numeric(votes), na.rm = TRUE) else NA_real_), by = .s]
        out <- merge(out, .fm_now, by = ".s", all.x = TRUE)
        .hit <- which(out$def_was_mp %in% TRUE & is.finite(out$.formal) & out$.formal > 0)
        if (length(.hit)) {
          .r0 <- out$.rate[.hit]
          # no extrapolation: a seat outside the fitted size range takes the nearest edge's scaling
          .lf <- pmin(pmax(log(out$.formal[.hit]), .sf$lo), .sf$hi)
          .r1 <- pmin(1, .r0 * exp(.sf$slope * (.lf - .sf$center)))
          data.table::set(out, i = .hit, j = ".rate", value = .r1)
          # report only the cells the rate reaches (a non-major cell with no own record of its own, below);
          # def_was_mp is also TRUE on every returning major-party member, whose rate is never used
          .dd <- unique(out[.hit][!is.na(def_pcv) & !party %in% MAJ & is.na(own_prev_pcv)], by = ".s")
          cat(sprintf("DSZ2 %s -> %s: sitting-member carry scaled by size in %d seat(s): %s\n", election_from, election_to,
                      nrow(.dd), paste(sprintf("%s %.0f votes %.3f", .dd$.s, .dd$.formal, .dd$.rate), collapse = ", ")))
        }
        out[, .formal := NULL]
      }
      # `transfer` HERE IS THE DISCOUNTED AMOUNT by default, and a few lines
      # up the minor-to-minor path deliberately uses the UNDISCOUNTED one.
      #
      # This path CONSERVES by default: `def_pcv * .rate` is added to the new
      # class and the same `def_pcv * .rate` is taken out of the old one, so
      # the votes a defector fails to carry are implicitly left with their
      # old party -- a new Nationals candidate inherits them.
      #
      # AUSPOL_DEFECT_CONSERVE (default "1", reproducing the above exactly):
      # "0" removes the FULL `def_pcv`, matching the minor-to-minor path's
      # own non-conserving treatment. Pre-registered 2026-09-17:
      # docs/plans/prereg-major-defector-conserve-2026-09-17.md. Only reaches
      # base_pred (the six harnesses pass major_discount; fit_xgb_primary_v6.R
      # never does, so this whole branch is unreached in the xgb layer
      # regardless of this switch -- verified, not assumed, before writing
      # this comment).
      .conserve <- identical(Sys.getenv("AUSPOL_DEFECT_CONSERVE", "1"), "1")
      out[, .transfer_amt := if (.conserve) def_pcv * .rate else def_pcv]
      out[is.na(own_prev_pcv) & !party %in% MAJ & !is.na(def_pcv),
          `:=`(own_prev_pcv = cls_pcv + def_pcv * .rate,
               prev_party   = def_party,
               transfer     = .transfer_amt)]
      out[, .transfer_amt := NULL]
      if (.defstate_on()) {
        # AUSPOL_DEFECTOR_STATE: a major-party candidate of ANOTHER seat of this jurisdiction who now
        # stands non-major here (Bowler, D'Orazio). R/defector_state.R holds the guards; every
        # match, refusal and removal is printed.
        xm <- .defector_cross_seat_cases(PREVT, NOWT, election_to, pooled, MAJ)
        rf <- attr(xm, "refused")
        if (!is.null(rf) && nrow(rf))
          cat(sprintf("DFS2! %s -> %s: %d cross-seat match(es) REFUSED: %s\n", election_from, election_to, nrow(rf),
                      paste(sprintf("%s [%s]", rf$person, rf$why), collapse = "; ")))
        if (nrow(xm)) {
          ix <- match(paste(out$.s, out$.k), paste(xm$.s_new, xm$.k))
          rate_x <- rep(major_discount, nrow(xm))
          if (!is.null(loser_discount) && is.finite(loser_discount)) rate_x[xm$was_mp %in% FALSE] <- loser_discount
          ok <- which(!is.na(ix) & is.na(out$own_prev_pcv) & !out$party %in% MAJ & is.na(out$def_pcv) &
                        out$party == xm$party_new[ix])
          if (length(ok)) {
            if (!"own_prev_source" %in% names(out)) out[, own_prev_source := NA_character_]
            carried <- xm$prior_pcv[ix[ok]] * rate_x[ix[ok]]
            # the carried vote is the new seat's own, and its old class in THIS seat did not lose it:
            # no transfer from this seat (the old seat's class gives it up, below)
            data.table::set(out, i = ok, j = "own_prev_pcv", value = out$cls_pcv[ok] + carried)
            data.table::set(out, i = ok, j = "prev_party", value = rep(NA_character_, length(ok)))
            data.table::set(out, i = ok, j = "transfer", value = rep(NA_real_, length(ok)))
            data.table::set(out, i = ok, j = "own_prev_source", value = rep("cross_seat", length(ok)))
            rm_rows <- list()
            for (jj in seq_along(ok)) {
              xr <- xm[ix[ok[jj]]]
              so <- NOWT$seat[normalise_seat(NOWT$seat) %in% c(xr$.s_old, if (xr$.s_old %in% names(rn)) unname(rn[xr$.s_old]))]
              amt <- if (.conserve) carried[jj] else xr$prior_pcv
              act <- "no removal (old seat not contested at the target election)"
              if (length(so)) {
                so <- so[1L]
                if (any(out$seat == so & out$party == xr$party_new)) {
                  act <- sprintf("no removal (a %s row already exists in %s)", xr$party_new, so)
                } else {
                  rm_rows[[length(rm_rows) + 1L]] <- data.table::data.table(
                    seat = so, party = xr$party_new, own_prev_pcv = NA_real_, prev_party = xr$party_old,
                    transfer = amt, own_prev_source = "cross_seat_removal")
                  act <- sprintf("%.1f removed from %s %s", amt, so, xr$party_old)
                }
              }
              cat(sprintf("DFS2 %s -> %s: %s %s %s %.1f%% (%s) -> %s %s %s: carry rate %.3f, %.1f carried onto class base %.1f; %s\n",
                          election_from, election_to, xr$person, xr$seat_old, xr$party_old, xr$prior_pcv,
                          if (isTRUE(xr$was_mp)) "sitting" else "not sitting", xr$seat_new, xr$party_new,
                          sprintf("(actual %.1f)", xr$target_pcv), rate_x[ix[ok[jj]]], carried[jj],
                          out$cls_pcv[ok[jj]], act))
            }
            if (length(rm_rows)) .defstate_removals <- data.table::rbindlist(rm_rows)
          }
        }
      }
      out[, .rate := NULL]
      out[, c("def_pcv", "def_party", "def_was_mp", "cls_pcv") := NULL]
    }
  }
  # CROSS-SEAT / CROSS-JURISDICTION PERSONAL VOTE (AUSPOL_CROSS_SEAT_VOTE, default
  # "1", shipped 2026-10-06 after its prereg; R/cross_seat_vote.R). A class leader still without an own
  # vote after every same-seat mechanism above is credited carry x their best
  # earlier NON-MAJOR result anywhere (other seat, state vs federal, skipped
  # cycle, by-election), time-forward and person-matched.
  if (identical(Sys.getenv("AUSPOL_CROSS_SEAT_VOTE", "1"), "1")) {
    out <- .apply_cross_seat_credit(out, NOWT, PREVT, C, election_from, election_to)
  }
  # THE VOTE MOVES WITH THE PERSON. `transfer` is how much of the prior class's
  # seat base this candidate's own vote was, and `prev_party` which class held
  # it. A caller that substitutes `own_prev_pcv` into the new class MUST also
  # take `transfer` out of `prev_party` -- see remove_transferred_votes().
  # Before 2026-09-06 nothing did: Stuart Bonds' 21.6% as One Nation in Hunter
  # 2019 became his IND base for 2022 AND stayed in the ONP class (24.3 + 17.6
  # into the simulator for one vote); Bob Katter's 46.7% as IND in Kennedy
  # 2010 did the same into OTH_RIGHT for 2013. NA when nothing moves.
  if (!"transfer" %in% names(out)) out[, transfer := NA_real_]
  out[!is.na(own_prev_pcv) & is.na(transfer), transfer := .own_prev_pcv_full]
  # A BY-ELECTION RESTANDER KEEPS THAT RESULT (AUSPOL_BYELECTION_PERSON, default "1" since 23 Nov 2026; "0" = nothing happens here;
  # docs/plans/prereg-byelection-person-2026-11-22.md). Without it the substitution of this function's value into
  # the class cell overwrites the by-election half blend with the person's PREVIOUS GENERAL ELECTION vote (Murray
  # nsw2019: Dalton 31.5 at the by-election, 4.18 used, 38.8 polled). Before the conserve block, so a transfer set
  # here is conserved like any other.
  .bp_mode <- Sys.getenv("AUSPOL_BYELECTION_PERSON", "1"); if (!nzchar(.bp_mode)) .bp_mode <- "1"
  if (!.bp_mode %in% c("0", "1")) stop("AUSPOL_BYELECTION_PERSON must be \"0\" or \"1\", not \"", .bp_mode, "\"", call. = FALSE)
  .bp_prior <- Sys.getenv("AUSPOL_BYELECTION_PRIOR", "blend")   # same default as published_flags.R ships
  if (identical(.bp_mode, "1") && .bp_prior %in% c("1", "blend")) {
    out <- .byelection_person_apply(out, election_from, election_to, weight = if (identical(.bp_prior, "blend")) 0.5 else 1,
                                    kf = kf, rn = rn)
  }
  # MINOR-TO-MINOR CONSERVE (AUSPOL_MINOR_DEFECT_CONSERVE=1): the origin
  # class keeps a fitted share of the defector's own prior vote instead of
  # losing all of it. Fitted leave-target-out inside this function so every
  # caller (six harnesses, fit_seats_full.R) gets it without a new argument.
  if (identical(Sys.getenv("AUSPOL_MINOR_DEFECT_CONSERVE", "1"), "1")) {
    .mm <- !is.na(out$own_prev_pcv) & !is.na(out$prev_party) & !out$prev_party %in% MAJ &
           !out$party %in% MAJ & out$prev_party != out$party & is.finite(out$transfer)
    if (any(.mm)) {
      .conserve_shrink_k()   # a bad K stops the run here, outside the tryCatch that would turn conserve off
      .fc <- tryCatch(fit_minor_defector_conserve(election_to, corpus = C),
                      error = function(e) { cat(sprintf("PPV1! minor-to-minor conserve fit FAILED, full transfer kept: %s\n", conditionMessage(e))); NULL })
      if (!is.null(.fc) && !is.null(.fc$frac) && is.finite(.fc$frac)) {
        out[.mm, transfer := transfer * (1 - .fc$frac)]
        cat(sprintf("PPV1 minor-to-minor conserve: origin keeps %.2f of the defector's vote (n=%d%s, target excluded), %d row(s)\n", .fc$frac, .fc$n,
                    if (!is.null(.fc$w)) sprintf(", median %.2f shrunk by w=%.2f", .fc$raw, .fc$w) else "", sum(.mm)))
      } else if (!is.null(.fc)) cat(sprintf("PPV1! minor-to-minor conserve: only %d case(s) to fit from (need 1, or 8 with AUSPOL_CONSERVE_SHRINK_K=off) -- full transfer kept\n", .fc$n))
    }
  }
  out[is.na(prev_party) | prev_party == party, `:=`(transfer = NA_real_, prev_party = NA_character_)]
  out[, .own_prev_pcv_full := NULL]
  keep <- c("seat", "party", "own_prev_pcv", "prev_party", "transfer",
            if ("own_prev_source" %in% names(out)) "own_prev_source")
  res <- out[, ..keep]
  if (!is.null(.defstate_removals) && nrow(.defstate_removals)) {
    # rows whose only job is remove_transferred_votes(): own_prev_pcv NA, so nothing substitutes
    res <- rbind(res, .defstate_removals[, ..keep], fill = TRUE)
  }
  res
}

#' Substitute a returning candidate's own previous vote into a class base
#'
#' The one shared implementation of every harness's `.own_x()` (six backtest
#' harnesses and `fit_seats_full.R`). For class `p`, a seat whose `own_prev` row has
#' a finite `own_prev_pcv` takes that value IN PLACE of the class base `x`, except
#' that a row marked `own_prev_source == "cross_seat"` (the
#' `AUSPOL_CROSS_SEAT_VOTE` credit for a person who earned a vote in another
#' seat or jurisdiction) may only RAISE the base: the result is
#' `max(x, own_prev_pcv)`. A person arriving from elsewhere adds to what the class
#' already had in this seat; replacing a stronger own-history base with the smaller
#' credit lowered Stuart (sa2022 IND 25.0 to 18.2, actual 48.5) and Baldivis (wa2017).
#' Without an `own_prev_source` column (switch off) this is exactly the old
#' wholesale replacement.
#'
#' @param own_prev [personal_prior_vote()]'s output, or `NULL`.
#' @param p Party class.
#' @param seats Seat names, aligned with `x`.
#' @param x Numeric class base for `seats`, in the same units as `own_prev_pcv`.
#' @return `x` with the substitutions applied.
#' @export
own_prev_substitute <- function(own_prev, p, seats, x) {
  if (is.null(own_prev)) return(x)
  ov <- own_prev[own_prev$party == p, ]
  if (!nrow(ov)) return(x)
  v <- stats::setNames(ov$own_prev_pcv, ov$seat)[seats]
  out <- x
  hit <- !is.na(v)
  new <- unname(v[hit])
  if ("own_prev_source" %in% names(ov)) {
    cs <- stats::setNames(ov$own_prev_source, ov$seat)[seats][hit] %in% "cross_seat"
    old <- x[hit]
    new[cs] <- ifelse(is.na(old[cs]), new[cs], pmax(old[cs], new[cs]))
  }
  out[hit] <- new
  out
}

#' Take a transferred personal vote OUT of the class it came from
#'
#' Companion to [personal_prior_vote()]. That function reports, per seat and
#' class, the leading candidate's own prior vote under whatever label they
#' stood under last time (`own_prev_pcv`), and which class that was
#' (`prev_party`) with the amount moved (`transfer`). Callers substitute
#' `own_prev_pcv` into the new class's seat base; this function does the
#' other half and subtracts `transfer` from `prev_party`'s seat base in the
#' same seat, floored at zero. Without it one vote is counted twice.
#'
#' @param mat Numeric matrix, seats in rows (named) and party classes in
#'   columns (named): the prior-election seat base the simulator starts from.
#' @param own_prev The table from [personal_prior_vote()], or `NULL` (returns
#'   `mat` unchanged).
#' @return `mat` with the transfers removed. Seats or classes absent from
#'   `mat` are skipped, not an error: a class the target election does not
#'   field has no column to adjust.
#' @export
remove_transferred_votes <- function(mat, own_prev) {
  if (is.null(own_prev)) return(mat)
  op <- data.table::as.data.table(own_prev)
  if (!all(c("seat", "party", "prev_party", "transfer") %in% names(op))) {
    stop("own_prev must carry seat, party, prev_party and transfer; got ",
         paste(names(op), collapse = ", "), call. = FALSE)
  }
  mv <- op[!is.na(op$transfer) & !is.na(op$prev_party) & op$prev_party != op$party &
             is.finite(op$transfer) & op$transfer > 0]
  applied <- 0L; skipped <- character(0)
  for (i in seq_len(nrow(mv))) {
    s <- mv$seat[i]; from <- mv$prev_party[i]
    if (!s %in% rownames(mat) || !from %in% colnames(mat)) {
      # A class the target does not field is expected; a SEAT that does not
      # match is a naming fault and must be visible, so both are named.
      skipped <- c(skipped, sprintf("%s/%s", s, from)); next
    }
    mat[s, from] <- max(0, mat[s, from] - mv$transfer[i])
    applied <- applied + 1L
  }
  # COVERAGE, carried on the result so every caller can print it: this
  # function exists to stop one vote being counted twice, and a skip leaves
  # that double count in place for the seat.
  attr(mat, "transfers") <- list(applied = applied, skipped = skipped)
  mat
}

#' Fit the major-party defector's retention rate, pooled across every
#' jurisdiction, leave-one-target-out
#'
#' `personal_prior_vote(major_discount = ...)` needs one number: what fraction
#' of a sitting major-party MP's vote survives when they defect and re-contest
#' their own seat under a non-major label. Before this function, that number
#' was fitted ONCE, inline, in `backtest_candidate_fed.R` alone (federal pairs
#' only, leave-one-election-out) and the other five harnesses hardcoded
#' `0.282` -- a frozen snapshot of one federal run, never refreshed and never
#' pooling the non-federal cases sitting in the same corpus (Ward/Kiama,
#' Graham/Pilbara, Northe/Morwell, Masters/Vasse and others).
#' `docs/plans/harness-unification-2026-09-08.md` names this exact drift.
#'
#' This pools every jurisdiction via [all_election_pairs()] (the shared list
#' built for exactly this leave-one-out pattern) instead of federal's own
#' narrower same-region chain, and every caller now shares one fit instead of
#' five carrying a stale copy and one recomputing it. Reported over all 22
#' pairs pooled: 14 defector cases, median retention 0.302 (individual ratios
#' 0.13 to 0.86) -- close to, but not identical to, the federal-only 0.282
#' this replaces, because the federal-only fit is a narrower sample of the
#' same underlying population, not a different one.
#'
#' Median, not mean: with 14 points spanning 0.13-0.86, the mean (0.378) is
#' pulled up by the two long-tenure independents who kept their seats (Ward
#' 0.72, Graham 0.86) exactly as much as it should be, but a caller fitting a
#' FLOOR for the typical case is better served by the median, which is also
#' what the pre-existing federal fit already used.
#'
#' @param target_election The election being scored. Its own (seat, party)
#'   defector cases are excluded from the fit -- this is what keeps the fit
#'   leave-one-out rather than fitting the number on the data it will be
#'   scored against.
#' @param corpus Optional pre-read candidacy table; read from
#'   `output/candidacies.csv` when `NULL`.
#' @param min_n Minimum defector cases required to return a fit. Below this,
#'   `discount` is `NULL` -- the same "not enough data" guard the original
#'   federal-only fit used (`BF0d!`).
#' @param pairs Optional list of `list(election=, prev=)`, as returned by
#'   [all_election_pairs()]; that function's real 22-pair list is used when
#'   `NULL`. Exposed so tests can inject a small synthetic pair list instead
#'   of depending on the real corpus.
#' @param pooled Include major-party candidates who were NOT the sitting
#'   member. `NULL` reads `AUSPOL_DEFECT_POOLED` (`"1"` or `"2"` enable it).
#'   `FALSE` fits on sitting members alone, the pre-2026-09-09 behaviour.
#' @param min_prior Minimum prior vote, in points, for a case to enter the
#'   fit. Stops a retention RATIO being taken on a denominator too small to
#'   mean anything -- Preece (Schubert sa2026) went 2.1% to 21.7%, a ratio of
#'   10.14 that on its own made the losing group look unusable.
#' @return A list: `discount` (median retention ratio, or `NULL`),
#'   `discount_mp` and `discount_loser` (the same for prior sitting members
#'   and everyone else, for the two-rate arm), `n` (cases used), `cases` (the
#'   underlying data.table, for inspection).
#' @export
fit_defector_discount <- function(target_election, corpus = NULL, min_n = 5L, pairs = NULL,
                                  pooled = NULL, min_prior = 10) {
  # POOLED MODE (AUSPOL_DEFECT_POOLED=1), per
  # docs/plans/prereg-defector-pooling-2026-09-09.md. Default FALSE reproduces
  # the sitting-member-only rate exactly.
  #
  # Excluding losing candidates was justified in this file by a comment reading
  # "5 corpus cases, mean retention 2.32 and sd 4.38 -- noise". Both halves were
  # wrong: there are 13 such cases, and the mean is destroyed by ONE ratio taken
  # on a 2.1% denominator (Preece, Schubert sa2026, 2.1 -> 21.7). Their MEDIAN is
  # 0.142 -- about half a sitting member's 0.282, which is both usable and
  # intuitive. But the two groups are NOT separable (Wilcoxon p = 0.408), and
  # partial pooling puts weight 0.12 on the losing-candidate estimate, so the
  # data supports ONE rate for every defector rather than two or an exclusion.
  if (is.null(pooled)) pooled <- Sys.getenv("AUSPOL_DEFECT_POOLED", "2") %in% c("1", "2")
  C <- corpus
  if (is.null(C)) {
    f <- file.path("output", "candidacies.csv")
    if (!file.exists(f)) {
      stop("fit_defector_discount() needs output/candidacies.csv; run ",
           "scripts/build_candidacies.R", call. = FALSE)
    }
    C <- data.table::fread(f, showProgress = FALSE)
  }
  C <- data.table::as.data.table(C)
  MAJ <- c("ALP", "LNP", "NAT")
  kk <- function(d) match_key(surname_of(if ("surname" %in% names(d)) d$surname else NA_character_,
                                          if ("name" %in% names(d)) d$name else NA_character_),
                               given_of(if ("given" %in% names(d)) d$given else NA_character_,
                                        if ("name" %in% names(d)) d$name else NA_character_),
                               "person")
  rn <- seat_rename_map()
  .dstate <- .defstate_on()   # AUSPOL_DEFECTOR_STATE (R/defector_state.R), default OFF

  if (is.null(pairs)) pairs <- all_election_pairs()
  pairs <- fit_pairs_for(target_election, pairs)   # time-forward (plans/prereg-time-forward-constants-2026-09-28.md)

  ratios <- rbindlist(lapply(pairs, function(pr) {
    PREVT <- C[C$election == pr$prev]
    NOWT  <- C[C$election == pr$election]
    if (!nrow(PREVT) || !nrow(NOWT)) return(NULL)
    PREVT <- data.table::copy(PREVT)[, `:=`(.k = kk(.SD), .s = normalise_seat(seat))]
    NOWT  <- data.table::copy(NOWT)[,  `:=`(.k = kk(.SD), .s = normalise_seat(seat))]
    align_person_keys(NOWT, PREVT); align_person_keys(PREVT, NOWT)
    if (!"elected" %in% names(PREVT)) return(NULL)
    PREVT[, .s_renamed := .s]
    PREVT[.s %in% names(rn), .s_renamed := rn[.s]]
    # `elected %in% TRUE` is the exclusion the pooled arm removes. min_prior
    # stops a retention RATIO being computed on a denominator too small to
    # mean anything -- it removes exactly one case from each group.
    a <- PREVT[nzchar(.k) & party %in% MAJ & (pooled | elected %in% TRUE) & pcv >= min_prior,
               .(.s, .s_renamed, .k, prior_pcv = pcv, was_mp = elected %in% TRUE)][
                 , .SD[which.max(prior_pcv)], by = .(.s, .k)]
    # electorate size (formal votes in the old seat at the previous election), for AUSPOL_DEFECT_SIZE
    .fm <- PREVT[, list(formal = if ("votes" %in% names(PREVT)) sum(as.numeric(votes), na.rm = TRUE) else NA_real_), by = .s]
    a <- merge(a, .fm, by = ".s", all.x = TRUE)
    a <- unique(rbind(a[, .(.s, .k, prior_pcv, was_mp, formal)],
                      a[, .(.s = .s_renamed, .k, prior_pcv, was_mp, formal)]))
    b <- NOWT[nzchar(.k) & !party %in% MAJ, .(.s, .k, target_pcv = pcv)][
      , .SD[which.max(target_pcv)], by = .(.s, .k)]
    m <- merge(a, b, by = c(".s", ".k"))
    if (.dstate) {
      # AUSPOL_DEFECTOR_STATE: the same person in a DIFFERENT seat of the same jurisdiction is a
      # case too (Bowler, D'Orazio), under the same guards the application uses.
      xs <- .defector_cross_seat_cases(PREVT, NOWT, pr$election, pooled, MAJ, min_prior)
      if (nrow(xs)) m <- rbind(m, xs[, list(.s = .s_new, .k, prior_pcv, was_mp, target_pcv, formal = NA_real_)], fill = TRUE)
    }
    if (!nrow(m)) return(NULL)
    m[, .(pair = pr$election, ratio = target_pcv / prior_pcv, was_mp, formal,
          level = if (startsWith(pr$election, "fed")) "fed" else "state")]
  }), fill = TRUE)

  if (.dstate) min_n <- 1L   # no cliff: the shrinkage below decides how much a thin sample is believed
  if (is.null(ratios) || nrow(ratios) < min_n) {
    # ALWAYS the same four fields, even here -- a caller that reads
    # $discount_loser on a list that only sometimes has it is one `&&` away
    # from "argument is of length zero" on the exact call chain
    # fit_seats_full.R uses. Found 2026-09-09 by the review gate, reproduced
    # by running R, not just read: with these fields absent,
    # `is.finite(.fd$discount_loser)` was `logical(0)` and `TRUE && logical(0)`
    # threw rather than evaluating.
    return(list(discount = NULL, discount_mp = NULL, discount_loser = NULL,
                n = if (is.null(ratios)) 0L else nrow(ratios), cases = ratios))
  }
  .size <- .defect_size_slope(ratios, target_election)
  # TWO-RATE MODE (AUSPOL_DEFECT_POOLED=2),
  # docs/plans/prereg-defector-two-rate-2026-09-09.md. `discount` stays the
  # rate for prior sitting members; `discount_loser` is the losing group's own
  # median. Pooling them to one number over-predicted the losers who collapse
  # and breached South Australia's floor -- the outcome check the shrinkage
  # rule prescribes when a pooled value looks wrong.
  med <- function(x) if (length(x)) stats::median(x, na.rm = TRUE) else NA_real_
  mp <- med(ratios$ratio[ratios$was_mp %in% TRUE])
  by_level <- NULL
  # SITTING-MEMBER CARRY BY LEVEL (AUSPOL_DEFECT_BY_LEVEL, SHIPPED "2" = federal only; "1" both levels, refused),
  # docs/plans/prereg-defector-by-level-2026-10-05.md. A federal member who
  # leaves a major party keeps far less than a state one (2026-10-05, 18 cases:
  # federal mean 0.23, state 0.56; docs/reviews/defector-carry-2026-10-05.md).
  # Each level's median is partially pooled toward the all-level median,
  # w = tau^2 / (tau^2 + se^2), tau^2 the between-level variance net of noise:
  # with no separable gap (tau^2 <= 0) both levels get the pooled rate, so a
  # thin level degrades to the old behaviour rather than falling off a cliff.
  # Mode "2" (Amendment 1, Pete 2026-10-05): federal targets only; a state target
  # keeps the pooled rate, because the state rate was fitted from as few as 3
  # cases and the small-n se let it through almost unshrunk (Hillarys wa2017
  # 21.7 -> 43.9, actual 20.1).
  .dbl <- Sys.getenv("AUSPOL_DEFECT_BY_LEVEL", "2")   # SHIPPED 2026-10-05 (Amendment 1); "0" = one all-level median
  dst <- NULL
  disc_loser <- med(ratios$ratio[ratios$was_mp %in% FALSE])
  if (.dstate) {
    # AUSPOL_DEFECTOR_STATE: target-level median partially pooled toward the all-level median
    # with K pseudo-cases; no cliff, NULL only with no sitting-member case anywhere earlier.
    dst <- .defstate_rate(ratios, target_election)
    mp <- if (is.finite(dst$rate)) dst$rate else NA_real_
    loser_fallback <- !is.finite(disc_loser)   # no losing-candidate case earlier: the all-case median stands in, said in the log
    if (loser_fallback) disc_loser <- stats::median(ratios$ratio[is.finite(ratios$ratio)])
    cat(sprintf("DFS1 %s: sitting-member carry rate %s | level %s, n_level %d, n_pooled %d, level median %s, pooled median %s, w = n/(n+%d) = %.3f | %d case(s) in all (losers rate %.3f%s)\n",
                target_election, if (is.finite(mp)) sprintf("%.3f", mp) else "NONE (no earlier sitting-member case)",
                dst$level, dst$n_level, dst$n_pooled,
                if (is.finite(dst$level_median)) sprintf("%.3f", dst$level_median) else "NA",
                if (is.finite(dst$pooled)) sprintf("%.3f", dst$pooled) else "NA", as.integer(dst$K), dst$w,
                nrow(ratios), disc_loser, if (loser_fallback) ", all-case fallback: no earlier losing-candidate case" else ""))
  }
  # JURISDICTION POOLING (AUSPOL_POOL_BY_JURISDICTION=1, default "0" = the code below unchanged).
  # Each rate is each jurisdiction's median partially pooled toward the precision-weighted
  # mean of the jurisdiction medians (R/pool_hierarchical.R), so a jurisdiction with many
  # cases (NT, 2026-10-13) cannot set the rate for every other one. Federal is one of the
  # jurisdictions, so this supersedes the federal/state split of AUSPOL_DEFECT_BY_LEVEL.
  # Not applied under AUSPOL_DEFECTOR_STATE, which has its own pooling.
  .pbj <- pool_by_jurisdiction_on() && !.dstate
  if (.pbj) {
    tj <- jurisdiction_of(target_election)
    pj <- function(sel) {
      rr <- ratios[sel & is.finite(ratios$ratio)]
      pool_by_group(rr$ratio, jurisdiction_of(rr$pair), tj)
    }
    p_mp <- pj(ratios$was_mp %in% TRUE)
    p_lo <- pj(ratios$was_mp %in% FALSE)
    p_all <- pj(rep(TRUE, nrow(ratios)))
    cat(sprintf("DEF-J %s: sitting-member carry pooled by jurisdiction: %s (case median was %s)\n",
                target_election, .pool_summary(p_mp), format(mp, digits = 3)))
    cat(sprintf("DEF-J %s: losing-candidate rate pooled by jurisdiction: %s (case median was %s)\n",
                target_election, .pool_summary(p_lo), format(disc_loser, digits = 3)))
    return(list(discount       = if (is.finite(p_all$estimate)) p_all$estimate else med(ratios$ratio),
                discount_mp    = if (is.finite(p_mp$estimate)) p_mp$estimate else mp,
                discount_loser = if (is.finite(p_lo$estimate)) p_lo$estimate else disc_loser,
                n = nrow(ratios), cases = ratios, by_level = NULL,
                by_jurisdiction = list(mp = p_mp, loser = p_lo, all = p_all), size = .size))
  }
  if (!.dstate && .dbl %in% c("1", "2")) {
    R <- ratios[was_mp %in% TRUE & is.finite(ratio)]
    lv <- R[, list(est = stats::median(ratio), n = .N,
                   se = if (.N >= 2L) 1.2533 * stats::sd(ratio) / sqrt(.N) else Inf), by = level]
    tau2 <- if (nrow(lv) >= 2L) max(0, stats::var(lv$est) - mean(pmin(lv$se, 1e6)^2)) else 0
    lv[, w := ifelse(is.finite(se) & (tau2 + se^2) > 0, tau2 / (tau2 + se^2), 0)]   # 0/0 (no spread, no gap) -> pooled
    lv[, shrunk := mp + w * (est - mp)]
    by_level <- lv
    tl <- if (startsWith(target_election, "fed")) "fed" else "state"
    hit <- if (.dbl == "2" && tl == "state") mp else lv$shrunk[lv$level == tl]
    cat(sprintf("DEF-L %s: sitting-member carry by level (pooled median %.3f, tau2 %.4f): %s -> using %s %.3f\n",
                target_election, mp, tau2,
                paste(sprintf("%s est %.3f n=%d se %.3f w %.2f shrunk %.3f", lv$level, lv$est, lv$n, lv$se, lv$w, lv$shrunk),
                      collapse = "; "),
                if (.dbl == "2" && tl == "state") "state (mode 2: pooled)" else tl, if (length(hit)) hit else mp))
    if (length(hit) == 1L && is.finite(hit)) mp <- hit
  }
  if (.dstate) {
    # mp NA (only losing candidates earlier): the all-case median is the pooled estimate, said so
    if (!is.finite(mp)) { mp <- stats::median(ratios$ratio[is.finite(ratios$ratio)])
      cat(sprintf("DFS1! %s: no sitting-member case; all-case median %.3f used for members\n", target_election, mp)) }
    return(list(discount = med(ratios$ratio), discount_mp = mp, discount_loser = disc_loser,
                n = nrow(ratios), cases = ratios, by_level = NULL, defector_state = dst, size = .size))
  }
  list(discount       = med(ratios$ratio),
       discount_mp    = mp,
       discount_loser = med(ratios$ratio[ratios$was_mp %in% FALSE]),
       n = nrow(ratios), cases = ratios, by_level = by_level, size = .size)
}

# AUSPOL_DEFECT_SIZE (default "0" = off; docs/reviews/defector-overcarry-2026-10-14.md): a sitting member's
# carry falls with electorate size. Fitted on the EARLIER sitting-member cases in `ratios` (already
# time-forward): log(retention) ~ log(formal votes in the old seat), centred on the cases' median log size.
# Shrunk toward a flat rate (slope 0) by positive-part James-Stein, w = max(0, 1 - se^2 / b^2): a slope
# no bigger than its own standard error contributes nothing, a well-measured one almost all of itself.
# Fewer than 4 usable cases gives slope 0 (the flat rate) rather than a fit on noise.
#' @noRd
.defect_size_on <- function() identical(Sys.getenv("AUSPOL_DEFECT_SIZE", "0"), "1")
#' @noRd
.defect_size_slope <- function(ratios, target_election) {
  none <- list(slope = 0, center = NA_real_, raw = NA_real_, se = NA_real_, w = 0, n = 0L)
  if (!.defect_size_on()) return(none)
  if (is.null(ratios) || !"formal" %in% names(ratios)) {
    cat(sprintf("DSZ1! %s: no case table with electorate size; flat carry kept\n", target_election)); return(none) }
  R <- ratios[ratios$was_mp %in% TRUE & is.finite(ratios$ratio) & ratios$ratio > 0 &
                is.finite(ratios$formal) & ratios$formal > 0]
  if (nrow(R) < 4L) {
    cat(sprintf("DSZ1! %s: %d earlier sitting-member case(s) with a size; flat carry kept\n", target_election, nrow(R)))
    return(modifyList(none, list(n = nrow(R))))
  }
  ctr <- stats::median(log(R$formal))
  x <- log(R$formal) - ctr; y <- log(R$ratio)
  f <- stats::lm(y ~ x)
  b <- unname(stats::coef(f)[2]); se <- unname(sqrt(diag(stats::vcov(f)))[2])
  w <- if (is.finite(b) && is.finite(se) && b != 0) max(0, 1 - se^2 / b^2) else 0
  cat(sprintf("DSZ1 %s: carry-vs-size slope %.3f (se %.3f, n=%d) shrunk x%.2f -> %.3f per log formal vote; centre %.0f formal votes\n",
              target_election, b, se, nrow(R), w, w * b, exp(ctr)))
  # The slope is only evidence inside the sizes it was fitted on: the first screen (2026-10-14) applied a
  # slope fitted on 10k+ seats to 4.5k-vote NT seats, tripling the carry (nt2016 log loss +0.30).
  list(slope = w * b, center = ctr, raw = b, se = se, w = w, n = nrow(R),
       lo = min(log(R$formal)), hi = max(log(R$formal)))
}

#' The vote share a sitting non-major member typically holds at their next election
#'
#' A NON-MAJOR by-election winner (Oakeshott, Lyne 2008; Donato, Orange 2016;
#' McGirr, Wagga Wagga 2018) is the sitting member at the next general election
#' but has no general-election vote of their own, so [personal_prior_vote()]
#' gave them nothing and the model predicted 7.7, 20.9 and 25.5 against 47.8,
#' 56.2 and 46.1. Their by-election share is a poor stand-in (crowded fields,
#' absent majors: 23.8 -> 49.2 in Orange, 63.8 -> 47.2 in Lyne). Pete chose
#' (2026-10-05) to credit the level sitting non-major members typically hold:
#' the median next-election share of every member elected in a non-major class
#' (IND, OTH, OTH_RIGHT, ONP) who stood again in the same seat, time-forward.
#' Measured on the five winners: RMSE 24.1 (nothing) -> 6.9 (this level), against
#' 16.5 for the by-election share; a federal/state split was not separable
#' (docs/reviews/byelection-level-2026-10-05.md).
#'
#' @param target_election Election being predicted; only pairs strictly before
#'   it are used ([fit_pairs_for()]).
#' @param corpus Optional candidacy table; `output/candidacies.csv` when `NULL`.
#' @param pairs Optional pair list, as from [all_election_pairs()].
#' @return A list: `level` (median next-election share, or `NA` with no cases),
#'   `n`, `cases`.
#' @export
fit_sitting_minor_level <- function(target_election, corpus = NULL, pairs = NULL) {
  C <- corpus
  if (is.null(C)) C <- data.table::fread(file.path("output", "candidacies.csv"), showProgress = FALSE)
  C <- data.table::as.data.table(C)
  NONMAJ <- c("IND", "OTH", "OTH_RIGHT", "ONP")
  kk <- function(d) match_key(surname_of(if ("surname" %in% names(d)) d$surname else NA_character_, d$name),
                               given_of(if ("given" %in% names(d)) d$given else NA_character_, d$name), "person")
  rn <- seat_rename_map()
  if (is.null(pairs)) pairs <- all_election_pairs()
  pairs <- fit_pairs_for(target_election, pairs)
  cases <- data.table::rbindlist(lapply(pairs, function(pr) {
    P <- C[C$election == pr$prev]; N <- C[C$election == pr$election]
    if (!nrow(P) || !nrow(N) || !"elected" %in% names(P)) return(NULL)
    P <- data.table::copy(P)
    P[, `:=`(.k = kk(.SD), .s = normalise_seat(seat))]
    N <- data.table::copy(N)[, `:=`(.k = kk(.SD), .s = normalise_seat(seat))]
    align_person_keys(N, P); align_person_keys(P, N)   # per pair, over the full election tables
    P <- P[P$elected %in% TRUE & P$party %in% NONMAJ]
    if (!nrow(P)) return(NULL)
    P[, .s2 := ifelse(.s %in% names(rn), unname(rn[.s]), .s)]
    a <- unique(rbind(P[nzchar(.k), list(.s, .k, prior_pcv = pcv)], P[nzchar(.k), list(.s = .s2, .k, prior_pcv = pcv)]))
    b <- N[nzchar(.k), list(next_pcv = max(pcv)), by = list(.s, .k)]
    m <- merge(a, b, by = c(".s", ".k"))
    if (!nrow(m)) return(NULL)
    m[, pair := pr$election][]
  }), fill = TRUE)
  if (is.null(cases) || !nrow(cases)) return(list(level = NA_real_, n = 0L, cases = cases))
  cases <- unique(cases, by = c("pair", ".k", ".s"))
  if (pool_by_jurisdiction_on()) {   # AUSPOL_POOL_BY_JURISDICTION=1, R/pool_hierarchical.R
    p <- pool_by_group(cases$next_pcv, jurisdiction_of(cases$pair), jurisdiction_of(target_election))
    cat(sprintf("SMJ  %s sitting non-major level pooled by jurisdiction: %s\n", target_election, .pool_summary(p)))
    return(list(level = p$estimate, n = nrow(cases), cases = cases, by_jurisdiction = p))
  }
  list(level = stats::median(cases$next_pcv), n = nrow(cases), cases = cases)
}

#' Fit the minor-to-minor defector discount, leave-target-out
#'
#' Same shape as [[fit_defector_discount]] but for a candidate who switched
#' between two NON-major parties (Stephen Andrew, ONP -> KAP, Mirani
#' qld2024) rather than out of a major one. Sized separately, not folded
#' into the major-party rate: the two groups' retention scales differ
#' (major-party sitting-MP median ~0.28-0.29, non-member ~0.142; this one's
#' median is 0.3255 on 18 corpus cases), so sharing a rate risks being wrong
#' for both. docs/reviews/minor-to-minor-defector-2026-09-16.md.
#'
#' `min_prior = 10` matches [[fit_defector_discount]]'s own floor -- a
#' retention RATIO on a denominator that small is mostly noise, the same
#' reason that function excludes them. No caller overrides it.
#'
#' **The sizing writeup and this default disagree, and the default wins.**
#' The "49% retention, p = 0.0003" figure quoted in the review and previously
#' in this docstring is a GEOMETRIC MEAN at `min_prior = 5` (34 cases,
#' geometric mean 0.50, t-test on log-ratio p = 0.00035). This function
#' returns a MEDIAN at `min_prior = 10`, which is 0.3255 -- a defector keeps
#' a third of their vote here, not half. Both differences run the same way,
#' so the shipped discount is harsher than the evidence that motivated it.
#' The harnesses measured the shipped value, so no published number is wrong;
#' what was wrong was a docstring citing evidence for a value the code does
#' not use. Verified by running the function 2026-09-16 after the review gate
#' queried the wording. Whether 0.33 or 0.50 forecasts better is a constants
#' question for a pre-registered grid.
#'
#' @param target_election The election being scored. Its own (seat, party)
#'   defector cases are excluded from the fit -- leave-one-out, same as
#'   [[fit_defector_discount]].
#' @param corpus Optional pre-read candidacy table; read from
#'   `output/candidacies.csv` when `NULL`.
#' @param min_n Minimum defector cases required to return a fit. Below this,
#'   `discount` is `NULL`.
#' @param pairs Optional list of `list(election=, prev=)`, as returned by
#'   [all_election_pairs()]; that function's real pair list is used when
#'   `NULL`.
#' @param min_prior Minimum prior vote, in points, for a case to enter the
#'   fit -- excludes a ratio taken on a denominator too small to mean
#'   anything.
#' @param agg `"median"` (default, what ships) or `"geomean"`. Added
#'   2026-09-17 for `docs/plans/prereg-minor-defector-rate-2026-09-17.md`,
#'   the pre-registered grid deciding whether `min_prior` and/or this
#'   statistic should change from the shipped `min_prior=10`/median. No
#'   caller other than that grid sets it away from the default.
#' @return A list: `discount` (median or geometric mean of the per-case
#'   retention ratios per `agg`, or `NULL` below `min_n`), `n` (cases used),
#'   `cases` (the underlying data.table). Called it a "median geometric"
#'   ratio until 2026-09-16, which read as a geometric mean and is a
#'   different statistic; the median is transform-invariant, so there was
#'   nothing geometric about it before `agg` existed.
#' @export
fit_minor_defector_discount <- function(target_election, corpus = NULL, min_n = 5L,
                                        pairs = NULL, min_prior = 10,
                                        agg = c("median", "geomean")) {
  agg <- match.arg(agg)
  C <- corpus
  if (is.null(C)) {
    f <- file.path("output", "candidacies.csv")
    if (!file.exists(f)) {
      stop("fit_minor_defector_discount() needs output/candidacies.csv; run ",
           "scripts/build_candidacies.R", call. = FALSE)
    }
    C <- data.table::fread(f, showProgress = FALSE)
  }
  C <- data.table::as.data.table(C)
  MAJ <- c("ALP", "LNP", "NAT")
  kk <- function(d) match_key(surname_of(if ("surname" %in% names(d)) d$surname else NA_character_,
                                          if ("name" %in% names(d)) d$name else NA_character_),
                               given_of(if ("given" %in% names(d)) d$given else NA_character_,
                                        if ("name" %in% names(d)) d$name else NA_character_),
                               "person")
  if (is.null(pairs)) pairs <- all_election_pairs()
  pairs <- fit_pairs_for(target_election, pairs)   # time-forward (plans/prereg-time-forward-constants-2026-09-28.md)

  ratios <- rbindlist(lapply(pairs, function(pr) {
    PREVT <- C[C$election == pr$prev]
    NOWT  <- C[C$election == pr$election]
    if (!nrow(PREVT) || !nrow(NOWT)) return(NULL)
    PREVT <- data.table::copy(PREVT)[, `:=`(.k = kk(.SD), .s = normalise_seat(seat))]
    NOWT  <- data.table::copy(NOWT)[,  `:=`(.k = kk(.SD), .s = normalise_seat(seat))]
    align_person_keys(NOWT, PREVT); align_person_keys(PREVT, NOWT)
    if (!"elected" %in% names(PREVT)) return(NULL)
    a <- PREVT[nzchar(.k) & !party %in% MAJ & pcv >= min_prior,
               .(.s, .k, prior_pcv = pcv, prior_party = party, was_mp = elected %in% TRUE)][
                 , .SD[which.max(prior_pcv)], by = .(.s, .k)]
    b <- NOWT[nzchar(.k) & !party %in% MAJ, .(.s, .k, target_pcv = pcv, party)][
      , .SD[which.max(target_pcv)], by = .(.s, .k)]
    m <- merge(a, b, by = c(".s", ".k"))
    m <- m[prior_party != party]
    if (!nrow(m)) return(NULL)
    m[, .(pair = pr$election, ratio = target_pcv / prior_pcv, was_mp)]
  }), fill = TRUE)

  if (is.null(ratios) || nrow(ratios) < min_n) {
    return(list(discount = NULL, discount_mp = NULL, discount_loser = NULL,
                n = if (is.null(ratios)) 0L else nrow(ratios), cases = ratios))
  }
  agg_fn <- function(x) if (!length(x)) NA_real_ else
    if (agg == "geomean") exp(mean(log(x), na.rm = TRUE)) else stats::median(x, na.rm = TRUE)
  # SITTING vs NON-SITTING, same split [[fit_defector_discount]] already uses
  # for major-party defectors -- found 2026-09-17 tracing why Murray, Orange
  # and Barwon's real Shooters-Fishers-and-Farmers-to-Independent sitting
  # members (retention 108-136%) were badly under-predicted by the single
  # pooled rate this function used to return. Of 18 corpus cases, 5 are
  # sitting members at the time of the switch (median retention 1.08) and 13
  # are not (median 0.276) -- a 4x gap, same shape as major-party defectors'
  # 0.28-0.29 (sitting) vs 0.142 (losing). `discount` stays the POOLED rate
  # for a caller not using the two-rate mode, byte-identical to before this
  # split. docs/reviews/minor-defector-two-rate-2026-09-17.md.
  # AUSPOL_POOL_BY_JURISDICTION=1 (median mode only): each rate is the target
  # jurisdiction's median partially pooled across jurisdictions (R/pool_hierarchical.R).
  if (pool_by_jurisdiction_on() && agg != "geomean") {
    tj <- jurisdiction_of(target_election)
    pj <- function(sel) {
      rr <- ratios[sel & is.finite(ratios$ratio)]
      p <- pool_by_group(rr$ratio, jurisdiction_of(rr$pair), tj)
      cat(sprintf("MDJ  %s minor defector rate pooled by jurisdiction: %s\n", target_election, .pool_summary(p)))
      p$estimate
    }
    return(list(discount       = pj(rep(TRUE, nrow(ratios))),
                discount_mp    = pj(ratios$was_mp %in% TRUE),
                discount_loser = pj(ratios$was_mp %in% FALSE),
                n = nrow(ratios), cases = ratios))
  }
  list(discount        = agg_fn(ratios$ratio),
       discount_mp     = agg_fn(ratios$ratio[ratios$was_mp %in% TRUE]),
       discount_loser  = agg_fn(ratios$ratio[ratios$was_mp %in% FALSE]),
       n = nrow(ratios), cases = ratios)
}

#' Keep the re-entry prior from overwriting a more-informed personal-vote floor
#'
#' `docs/plans/prereg-reentry-personal-vote-priority-2026-09-08.md`. Every
#' harness applies `apply_reentry_prior()`'s fill to `shares` "on the
#' post-swing projection" -- unconditionally, even for a cell
#' [personal_prior_vote()] (with `major_discount` set) already informed with
#' an identity-matched floor. Gareth Ward's Kiama (LNP 53.6% -> IND, real
#' result 38.8%) is the case: the generic re-entry GLM predicts IND at 13.1%,
#' discarding the defector's own 15.1% floor -- close in magnitude here, but
#' the mechanism is the wrong one to have the last word on a cell it has no
#' identity-specific information about. Pilbara wa2001 (Larry Graham, ALP ->
#' IND) is the same shape.
#'
#' This is a filter on the WRITE, not a change to either mechanism: both
#' keep computing what they already compute, and only the collision at
#' write time changes. A no-op whenever `own_prev` is `NULL` (i.e.
#' `AUSPOL_DEFECT_DISCOUNT` off) or carries no matching cell.
#'
#' @param reentry_cells A `data.frame`/`data.table` with `seat` and `party`
#'   columns -- the `"reentry"` attribute from [apply_reentry_prior()] (via
#'   [reentry_apply_harness()]), before it is written into `shares`.
#' @param own_prev [personal_prior_vote()]'s output, or `NULL`.
#' @return `reentry_cells` with any row matching an `own_prev` (seat, party)
#'   pair removed.
#' @export
protect_personal_vote_cells <- function(reentry_cells, own_prev) {
  if (is.null(reentry_cells) || !nrow(reentry_cells)) return(reentry_cells)
  if (is.null(own_prev) || !nrow(own_prev)) return(reentry_cells)
  op <- data.table::as.data.table(own_prev)
  op <- op[!is.na(op$own_prev_pcv)]
  if (!nrow(op)) return(reentry_cells)
  rc <- data.table::as.data.table(reentry_cells)
  key <- paste(op$seat, op$party)
  rc[!paste(rc$seat, rc$party) %in% key]
}

# ---- A DEPARTED DEFECTOR'S VOTE GOES HOME --------------------------------
# docs/plans/prereg-departed-origin-return-2026-09-18.md. Morwell vic2022:
# Russell Northe (National 2014, IND 2018 at 19.6) retired; the Nationals
# rose from our 27.2 to 38.4. AUSPOL_HONOUR_DEPARTED decays his class and
# renormalisation spreads the released vote pro-rata; these functions send a
# fitted share of it back to the party he came from, which the candidacy
# corpus knows.

.corpus_or_load <- function(corpus, who) {
  if (!is.null(corpus)) return(data.table::as.data.table(corpus))
  f <- file.path("output", "candidacies.csv")
  if (!file.exists(f)) stop(who, "() needs output/candidacies.csv; run scripts/build_candidacies.R", call. = FALSE)
  data.table::fread(f, showProgress = FALSE)
}

#' Departed class leaders who earlier stood for a major party in the seat
#'
#' For the pair `election_from -> election_to`: every seat/class where the
#' class's leading candidate at `election_from` (non-major class, at least
#' `min_pcv` points) does not stand in that seat at `election_to` under any
#' label, and who at some election BEFORE `election_from` stood for a major
#' party in the same seat. That party is `origin`.
#'
#' @param election_from,election_to Election labels.
#' @param corpus Candidacy corpus; `output/candidacies.csv` when `NULL`.
#' @param min_pcv Minimum leader vote, in points, to count.
#' @return data.table: seat, party, origin, name, lead_pcv. Zero rows when
#'   nothing qualifies.
#' @export
departed_defectors <- function(election_from, election_to, corpus = NULL, min_pcv = 5) {
  C <- .corpus_or_load(corpus, "departed_defectors")
  MAJ <- c("ALP", "LNP", "NAT")
  kf <- function(d) match_key(surname_of(if ("surname" %in% names(d)) d$surname else NA_character_,
                                         if ("name" %in% names(d)) d$name else NA_character_),
                              given_of(if ("given" %in% names(d)) d$given else NA_character_,
                                       if ("name" %in% names(d)) d$name else NA_character_), "person")
  C <- data.table::copy(C)[, .k := kf(.SD), .SDcols = names(C)]
  dates <- election_dates()
  C[, .d := dates[election]]
  # ALIGN PER ELECTION PAIR (plus the earlier major-party history), never over the
  # whole corpus: a corpus-wide pass lets a LATER election change an earlier key.
  P0 <- data.table::copy(C[C$election == election_from])
  N0 <- data.table::copy(C[C$election == election_to])
  d_from <- dates[[election_from]]
  H0 <- data.table::copy(C[C$party %in% MAJ & C$.d < d_from & nzchar(C$.k)])
  if (nrow(P0) && nrow(N0)) {
    align_person_keys(N0, P0); align_person_keys(P0, N0)
    align_person_keys(H0, P0); align_person_keys(P0, H0)   # a stemless given borrows its same-seat namesake's stem
  }
  PREVT <- P0[!P0$party %in% MAJ & nzchar(P0$.k)]
  NOWT  <- N0
  empty <- data.table::data.table(seat = character(0), party = character(0), origin = character(0),
                                  name = character(0), lead_pcv = numeric(0))
  if (!nrow(PREVT) || !nrow(NOWT)) return(empty)
  lead <- PREVT[, .SD[which.max(pcv)], by = .(seat, party)][, .(seat, party, .k, name, lead_pcv = pcv)]
  lead <- lead[lead$lead_pcv >= min_pcv & lead$seat %in% NOWT$seat &
                 !paste(lead$seat, lead$.k) %in% paste(NOWT$seat, NOWT$.k)]
  if (!nrow(lead)) return(empty)
  H <- H0[, .(seat, .k, party, .d)]
  H <- H[order(-.d)][, .SD[1L], by = .(seat, .k)][, .(seat, .k, origin = party)]
  out <- merge(lead, H, by = c("seat", ".k"))
  out[, .(seat, party, origin, name, lead_pcv)]
}

#' Fit the share of a departed defector's vote that returns to their origin party
#'
#' Time-forward over the pairs dated before the target ([fit_pairs_for()]):
#' for each case from [departed_defectors()], `(origin party's actual vote at
#' election_to - origin_prev * statewide ratio) / lead_pcv`, clipped to
#' `[0, 1]`, then the median (`stat = "median"`) or mean (`"mean"`), shrunk
#' toward 0 (no vote goes home beyond the swing) by `n / (n + k)`, `k` =
#' `AUSPOL_DEPARTED_ORIGIN_SHRINK_K` (default 3). The fit was leave-target-out
#' until 2026-10-24, so it learned from later elections, and it refused below
#' 5 cases rather than shrinking. docs/plans/prereg-departed-origin-tf-2026-10-24.md.
#'
#' @param target_election Election being forecast; only earlier pairs are used.
#' @param corpus,pairs As in [fit_defector_discount()].
#' @param stat `"median"` or `"mean"`.
#' @param min_n Fewer usable cases than this returns `frac = NULL`. Default 1:
#'   the shrinkage handles thin case counts.
#' @return list(frac, frac_raw, n, k, cases).
#' @export
fit_departed_origin_return <- function(target_election, corpus = NULL, pairs = NULL,
                                       stat = c("median", "mean"), min_n = 1L) {
  stat <- match.arg(stat)
  C <- .corpus_or_load(corpus, "fit_departed_origin_return")
  if (is.null(pairs)) pairs <- all_election_pairs()
  pairs <- fit_pairs_for(target_election, pairs)
  k <- as.numeric(Sys.getenv("AUSPOL_DEPARTED_ORIGIN_SHRINK_K", "3"))
  if (!is.finite(k) || k < 0) stop("AUSPOL_DEPARTED_ORIGIN_SHRINK_K must be a non-negative number", call. = FALSE)
  ST <- C[, .(v = sum(votes)), by = .(election, party)][, share := 100 * v / sum(v), by = election]
  seat_share <- function(el, s, p) { v <- C[C$election == el & C$seat == s & C$party == p, sum(pcv)]; if (length(v)) v else 0 }
  rows <- lapply(pairs, function(pr) {
    if (identical(pr$election, target_election)) return(NULL)
    d <- departed_defectors(pr$prev, pr$election, corpus = C)
    if (!nrow(d)) return(NULL)
    d[, pair := pr$election]
    d[, origin_prev := mapply(seat_share, pr$prev, seat, origin)]
    d[, origin_now  := mapply(seat_share, pr$election, seat, origin)]
    d[, ratio := mapply(function(p) { a <- ST[election == pr$election & party == p]$share
                                      b <- ST[election == pr$prev & party == p]$share
                                      if (length(a) && length(b) && b > 0) a / b else NA_real_ }, origin)]
    d[origin_now > 0 & is.finite(ratio)]
  })
  cases <- data.table::rbindlist(rows, fill = TRUE)
  if (!nrow(cases)) return(list(frac = NULL, n = 0L, cases = cases))
  cases[, frac := pmin(1, pmax(0, (origin_now - origin_prev * ratio) / lead_pcv))]
  n <- nrow(cases)
  if (n < min_n) return(list(frac = NULL, n = n, cases = cases))
  raw <- if (stat == "median") stats::median(cases$frac) else mean(cases$frac)
  list(frac = raw * n / (n + k), frac_raw = raw, n = n, k = k, cases = cases)
}

#' Move a departed defector's vote to their origin party in the prior matrix
#'
#' For each [departed_defectors()] case, `frac * lead_pcv` points move from
#' the departed class's column to the origin party's column, in the seat's
#' row of `mat` (rows seats, columns classes, in points). The class then
#' decays under the departed slope on what is left. Missing seat or column:
#' skipped and named in `attr(, "departed_origin")`.
#'
#' @param mat Prior share matrix, seats by classes.
#' @param election_from,election_to Election labels.
#' @param frac Share of the leader's vote to move, from
#'   [fit_departed_origin_return()]. `NULL` returns `mat` untouched.
#' @param corpus Candidacy corpus; `output/candidacies.csv` when `NULL`.
#' @return `mat` with attribute `departed_origin`: list(applied, skipped, cases).
#' @export
route_departed_origin <- function(mat, election_from, election_to, frac, corpus = NULL) {
  if (is.null(frac) || !is.finite(frac) || frac <= 0) return(mat)
  d <- departed_defectors(election_from, election_to, corpus = corpus)
  applied <- 0L; skipped <- character(0)
  for (i in seq_len(nrow(d))) {
    s <- d$seat[i]; from <- d$party[i]; to <- d$origin[i]
    if (!s %in% rownames(mat) || !from %in% colnames(mat) || !to %in% colnames(mat)) {
      skipped <- c(skipped, sprintf("%s/%s->%s", s, from, to)); next
    }
    amt <- min(frac * d$lead_pcv[i], mat[s, from])
    mat[s, from] <- mat[s, from] - amt
    mat[s, to]   <- mat[s, to] + amt
    applied <- applied + 1L
  }
  attr(mat, "departed_origin") <- list(applied = applied, skipped = skipped, cases = d)
  mat
}

# AUSPOL_CONSERVE_SHRINK_K: a positive number (shipped 3, 2026-10-16; unset means 3), or "off" for the
# old min_n cliff (NA here). Anything else stops, so a typo cannot silently mean "cliff" or switch the
# conserve step off.
.conserve_shrink_k <- function() {
  raw <- Sys.getenv("AUSPOL_CONSERVE_SHRINK_K", "3")
  if (!nzchar(raw) || identical(tolower(raw), "off")) return(NA_real_)
  k <- suppressWarnings(as.numeric(raw))
  if (!is.finite(k) || k <= 0)
    stop("AUSPOL_CONSERVE_SHRINK_K must be a positive number or unset, not \"", raw, "\"", call. = FALSE)
  k
}

#' Fit how much of a minor-to-minor defector's vote stays with the origin party
#'
#' Leave-target-out over every other pair. For each candidate who stood
#' for one minor class (GRN/ONP/OTH_RIGHT/OTH, at least `min_pcv` points)
#' and then for a different non-major class in the same seat, the share
#' of their own prior vote the ORIGIN class still received at the next
#' election beyond its statewide swing, clipped to `[0, 1]`; the median.
#' Measured 2026-09-19 on 26 cases: median 0.38, mean 0.55 (SE 0.12); the
#' shipped minor-to-minor path removed all of it (Mirani's One Nation kept
#' 11.9 where we gave 0.9). docs/plans/prereg-minor-defector-conserve-2026-09-19.md.
#'
#' @param target_election Pair excluded from the fit.
#' @param corpus,pairs As in [fit_defector_discount()].
#' @param min_pcv,min_n Minimum prior vote per case; minimum cases to fit
#'   (`min_n` is used only when `AUSPOL_CONSERVE_SHRINK_K="off"`).
#' @return list(frac, n, cases). By default (`AUSPOL_CONSERVE_SHRINK_K`, shipped 3)
#'   `frac` is the median times `w = n / (n + K)` at any `n >= 1`, and the list also
#'   carries `w` and the unshrunk median `raw`. With `"off"`, `frac` is NULL below `min_n`.
#' @export
fit_minor_defector_conserve <- function(target_election, corpus = NULL, pairs = NULL, min_pcv = 5, min_n = 8L) {
  C <- .corpus_or_load(corpus, "fit_minor_defector_conserve")
  MAJ <- c("ALP", "LNP", "NAT"); MINOR <- c("GRN", "ONP", "OTH_RIGHT", "OTH")
  kf <- function(d) match_key(surname_of(if ("surname" %in% names(d)) d$surname else NA_character_,
                                         if ("name" %in% names(d)) d$name else NA_character_),
                              given_of(if ("given" %in% names(d)) d$given else NA_character_,
                                       if ("name" %in% names(d)) d$name else NA_character_), "person")
  C <- data.table::copy(C)[, .k := kf(.SD), .SDcols = names(C)]
  if (is.null(pairs)) pairs <- all_election_pairs()
  # AUSPOL_CONSERVE_TF (2026-10-13; "0" = the shipped leave-target-out behaviour): "1" trains on elections dated
  # BEFORE the target only. The comment below said time-forward, but only the target itself was ever dropped,
  # so every later election trained the earlier targets (docs/reviews/pooled-fits-inventory-2026-10-13.md).
  if (!identical(Sys.getenv("AUSPOL_CONSERVE_TF", "1"), "0")) pairs <- fit_pairs_for(target_election, pairs)   # shipped "1" 2026-10-14
  ST <- C[, list(v = sum(votes, na.rm = TRUE)), by = list(election, party)][, share := 100 * v / sum(v), by = election]
  cs <- function(el, s, p) { v <- C[C$election == el & C$seat == s & C$party == p, sum(pcv, na.rm = TRUE)]; if (length(v)) v else 0 }
  rows <- data.table::rbindlist(lapply(pairs, function(pr) {
    if (identical(pr$election, target_election)) return(NULL)
    # Align within THIS pair only (time-forward: no other election's rows can move a key).
    P0 <- data.table::copy(C[C$election == pr$prev]); N0 <- data.table::copy(C[C$election == pr$election])
    if (!nrow(P0) || !nrow(N0)) return(NULL)
    align_person_keys(N0, P0); align_person_keys(P0, N0)
    a <- P0[P0$party %in% MINOR & P0$pcv >= min_pcv & nzchar(P0$.k), list(seat, .k, prev_party = party, prev_pcv = pcv)]
    b <- N0[!N0$party %in% MAJ & nzchar(N0$.k), list(seat, .k, party)]
    m <- merge(a, b, by = c("seat", ".k"))[prev_party != party]
    if (!nrow(m)) return(NULL)
    m[, origin_now := mapply(cs, pr$election, seat, prev_party)]
    m[, origin_cls_prev := mapply(cs, pr$prev, seat, prev_party)]
    m[, ratio := mapply(function(p) { a1 <- ST[ST$election == pr$election & ST$party == p]$share; b1 <- ST[ST$election == pr$prev & ST$party == p]$share
                                      if (length(a1) && length(b1) && b1 > 0) a1 / b1 else NA_real_ }, prev_party)]
    m[, pair := pr$election]
    m[is.finite(ratio)]
  }), fill = TRUE)
  if (!nrow(rows)) return(list(frac = NULL, n = 0L, cases = rows))
  rows[, kept := origin_now - (origin_cls_prev - prev_pcv) * ratio]
  rows[, frac := pmin(1, pmax(0, kept / prev_pcv))]
  # AUSPOL_CONSERVE_SHRINK_K (2026-10-16; "" = the min_n cliff): shrink the median toward 0 (the
  # no-conserve behaviour) by w = n / (n + K) instead of discarding it below min_n. Under time-forward
  # fitting the cliff dropped nsw2015's 7 cases (median 0.35) outright and believed fed2016's 8 (0.51)
  # outright; CLAUDE.md "Fit constants with SHRINKAGE, never a hard min_n cliff".
  k <- .conserve_shrink_k()
  if (!is.na(k)) {
    n <- nrow(rows); w <- n / (n + k)
    return(list(frac = w * stats::median(rows$frac), n = n, cases = rows, w = w, raw = stats::median(rows$frac)))
  }
  if (nrow(rows) < min_n) return(list(frac = NULL, n = nrow(rows), cases = rows))
  list(frac = stats::median(rows$frac), n = nrow(rows), cases = rows)
}
