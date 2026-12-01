# FLOW-LEVEL SCORE OF HOW-TO-VOTE CARDS (lane A, docs/plans/prereg-flow-htv-2026-12-01.md).
#
# For every exclusion event with a known card for the excluded candidate, predict the split of the pile between each
# pair of surviving recipient classes three ways -- class history alone, history + centred card (arm C, primary),
# history + uncentred card (arm U) -- with the card effect fitted only on elections dated before the one scored, and
# score log loss over votes and mean absolute error against the actual distribution of preferences.
#
# Inputs (read only): external/elections/*-transfers.csv (class-level, every election), the vic2022 per-candidate
# distribution tables in external/elections/cache/vec-2022-vic/, external/reference/htv/vic2022/card-orders.csv and
# vic2026/card-orders.csv (scripts/parse_htv_cards_vec.py), external/reference/htv/news-recommendations.csv.
# Writes nothing under output/: tables go to the directory named by FLOW_HTV_OUT (default: a temp dir) and stdout.
#
# Run: powershell.exe -Command 'Rscript "scripts/score_flow_htv.R"'

suppressMessages(devtools::load_all(quiet = TRUE))
suppressMessages(library(data.table))

OUT <- Sys.getenv("FLOW_HTV_OUT", file.path(tempdir(), "flow-htv"))
dir.create(OUT, showWarnings = FALSE, recursive = TRUE)
MAIN <- c("ALP", "LNP", "GRN", "IND", "ONP")
CHAIN <- c("wa2013", "fed2016", "nsw2019", "fed2022", "vic2022", "fed2025", "sa2026")
SHRINK_N <- 3      # history cell weight n/(n+3)
PRIOR_SD_COMMON <- 1
PRIOR_SD_GROUP <- 0.5

# ---------------------------------------------------------------- transfers (class level), all elections
tf <- list.files("external/elections", pattern = "-transfers[.]csv$", full.names = TRUE)
tf <- tf[!grepl("-detail", tf)]
tx <- rbindlist(lapply(tf, function(f) {
  d <- fread(f, showProgress = FALSE)
  if (!"to_n" %in% names(d)) d[, to_n := NA_integer_]
  d[, list(election, seat = as.character(seat), round = as.integer(round), from, to, votes = as.numeric(votes), to_n)]
}))
tx <- unique(tx)
cat(sprintf("CHV1 transfers: %d rows, %d elections, %d events\n", nrow(tx), uniqueN(tx$election),
            uniqueN(tx[, list(election, seat, round)])))

# pair outcomes: every pair of MAIN recipient classes that both received votes, each a single candidate (to_n 1 or
# unknown for ALP/LNP/GRN; IND and ONP need to_n == 1)
pair_rows <- function(tx) {
  r <- tx[to %in% MAIN & votes > 0 & (is.na(to_n) & to %in% c("ALP", "LNP", "GRN") | to_n %in% 1L)]
  ev <- r[, list(to = list(to), votes = list(votes)), by = c("election", "seat", "round", "from")]
  out <- ev[, {
    tt <- to[[1]]; vv <- votes[[1]]
    if (length(tt) < 2) NULL else {
      cb <- utils::combn(seq_along(tt), 2)
      list(A = tt[cb[1, ]], B = tt[cb[2, ]], vA = vv[cb[1, ]], vB = vv[cb[2, ]], alive = paste(sort(tt), collapse = "+"))
    }
  }, by = c("election", "seat", "round", "from")]
  # canonical order A < B
  sw <- out$A > out$B
  out[sw, c("A", "B", "vA", "vB") := list(B, A, vB, vA)]
  out[, w := vA + vB][, y := vA / w]
  out[w > 0]
}
pr <- pair_rows(tx)
cat(sprintf("CHV2 pair outcomes: %d rows over %d events\n", nrow(pr), uniqueN(pr[, list(election, seat, round)])))

