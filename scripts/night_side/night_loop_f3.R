# ELECTION-NIGHT LOOP: poll the snapshot source every N seconds, run a cycle when a new snapshot appears.
#
#   Rscript scripts/night_loop.R --every=60 [--max-cycles=0] [--retries=3] [--stale-min=20] <the same flags as scripts/night_runner.R> [--upload-key=auspol/night/vic2026.json]
#       [--proj-sd=old|fitted]   (projection sd: old = the rehearsal table, default; fitted = scripts/fit_night_projection_sd.R)
#       [--booth-knn=h,k,size_w,types]   (lane F, the per-booth best guess; absent = night_cycle's default 10,1,10,2 (polling booths + vote types matched to similar booths), off turns it off; docs/plans/prereg-night-booth-guess-2026-11-28.md)
#       [--same-class=off|on] [--flow-pool=off|on] [--tcp-by-type=off|on] [--tcp-cand=on|off]   (lane B: B1-B3 off by
#        default; B1c --tcp-cand ON by default, --tcp-cand=off turns it off; docs/plans/prereg-night-lane-b-2026-11-27.md)
#
# A bad snapshot is archived (raw), logged, retried up to --retries times (it may be half written), then skipped
# until a NEWER one lands. The last good JSON is never touched by a failed cycle (night_publish_json writes a temp
# file and renames, only after the document reads back). The prior state and reference table are read once.
# Stop the loop with Ctrl+C (or --max-cycles=N for tests). One R process; with --upload-key it also runs scripts/night_publish_r2.sh (bash + wrangler) after each good cycle.
options(auspol.root = normalizePath("."))
# F3PKG_DIR: the capture copy of the package (default C:/night28/f3pkg; rebuilt from dev, scripts/night_side/f3pkg-patch/README.md)
suppressMessages({ library(data.table); devtools::load_all(Sys.getenv("F3PKG_DIR", "C:/night28/f3pkg"), quiet = TRUE) })
source("external/reference/benchmarks/vic2026-night/model_capture.R")
source("scripts/harness_defaults.R")   # the published configuration, as night_replay.R and the harnesses apply it
a <- commandArgs(trailingOnly = TRUE)
# SAME MODEL AS THE LIVE LOOP (2 Dec 2026): this side run must be the live run plus the capture hook, so its final three
# agree with the published seat odds. live_f3.sh (29 Nov) copied the live flags of that morning (take 8: --tcp-pair-cal=off,
# no NIGHT_FLOW_GROUP_FILE); the live loop has since moved to take 12 (scripts/night_side/launchers/live_take12.sh, 9:56am
# 2 Dec: --tcp-pair-cal=fitted, cross-seat flow pooling by upper-house region via NIGHT_FLOW_GROUP_FILE, and the VEC's
# three-candidate counts by voting centre via NIGHT_TCP_3CP_BOOTH). The launcher keeps running with the old flags, and each
# cycle is a fresh Rscript, so the live values are forced here. WHEN A NEW LIVE TAKE CHANGES A FLAG OR AN ENV VAR, CHANGE IT
# HERE TOO. The state file is the live loop's own copy (C:/night28/night-state-vic-2026.rds).
a <- c(a[!grepl("^--tcp-pair-cal=", a)], "--tcp-pair-cal=fitted")
Sys.setenv(NIGHT_FLOW_GROUP_FILE = "C:/dev/auspol/scripts/night_side/district-region-vic2026.csv",
           NIGHT_COUNTED_EXPECTED = "1", NIGHT_TCP_SEAT_TOTALS = "C:/night28/tcpcheck/tcp-seat-totals.json",
           NIGHT_TCP_3CP_BOOTH = "1", NIGHT_TCP_3CP_BOOTH_DIR = "C:/night28/3cp-booth",
           NIGHT_TCP_UNSEEN = "1")   # take 13 (2 Dec, 6:20pm): counted votes kept, only the unseen votes projected; the package copy must be rebuilt for it to act
message("F3S settings forced to live take 12's: --tcp-pair-cal=fitted, NIGHT_FLOW_GROUP_FILE, NIGHT_COUNTED_EXPECTED=1, ",
        "NIGHT_TCP_SEAT_TOTALS, NIGHT_TCP_3CP_BOOTH=1 (", Sys.getenv("NIGHT_TCP_3CP_BOOTH_DIR"), "); package ", Sys.getenv("F3PKG_DIR", "C:/night28/f3pkg"))
