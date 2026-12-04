// The per-draw core of simulate_seat_contests(), ported from R on 2026-09-07.
//
// THE CONTRACT IS BYTE-IDENTICAL OUTPUT. Every random number is drawn from R's
// own generator, in the same order the R loop drew it (R::rnorm, R::runif,
// R_unif_index), every sum is accumulated in long double exactly as R's sum()
// does, and every arithmetic expression keeps the R evaluation order (so
// `v[others] * (pool_v - add) / pool_v` is (v * (pool_v - add)) / pool_v, not
// v * ((pool_v - add) / pool_v)). tests/testthat/test-seat-sim.R asserts
// identical() against the R engine with every mechanism switched on, and a
// full federal run was compared byte for byte before this shipped.
//
// Anything the R loop does that this does not is handled by the R engine:
// `party_draws`, and a party count too large for the dense cell tables.
#include <Rcpp.h>
#include <unordered_map>
using namespace Rcpp;

// NO FLOATING-POINT CONTRACTION in this file. R's interpreter rounds every `*`
// and `+` separately; GCC's default -ffp-contract=fast fuses `a * b + c` into
// one FMA (a single rounding) whenever the target has FMA. Ubuntu 26.04's GCC
// 15 targets x86-64-v3 by default, so on the ubuntu-latest CI runner from
// 2026-10-25 the core drifted from the R loop by one ULP in tcp_share and the
// byte-identity tests failed. Done here, not as PKG_CXXFLAGS in src/Makevars,
// because R CMD check --as-cran warns on that flag as non-portable and CI
// treats warnings as errors.
#if defined(__clang__)
#pragma clang fp contract(off)
#elif defined(__GNUC__)
#pragma GCC optimize("fp-contract=off")
#endif

static inline double ld_sum(const std::vector<double>& x, const std::vector<int>& idx) {
  long double s = 0.0L;
  for (size_t t = 0; t < idx.size(); ++t) s += x[idx[t]];
  return (double) s;
}