# ---------------------------------------------------------------- history h(k, A, B), time-forward
hist_for <- function(target) {
  keep_el <- unique(pr$election)[elections_before(unique(pr$election), target)]
  h <- pr[election %in% keep_el]
  cell <- h[, list(sA = sum(vA), sw = sum(w), n = .N), by = c("from", "A", "B")]
  pairw <- h[, list(pA = sum(vA) / sum(w)), by = c("A", "B")]
  cell <- merge(cell, pairw, by = c("A", "B"), all.x = TRUE)
  cell[, h := plogis((n / (n + SHRINK_N)) * qlogis(pmin(pmax(sA / sw, 0.005), 0.995)) +
                       (SHRINK_N / (n + SHRINK_N)) * qlogis(pmin(pmax(pA, 0.005), 0.995)))]
  list(cell = cell[, list(from, A, B, h)], pair = pairw)
}
attach_h <- function(d, target) {
  H <- hist_for(target)
  d <- merge(d, H$cell, by = c("from", "A", "B"), all.x = TRUE)
  d <- merge(d, H$pair, by = c("A", "B"), all.x = TRUE)
  d[is.na(h), h := pA]
  d[is.na(h), h := 0.5]
  d[, pA := NULL]
  d
}

# ---------------------------------------------------------------- card directions
cls <- function(p) classify_party(p)
pos_dir <- function(ranks, A, B, alive) {   # ranks: named by class, lower = higher on card; d = s_A - s_B,
  # s = -(position among the ALIVE recipient classes), as the prereg defines it
  if (is.na(ranks[A]) || is.na(ranks[B])) return(NA_real_)
  al <- intersect(strsplit(alive, "+", fixed = TRUE)[[1]], names(ranks))
  r <- ranks[al]
  if (anyNA(r)) r <- r[!is.na(r)]
  pos <- rank(r)
  unname(pos[B] - pos[A])
}

# (1) VEC full orders: vic2022 / vic2026
vec_cards <- function(election) {
  f <- file.path("external/reference/htv", election, "card-orders.csv")
  if (!file.exists(f)) { cat("CHV3!", f, "missing\n"); return(NULL) }
  co <- fread(f, showProgress = FALSE, colClasses = list(character = "rank"))
  co[, rank := suppressWarnings(as.integer(rank))]
  co <- co[card_status == "full" & nzchar(card_first)]
  co[, cls := cls(party)]
  # the recommending candidate is the one numbered 1
  rec <- unique(co[candidate == card_first, list(election, district, file, rec_party = party, rec_cls = cls)])
  co <- merge(co, rec, by = c("election", "district", "file"))
  co
}

# per-candidate vic2022 distribution: seat, round, from_cand, pile, own first preferences
vic2022_events <- function() {
  CACHE <- "external/elections/cache/vec-2022-vic"
  cells <- function(row) { m <- regmatches(row, gregexpr("(?s)<t[hd][^>]*>.*?</t[hd]>", row, perl = TRUE))[[1]]
                           trimws(gsub("&nbsp;", " ", gsub("<[^>]+>", "", m))) }
  num <- function(x) suppressWarnings(as.numeric(gsub("[^0-9-]", "", x)))
  seats <- load_seats(2022, "vic")$seat
  slug <- tolower(gsub(" +", "-", gsub("['.]", "", seats)))
  out <- list()
  for (i in seq_along(slug)) {
    fd <- file.path(CACHE, paste0(slug[i], "-dist.html"))
    if (!file.exists(fd)) next
    h2 <- paste(readLines(fd, warn = FALSE), collapse = "\n")
    tabs2 <- regmatches(h2, gregexpr("(?s)<table.*?</table>", h2, perl = TRUE))[[1]]
    tab <- tabs2[grepl("first preference votes", tolower(tabs2))][1]
    if (is.na(tab)) next
    rows <- regmatches(tab, gregexpr("(?s)<tr.*?</tr>", tab, perl = TRUE))[[1]]
    hdr <- cells(rows[1]); cand <- hdr[-1]; cand <- cand[nzchar(cand) & toupper(cand) != "TOTAL"]
    fp <- NULL
    for (r in rows[-1]) {
      cs <- cells(r)
      if (!length(cs)) next
      if (is.null(fp) && grepl("first preference", tolower(cs[1]))) fp <- setNames(num(cs[2:(1 + length(cand))]), cand)
      m <- regmatches(cs[1], regexec("Transfer of ([0-9,]+) ballot papers of (.+?)[[:space:]]*[(]([0-9]+)(st|nd|rd|th) excluded", cs[1]))[[1]]
      if (length(m) < 4) next
      out[[length(out) + 1L]] <- data.table(seat = seats[i], round = as.integer(m[4]), from_cand = trimws(m[3]),
                                            pile = num(m[2]), own_fp = if (is.null(fp)) NA_real_ else unname(fp[trimws(m[3])]))
    }
  }
  ev <- rbindlist(out)
  ev[, election := "vic2022"]
  ev
}

