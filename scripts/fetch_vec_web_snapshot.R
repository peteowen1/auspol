# Fetch one snapshot of the VEC results website for the night runner (the VEC refused the results feed, 11 Nov 2026,
# and pointed to the website, which it says matches the feed and updates as often).
#
#   Rscript scripts/fetch_vec_web_snapshot.R --index=<results page URL> --out=<snapshot root>
#       [--districts=external/reference/vec/2026/vec-candidates-2026.csv | Name1,Name2] [--every=0] [--max-cycles=0] [--parallel=4] [--retries=3]
#       [--cooldown=300] [--retry-pause=5,15,30]
#
# From --index it finds every district's two "results by voting centre" pages (first preferences, two-candidate):
# directly if the index links to them, else through the district result pages it links to (one level). Each district in
# the official list must be found; the names on the night come from that list, never from a page address. Writes
# <out>/<YYYYMMDD_HHMMSS>/ (Melbourne time, the stamp the night runner orders by): <slug>-fp.html, <slug>-2cp.html,
# manifest.csv (district, fp, tcp, fp_url, tcp_url) and DONE last, so the runner never reads a folder mid-fetch.
# Pages are saved exactly as received. Polite: one request at a time, a pause between them. --every=N repeats every N
# seconds (0 = once). Check codes VWF1-VWF10 (VWF7! = the site refused a retry round; VWF9 = a 2CP placeholder; VWF10! = old first-preference copies).
#
# The 2026 results URL is not known before the night: pass whatever results page lists the districts (tested on the
# Nepean 2026 by-election pages, 11 Nov 2026).
suppressMessages(library(data.table))
a <- commandArgs(trailingOnly = TRUE)
flag <- function(name, default = NULL) { h <- grep(paste0("^--", name, "="), a, value = TRUE); if (length(h)) sub("^[^=]*=", "", h[1]) else default }
index <- flag("index"); out <- flag("out"); if (is.null(index) || is.null(out)) stop("VWF1! need --index and --out")
dsrc <- flag("districts", "external/reference/vec/2026/vec-candidates-2026.csv")
every <- as.numeric(flag("every", "0")); max_cycles <- as.integer(flag("max-cycles", "0")); pause <- as.numeric(flag("pause", "0.5"))
districts <- if (file.exists(dsrc)) sort(unique(sub(" District$", "", fread(dsrc, showProgress = FALSE)$district))) else trimws(strsplit(dsrc, ",")[[1]])
if (!length(districts)) stop("VWF1! no districts from ", dsrc)
slug <- function(x) gsub("^-|-$", "", gsub("[^a-z0-9]+", "-", tolower(x)))
base <- regmatches(index, regexpr("^https?://[^/]+", index))
UA <- "auspol election-night reader (personal, non-commercial; polls each page every few minutes)"
get <- function(u) { Sys.sleep(pause)
  r <- tryCatch({ con <- url(u, headers = c("User-Agent" = UA)); on.exit(close(con)); paste(readLines(con, warn = FALSE, encoding = "UTF-8"), collapse = "\n") },
                error = function(e) NA_character_)
  if (is.na(r) || !grepl("</html>", r, fixed = TRUE)) NA_character_ else r }