flag <- function(name, default = NULL) { h <- grep(paste0("^--", name, "="), a, value = TRUE); if (length(h)) sub("^[^=]*=", "", h[1]) else default }
need <- function(n) { v <- flag(n); if (is.null(v)) stop("NWL1! --", n, "= is required"); v }
cfg <- list(source = need("source"), archive = need("archive"), setup = flag("setup", need("source")), state = need("state"), ref = need("ref"),
            out = need("out"), base_json = flag("base-json"), gap_k = as.numeric(flag("gap_k", "5")),
            sims = if (!is.null(flag("sims"))) as.integer(flag("sims")) else NULL,
            use_tcp = identical(flag("tcp", "1"), "1"), allow_stub = identical(flag("allow-stub", "0"), "1"),
            turnout = flag("turnout"), council_lean = flag("council-lean"), early_partial = identical(flag("early-partial", "0"), "1"), allow_unmatched = identical(flag("allow-unmatched", "0"), "1"), allow_projected = identical(flag("allow-projected", "0"), "1"),
            surge_fade = !identical(flag("surge-fade", "1"), "0"), tcp_center = flag("tcp-center", "median"), tcp_flow_floor = as.numeric(flag("tcp-flow-floor", "0.01")), tcp_own_fp = identical(flag("tcp-own-fp", "0"), "1"), tcp_pair_cal = flag("tcp-pair-cal", "fitted"), source_type = flag("source-type", "feed"), enrolment = flag("enrolment"), places = flag("places"), cand_ref = flag("cand-ref"), class_split = flag("class-split"), proj_sd = flag("proj-sd", "old"), rep_sd = flag("rep-sd"), type_sd = flag("type-sd"), proj_tails = flag("proj-tails"), booth_knn = flag("booth-knn"),
            # lane B: B1-B3 off unless "on"; --tcp-cand (B1c) unset means night_cycle's default (on), "off" turns it off
            same_class = flag("same-class", "off"), flow_pool = flag("flow-pool", "off"), tcp_by_type = flag("tcp-by-type", "off"), tcp_cand = flag("tcp-cand"), cache = new.env())
upload_key <- flag("upload-key")   # e.g. auspol/night/vic2026.json: after each good cycle, scripts/night_publish_r2.sh uploads --out there
every <- as.numeric(flag("every", "60")); max_cycles <- as.integer(flag("max-cycles", "0")); retries <- as.integer(flag("retries", "3"))
# --stale-min: warn (NWL3, once per quiet spell) when no new snapshot has appeared for this many minutes; 0 turns it off.
stale_min <- as.numeric(flag("stale-min", "20")); stale <- NULL
log_f <- file.path(cfg$archive, "night-loop.log")
dir.create(cfg$archive, recursive = TRUE, showWarnings = FALSE)
say <- function(...) { l <- paste0(format(Sys.time(), "%Y-%m-%d %H:%M:%S"), "  ", ...); cat(l, "\n"); cat(l, "\n", file = log_f, append = TRUE) }
last_ok <- NULL; fails <- 0L; last_try <- NULL; cycles <- 0L
say("loop start: every ", every, "s, source ", cfg$source, ", proj-sd ", cfg$proj_sd, ", rep-sd ",
    { ra <- .night_rep_sd_cfg(cfg$rep_sd); if (is.null(ra)) "off" else paste(ra$rep_sd, collapse = ",") },
    ", type-sd ", if (is.null(cfg$type_sd)) "off" else cfg$type_sd, ", proj-tails ", if (is.null(cfg$proj_tails)) .NIGHT_PROJ_TAILS else cfg$proj_tails,
    ", booth-knn ", if (is.null(cfg$booth_knn)) .NIGHT_BOOTH_KNN else cfg$booth_knn,
    ", same-class ", cfg$same_class, ", flow-pool ", cfg$flow_pool, ", tcp-by-type ", cfg$tcp_by_type,
    ", tcp-cand ", if (.night_tcp_cand_cfg(cfg$tcp_cand)) "on" else "off")
repeat {
  # the website source's snapshots are folders (night_web_latest()); the feed's are files (night_fetch_snapshot()).
  # Before 11 Nov 2026 this read the feed only, so a --source-type=web loop waited forever (dress rehearsal).
  newest <- night_snapshot_stamp(if (identical(cfg$source_type, "web")) night_web_latest(cfg$source) else night_fetch_snapshot(cfg$source))
  stale <- night_stale_check(stale, newest, Sys.time(), stale_min)
  if (!is.null(stale$message)) say(stale$message)
  skip <- identical(newest, last_ok) || (identical(newest, last_try) && fails >= retries)
  if (!is.na(newest) && !skip) {
    r <- tryCatch(night_cycle(cfg), error = function(e) list(status = "failed", stamp = newest, summary = paste("FAILED (uncaught):", conditionMessage(e))))
    say(r$summary)
    cycles <- cycles + 1L
    if (identical(r$status, "ok")) { last_ok <- newest; fails <- 0L; last_try <- NULL
      # a failed upload leaves the site on the previous file; logged loudly, retried with the next snapshot
      if (!is.null(upload_key)) { up <- suppressWarnings(system2("bash", c("scripts/night_publish_r2.sh", shQuote(cfg$out), shQuote(upload_key)), stdout = TRUE, stderr = TRUE))
        say(if (length(up)) paste(up, collapse = " | ") else "NWL2! upload produced no output", if (!is.null(attr(up, "status"))) paste0("  (exit ", attr(up, "status"), ")") else "") } }
    else { fails <- if (identical(newest, last_try)) fails + 1L else 1L; last_try <- newest
           if (fails >= retries) say("giving up on ", newest, " after ", fails, " attempts; waiting for a newer snapshot (last good JSON untouched)") }
  }
  if (max_cycles > 0L && cycles >= max_cycles) break
  Sys.sleep(every)
}
say("loop end")