card_dirs_vec <- function(election, events) {
  co <- vec_cards(election)
  if (is.null(co)) return(NULL)
  # events: seat, round, from_cand. Join the excluded candidate's cards; ranks by class among that card's candidates
  ev <- merge(events, unique(co[, list(district, file, card_first)]), by.x = c("seat", "from_cand"),
              by.y = c("district", "card_first"), allow.cartesian = TRUE)
  if (!nrow(ev)) return(NULL)
  rk <- co[, list(district, file, cls, rank)]
  res <- list()
  for (i in seq_len(nrow(ev))) {
    e <- ev[i]
    rr <- rk[rk$district == e$seat & rk$file == e$file]
    # one candidate per class only
    one <- rr[, .N, by = cls][N == 1L, cls]
    rr <- rr[rr$cls %in% one & !is.na(rr$rank)]
    ranks <- setNames(rr$rank, rr$cls)
    res[[i]] <- data.table(election = election, seat = e$seat, round = e$round, file = e$file, ranks = list(ranks))
  }
  rbindlist(res)
}

# (2) news recommendations
news_map <- function(x) {
  x <- trimws(gsub("[(].*?[)]", "", x))
  out <- rep(NA_character_, length(x))
  out[grepl("^(ALP|Labor)$", x, ignore.case = TRUE)] <- "ALP"
  out[grepl("^(LIB|Liberal|Coalition|LNP|NAT|Nationals|Liberal/Nationals)$", x, ignore.case = TRUE)] <- "LNP"
  out[grepl("^(GRN|Greens)$", x, ignore.case = TRUE)] <- "GRN"
  out[grepl("^IND", x)] <- "IND"
  out[grepl("^One Nation$", x, ignore.case = TRUE)] <- "ONP"
  out
}
news_dirs <- function() {
  nr <- fread("external/reference/htv/news-recommendations.csv", showProgress = FALSE)
  nr <- nr[!grepl("^All|ALL", seat)]
  nr[, from_cls := news_map(from_party)]
  nr[is.na(from_cls), from_cls := classify_party(from_party)]
  nr[, X := news_map(recommends_above)]
  nr[, Y := news_map(below)]
  other_major <- fifelse(nr$X == "ALP", "LNP", fifelse(nr$X == "LNP", "ALP", NA_character_))
  fill_y <- is.na(nr$Y) & !nzchar(trimws(nr$below))
  nr[fill_y, Y := other_major[fill_y]]
  nr[, open := recommends_above == "OPEN"]
  keep <- nr[(open | (!is.na(X) & !is.na(Y) & X != Y))]
  cat(sprintf("CHV4 news rows: %d read, %d usable (pair named or open), %d not mappable to a pair\n",
              nrow(nr), nrow(keep), nrow(nr) - nrow(keep)))
  keep[, list(election, seat, from = from_cls, X, Y, open)]
}