# --parallel=N (default 4; Pete, 21 Nov 2026): up to N pages in flight at once. One at a time a snapshot of 174 pages
# took 297 s (1.7 s a page), so the night refreshed every 5 minutes. --parallel=1 is the old one-at-a-time path with
# its pause. Same completeness rule either way: a page without its closing </html> counts as failed.
par_n <- max(1L, as.integer(flag("parallel", "4")))
retries <- suppressWarnings(as.integer(flag("retries", "3"))); if (is.na(retries)) stop("VWF1! --retries must be a whole number")
retries <- max(0L, retries)   # retry rounds for the failed pages of a snapshot; 0 = none
# --retry-pause=a,b,c: seconds before retry round 1, 2, 3 (the last repeats). Default 5,15,30 (the laptop). The GitHub
# backup uses 120: the site serves a runner ~110 pages then refuses the rest for a while (24 Nov, run 45189369953:
# 110-124 of 174 a snapshot, different districts each time), so the missing pages are fetched in the next window and
# the pages already in hand are kept.
retry_pause <- suppressWarnings(as.numeric(strsplit(flag("retry-pause", "5,15,30"), ",", fixed = TRUE)[[1]]))
if (!length(retry_pause) || anyNA(retry_pause) || any(retry_pause < 0)) stop("VWF1! --retry-pause must be seconds, comma-separated")
get_many <- function(urls) {
  if (par_n <= 1L || length(urls) <= 1L) return(vapply(urls, get, character(1), USE.NAMES = FALSE))
  res <- rep(NA_character_, length(urls)); why <- rep("no reply", length(urls))
  # multiplex off: with it on, each connection carries up to 10 HTTP/2 streams, so "4" could be 40 pages in flight
  pool <- curl::new_pool(total_con = par_n, host_con = par_n, multiplex = FALSE)
  # GROUPS of N, each run to the end before the next is added. Adding every page at once left the ones waiting for a
  # free connection to hit curl's 10 s connect clock while still queued: 46 of 87 pages "timed out" (21 Nov 2026).
  for (g in split(seq_along(urls), ceiling(seq_along(urls) / par_n))) {
    for (i in g) local({ k <- i
      h <- curl::new_handle(url = urls[k], useragent = UA, timeout = 60)
      curl::multi_add(h, pool = pool,
        # an error in here (rawToChar on a body holding a NUL byte) would abort multi_run and the whole --every loop,
        # so it costs that one page instead: NA, then VWF3 and no DONE, as the one-at-a-time path does
        done = function(r) tryCatch({ if (r$status_code == 200L) { s <- rawToChar(r$content); Encoding(s) <- "UTF-8"
                               if (grepl("</html>", s, fixed = TRUE)) res[k] <<- s else why[k] <<- sprintf("HTTP 200 without </html> (%d bytes)", length(r$content))
                             } else why[k] <<- paste("HTTP", r$status_code) }, error = function(e) why[k] <<- paste("unreadable body:", conditionMessage(e))),
        fail = function(e) why[k] <<- as.character(e)[1]) })
    curl::multi_run(pool = pool)
  }
  # WHY a page failed, counted by cause (22 Nov 2026: from a GitHub runner 52-74 of 174 pages failed every snapshot
  # and the cause had been thrown away, so the log could not say whether it was a block, a timeout or a short page)
  if (anyNA(res)) { t <- sort(table(why[is.na(res)]), decreasing = TRUE)
    cat(sprintf("VWF5! %d of %d page(s) failed: %s\n", sum(is.na(res)), length(urls), paste(sprintf("%d x %s", as.integer(t), names(t)), collapse = "; "))) }
  res
}
links <- function(h) { l <- regmatches(h, gregexpr('href="[^"#]+"', h))[[1]]; l <- unique(gsub('^href="|"$', "", l))
  # "//other-host/..." is another site (the page's read-aloud link carries this page's own address in its query, so it
  # passed the "district" + "result" filter and was fetched from the VEC as a path: HTTP 500, 21 Nov rehearsal)
  l <- l[!startsWith(l, "//")]
  ifelse(grepl("^https?://", l), l, paste0(base, ifelse(startsWith(l, "/"), "", "/"), l)) }
vc_links <- function(l) list(fp = l[grepl("district-results-by-voting-centre$", l, ignore.case = TRUE)],
                             tcp = l[grepl("2cp-results-by-voting-centre$", l, ignore.case = TRUE)])
# the district a voting-centre link belongs to: the slug before "-district-results-by-..." or "-2cp-results-by-..."
link_slug <- function(u) slug(sub("-(district|2cp)-results-by-voting-centre$", "", basename(u), ignore.case = TRUE))

discover <- function() {
  h <- get(index); if (is.na(h)) stop("VWF2! could not read the index page ", index)
  l <- links(h); v <- vc_links(l)
  if (!length(v$fp)) {   # one level down: the district result pages
    dl <- l[grepl("district", l, ignore.case = TRUE) & grepl("result", l, ignore.case = TRUE) & !grepl("voting-centre", l, ignore.case = TRUE)]
    dl <- dl[startsWith(dl, base)]
    cat(sprintf("VWF2 index has no voting-centre links; following %d district result page(s)\n", length(dl)))
    for (hh in get_many(dl)) { if (is.na(hh)) next; vv <- vc_links(links(hh)); v$fp <- c(v$fp, vv$fp); v$tcp <- c(v$tcp, vv$tcp) }
  }
  fp <- unique(v$fp); tcp <- unique(v$tcp)
  m <- data.table(district = districts, s = slug(districts))
  m[, fp_url := fp[match(s, link_slug(fp))]][, tcp_url := tcp[match(s, link_slug(tcp))]]
  # A district with its first-preference page but NO by-booth two-candidate page is kept, without that page (30 Nov
  # 2026: Ivanhoe and Williamstown went to a three-candidate recount and their two-candidate links disappeared; the
  # fetcher stopped at start-up and the live model froze). Only a missing first-preference page stops the fetcher.
  no_tcp <- m[!is.na(fp_url) & is.na(tcp_url)]
  if (nrow(no_tcp)) cat(sprintf("VWF2! no by-booth two-candidate page for %d district(s), fetched without it: %s\n", nrow(no_tcp), paste(no_tcp$district, collapse = ", ")))
  miss <- m[is.na(fp_url)]
  cat(sprintf("VWF2 %d of %d districts have both pages linked\n", nrow(m) - nrow(miss) - nrow(no_tcp), nrow(m)))
  if (nrow(miss)) stop("VWF2! no voting-centre pages found for: ", paste(utils::head(miss$district, 10), collapse = ", "),
                       if (nrow(miss) > 10) sprintf(" (+%d more)", nrow(miss) - 10) else "")
  m
}

