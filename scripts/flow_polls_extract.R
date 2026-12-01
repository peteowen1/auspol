#!/usr/bin/env Rscript
# Pollsters' respondent-allocated two-party figures, gathered from every poll source on disk (lane C, source 5).
#
# Prereg: docs/plans/prereg-flow-polls-uh-2026-12-01.md. Sources (all read-only):
#   1. external/reference/polls/archive/morgan_rows.csv       Roy Morgan 2004-07, both measures + primaries
#   2. external/reference/polls/pollbludger/bludgertrack_polls.csv  BludgerTrack tables (fed2025, fed2028, vic2026),
#      national scope; respondent-allocated (ALPra) and/or last-election (ALP2) + primaries
#   3. external/reference/polls/pollbludger/posts.csv           Poll Bludger post text 2004-2026: sentences quoting BOTH
#      measures, parsed by fpu_parse_ra_sentence() (no primaries; the minor share comes from AE's poll file)
# Output: external/reference/polls/derived/poll-ra-readings.csv (one row per poll reading; never output/).
# Check codes: PRX1 counts by source, PRX2 text parser validated against the structured sources, PRX3 sign-flip check,
# PRX4 coverage by election. ("PRX" is unused elsewhere.)
# Run: powershell.exe -Command 'Rscript "scripts/flow_polls_extract.R"'

suppressPackageStartupMessages(library(data.table))
options(auspol.root = normalizePath("."))
suppressMessages(devtools::load_all(quiet = TRUE))

P <- "external/reference/polls"
out_dir <- file.path(P, "derived"); dir.create(out_dir, showWarnings = FALSE)
cycles <- load_election_cycles()

# ---- 1. Morgan archive ------------------------------------------------------------------------------------------
mo <- fread(file.path(P, "archive/morgan_rows.csv"))
mo <- mo[!is.na(tpp_alp_say)]
morgan <- mo[, .(source = "morgan_archive", region = "fed", pollster = "Roy Morgan",
                 mid = as.Date(start) + as.integer(as.Date(end) - as.Date(start)) %/% 2L,
                 # LNP already includes the Nationals in this file (rows sum to 100 without NAT; with it, 101.5-104)
                 alp = ALP, lnp = LNP, grn = GRN, onp = ONP,
                 oth = fifelse(is.na(DEM), 0, DEM) + fifelse(is.na(FF), 0, FF) + fifelse(is.na(OTH), 0, OTH),
                 und = 0, ra_alp = tpp_alp_say, prev_alp_pub = tpp_alp_2004, text = label)]

# ---- 2. BludgerTrack -------------------------------------------------------------------------------------------
bt <- fread(file.path(P, "pollbludger/bludgertrack_polls.csv"), colClasses = "character")
num <- function(x) suppressWarnings(as.numeric(x))
bt <- bt[scope %in% c("NAT", "STATEWIDE") | grepl("^STATEW", scope)]
bt[, onp_v := fifelse(!is.na(num(PHON)), num(PHON), num(ONP))]
bt[, `:=`(ALPn = num(ALP), LNCn = num(LNC), GRNn = num(GRN), UNDn = fifelse(is.na(num(UND)), 0, num(UND)),
          ALPra_n = num(ALPra), LNCra_n = num(LNCra), ALP2_n = num(ALP2), LNC2_n = num(LNC2))]
bt <- bt[!is.na(ALPn) & !is.na(LNCn)]
bt[, ra_v := fifelse(!is.na(ALPra_n) & !is.na(LNCra_n), 100 * ALPra_n / (ALPra_n + LNCra_n), NA_real_)]
bt[, pv_v := fifelse(!is.na(ALP2_n) & !is.na(LNC2_n), 100 * ALP2_n / (ALP2_n + LNC2_n), NA_real_)]
btr <- bt[, .(source = "bludgertrack", region = fifelse(cycle == "vic2026", "vic", "fed"), pollster,
              mid = as.Date(median_date), alp = ALPn, lnp = LNCn, grn = GRNn,
              onp = fifelse(is.na(onp_v), 0, onp_v),
              oth = pmax(0, 100 - UNDn - ALPn - LNCn - fifelse(is.na(GRNn), 0, GRNn) - fifelse(is.na(onp_v), 0, onp_v)),
              und = UNDn, ra_alp = ra_v, prev_alp_pub = pv_v, text = paste(cycle, Id))]