# ---------------------------------------------------------------- build the scored table
pairs_with_cards <- function() {
  out <- list()
  # VEC vic2022: per-candidate events matched to class events by seat and round (one exclusion per round)
  ev22 <- vic2022_events()
  cat(sprintf("CHV5 vic2022 per-candidate exclusions: %d in %d seats\n", nrow(ev22), uniqueN(ev22$seat)))
  cd <- card_dirs_vec("vic2022", ev22)
  p22 <- pr[election == "vic2022"]
  if (!is.null(cd)) {
    m <- merge(p22, cd, by = c("election", "seat", "round"), allow.cartesian = TRUE)
    m[, d := mapply(function(r, a, b, al) pos_dir(r, a, b, al), ranks, A, B, alive)]
    m <- m[!is.na(d), list(d = mean(d), n_cards = .N), by = c("election", "seat", "round", "from", "A", "B", "vA", "vB", "w", "y", "alive")]
    m <- merge(m, ev22[, list(seat, round, pile, own_fp)], by = c("seat", "round"), all.x = TRUE)
    m[, source := "vec_card"]
    out[[1]] <- m
    cat(sprintf("CHV6 vic2022 card pairs: %d pair rows, %d events, %d candidates' cards\n", nrow(m),
                uniqueN(m[, list(seat, round)]), uniqueN(m[, list(seat, round)])))
  }
  # news rows: match on election, seat, excluded class; the class must be excluded in exactly one round in that seat
  nd <- news_dirs()
  pn <- pr[election %in% unique(nd$election)]
  once <- pn[, list(nr = uniqueN(round)), by = c("election", "seat", "from")][nr == 1L]
  pn <- merge(pn, once[, list(election, seat, from)], by = c("election", "seat", "from"))
  mm <- merge(pn, nd, by = c("election", "seat", "from"), allow.cartesian = TRUE)
  mm[, d := fifelse(open, 0, fifelse(A == X & B == Y, 1, fifelse(A == Y & B == X, -1, NA_real_)))]
  mm <- mm[!is.na(d), list(d = mean(d), n_cards = .N), by = c("election", "seat", "round", "from", "A", "B", "vA", "vB", "w", "y", "alive")]
  mm[, `:=`(pile = NA_real_, own_fp = NA_real_, source = "news")]
  cat(sprintf("CHV7 news card pairs matched to a distribution: %d rows (%s)\n", nrow(mm),
              paste(mm[, .N, by = election][, sprintf("%s %d", election, N)], collapse = ", ")))
  out[[2]] <- mm
  rbindlist(out, use.names = TRUE, fill = TRUE)
}

cp <- pairs_with_cards()
cp[, group := fifelse(from == "GRN", "GRN", fifelse(from == "IND", "IND", fifelse(from %in% c("ALP", "LNP"), "MAJOR", "MINOR")))]
# centring: mean d within (election, from class, pair) over events with a known card
cp[, dbar := mean(d), by = c("election", "from", "A", "B")]
cp[, dc := d - dbar]

# ---------------------------------------------------------------- beta: fitted on earlier card elections, shrunk
fit_beta <- function(train, col) {
  tr <- train[group != "MAJOR" & get(col) != 0]
  if (nrow(tr) < 3) return(list(common = 0, groups = c(GRN = 0, IND = 0, MINOR = 0), n = nrow(tr), se = NA))
  tr[, off := qlogis(pmin(pmax(h, 0.005), 0.995))]
  tr[, x := get(col)]
  ww <- tr$w / mean(tr$w)
  g1 <- suppressWarnings(stats::glm(y ~ 0 + x + offset(off), family = stats::quasibinomial(), weights = ww, data = tr))
  est <- unname(coef(g1)["x"]); se <- unname(sqrt(diag(stats::vcov(g1)))["x"])
  wc <- PRIOR_SD_COMMON^2 / (PRIOR_SD_COMMON^2 + se^2)
  common <- wc * est
  gr <- c(GRN = common, IND = common, MINOR = common)
  for (g in names(gr)) {
    tg <- tr[group == g]
    if (nrow(tg) < 3 || stats::var(tg$x) == 0) next
    wg <- tg$w / mean(tr$w)
    gg <- suppressWarnings(stats::glm(y ~ 0 + x + offset(off), family = stats::quasibinomial(), weights = wg, data = tg))
    eg <- unname(coef(gg)["x"]); sg <- unname(sqrt(diag(stats::vcov(gg)))["x"])
    if (!is.finite(sg)) next
    k <- PRIOR_SD_GROUP^2 / (PRIOR_SD_GROUP^2 + sg^2)
    gr[g] <- common + k * (eg - common)
  }
  list(common = common, groups = gr, n = nrow(tr), est = est, se = unname(se))
}

ll <- function(y, p, w) { p <- pmin(pmax(p, 1e-6), 1 - 1e-6); -w * (y * log(p) + (1 - y) * log(1 - p)) }

