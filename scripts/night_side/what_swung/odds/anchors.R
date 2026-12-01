# ANCHORS for the vote-odds model -- written 2026-11-30 BEFORE the first fit was run.
# Each is checked on the point estimate (pass/fail) and we also report whether the
# 90% district-bootstrap range excludes zero. A failure is reported, never hidden.
#
# (a) bachelor degree or higher raises the Greens:          g[GRN, degree]  > 0
# (b) 75+ raises the Coalition and lowers the Greens:        g[LNP, a75p] > 0 and g[GRN, a75p] < 0
#     (relative to the 35-54 reference band)
# (c) trades/labourers raises One Nation:                    g[ONP, trades] > 0
# (d) renting raises Greens or Labor:                        g[GRN, renter] > 0 or g[ALP, renter] > 0
# (e) every implied probability for each of the 20 profiles below lies in [0, 1]
#     (reported BEFORE any clipping; the profile file below is fixed in advance).

ANCHORS <- list(
  a = list(text = "bachelor+ raises the Greens",
           test = function(G) G["degree", "GRN"] > 0, terms = list(c("degree", "GRN"))),
  b = list(text = "75+ raises the Coalition and lowers the Greens",
           test = function(G) G["a75p", "LNP"] > 0 && G["a75p", "GRN"] < 0,
           terms = list(c("a75p", "LNP"), c("a75p", "GRN"))),
  c = list(text = "trades/labourers raises One Nation",
           test = function(G) G["trades", "ONP"] > 0, terms = list(c("trades", "ONP"))),
  d = list(text = "renting raises Greens or Labor",
           test = function(G) G["renter", "GRN"] > 0 || G["renter", "ALP"] > 0,
           terms = list(c("renter", "GRN"), c("renter", "ALP")))
)

# The 20 profiles. Characteristics not listed are 0. Age reference band is 35-54.
# trades = works in technicians & trades or labourers; inc1500 = personal income $1,500+/week;
# lang_other = speaks a language other than English at home.
PROFILES <- list(
  list(id = "P01", label = "45-year-old Australian-born man, no degree, owns home, office job, under $1,500/wk (the reference person)", x = c()),
  list(id = "P02", label = "25-year-old woman, renter, bachelor degree, Australian-born", x = c(a18_34 = 1, female = 1, renter = 1, degree = 1)),
  list(id = "P03", label = "25-year-old man, renter, bachelor degree, Australian-born", x = c(a18_34 = 1, renter = 1, degree = 1)),
  list(id = "P04", label = "60-year-old home-owning tradie (man), no degree", x = c(a55_74 = 1, trades = 1)),
  list(id = "P05", label = "80-year-old woman, owns home, Australian-born", x = c(a75p = 1, female = 1)),
  list(id = "P06", label = "80-year-old man born overseas, speaks another language at home, owns home", x = c(a75p = 1, overseas = 1, lang_other = 1)),
  list(id = "P07", label = "40-year-old woman, degree, owns home, earns $1,500+/wk", x = c(female = 1, degree = 1, inc1500 = 1)),
  list(id = "P08", label = "45-year-old man, degree, owns home, earns $1,500+/wk", x = c(degree = 1, inc1500 = 1)),
  list(id = "P09", label = "30-year-old male tradie, renter", x = c(a18_34 = 1, trades = 1, renter = 1)),
  list(id = "P10", label = "22-year-old woman, renter, no degree", x = c(a18_34 = 1, female = 1, renter = 1)),
  list(id = "P11", label = "50-year-old woman born overseas, another language at home, renter, no degree", x = c(female = 1, overseas = 1, lang_other = 1, renter = 1)),
  list(id = "P12", label = "45-year-old man born overseas, another language at home, tradie, owns home", x = c(overseas = 1, lang_other = 1, trades = 1)),
  list(id = "P13", label = "65-year-old woman, degree, owns home (retired)", x = c(a55_74 = 1, female = 1, degree = 1)),
  list(id = "P14", label = "65-year-old man, no degree, owns home (retired)", x = c(a55_74 = 1)),
  list(id = "P15", label = "30-year-old born overseas, another language at home, degree, renter (man)", x = c(a18_34 = 1, overseas = 1, lang_other = 1, degree = 1, renter = 1)),
  list(id = "P16", label = "45-year-old Australian-born woman, no degree, renter", x = c(female = 1, renter = 1)),
  list(id = "P17", label = "60-year-old male tradie earning $1,500+/wk, owns home", x = c(a55_74 = 1, trades = 1, inc1500 = 1)),
  list(id = "P18", label = "28-year-old woman, degree, owns home, earns $1,500+/wk", x = c(a18_34 = 1, female = 1, degree = 1, inc1500 = 1)),
  list(id = "P19", label = "80-year-old woman born overseas, another language at home", x = c(a75p = 1, female = 1, overseas = 1, lang_other = 1)),
  list(id = "P20", label = "45-year-old Australian-born male labourer, renter", x = c(trades = 1, renter = 1))
)
