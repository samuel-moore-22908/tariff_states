//------------------------------------------------------------------------------
** ETA (AKA employment response: how state x sector employment moves with the burden B)
//------------------------------------------------------------------------------

** d4 ln E = eta_1 d4 B^(1) + eta_2 d4 B^(2) + state + quarter + sector + COVID x sector + state x sector effects
** B the net tariff effect on value added (04), differenced within each episode's burden
** two runs: unweighted, and weighted by the state-sector's previous-year employment (main)

** run from the repository root, so the later steps find code/stata/_common.do
cd "C:\Users\smoor\GitHub\tariff_chain"

do "code/stata/_common.do"

//------------------------------------------------------------------------------
** 0. Burden: year-over-year change in B within each episode (04)
//------------------------------------------------------------------------------

** each quarter keeps its own episode's burden: 2018-19 before 2024Q4, 2025-26 from it
tempfile burden
local first 1
foreach episode in "2018-19" "2025-26" {

	use "$PROC/burden.dta", clear
	keep if episode == "`episode'"

	** year-over-year (four-quarter) difference within each state x sector cell
	egen long cellid = group(state_abbr bea_code)
	gen int tq = yq(floor(q/10), mod(q,10))
	xtset cellid tq
	gen double d4_B = B - L4.B
	xtset, clear
	drop cellid tq

	if "`episode'" == "2018-19" keep if q < 20244
	else keep if q >= 20244
	keep state_abbr bea_code q B d4_B
	if `first' save `burden'
	else {
		append using `burden'
		save `burden', replace
	}
	local first 0

}

//------------------------------------------------------------------------------
** 1. Employment: LHS, weights and the eta panel
//------------------------------------------------------------------------------

** LHS: year-over-year change in log employment (00b)
use "$PROC/employment_quarterly.dta", clear
gen double d4_ly = ln(employment) - ln(employment_year_ago) if employment_year_ago > 0
merge 1:1 state_abbr bea_code q using `burden', keep(match) nogen
drop if missing(d4_ly) | missing(d4_B)

** weight: the state-sector's previous-year employment (00b), current employment where that is missing
gen int year = floor(q/10)
merge m:1 state_abbr bea_code year using "$PROC/employment_lagged.dta", keep(master match) nogen
replace wt_emp = employment if !(wt_emp > 0) | missing(wt_emp)

keep if inrange(q, 20151, 20262)   // sample window: 2015Q1-2026Q2

** separate the burden by tariff episode
gen double d4_B_p1 = cond(q <  20244, d4_B, 0)
gen double d4_B_p2 = cond(q >= 20244, d4_B, 0)

** COVID fixed effect: one group per sector x quarter in 2020Q1-2021Q4, a single group for every other quarter
** saved as cov, the name 08_reduced reads
gen str40 cov_s = cond(inrange(q, 20201, 20214), bea_code + "|" + string(q), "none")
egen long cov = group(cov_s)
drop cov_s
save "$PROC/eta_panel.dta", replace

//------------------------------------------------------------------------------
** 2. Run Regressions
//------------------------------------------------------------------------------

* FEs
rename cov covidxSector
egen long sector = group(bea_code)
egen long state = group(state_abbr)
egen long statexSector = group(state_abbr bea_code)

* results file: one row per regressor x specification
postfile results str12 stage str60 spec str16 x double(b se se2way) long(N clusters) double(r2_within kish_n) ///
	using "$PROC/results_eta.dta", replace

local spec1 "by episode, unweighted"
local w1    ""

local spec2 "by episode, lagged weights"
local w2    "[aw=wt_emp]"

forvalues j = 1/2 {

	** SEs clustered by sector
	reghdfe d4_ly d4_B_p1 d4_B_p2 `w`j'', absorb(state q sector covidxSector statexSector) vce(cluster sector)
	matrix bhat = e(b)
	matrix V1 = e(V)
	local N = e(N)
	local G = e(N_clust)
	local r2w = e(r2_within)

	** Kish effective sample size of the weights, (sum of w)^2 / (sum of w^2); N when unweighted
	local kish = `N'
	if `j' == 2 {
		gen double kish_w = wt_emp if e(sample)
		qui summ kish_w
		local sum_w = r(sum)
		qui replace kish_w = kish_w^2
		qui summ kish_w
		local kish = `sum_w'^2 / r(sum)
		drop kish_w
	}

	** the same regression with SEs clustered two ways, by sector and by state
	qui reghdfe d4_ly d4_B_p1 d4_B_p2 `w`j'', absorb(state q sector covidxSector statexSector) vce(cluster sector state)
	matrix V2 = e(V)

	local k = 0
	foreach x in d4_B_p1 d4_B_p2 {
		local ++k
		post results ("eta") ("`spec`j''") ("`x'") (bhat[1,`k']) (sqrt(V1[`k',`k'])) (sqrt(V2[`k',`k'])) ///
			(`N') (`G') (`r2w') (`kish')
	}

}

postclose results
use "$PROC/results_eta.dta", clear
export delimited using "$TAB/results_eta.csv", replace