score_rows <- list(); beta_rows <- list(); all_scored <- list()
for (T in CHAIN) {
  tgt <- cp[election == T]
  if (!nrow(tgt)) { cat(sprintf("CHV8 %s: no card pairs, skipped\n", T)); next }
  tgt <- attach_h(copy(tgt), T)
  before <- unique(cp$election)[elections_before(unique(cp$election), T)]
  train <- rbindlist(lapply(before, function(E) attach_h(copy(cp[election == E]), E)))
  bC <- if (nrow(train)) fit_beta(train, "dc") else list(common = 0, groups = c(GRN = 0, IND = 0, MINOR = 0), n = 0, se = NA, est = NA)
  bU <- if (nrow(train)) fit_beta(train, "d") else bC
  beta_rows[[T]] <- data.table(target = T, train = paste(before, collapse = ","), n_train = bC$n,
                               C_est = bC$est %||% NA, C_se = bC$se %||% NA, C_common = bC$common,
                               C_GRN = bC$groups["GRN"], C_IND = bC$groups["IND"], C_MINOR = bC$groups["MINOR"],
                               U_common = bU$common, U_MINOR = bU$groups["MINOR"])
  bg <- function(b, g) ifelse(g == "MAJOR", 0, b$groups[g])
  tgt[, pH := h]
  tgt[, pC := plogis(qlogis(pmin(pmax(h, 0.005), 0.995)) + bg(bC, group) * dc)]
  tgt[, pU := plogis(qlogis(pmin(pmax(h, 0.005), 0.995)) + bg(bU, group) * d)]
  all_scored[[T]] <- tgt
}
sc <- rbindlist(all_scored, fill = TRUE)
fwrite(sc[, !"alive"], file.path(OUT, "flow-htv-scored-pairs.csv"))
cat("CHV9 beta per target (C = centred, primary; U = uncentred; logit units per rank step; shrunk):\n")
print(rbindlist(beta_rows), digits = 3)

# ---------------------------------------------------------------- score tables
clus <- function(dd, a, b) {   # change in log loss per vote, arm a minus b, SE clustered on election-seat
  dd <- dd[, list(D = sum(ll(y, get(a), w) - ll(y, get(b), w)), W = sum(w)), by = intersect(c("election", "seat"), names(dd))]
  m <- sum(dd$D) / sum(dd$W); S <- nrow(dd)
  se <- if (S > 1) sqrt(sum((dd$D - m * dd$W)^2) * S / (S - 1)) / sum(dd$W) else NA_real_
  c(m, se)
}
tab_for <- function(s, label) {
  s[, {
    cC <- clus(.SD, "pC", "pH"); cU <- clus(.SD, "pU", "pH")
    list(scope = label, n_pairs = .N, n_events = uniqueN(paste(seat, round)), n_seats = uniqueN(seat),
         votes = sum(w),
         ll_hist = sum(ll(y, pH, w)) / sum(w), ll_C = sum(ll(y, pC, w)) / sum(w), ll_U = sum(ll(y, pU, w)) / sum(w),
         dC = cC[1], seC = cC[2], dU = cU[1], seU = cU[2],
         mae_hist = 100 * sum(w * abs(y - pH)) / sum(w), mae_C = 100 * sum(w * abs(y - pC)) / sum(w),
         mae_U = 100 * sum(w * abs(y - pU)) / sum(w))
  }, by = election]
}
prim <- sc[group != "MAJOR"]
t1 <- tab_for(prim, "primary (excluded class not ALP/LNP)")
pooled <- prim[, {
  cC <- clus(.SD, "pC", "pH"); cU <- clus(.SD, "pU", "pH")
  list(election = "POOLED", scope = "primary", n_pairs = .N, n_events = uniqueN(paste(election, seat, round)),
       n_seats = uniqueN(paste(election, seat)), votes = sum(w),
       ll_hist = sum(ll(y, pH, w)) / sum(w), ll_C = sum(ll(y, pC, w)) / sum(w), ll_U = sum(ll(y, pU, w)) / sum(w),
       dC = cC[1], seC = cC[2], dU = cU[1], seU = cU[2],
       mae_hist = 100 * sum(w * abs(y - pH)) / sum(w), mae_C = 100 * sum(w * abs(y - pC)) / sum(w),
       mae_U = 100 * sum(w * abs(y - pU)) / sum(w))
}]
t1 <- rbind(t1, pooled, fill = TRUE)
cat("\nCHV10 PRIMARY: log loss per vote (nats, lower is better) and MAE (points of share to A, lower is better);\n")
cat("     dC/dU = arm minus history, SE clustered on seat; only events with a known card are scored\n")
print(t1, digits = 4)
fwrite(t1, file.path(OUT, "flow-htv-score-primary.csv"))
cat("\nCHV11 by excluded group (all chain elections):\n")
print(prim[, list(n_pairs = .N, ll_hist = sum(ll(y, pH, w)) / sum(w), ll_C = sum(ll(y, pC, w)) / sum(w),
                  mae_hist = 100 * sum(w * abs(y - pH)) / sum(w), mae_C = 100 * sum(w * abs(y - pC)) / sum(w)),
           by = c("election", "group")], digits = 4)