cat(sprintf("PRX1 BludgerTrack national/statewide rows %d: respondent-allocated %d, last-election %d, both %d\n",
            nrow(btr), sum(!is.na(btr$ra_alp)), sum(!is.na(btr$prev_alp_pub)),
            sum(!is.na(btr$ra_alp) & !is.na(btr$prev_alp_pub))))
btr <- btr[!is.na(ra_alp)]

# ---- 3. Poll Bludger text --------------------------------------------------------------------------------------
posts <- fread(file.path(P, "pollbludger/posts.csv"), encoding = "UTF-8")
region_of <- function(cat) {
  cat <- tolower(cat)
  fifelse(grepl("federal", cat), "fed",
  fifelse(grepl("victoria", cat), "vic",
  fifelse(grepl("queensland", cat), "qld",
  fifelse(grepl("new-south-wales|nsw", cat), "nsw",
  fifelse(grepl("south-australia|sa-politics", cat), "sa",
  fifelse(grepl("western-australia|wa-politics", cat), "wa", NA_character_))))))
}
firm_re <- "Morgan|Newspoll|Essential|Ipsos|Galaxy|ReachTEL|Resolve|YouGov|Redbridge|RedBridge|Freshwater|DemosAU|Nielsen|Lonergan|uComms|Pyxis|Spectre|Taverner|Sexton|Fairfax"
rows <- list()
for (i in seq_len(nrow(posts))) {
  tx <- posts$text[i]
  if (!grepl("respondent", tx, ignore.case = TRUE)) next
  sents <- unlist(strsplit(tx, "(?<=[.!?])\\s+", perl = TRUE))
  for (s in sents) {
    r <- fpu_parse_ra_sentence(s)
    if (is.null(r)) next
    f <- regmatches(s, regexpr(firm_re, s))
    rows[[length(rows) + 1L]] <- data.table(post_id = posts$post_id[i], date = as.Date(substr(posts$date[i], 1, 10)),
                                            region = region_of(posts$categories[i]), pollster = if (length(f)) f else NA_character_,
                                            ra = r$ra, prev = r$prev, leader = r$leader, text = s)
  }
}
pb <- rbindlist(rows)
cat(sprintf("PRX1 Poll Bludger sentences parsed with both measures: %d (leader named in %d; region known in %d)\n",
            nrow(pb), sum(!is.na(pb$leader)), sum(!is.na(pb$region))))

# orient: the named leader; else the side closer to AE's average two-party figure within 30 days (only when that
# average is at least 2 points from 50)
ae <- rbindlist(lapply(c("fed", "nsw", "vic", "qld", "sa", "wa"), function(rg) {
  d <- load_polls(rg)   # the package's reader of AE's poll-data-<region>.csv (handles its comment fields)
  nm <- names(d)
  lnp <- if ("LNP" %in% nm) d$LNP else d$LIB
  if (rg == "wa" && "NAT" %in% nm) lnp <- lnp + fifelse(is.na(d$NAT), 0, d$NAT)
  data.table(region = rg, date = as.Date(d$date), tpp = d$tpp_published, alp = d$ALP, lnp = lnp)
}))
ae <- ae[!is.na(date)]
ae_near <- function(rg, dt) {
  rg_v <- rg; dt_v <- dt
  k <- which(ae$region == rg_v & abs(as.numeric(ae$date - dt_v)) <= 30)
  if (!length(k)) return(c(tpp = NA_real_, m = NA_real_))
  c(tpp = mean(ae$tpp[k], na.rm = TRUE), m = mean(100 - ae$alp[k] - ae$lnp[k], na.rm = TRUE))
}
nr <- t(vapply(seq_len(nrow(pb)), function(i) if (is.na(pb$region[i])) c(tpp = NA_real_, m = NA_real_) else ae_near(pb$region[i], pb$date[i]), numeric(2)))
pb[, `:=`(ae_tpp = nr[, "tpp"], ae_minor = nr[, "m"])]
pb[, orient := leader]
fill <- which(is.na(pb$orient) & !is.na(pb$ae_tpp) & abs(pb$ae_tpp - 50) >= 2)
pb$orient[fill] <- ifelse(pb$ae_tpp[fill] > 50, "ALP", "LNP")
pb[, `:=`(ra_alp = fifelse(orient == "ALP", ra, 100 - ra), prev_alp_pub = fifelse(orient == "ALP", prev, 100 - prev))]
# where the named leader disagrees with AE's side by a clear margin, flag it (counted, kept out)
pb[, side_clash := !is.na(leader) & !is.na(ae_tpp) & abs(ae_tpp - 50) >= 3 & ((ae_tpp > 50) != (leader == "ALP"))]
cat(sprintf("PRX1   oriented %d (named %d, from AE side %d); named leader against AE's side by 3+ points: %d (dropped)\n",
            sum(!is.na(pb$orient)), sum(!is.na(pb$leader)), length(fill), sum(pb$side_clash)))
