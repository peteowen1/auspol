# Lane B of docs/plans/more-flow-data-2026-12-01.md, step 1: SA1 Census profile + SA1 location, four states.
#
# Reads the ABS 2021 GCP SA1 packs (external/reference/census/sa1-2021/2021_GCP_SA1_for_<STATE>_short-header.zip)
# and the SA1 2021 boundaries, keeps only the numerator/base columns docs/plans/prereg-flow-census-2026-12-01.md
# names, and writes one row per SA1: state, SA1 code, x/y (Australian Albers, EPSG:3577, metres) of the
# point-on-surface, and the eight features' numerators and bases.
#
# Writes ONLY to AUSPOL_FLOW_CENSUS_DIR (default: a folder under tempdir's parent); never under output/.
# Run: powershell.exe -Command 'Rscript "scripts/flow_census_prep.R"'
suppressPackageStartupMessages({ library(data.table); library(sf) })
sf_use_s2(FALSE)
OUT <- Sys.getenv("AUSPOL_FLOW_CENSUS_DIR", "")
if (!nzchar(OUT)) stop("set AUSPOL_FLOW_CENSUS_DIR (a folder outside output/)")
if (grepl("(^|[/\\\\])output([/\\\\]|$)", normalizePath(OUT, winslash = "/", mustWork = FALSE))) stop("refusing to write under output/")
dir.create(OUT, showWarnings = FALSE, recursive = TRUE)
SRC <- "external/reference/census/sa1-2021"
STATES <- c(NSW = "1", VIC = "2", QLD = "3", SA = "4")

rd <- function(zip, st, tab, cols) {
  inner <- sprintf("2021 Census GCP Statistical Area 1 for %s/2021Census_%s_%s_SA1.csv", st, tab, st)
  td <- file.path(tempdir(), st); dir.create(td, showWarnings = FALSE)
  utils::unzip(zip, files = inner, exdir = td, junkpaths = TRUE)
  f <- file.path(td, basename(inner))
  hdr <- names(fread(f, nrows = 0))
  miss <- setdiff(cols, hdr)
  if (length(miss)) stop(st, " ", tab, " missing columns: ", paste(miss, collapse = ", "))
  d <- fread(f, select = c("SA1_CODE_2021", cols), colClasses = list(character = "SA1_CODE_2021"))
  unlink(f); d
}

kid <- paste0("Age_yr_", c("0_4", "5_9", "10_14", "15", "16", "17"), "_P")
c18_34 <- paste0("Age_yr_", c("18", "19", "20_24", "25_29", "30_34"), "_P")
c65p <- paste0("Age_yr_", c("65_69", "70_74", "75_79", "80_84", "85_89", "90_94", "95_99", "100_yr_over"), "_P")
ab <- c("15_24", "25_44", "45_54", "55_64", "65_74", "75_84", "85ov")