maj <- sc[group == "MAJOR"]
if (nrow(maj)) { cat("\nCHV12 Labor/Coalition-excluded card events (reported, not primary; history only, no card term):\n")
  print(maj[, list(n_pairs = .N, ll_hist = sum(ll(y, pH, w)) / sum(w), mae_hist = 100 * sum(w * abs(y - pH)) / sum(w)), by = election]) }
# secondary: vic2022 piles at least half own first preferences
p2 <- prim[election == "vic2022" & !is.na(own_fp) & own_fp / pile >= 0.5]
if (nrow(p2)) { cat("\nCHV13 vic2022, piles >= half own first preferences:\n"); print(tab_for(p2, "vic2022 own-fp >= 50%"), digits = 4) }
# not-two-seats: drop the two largest-gain seats from the pooled primary
gains <- prim[, list(D = sum(ll(y, pC, w) - ll(y, pH, w))), by = c("election", "seat")][order(D)]
if (nrow(gains) > 2) {
  drop2 <- gains[1:2]
  rest <- prim[!paste(election, seat) %in% paste(drop2$election, drop2$seat)]
  cc <- clus(rest, "pC", "pH")
  cat(sprintf("\nCHV14 two largest-gain seats dropped (%s): dC %+.4f SE %.4f\n",
              paste(drop2$election, drop2$seat, collapse = "; "), cc[1], cc[2]))
}
# leave-one-election-out (reported)
cat("\nCHV15 leave-one-election-out, pooled primary dC (SE):\n")
for (E in unique(prim$election)) { cc <- clus(prim[election != E], "pC", "pH"); cat(sprintf("  without %-8s %+.4f (%.4f)\n", E, cc[1], cc[2])) }

# ---------------------------------------------------------------- POST-HOC, DESCRIPTIVE ONLY (not in the prereg; cannot
# trigger step 5): vic2022 leave-one-seat-out. vic2022 is the first election with every candidate's card, so the
# time-forward chain scores it with beta = 0. Here each vic2022 seat is predicted with beta fitted on the OTHER vic2022
# seats (plus earlier card elections). Same-election fitting shares that election's mood, so this is an upper bound on
# what a time-forward fit would get, not a substitute for one.
v22 <- attach_h(copy(cp[election == "vic2022"]), "vic2022")
pre22 <- unique(cp$election)[elections_before(unique(cp$election), "vic2022")]
tr_pre <- rbindlist(lapply(pre22, function(E) attach_h(copy(cp[election == E]), E)))
loso <- rbindlist(lapply(unique(v22$seat), function(S0) {
  held <- v22[v22$seat == S0]
  b <- fit_beta(rbind(tr_pre, v22[v22$seat != S0], fill = TRUE), "dc")
  held[, pH := h]
  held[, pC := plogis(qlogis(pmin(pmax(h, 0.005), 0.995)) + ifelse(group == "MAJOR", 0, b$groups[group]) * dc)]
  held[group != "MAJOR"]
}))
cl <- clus(loso, "pC", "pH")
cat(sprintf("\nCHV21 POST-HOC vic2022 leave-one-seat-out (descriptive, not preregistered): %d pair rows, %d seats; log loss per vote history %.4f, card %.4f, change %+.4f (SE %.4f, clustered on seat); MAE %.2f -> %.2f points\n",
            nrow(loso), uniqueN(loso$seat), sum(ll(loso$y, loso$pH, loso$w)) / sum(loso$w), sum(ll(loso$y, loso$pC, loso$w)) / sum(loso$w),
            cl[1], cl[2], 100 * sum(loso$w * abs(loso$y - loso$pH)) / sum(loso$w), 100 * sum(loso$w * abs(loso$y - loso$pC)) / sum(loso$w)))