one_snapshot <- function(m) {
  stamp <- format(as.POSIXct(Sys.time(), tz = "Australia/Melbourne"), "%Y%m%d_%H%M%S", tz = "Australia/Melbourne")
  d <- file.path(out, stamp); dir.create(d, recursive = TRUE, showWarnings = FALSE)
  bad <- character(0)
  jobs <- rbind(m[, list(district, u = fp_url, f = paste0(s, "-fp.html"), k = "fp")], m[, list(district, u = tcp_url, f = paste0(s, "-2cp.html"), k = "tcp")])
  # ELECTION NIGHT 28 Nov 2026, 11:45pm: VEC_SKIP_TCP=1 does not request the by-booth 2CP pages at all. All 88 have
  # answered 404 since 7:48pm, so every round sent 88 requests plus 88 retries for nothing (half of all our requests),
  # and at 11:23pm the VEC stopped answering this machine altogether. Skipped pages take the carry-over / placeholder
  # path below, exactly as a failed page does. Unset: unchanged.
  skip <- (identical(Sys.getenv("VEC_SKIP_TCP"), "1") & jobs$k == "tcp") | is.na(jobs$u)   # no link: skipped, as above
  pages <- rep(NA_character_, nrow(jobs))
  pages[!skip] <- get_many(jobs$u[!skip])
  # RETRY ONLY THE FAILED PAGES (22 Nov 2026): one failed page of 174 voids the whole snapshot, and the VEC site
  # answers bursts with HTTP 999 (4 to 74 pages a snapshot from a GitHub runner). Up to --retries rounds (default 3),
  # waiting 5, 15, then 30 s first. Pages that arrived are never fetched again, so a clean snapshot is unchanged.
  # A round that recovers NOTHING ends the retries (24 Nov 2026: a GitHub runner, refused on every page, retried 3 times
  # a snapshot every 90 s for 45 minutes and stayed blocked); the main loop then cools down before the next snapshot.
  refused <- FALSE
  for (r in seq_len(retries)) {
    again <- which(is.na(pages) & !skip); if (!length(again)) break
    Sys.sleep(retry_pause[min(r, length(retry_pause))])
    pages[again] <- get_many(jobs$u[again])
    cat(sprintf("VWF6 %s: retry %d of %d page(s), %d still failed\n", stamp, r, length(again), sum(is.na(pages))))
    # refused = nothing recovered AND a quarter or more of the snapshot still missing: a wholesale block. A few pages
    # that stay missing (one not yet published) keep the old short retries and --every (review, 24 Nov: one 404 among
    # 174 would otherwise cost the laptop a 5-20 minute cooldown on the night)
    if (sum(is.na(pages) & !skip) == length(again)) { refused <- length(again) >= 0.25 * sum(!skip); break }
  }
  prev_snap <- { ds <- sort(dirname(Sys.glob(file.path(out, "*", "DONE")))); ds <- ds[ds != d]; if (length(ds)) ds[length(ds)] else NA_character_ }
  carried <- 0L; carried_fp <- character(); stale_fp <- character()
  # REVIEW 29 Nov 3:45am: a FIRST-PREFERENCE page is carried over only when few failed (a tenth or fewer). Carrying all
  # of them turned a wholesale block into a fresh DONE on frozen data with no cooldown: the runner would publish old
  # counts as new and the fetcher would go on hitting a site that is refusing it. 2CP pages are carried as before.
  carry_fp_ok <- sum(is.na(pages) & jobs$k == "fp") <= 0.1 * sum(jobs$k == "fp")
  for (i in seq_len(nrow(jobs))) {
    # ELECTION NIGHT 28 Nov 2026, 6:10pm: four districts' 2CP pages were linked but answered 404 (not published yet), and
    # one missing page voided every snapshot. A missing 2CP page with its first-preference page present is written as an
    # empty placeholder (no table: the seat simply has no 2CP count yet) and reported, not treated as a failed snapshot.
    # 7:58pm: the VEC site drops pages to HTTP 404 for a moment while it republishes them (21, then 88 of 176 in two
    # rounds), so a 404 is NOT "never published". A page that failed now but was saved in the last finished snapshot is
    # CARRIED OVER from it (one round stale) instead of voiding the snapshot or blanking a seat's 2CP count.
    if (is.na(pages[i]) && (jobs$k[i] == "tcp" || carry_fp_ok) && !is.na(prev_snap) && file.exists(file.path(prev_snap, jobs$f[i])) && file.size(file.path(prev_snap, jobs$f[i])) > 500) {
      file.copy(file.path(prev_snap, jobs$f[i]), file.path(d, jobs$f[i]), overwrite = TRUE); carried <- carried + 1L
      # how many rounds running this page has been a copy (review, 29 Nov 4:40pm: the previous snapshot may itself hold
      # a carried page, so one seat could sit on an hours-old page behind a fresh DONE with only a count in the log).
      # The count rides beside the page as <page>.carried; a first-preference page on its second round or more is named
      # with VWF10!, every round, until a fresh copy arrives. Deliberately skipped 2CP pages (VEC_SKIP_TCP) are not news.
      pc <- file.path(prev_snap, paste0(jobs$f[i], ".carried"))
      n_c <- (if (file.exists(pc)) suppressWarnings(as.integer(readLines(pc, n = 1L, warn = FALSE))) else 0L) + 1L; if (is.na(n_c)) n_c <- 1L
      writeLines(as.character(n_c), file.path(d, paste0(jobs$f[i], ".carried")))
      if (jobs$k[i] == "fp") carried_fp <- c(carried_fp, sprintf("%s (%d round%s)", jobs$district[i], n_c, if (n_c == 1L) "" else "s"))
      if (jobs$k[i] == "fp" && n_c >= 2L) stale_fp <- c(stale_fp, sprintf("%s (%d rounds)", jobs$district[i], n_c))
      next }
    if (is.na(pages[i]) && jobs$k[i] == "tcp" && !is.na(pages[match(paste(jobs$district[i], "fp"), paste(jobs$district, jobs$k))])) {
      writeLines("<html><body><!-- 2CP page not published --></body></html>", file.path(d, jobs$f[i]), useBytes = TRUE)
      cat(sprintf("VWF9 %s: no 2CP page yet for %s (placeholder written)\n", stamp, jobs$district[i])); next }
    if (is.na(pages[i])) { bad <- c(bad, paste(jobs$district[i], jobs$k[i])); next }
    writeLines(pages[i], file.path(d, jobs$f[i]), useBytes = TRUE)
  }
  if (carried) cat(sprintf("VWF8 %s: %d page(s) carried over from the previous snapshot (failed or skipped this round)%s\n", stamp, carried,
                           if (length(carried_fp)) paste0("; first-preference pages: ", paste(carried_fp, collapse = ", ")) else "; no first-preference page among them"))
  if (length(stale_fp)) cat(sprintf("VWF10! %s: %d first-preference page(s) are OLD copies, not this round's: %s. Those seats' counts are frozen until the page answers.\n",
                                    stamp, length(stale_fp), paste(stale_fp, collapse = ", ")))
  if (length(bad)) { cat(sprintf("VWF3! %s: %d page(s) failed (%s); no DONE, the runner keeps the previous snapshot\n", stamp, length(bad),
                                 paste(utils::head(bad, 5), collapse = "; ")))
    return(invisible(if (refused) "refused" else FALSE)) }
  fwrite(m[, list(district, fp = paste0(s, "-fp.html"), tcp = paste0(s, "-2cp.html"), fp_url, tcp_url)], file.path(d, "manifest.csv"))
  writeLines(format(Sys.time(), tz = "Australia/Melbourne", usetz = TRUE), file.path(d, "DONE"))
  cat(sprintf("VWF4 %s: %d districts, %d pages saved\n", stamp, nrow(m), 2L * nrow(m)))
  invisible(TRUE)
}

# --cooldown=N (default 300 s): after a snapshot whose last retry recovered nothing with a quarter or more of its pages
# missing (the site refusing us), wait N seconds (or --every if longer) before the next one, doubling each time it
# happens again (to 4N), back to --every after any other result.
cooldown <- as.numeric(flag("cooldown", "300")); if (is.na(cooldown) || cooldown < 0) stop("VWF1! --cooldown must be a number of seconds")
m <- discover(); n <- 0L; strikes <- 0L
repeat {
  ok <- one_snapshot(m); n <- n + 1L
  if (every <= 0 || (max_cycles > 0 && n >= max_cycles)) break
  if (identical(ok, "refused")) {
    strikes <- strikes + 1L; wait <- max(every, cooldown * 2^min(strikes - 1L, 2L))
    cat(sprintf("VWF7! the site refused a whole retry round (%d time(s) running): waiting %.0f s before the next snapshot\n", strikes, wait))
  } else { strikes <- 0L; wait <- every }
  Sys.sleep(wait)
}