pb <- pb[!is.na(orient) & !is.na(region) & !side_clash]
# the same poll is often quoted in more than one post: one reading per region, firm, figures and fortnight
pb[, wk := as.integer(date) %/% 14L]
pb <- unique(pb, by = c("region", "pollster", "ra_alp", "prev_alp_pub", "wk"))
pbr <- pb[, .(source = "pb_text", region, pollster = fifelse(is.na(pollster), "unnamed", pollster), mid = date - 3L,
              alp = NA_real_, lnp = NA_real_, grn = NA_real_, onp = NA_real_, oth = NA_real_, und = NA_real_,
              ra_alp, prev_alp_pub, text, ae_minor)]

# ---- 4. Poll Bludger LLM-extracted polls (primaries + two-party) whose two-party figure the post calls respondent-
# allocated: a sentence labelled respondent-allocated, with no last-election label, quoting the same two-party pair.
llm <- fread(file.path(P, "pollbludger/pb_llm_polls.csv"), colClasses = "character")
llm <- llm[!is.na(num(alp_2pp)) & !is.na(num(alp)) & !is.na(num(coalition))]
ptext <- setNames(posts$text, as.character(posts$post_id))
is_ra <- vapply(seq_len(nrow(llm)), function(i) {
  tx <- ptext[llm$post_id[i]]
  if (is.na(tx)) return(FALSE)
  a2 <- num(llm$alp_2pp[i]); vals <- c(a2, 100 - a2)
  for (s in unlist(strsplit(tx, "(?<=[.!?])\\s+", perl = TRUE))) {
    low <- tolower(s)
    if (!grepl(.fpu_ra_re, low, perl = TRUE) || grepl(.fpu_prev_re, low, perl = TRUE)) next
    m <- regmatches(low, gregexpr("([0-9]{2}(?:\\.5)?)-([0-9]{2}(?:\\.5)?)", low, perl = TRUE))[[1]]
    if (length(m) && any(as.numeric(sub("-.*", "", m)) %in% vals)) return(TRUE)
  }
  FALSE
}, logical(1))
llm <- llm[is_ra]
z0 <- function(x) fifelse(is.na(num(x)), 0, num(x))
llmr <- llm[, .(source = "pb_llm_ra", region, pollster, mid = as.Date(post_date) - 3L, alp = num(alp), lnp = num(coalition),
                grn = z0(greens), onp = z0(one_nation),
                oth = pmax(0, 100 - z0(undecided) - num(alp) - num(coalition) - z0(greens) - z0(one_nation)),
                und = z0(undecided), ra_alp = num(alp_2pp), prev_alp_pub = NA_real_, text = quote, ae_minor = NA_real_)]
cat(sprintf("PRX1 Poll Bludger extracted polls with primaries whose two-party figure is labelled respondent-allocated: %d\n", nrow(llmr)))