print(loso[, list(n_pairs = .N, ll_hist = sum(ll(y, pH, w)) / sum(w), ll_C = sum(ll(y, pC, w)) / sum(w),
                  mae_hist = 100 * sum(w * abs(y - pH)) / sum(w), mae_C = 100 * sum(w * abs(y - pC)) / sum(w)), by = group], digits = 4)

# ---------------------------------------------------------------- Victoria 2026 after-the-fact check (chooses nothing)
# The others' three-way split between Labor, Liberal and Greens in Williamstown and Ivanhoe, history alone and with
# cards, beta fitted on every chain election (all before vic2026), against the VEC's three-candidate count.
all_train <- rbindlist(lapply(unique(cp$election), function(E) attach_h(copy(cp[election == E]), E)))
bC26 <- fit_beta(all_train, "dc"); bU26 <- fit_beta(all_train, "d")
cat(sprintf("\nCHV17 beta for vic2026 (fitted on %d card pair rows): C common %.3f (GRN %.3f IND %.3f MINOR %.3f); U common %.3f MINOR %.3f\n",
            bC26$n, bC26$common, bC26$groups["GRN"], bC26$groups["IND"], bC26$groups["MINOR"], bU26$common, bU26$groups["MINOR"]))
# three-way history: earlier events whose recipients were exactly Labor, Coalition and Greens
ev3 <- tx[votes > 0, list(rset = paste(sort(unique(to)), collapse = "+"), vALP = sum(votes[to == "ALP"]),
                         vLNP = sum(votes[to == "LNP"]), vGRN = sum(votes[to == "GRN"])), by = c("election", "seat", "round", "from")]
ev3 <- ev3[rset == "ALP+GRN+LNP" & elections_before(election, "vic2026")]
h3all <- ev3[, list(ALP = sum(vALP), LNP = sum(vLNP), GRN = sum(vGRN))]
h3all <- unlist(h3all) / sum(unlist(h3all))
h3 <- ev3[, list(n = .N, ALP = sum(vALP), LNP = sum(vLNP), GRN = sum(vGRN)), by = from]
h3_for <- function(k) {
  r <- h3[h3$from == k]
  if (!nrow(r)) return(h3all)
  own <- c(ALP = r$ALP, LNP = r$LNP, GRN = r$GRN); own <- own / sum(own)
  a <- r$n / (r$n + SHRINK_N)
  p <- exp(a * log(pmax(own, 1e-3)) + (1 - a) * log(h3all)); p / sum(p)
}
cat(sprintf("CHV18 three-way history (events with exactly Labor, Coalition, Greens receiving, before vic2026): %d events; all classes ALP %.1f LNP %.1f GRN %.1f\n",
            nrow(ev3), 100 * h3all["ALP"], 100 * h3all["LNP"], 100 * h3all["GRN"]))