// [[Rcpp::export]]
List seat_sim_core(NumericMatrix shares, int n_sims, int shift_mode,
                   NumericMatrix shift_mat, NumericVector sd_vec, NumericMatrix chol_t,
                   NumericVector seat_sd_vec, bool has_level, NumericMatrix sd_cell_pre,
                   NumericVector surge_h, IntegerVector surge_party_idx, IntegerVector surge_idx,
                   double surge_floor, NumericVector surge_mu, NumericVector surge_sd,
                   bool surge_from_zero,
                   NumericMatrix cell_mat, LogicalVector cell_has,
                   NumericMatrix ss_mat, LogicalVector ss_has,
                   NumericMatrix pool_mat, bool has_pw, NumericMatrix pw_mat,
                   NumericVector flow_sd_by, double smooth, double fallback_smooth,
                   NumericVector shrink,
                   IntegerVector ov_seat, IntegerVector ov_key, NumericMatrix ov_mat,
                   double fallback_flow_sd = 0,
                   NumericVector ov_sd = NumericVector::create(),
                   bool keep_fp = false,
                   bool has_bo = false,
                   NumericMatrix bo_p = NumericMatrix(0, 0),
                   NumericVector bo_q = NumericVector::create(),
                   bool has_split = false, IntegerVector split_cls = IntegerVector::create(),
                   NumericMatrix split_r = NumericMatrix(0, 0),
                   NumericVector split_fv = NumericVector::create(),
                   bool has_eq = false,
                   NumericMatrix eq = NumericMatrix(0, 0),
                   bool za = false,
                   LogicalMatrix absent = LogicalMatrix(0, 0),
                   bool surge_level = false,
                   NumericVector exhaust_by = NumericVector::create(),
                   bool has_clu = false,
                   NumericMatrix clu_z = NumericMatrix(0, 0),
                   IntegerVector clu_col = IntegerVector::create(),
                   NumericMatrix clu_load = NumericMatrix(0, 0),
                   bool keep_stages = false,
                   double standing_floor = 0.0,
                   NumericMatrix sf_cdf = NumericMatrix(0, 0),
                   IntegerVector sf_n = IntegerVector::create(),
                   double override_smooth = -1.0,
                   double flow_cor_rho = 0.0,
                   NumericMatrix flow_ez = NumericMatrix(0, 0)) {
  const int nseat = shares.nrow(), K = shares.ncol();
  const double f_sr = flow_cor_rho > 0.0 ? std::sqrt(flow_cor_rho) : 0.0;
  const double f_s1 = flow_cor_rho > 0.0 ? std::sqrt(1.0 - flow_cor_rho) : 1.0;
  // KEEP_STAGES (30 Nov 2026, Pete: "who comes second" in three-way seats such as Brunswick): when the elimination loop
  // reaches FOUR and then THREE candidates, add that set of survivors (a bit mask over the K classes) and their vote
  // shares at that moment to a per-seat tally. Reading only: no random numbers, nothing else changes, so a run with it
  // on is byte-identical to one with it off. Not recorded on the Coalition-split path (split seats), which has its own
  // loop. Tally row layout: [count, sum of share of class 0, ..., class K-1].
  std::vector<std::unordered_map<int, std::vector<double> > > st3(keep_stages ? nseat : 0), st4(keep_stages ? nseat : 0);
  // OPTIONAL-PREFERENTIAL EXHAUSTION (R/seat_sim.R EXHAUST_BY, ported 7 Nov 2026): percent of
  // an excluded candidate's votes that reach nobody. One multiply on `pot` per transfer, at the
  // same four places and in the same order as the R loop, so the two engines stay byte-identical.
  const bool has_ex = exhaust_by.size() == K;
  // PER-SEAT CONDITIONAL OVERRIDE, sparse. The shared cell_mat is dense over
  // the key space but has no seat dimension; a per-seat dense table would be
  // nseat * (K+1) * 2^K * K doubles, which is why this is a hash instead.
  // Keyed (seat, packed key) -> row index into ov_mat. Empty when the caller
  // passes no override, and then this costs one bool test per exclusion.
  const bool has_ov = ov_seat.size() > 0;
  const long long KEYSPACE = (long long) (K + 1) * (1LL << K);
  std::unordered_map<long long, int> ov_idx;
  if (has_ov) {
    ov_idx.reserve((size_t) ov_seat.size() * 2);
    for (int t = 0; t < ov_seat.size(); ++t)
      ov_idx[(long long) ov_seat[t] * KEYSPACE + (long long) ov_key[t]] = t;
  }
  IntegerMatrix wins(nseat, K), totals(n_sims, K);
  IntegerMatrix tcp_w(n_sims, nseat), tcp_r(n_sims, nseat);
  NumericMatrix tcp_share(n_sims, nseat);
  std::fill(tcp_w.begin(), tcp_w.end(), NA_INTEGER);
  std::fill(tcp_r.begin(), tcp_r.end(), NA_INTEGER);
  std::fill(tcp_share.begin(), tcp_share.end(), NA_REAL);
  long long n_fb = 0, n_tx = 0, n_recipient_fb_draw = 0, n_bo = 0;
  // AUSPOL_SURGE_LEVEL (R/seat_sim.R surge_level): per seat, draws where the
  // fired surge RAISED the recipient to its drawn level, and draws where it
  // fired but the recipient already sat at or above that level (no change).
  IntegerVector lvl_raise(nseat), lvl_noop(nseat);
  // BREAKOUT MIXTURE: per seat, the columns with p > 0, in column order (the
  // R loop's which()). Empty for every seat when has_bo is false.
  const int n_q = bo_q.size();
  std::vector< std::vector<int> > bo_cols(has_bo ? nseat : 0);
  if (has_bo) for (int i = 0; i < nseat; ++i) for (int k = 0; k < K; ++k) if (bo_p(i, k) > 0) bo_cols[i].push_back(k);
  const double pow2K = std::ldexp(1.0, K);   // 2^K, exact
  const int n_surge = surge_idx.size();
  const bool surge_any = n_surge > 0;
  // KEEP_FP: each draw's primaries (after noise and surge, before any
  // preference is distributed), normalised to 100, for per-seat ranges on the
  // published page. Writes only; draws no random number, so every other
  // output is unchanged. n_sims x nseat x K, column-major like an R array.
  NumericVector fp;
  if (keep_fp) {
    fp = NumericVector((R_xlen_t) n_sims * nseat * K, NA_REAL);
    fp.attr("dim") = IntegerVector::create(n_sims, nseat, K);
  }

  std::vector<double> shift(K), z(K), v(K), base(K), sdc(K), p, w;
  std::vector<int> alive, cand, bo_hit;
  alive.reserve(K); cand.reserve(K); p.reserve(K); w.reserve(K);
  int s_cur = 0;

  // One transfer's destination shares over `tgt`, into `p`: the same lookup,
  // smoothing and noise as the elimination loop below, as R/seat_sim.R's
  // .split_flow(). Used only by the coalition-split count.
  auto split_flow = [&](int i, int from, const std::vector<int>& tgt) {
    const size_t na = tgt.size();
    p.resize(na); w.resize(na);
    if (na == 0) return;
    double mask = 0.0;
    for (size_t t = 0; t < na; ++t) mask += std::ldexp(1.0, tgt[t]);
    const int ki = (int) ((from + 1) * pow2K + mask);
    const double* row = nullptr;
    int stride = 0;
    bool got_cell = false;
    bool is_ov = false;
    double ov_hit_sd = 0.0;
    if (has_ov) {
      std::unordered_map<long long, int>::const_iterator it =
        ov_idx.find((long long) i * KEYSPACE + (long long) ki);
      if (it != ov_idx.end()) {
        got_cell = true;
        is_ov = true;
        row = &ov_mat(it->second, 0);
        stride = ov_mat.nrow();
        if (ov_sd.size() > it->second) ov_hit_sd = ov_sd[it->second];
      }
    }
    if (!got_cell) {
      got_cell = cell_has[ki];
      if (got_cell) { row = &cell_mat(ki, 0); stride = cell_mat.nrow(); }
      else {
        ++n_fb;
        if (ss_has[ki]) { row = &ss_mat(ki, 0); stride = ss_mat.nrow(); }
        else if (has_pw) { row = &pw_mat(from, 0); stride = pw_mat.nrow(); }
        else { row = &pool_mat(from, 0); stride = pool_mat.nrow(); }
      }
    }
    ++n_tx;
    long double ts = 0.0L;
    for (size_t t = 0; t < na; ++t) { w[t] = row[(size_t) tgt[t] * stride]; ts += w[t]; }
    const double tot = (double) ts;
    const double u = 1.0 / (double) na;
    const double sm = (!got_cell) ? std::max(smooth, fallback_smooth)
                      : (is_ov && override_smooth >= 0.0) ? override_smooth : smooth;
    if (tot <= 0) { for (size_t t = 0; t < na; ++t) p[t] = u; }
    else { for (size_t t = 0; t < na; ++t) p[t] = (1.0 - sm) * (w[t] / tot) + sm * u; }
    const double fsd = (ov_hit_sd > 0) ? ov_hit_sd
                       : ((!got_cell) ? std::max(flow_sd_by[from], fallback_flow_sd) : flow_sd_by[from]);
    if (fsd > 0 && na > 1) {
      if (flow_cor_rho > 0.0) {
        for (size_t t = 0; t < na; ++t) {
          const double zs = R::rnorm(0.0, 1.0);
          const double ez = flow_ez(s_cur, from * K + tgt[t]);
          const double e = (f_sr * ez + f_s1 * zs) * (fsd / 100.0);
          const double q = p[t] + e;
          p[t] = q > 0 ? q : 0;
        }
      } else {
        for (size_t t = 0; t < na; ++t) { const double e = R::rnorm(0.0, fsd / 100.0); const double q = p[t] + e; p[t] = q > 0 ? q : 0; }
      }
      long double ps = 0.0L;
      for (size_t t = 0; t < na; ++t) ps += p[t];
      const double psd = (double) ps;
      if (psd > 0) { for (size_t t = 0; t < na; ++t) p[t] = p[t] / psd; }
      else { for (size_t t = 0; t < na; ++t) p[t] = u; }
    }
  };

  RNGScope scope;
  Function matprod("%*%");
  for (int s = 0; s < n_sims; ++s) {
    s_cur = s;
    // ---- statewide shift for this draw, in the R loop's RNG order ----
    if (shift_mode == 0) {
      for (int k = 0; k < K; ++k) shift[k] = shift_mat(s, k);
    } else if (shift_mode == 1) {
      for (int k = 0; k < K; ++k) shift[k] = R::rnorm(0.0, sd_vec[k]);
    } else {
      // The R loop does `as.vector(chol_t %*% rnorm(K)) * sd_vec`. The product
      // is R's own `%*%`, i.e. whatever BLAS this R links to -- a hand-written
      // accumulation matched reference BLAS on Windows and NOT the Linux CI
      // runner's BLAS (last-bit differences, 2026-09-07). So the product is
      // delegated to R's `%*%` itself, which makes the identity hold on any
      // platform by construction. 20,000 calls cost well under a second.
      NumericVector zz(K);
      for (int k = 0; k < K; ++k) zz[k] = R::rnorm(0.0, 1.0);
      NumericVector y = matprod(chol_t, zz);
      for (int k = 0; k < K; ++k) shift[k] = y[k] * sd_vec[k];
    }
    for (int i = 0; i < nseat; ++i) {
      for (int k = 0; k < K; ++k) base[k] = shares(i, k);
      if (!has_level) { for (int k = 0; k < K; ++k) sdc[k] = seat_sd_vec[k]; }
      else { for (int k = 0; k < K; ++k) sdc[k] = sd_cell_pre(i, k); }
      for (int k = 0; k < K; ++k) {
        // empirical error distribution (R/seat_sim.R .eq_z): one uniform, linear interpolation
        double e;
        if (has_eq) {
          const int Q = eq.ncol();
          const double u = R::runif(0.0, 1.0);
          const double pos = u * (Q - 1);
          double i0d = std::floor(pos);
          const double fr = pos - i0d;
          int i0 = (int) i0d; if (i0 > Q - 1) i0 = Q - 1;
          const int i1 = i0 + 1 > Q - 1 ? Q - 1 : i0 + 1;
          const double a = eq(k, i0), b = eq(k, i1);
          e = sdc[k] * (a + fr * (b - a));
        } else {
          e = R::rnorm(0.0, sdc[k]);
        }
        v[k] = base[k] + shift[k] + e;
        // SEAT CLUSTER FACTOR (AUSPOL_SEAT_CLUSTER_COR, R/seat_cluster.R): one standard normal per
        // (draw, cluster, class), precomputed in R on its own stream, times this cell's loading.
        // Draws no random number here, so the off path is the old run exactly.
        if (has_clu && clu_col[i] >= 0) v[k] = v[k] + clu_load(i, k) * clu_z(s, clu_col[i] + k);
        if (v[k] < 0) v[k] = 0;
        if (za && absent(i, k)) v[k] = 0;   // not standing (R/seat_sim.R absent_m)
      }
      // ---- breakout mixture (R/seat_sim.R, same RNG order and arithmetic) ----
      // RNG order: one uniform per eligible cell in column order, THEN one more
      // per breakout that fired -- the R loop draws the first set vectorised.
      bo_hit.clear();
      if (has_bo) for (size_t t = 0; t < bo_cols[i].size(); ++t) {
        const int k = bo_cols[i][t];
        if (R::runif(0.0, 1.0) < bo_p(i, k)) bo_hit.push_back(k);
      }
      for (size_t t = 0; t < bo_hit.size(); ++t) {
        const int k = bo_hit[t];
        {
          const double x = R::runif(0.0, 1.0) * (double) (n_q - 1);
          const double i0 = std::floor(x);
          const double fr = x - i0;
          const int ii = (int) i0;
          const double lo = bo_q[ii];
          const double hi = (ii + 1 < n_q) ? bo_q[ii + 1] : lo;
          const double B = lo + fr * (hi - lo);
          long double sv = 0.0L;
          for (int kk = 0; kk < K; ++kk) sv += v[kk];
          const double S = (double) sv;
          const double rest = S - v[k];
          if (S > 0 && rest > 0) {
            const double nv = B / 100.0 * S;
            const double f = (S - nv) / rest;
            for (int kk = 0; kk < K; ++kk) if (kk != k) v[kk] = v[kk] * f;
            v[k] = nv;
            ++n_bo;
          }
        }
      }
      // ---- insurgency surge ----
      if (surge_h[i] > 0 && surge_any) {
        int j0 = surge_party_idx[i];              // 1-based or NA
        if (j0 != NA_INTEGER && v[j0 - 1] <= 0 && !surge_from_zero) { j0 = NA_INTEGER; ++n_recipient_fb_draw; }
        cand.clear();
        if (j0 != NA_INTEGER) cand.push_back(j0 - 1);
        else for (int t = 0; t < n_surge; ++t) { const int c = surge_idx[t] - 1; if (v[c] >= surge_floor) cand.push_back(c); }
        if (!cand.empty() && R::runif(0.0, 1.0) < surge_h[i]) {
          int j;
          if (j0 != NA_INTEGER) j = j0 - 1;
          else { j = cand[0]; for (size_t t = 1; t < cand.size(); ++t) if (v[cand[t]] > v[j]) j = cand[t]; }
          double add = R::rnorm(surge_mu[i], surge_sd[i]);
          if (surge_level) {
            // LEVEL, not gain: the draw is the share the recipient reaches
            // (surge_mu is the mean vote of past emergence WINNERS, who started
            // near zero). Relative to this draw's own total, as the breakout
            // does, so the rule is scale-free. Same random number as the gain
            // rule, so the two modes share every draw.
            long double sv = 0.0L;
            for (int k = 0; k < K; ++k) sv += v[k];
            const double target = add / 100.0 * (double) sv;
            if (target > v[j]) add = target - v[j];
            else { add = 0; ++lvl_noop[i]; }
          }
          if (add > 0) {
            long double pv = 0.0L;
            for (int k = 0; k < K; ++k) if (k != j) pv += v[k];
            const double pool_v = (double) pv;
            if (pool_v > add) {
              for (int k = 0; k < K; ++k) if (k != j) v[k] = (v[k] * (pool_v - add)) / pool_v;
              v[j] = v[j] + add;
              if (surge_level) ++lvl_raise[i];
            }
          }
        }
      }
      if (keep_fp) {
        long double fs = 0.0L;
        for (int k = 0; k < K; ++k) fs += v[k];
        const double fsum = (double) fs;
        if (fsum > 0) for (int k = 0; k < K; ++k)
          fp[(R_xlen_t) s + (R_xlen_t) n_sims * ((R_xlen_t) i + (R_xlen_t) nseat * k)] = 100.0 * v[k] / fsum;
      }
      // ---- coalition split (R/seat_sim.R, same order and arithmetic) ----
      // The junior Coalition candidate holds jv, outside the class vector; the
      // split slot always holds a live candidate of that class. split_cls is 1-based per seat
      // (0: no split); the Coalition split and the class split (AUSPOL_CLASS_SPLIT) share this count.
      if (has_split && split_cls[i] > 0 && split_r(s, i) > 0 && v[split_cls[i] - 1] > 0) {
        const int L = split_cls[i] - 1;
        const double split_f = split_fv[i];
        double jv = split_r(s, i) * v[L];
        v[L] = v[L] - jv;
        bool jal = true;
        alive.clear();
        for (int k = 0; k < K; ++k) if (v[k] > 0) alive.push_back(k);
        const size_t n0 = alive.size();
        std::vector<int> others;
        while (alive.size() + (jal ? 1 : 0) > 2) {
          // keep_stages on the split path: candidates still in = alive + the split-off one; while the split candidate is
          // in, its class shows once with both candidates' votes together (a mask cannot hold a class twice)
          if (keep_stages) {
            const size_t nc = alive.size() + (jal ? 1 : 0);
            if (nc == 3 || nc == 4) {
              int mask_s = 0; long double tot_s = jal ? (long double) jv : 0.0L;
              for (size_t t = 0; t < alive.size(); ++t) { mask_s |= (1 << alive[t]); tot_s += v[alive[t]]; }
              if (jal) mask_s |= (1 << L);
              std::vector<double>& acc = (nc == 3 ? st3 : st4)[i][mask_s];
              if (acc.empty()) acc.assign(K + 1, 0.0);
              acc[0] += 1.0;
              if (tot_s > 0) {
                for (size_t t = 0; t < alive.size(); ++t) acc[1 + alive[t]] += v[alive[t]] / (double) tot_s;
                if (jal) acc[1 + L] += jv / (double) tot_s;
              }
            }
          }
          int from_pos = 0;
          for (size_t t = 1; t < alive.size(); ++t) if (v[alive[t]] < v[alive[from_pos]]) from_pos = t;
          const int from = alive[from_pos];
          if (jal && jv < v[from]) {
            double pot = jv;
            if (has_ex && exhaust_by[L] > 0) pot = pot * (1 - exhaust_by[L] / 100);
            jv = 0; jal = false;
            others.clear();
            for (size_t t = 0; t < alive.size(); ++t) if (alive[t] != L) others.push_back(alive[t]);
            split_flow(i, L, others);
            v[L] = v[L] + split_f * pot;
            for (size_t t = 0; t < others.size(); ++t) v[others[t]] = v[others[t]] + ((1 - split_f) * pot) * p[t];
          } else if (jal && from == L) {
            double pot = v[L];
            if (has_ex && exhaust_by[L] > 0) pot = pot * (1 - exhaust_by[L] / 100);
            others.clear();
            for (size_t t = 0; t < alive.size(); ++t) if (alive[t] != L) others.push_back(alive[t]);
            split_flow(i, L, others);
            for (size_t t = 0; t < others.size(); ++t) v[others[t]] = v[others[t]] + ((1 - split_f) * pot) * p[t];
            v[L] = jv + split_f * pot;
            jv = 0; jal = false;
          } else {
            double pot = v[from];
            if (has_ex && exhaust_by[from] > 0) pot = pot * (1 - exhaust_by[from] / 100);
            alive.erase(alive.begin() + from_pos);
            split_flow(i, from, alive);
            std::vector<double> add(alive.size());
            for (size_t t = 0; t < alive.size(); ++t) add[t] = pot * p[t];
            if (jal) {
              size_t li = 0;
              for (size_t t = 0; t < alive.size(); ++t) if (alive[t] == L) li = t;
              const double fr_j = jv / (v[L] + jv);
              jv = jv + add[li] * fr_j;
              add[li] = add[li] * (1 - fr_j);
            }
            for (size_t t = 0; t < alive.size(); ++t) v[alive[t]] = v[alive[t]] + add[t];
            v[from] = 0;
          }
        }
        int wk; int fin0, fin1;
        if (jal) {
          wk = L; fin0 = L; fin1 = L;
          tcp_w(s, i) = L + 1; tcp_r(s, i) = L + 1;
          tcp_share(s, i) = std::max(v[L], jv) / (v[L] + jv);
        } else {
          int wpos = 0;
          for (size_t t = 1; t < alive.size(); ++t) if (v[alive[t]] > v[alive[wpos]]) wpos = t;
          wk = alive[wpos];
          fin0 = alive.size() > 0 ? alive[0] : wk; fin1 = alive.size() > 1 ? alive[1] : wk;
          if (alive.size() == 2) {
            tcp_w(s, i) = wk + 1;
            tcp_r(s, i) = alive[1 - wpos] + 1;
            tcp_share(s, i) = v[wk] / ld_sum(v, alive);
          }
        }
        if (standing_floor > 0.0) {
          if (sf_n[i] > 1 && R::runif(0.0, 1.0) < standing_floor) {
            const double u2 = R::runif(0.0, 1.0);
            for (int k = 0; k < K; ++k) {
              if (sf_cdf(i, k) >= 0.0 && u2 <= sf_cdf(i, k)) { wk = k; break; }
            }
          }
        } else if (shrink[i] > 0 && n0 > 1 && R::runif(0.0, 1.0) < shrink[i]) {
          const int pick = (int) R_unif_index(2.0);
          wk = pick == 0 ? fin0 : fin1;
        }
        wins(i, wk) += 1;
        totals(s, wk) += 1;
        continue;
      }
      // ---- eliminations ----
      alive.clear();
      for (int k = 0; k < K; ++k) if (v[k] > 0) alive.push_back(k);
      while (alive.size() > 2) {
        if (keep_stages && (alive.size() == 3 || alive.size() == 4)) {
          int mask_s = 0; long double tot_s = 0.0L;
          for (size_t t = 0; t < alive.size(); ++t) { mask_s |= (1 << alive[t]); tot_s += v[alive[t]]; }
          std::vector<double>& acc = (alive.size() == 3 ? st3 : st4)[i][mask_s];
          if (acc.empty()) acc.assign(K + 1, 0.0);
          acc[0] += 1.0;
          if (tot_s > 0) for (size_t t = 0; t < alive.size(); ++t) acc[1 + alive[t]] += v[alive[t]] / (double) tot_s;
        }
        int from_pos = 0;
        for (size_t t = 1; t < alive.size(); ++t) if (v[alive[t]] < v[alive[from_pos]]) from_pos = t;
        const int from = alive[from_pos];
        double pot = v[from];
        if (has_ex && exhaust_by[from] > 0) pot = pot * (1 - exhaust_by[from] / 100);
        alive.erase(alive.begin() + from_pos);
        double mask = 0.0;
        for (size_t t = 0; t < alive.size(); ++t) mask += std::ldexp(1.0, alive[t]);
        const double key = (from + 1) * pow2K + mask;   // R's from is 1-based
        const int ki = (int) key;                       // exact: key < (K+1) * 2^K
        // Rcpp matrices are column-major: the element for party k on a row
        // sits `k * nrow` doubles past that row's first element, so every
        // source below carries its own stride.
        const double* row;
        int stride = 0;
        bool got_cell = false;
        bool is_ov = false;
        // PER-CELL FLOW UNCERTAINTY. ov_sd carries one fitted sd per override
        // row -- how much THIS flow actually drifts between elections, from
        // scripts/fit_flow_drift.R, which measures 2.7 to 17.5 points
        // depending on how many events back the rate, how many survivors are
        // in the contest, and how stale it is. A single global flow_sd cannot
        // express that range, which is why the blanket version made federal
        // log loss worse. 0 means "not supplied", and the old per-source
        // behaviour applies unchanged.
        double ov_hit_sd = 0.0;
        // PER-SEAT override, consulted BEFORE the shared table -- the same
        // order R/seat_sim.R:1046 uses. A hit sets got_cell, so it takes plain
        // `smooth` and NOT max(smooth, fallback_smooth): an override row is a
        // claim about THIS contest, which is exactly what a real cell is and
        // what a pooled fallback is not.
        if (has_ov) {
          std::unordered_map<long long, int>::const_iterator it =
            ov_idx.find((long long) i * KEYSPACE + (long long) ki);
          if (it != ov_idx.end()) {
            got_cell = true;
            is_ov = true;
            row = &ov_mat(it->second, 0);
            stride = ov_mat.nrow();
            if (ov_sd.size() > it->second) ov_hit_sd = ov_sd[it->second];
          }
        }
        if (!got_cell) {
          got_cell = cell_has[ki];
          if (got_cell) { row = &cell_mat(ki, 0); stride = cell_mat.nrow(); }
          else {
            ++n_fb;
            if (ss_has[ki]) { row = &ss_mat(ki, 0); stride = ss_mat.nrow(); }
            else if (has_pw) { row = &pw_mat(from, 0); stride = pw_mat.nrow(); }
            else { row = &pool_mat(from, 0); stride = pool_mat.nrow(); }
          }
        }
        ++n_tx;
        const size_t na = alive.size();
        w.resize(na); p.resize(na);
        long double ts = 0.0L;
        for (size_t t = 0; t < na; ++t) { w[t] = row[(size_t) alive[t] * stride]; ts += w[t]; }
        const double tot = (double) ts;
        const double u = 1.0 / (double) na;
        const double sm = (!got_cell) ? std::max(smooth, fallback_smooth)
                          : (is_ov && override_smooth >= 0.0) ? override_smooth : smooth;
        if (tot <= 0) { for (size_t t = 0; t < na; ++t) p[t] = u; }
        else { for (size_t t = 0; t < na; ++t) p[t] = (1.0 - sm) * (w[t] / tot) + sm * u; }
        // FALLBACK-ONLY EXTRA NOISE, same condition fallback_smooth already
        // uses. A fallback row is not a measurement of THIS contest, so it
        // gets AT LEAST fallback_flow_sd on top of whatever flow_sd_by[from]
        // already gives it; a real exact-cell hit is untouched. See the
        // fallback_flow_sd docstring in R/seat_sim.R.
        const double fsd = (ov_hit_sd > 0) ? ov_hit_sd
                           : ((!got_cell) ? std::max(flow_sd_by[from], fallback_flow_sd) : flow_sd_by[from]);
        if (fsd > 0 && na > 1) {
          if (flow_cor_rho > 0.0) {
            for (size_t t = 0; t < na; ++t) {
              const double zs = R::rnorm(0.0, 1.0);
              const double ez = flow_ez(s, from * K + alive[t]);
              const double e = (f_sr * ez + f_s1 * zs) * (fsd / 100.0);
              const double q = p[t] + e;
              p[t] = q > 0 ? q : 0;
            }
          } else {
            for (size_t t = 0; t < na; ++t) { const double e = R::rnorm(0.0, fsd / 100.0); const double q = p[t] + e; p[t] = q > 0 ? q : 0; }
          }
          long double ps = 0.0L;
          for (size_t t = 0; t < na; ++t) ps += p[t];
          const double psd = (double) ps;
          if (psd > 0) { for (size_t t = 0; t < na; ++t) p[t] = p[t] / psd; }
          else { for (size_t t = 0; t < na; ++t) p[t] = u; }
        }
        for (size_t t = 0; t < na; ++t) v[alive[t]] = v[alive[t]] + pot * p[t];
        v[from] = 0;
      }
      // ---- winner, TCP, shrink ----
      // Every party at or below zero after noise leaves nothing alive. The R
      // loop credits nobody for that seat-draw (an integer(0) index is a
      // no-op on `wins`/`totals`, TCP is not written, and the shrink toss
      // short-circuits before its runif), so this does the same: no write,
      // no random number. Found by review 2026-09-07 -- alive[0] on an empty
      // vector was undefined behaviour and mis-credited a party.
      if (alive.empty()) continue;
      int wpos = 0;
      for (size_t t = 1; t < alive.size(); ++t) if (v[alive[t]] > v[alive[wpos]]) wpos = t;
      int wk = alive[wpos];
      if (alive.size() == 2) {
        tcp_w(s, i) = wk + 1;
        tcp_r(s, i) = alive[1 - wpos] + 1;
        tcp_share(s, i) = v[wk] / ld_sum(v, alive);
      }
      if (standing_floor > 0.0) {
        if (sf_n[i] > 1 && R::runif(0.0, 1.0) < standing_floor) {
          const double u2 = R::runif(0.0, 1.0);
          for (int k = 0; k < K; ++k) {
            if (sf_cdf(i, k) >= 0.0 && u2 <= sf_cdf(i, k)) { wk = k; break; }
          }
        }
      } else if (shrink[i] > 0 && alive.size() > 1 && R::runif(0.0, 1.0) < shrink[i]) {
        const int pick = (int) R_unif_index((double) alive.size());
        wk = alive[pick];
      }
      wins(i, wk) += 1;
      totals(s, wk) += 1;
    }
  }
  // stages: per seat, one matrix per stage with rows = survivor sets seen, columns = [mask, count, mean share per class]
  List stages = R_NilValue;
  if (keep_stages) {
    List s3(nseat), s4(nseat);
    for (int which = 0; which < 2; ++which) {
      std::vector<std::unordered_map<int, std::vector<double> > >& src = which == 0 ? st3 : st4;
      for (int i = 0; i < nseat; ++i) {
        NumericMatrix m((int) src[i].size(), K + 2); int r = 0;
        for (std::unordered_map<int, std::vector<double> >::const_iterator it = src[i].begin(); it != src[i].end(); ++it, ++r) {
          m(r, 0) = it->first; m(r, 1) = it->second[0];
          for (int k = 0; k < K; ++k) m(r, 2 + k) = it->second[0] > 0 ? it->second[1 + k] / it->second[0] : 0.0;
        }
        if (which == 0) s3[i] = m; else s4[i] = m;
      }
    }
    stages = List::create(_["three"] = s3, _["four"] = s4);
  }
  return List::create(_["stages"] = stages, _["wins"] = wins, _["totals"] = totals, _["tcp_w"] = tcp_w,
                      _["tcp_r"] = tcp_r, _["tcp_share"] = tcp_share,
                      _["n_fb"] = (double) n_fb, _["n_tx"] = (double) n_tx,
                      _["n_recipient_fb_draw"] = (double) n_recipient_fb_draw,
                      _["n_bo"] = (double) n_bo,
                      _["lvl_raise"] = lvl_raise, _["lvl_noop"] = lvl_noop,
                      _["fp"] = keep_fp ? (SEXP) fp : R_NilValue);
}