# ---- PRX2: text parser against the structured sources where they overlap -----------------------------------------
struct <- rbind(morgan, btr)[!is.na(prev_alp_pub)]
ov <- list()
for (i in seq_len(nrow(pbr))) {
  if (pbr$region[i] != "fed") next
  rg_d <- pbr$mid[i]
  firm_ok <- if (is.na(pbr$pollster[i]) || pbr$pollster[i] == "unnamed") rep(TRUE, nrow(struct)) else
    grepl(pbr$pollster[i], struct$pollster, ignore.case = TRUE)
  k <- which(firm_ok & abs(as.numeric(struct$mid - rg_d)) <= 10 & abs(struct$ra_alp - pbr$ra_alp[i]) < 0.01)
  if (length(k)) {
    k <- k[which.min(abs(as.numeric(struct$mid[k] - rg_d)))]
    ov[[length(ov) + 1L]] <- data.table(i = i, text_gap = pbr$ra_alp[i] - pbr$prev_alp_pub[i],
                                        struct_gap = struct$ra_alp[k] - struct$prev_alp_pub[k],
                                        struct_firm = struct$pollster[k], struct_mid = struct$mid[k], text = pbr$text[i])
  }
}
ov <- rbindlist(ov)
if (nrow(ov)) {
  cat(sprintf("PRX2 text vs structured, same firm and Labor respondent-allocated figure within 10 days: %d pairs; gap identical in %d, sign agrees in %d\n",
              nrow(ov), sum(abs(ov$text_gap - ov$struct_gap) < 0.01), sum(sign(ov$text_gap) == sign(ov$struct_gap))))
  bad <- ov[abs(text_gap - struct_gap) >= 0.01]
  for (j in seq_len(nrow(bad))) cat(sprintf("  PRX2 differs: text %+.1f vs %s %s %+.1f | %s\n", bad$text_gap[j],
                                            bad$struct_firm[j], bad$struct_mid[j], bad$struct_gap[j], substr(bad$text[j], 1, 220)))
} else cat("PRX2 text vs structured: no overlapping polls\n")
# drop text readings that duplicate a structured row (same figure within 10 days)
dup <- vapply(seq_len(nrow(pbr)), function(i) {
  any(struct$region == pbr$region[i] & abs(as.numeric(struct$mid - pbr$mid[i])) <= 10 &
        abs(struct$ra_alp - pbr$ra_alp[i]) < 0.01)
}, logical(1))
pbr <- pbr[!dup]

# ---- PRX3: sign flip -----------------------------------------------------------------------------------------------
s <- "The Coalition now leads 54.5-45.5 on respondent-allocated preferences and 51.5-48.5 on previous election preferences."
a <- fpu_parse_ra_sentence(s); b <- fpu_parse_ra_sentence(sub("The Coalition", "Labor", s))
cat(sprintf("PRX3 sign flip: leader %s -> %s (must differ)\n", a$leader, b$leader))
stopifnot(a$leader != b$leader)

# ---- assemble, assign elections by date ---------------------------------------------------------------------------
morgan[, ae_minor := NA_real_]; btr[, ae_minor := NA_real_]
rd <- rbind(morgan, btr, pbr, llmr, fill = TRUE)
cy <- cycles[order(region, end)]
rd[, election := vapply(seq_len(.N), function(i) {
  rg <- region[i]; d <- mid[i]
  k <- which(cy$region == rg & cy$end >= d)
  if (!length(k)) NA_character_ else paste0(rg, cy$year[k[1]])
}, character(1))]
rd[, days_before := vapply(seq_len(.N), function(i) {
  rg <- region[i]; d <- mid[i]
  k <- which(cy$region == rg & cy$end >= d)
  if (!length(k)) NA_integer_ else as.integer(cy$end[k[1]] - d)
}, integer(1))]
fwrite(rd, file.path(out_dir, "poll-ra-readings.csv"))
cat("\nPRX4 Readings by election (all, and within 180 days of polling day):\n")
print(rd[, .(n = .N, n180 = sum(days_before <= 180, na.rm = TRUE), with_primaries = sum(!is.na(alp)),
              with_pub_prev = sum(!is.na(prev_alp_pub)), sources = paste(unique(source), collapse = "+")),
          by = election][order(election)])