all_st <- list()
for (st in names(STATES)) {
  zip <- file.path(SRC, sprintf("2021_GCP_SA1_for_%s_short-header.zip", st))
  if (!file.exists(zip)) stop("missing ", zip)
  g4 <- merge(rd(zip, st, "G04A", c(kid, c18_34)), rd(zip, st, "G04B", c(c65p, "Tot_P")), by = "SA1_CODE_2021")
  cen <- g4[, list(SA1 = SA1_CODE_2021,
                   adults = Tot_P - rowSums(.SD[, kid, with = FALSE]),
                   p15 = Tot_P - Age_yr_0_4_P - Age_yr_5_9_P - Age_yr_10_14_P,
                   n18_34 = rowSums(.SD[, c18_34, with = FALSE]),
                   n65p = rowSums(.SD[, c65p, with = FALSE]))]
  g14 <- rd(zip, st, "G14", c("SB_OSB_NRA_Tot_P", "Religious_affiliation_ns_P", "Tot_P"))
  g14 <- g14[, list(SA1 = SA1_CODE_2021, n_norel = SB_OSB_NRA_Tot_P, rel_base = Tot_P - Religious_affiliation_ns_P)]
  g49 <- rd(zip, st, "G49B", c("P_PGrad_Deg_Total", "P_GradDip_and_GradCert_Total", "P_BachDeg_Total"))
  g49 <- g49[, list(SA1 = SA1_CODE_2021, n_degree = P_PGrad_Deg_Total + P_GradDip_and_GradCert_Total + P_BachDeg_Total)]
  g60 <- rd(zip, st, "G60B", c("P_Tot_TechnicTrades_W", "P_Tot_Labourers"))
  g60 <- g60[, list(SA1 = SA1_CODE_2021, n_trades = P_Tot_TechnicTrades_W + P_Tot_Labourers)]
  g9 <- merge(rd(zip, st, "G09F", paste0("P_Australia_", ab)),
              rd(zip, st, "G09H", c(paste0("P_Tot_", ab), "P_COB_NS_Tot", "P_Tot_Tot")), by = "SA1_CODE_2021")
  g9[, tot15 := rowSums(.SD), .SDcols = paste0("P_Tot_", ab)]
  g9[, aus15 := rowSums(.SD), .SDcols = paste0("P_Australia_", ab)]
  g9[, ns15 := fifelse(P_Tot_Tot > 0, P_COB_NS_Tot * tot15 / P_Tot_Tot, 0)]
  g9 <- g9[, list(SA1 = SA1_CODE_2021, cob_base = tot15 - ns15, n_overseas = pmax(tot15 - aus15 - ns15, 0))]
  g37 <- rd(zip, st, "G37", c("R_Tot_Total", "Ten_type_NS_Total", "Total_Total"))
  g37 <- g37[, list(SA1 = SA1_CODE_2021, n_rent = R_Tot_Total, rent_base = Total_Total - Ten_type_NS_Total)]
  g17 <- rd(zip, st, "G17C", c("P_1500_1749_Tot", "P_1750_1999_Tot", "P_2000_2999_Tot", "P_3000_3499_Tot",
                               "P_3500_more_Tot", "P_PI_NS_ns_Tot", "P_Tot_Tot"))
  g17 <- g17[, list(SA1 = SA1_CODE_2021,
                    n_inc = P_1500_1749_Tot + P_1750_1999_Tot + P_2000_2999_Tot + P_3000_3499_Tot + P_3500_more_Tot,
                    inc_base = P_Tot_Tot - P_PI_NS_ns_Tot)]
  for (t in list(g14, g49, g60, g9, g37, g17)) cen <- merge(cen, t, by = "SA1", all.x = TRUE)
  num <- setdiff(names(cen), "SA1")
  for (cc in num) set(cen, which(is.na(cen[[cc]])), cc, 0)
  cen[, state := st]

  shp <- sprintf("/vsizip/%s/SA1_2021_AUST_GDA2020.shp", normalizePath(file.path(SRC, "SA1_2021_AUST_SHP_GDA2020.zip"), winslash = "/"))
  g <- st_read(shp, quiet = TRUE,
               query = sprintf("SELECT SA1_CODE21 FROM SA1_2021_AUST_GDA2020 WHERE STE_CODE21 = '%s'", STATES[[st]]))
  g <- g[!st_is_empty(g), ]
  g <- st_transform(g, 3577)
  xy <- st_coordinates(st_point_on_surface(st_geometry(g)))
  loc <- data.table(SA1 = g$SA1_CODE21, x = xy[, 1], y = xy[, 2])
  rm(g); invisible(gc())
  n0 <- nrow(cen)
  cen <- merge(cen, loc, by = "SA1")
  cat(sprintf("CEN1 %s: %d SA1 profiles, %d with a location; adults %s\n", st, n0, nrow(cen),
              format(sum(cen$adults), big.mark = ",")))
  stopifnot(nrow(cen) > 0.95 * n0, sum(cen$adults) > 5e5)
  all_st[[st]] <- cen
}
CEN <- rbindlist(all_st, use.names = TRUE)
fwrite(CEN, file.path(OUT, "sa1-census-2021.csv"))
cat(sprintf("CEN2 wrote %s: %d SA1s, %d columns\n", file.path(OUT, "sa1-census-2021.csv"), nrow(CEN), ncol(CEN)))