hr <- fread("external/reference/htv/vic2026/hand-read-cards.csv", showProgress = FALSE)
hr[, cls := classify_party(fifelse(party == "Independent", "Independent", party))]
hr[, grp := fifelse(cls == "GRN", "GRN", fifelse(cls == "IND", "IND", "MINOR"))]
# position score among the three: top +1, middle 0, bottom -1; open card 0
pos3 <- function(a, l, g) { if (anyNA(c(a, l, g))) return(c(ALP = 0, LNP = 0, GRN = 0)); r <- rank(c(ALP = a, LNP = l, GRN = g)); 2 - r }
S <- t(mapply(pos3, hr$alp_rank, hr$lib_rank, hr$grn_rank))
# centring: the class's mean position over every vic2026 card of that class in a seat with all three standing (parsed
# full cards plus these hand-read ones)
co26 <- vec_cards("vic2026")
sbar <- NULL
if (!is.null(co26)) {
  m26 <- co26[cls %in% c("ALP", "LNP", "GRN"), list(n = uniqueN(cls), ALP = min(rank[cls == "ALP"]), LNP = min(rank[cls == "LNP"]),
                                                   GRN = min(rank[cls == "GRN"])), by = c("district", "file", "rec_cls")]
  m26 <- m26[n == 3L & !rec_cls %in% c("ALP", "LNP", "GRN")]
  if (nrow(m26)) {
    ps <- t(mapply(pos3, m26$ALP, m26$LNP, m26$GRN))
    sbar <- data.table(cls = m26$rec_cls, ps)[, lapply(.SD, mean), by = cls]
    cat("CHV19 vic2026 mean card position by excluded class (+1 top of the three, -1 bottom), parsed full cards:\n"); print(sbar, digits = 2)
  }
}
pred3 <- function(arm) {
  out <- matrix(NA_real_, nrow(hr), 3, dimnames = list(NULL, c("ALP", "LNP", "GRN")))
  for (i in seq_len(nrow(hr))) {
    h <- h3_for(hr$cls[i])
    s <- S[i, ]
    if (arm == "C" && !is.null(sbar) && hr$cls[i] %in% sbar$cls) s <- s - unlist(sbar[sbar$cls == hr$cls[i], c("ALP", "LNP", "GRN")])
    b <- switch(arm, H = 0, C = bC26$groups[hr$grp[i]], U = bU26$groups[hr$grp[i]])
    u <- log(h) + b * s; p <- exp(u); out[i, ] <- p / sum(p)
  }
  out
}
counted <- c(Williamstown = 644 / (2048 + 644 + 1807), Ivanhoe = 232 / (232 + 725 + 742))
for (D in c("Williamstown", "Ivanhoe")) {
  idx <- which(hr$district == D)
  w <- hr$fp_votes[idx]
  res <- sapply(c("H", "C", "U"), function(a) { p <- pred3(a)[idx, , drop = FALSE]; colSums(p * w) / sum(w) })
  cat(sprintf("CHV20 %s, Labor's share of the others' votes at the three-candidate stage: history %.1f%%, centred card %.1f%%, uncentred card %.1f%%; counted %.1f%% (partial count)\n",
              D, 100 * res["ALP", "H"], 100 * res["ALP", "C"], 100 * res["ALP", "U"], 100 * counted[D]))
  print(round(100 * res, 1))
}

saveRDS(list(beta = rbindlist(beta_rows), cp = cp), file.path(OUT, "flow-htv-fit.rds"))
# The card effect R/flow_htv.R reads (flow_htv_beta_for()): centred arm, each target fitted only on card elections
# dated before it. vic2026 uses every chain election. Written ONLY with FLOW_HTV_WRITE_BETA=1 (a reference file, not
# output/); rerun this script whenever a card or transfer file is added, or the table goes stale.
if (identical(Sys.getenv("FLOW_HTV_WRITE_BETA"), "1")) {
  br <- rbindlist(beta_rows)
  bt <- rbind(br[, list(target, n_train, GRN = C_GRN, IND = C_IND, MINOR = C_MINOR)],
              data.table(target = "vic2026", n_train = bC26$n, GRN = bC26$groups[["GRN"]], IND = bC26$groups[["IND"]],
                         MINOR = bC26$groups[["MINOR"]]))
  bt <- melt(bt, id.vars = c("target", "n_train"), variable.name = "group", value.name = "beta")
  bt[, fitted_on := "card elections dated before target (scripts/score_flow_htv.R, prereg-flow-htv-2026-12-01.md)"]
  fwrite(bt[order(target, group)], "external/reference/htv/flow-htv-beta.csv")
  cat("CHV23 wrote external/reference/htv/flow-htv-beta.csv:", nrow(bt), "rows\n")
}
cat("\nCHV16 wrote", OUT, "\n")
