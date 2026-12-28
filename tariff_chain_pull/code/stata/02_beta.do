//------------------------------------------------------------------------------
** BETA (AKA protection: own tariffs raise state x sector value added)
//------------------------------------------------------------------------------

** run from the repository root, so the later steps (04-10) find code/stata/_common.do
cd "C:\Users\smoor\GitHub\tariff_chain"

do "code/stata/_common.do"

//------------------------------------------------------------------------------
** 0. Controls: fitted input cost and energy prices
//------------------------------------------------------------------------------

** fitted cost control: year-over-year change in theta's fitted cost term (01), within each episode
use "$PROC/fitted_cost.dta", clear
egen long cellid = group(state_abbr bea_code episode)
gen int tq = yq(floor(q/10), mod(q,10))
xtset cellid tq
gen double dcost = cost_va - L4.cost_va
xtset, clear
drop cellid tq

** each quarter keeps its own episode: 2018-19 before 2024Q4, 2025-26 from it
keep if (q < 20244 & episode == "2018-19") | (q >= 20244 & episode == "2025-26")
keep state_abbr bea_code q dcost
tempfile dcost
save `dcost'

** energy control: theta's control, one value per sector x quarter. Nominal value added of oil, petroleum and
** energy-intensive sectors swings with oil prices (the 2019 fall, the 2026 shock), which coincided with tariff changes
use "$PROC/theta_panel.dta", clear
collapse (mean) energy, by(bea_code q)
tempfile energy
save `energy'

//------------------------------------------------------------------------------
** 1. Create the Value Added Measure for the LHS
//------------------------------------------------------------------------------

** state value added = national sector value added x the state's share of the sector
** main share (p): the state's QCEW wage share in the same quarter, year-ago share from the same QCEW file
** alternatives: QCEW employment share in the same quarter (q), previous-year wage share (w)
** each nominal (n) and real (r)

tempfile parts
local first 1
foreach base_year in 2017 2024 {

	** bring in state shares and national value added
	use "$PROC/state_gdp.dta", clear
	keep state_abbr bea_code q wage_sh
	merge m:1 bea_code q using "$PROC/national_value_added.dta", keep(master match) nogen ///
		keepusing(ln_va_nominal ln_va_real d4_ln_va_nominal d4_ln_va_real)
	merge 1:1 state_abbr bea_code q using "$PROC/state_employment_shares.dta", keep(master match) nogen
	merge 1:1 state_abbr bea_code q using "$PROC/state_quarterly_wage_shares.dta", keep(master match) nogen
	gen double y_n_w = ln_va_nominal + ln(wage_sh)
	gen double y_r_w = ln_va_real + ln(wage_sh)

	** add tariffs
	merge 1:1 state_abbr bea_code q using "$PROC/state_tariff.dta", keep(master match) nogen keepusing(tariff_`base_year'lines)
	rename tariff_`base_year'lines t
	gen double ltau = ln(1 + t)

	** year-over-year (four-quarter) differences within each state x sector cell
	egen long cellid = group(state_abbr bea_code)
	gen int tq = yq(floor(q/10), mod(q,10))
	xtset cellid tq
	gen double d4_ltau = ltau - L4.ltau
	gen double d4_y_n_w = y_n_w - L4.y_n_w
	gen double d4_y_r_w = y_r_w - L4.y_r_w
	xtset, clear
	drop cellid tq

	** same-quarter QCEW shares: the share change comes from one QCEW file
	gen double d4_y_n_q = d4_ln_va_nominal + ln(emp_sh) - ln(emp_sh_year_ago)
	gen double d4_y_r_q = d4_ln_va_real + ln(emp_sh) - ln(emp_sh_year_ago)
	gen double d4_y_n_p = d4_ln_va_nominal + ln(qwage_sh) - ln(qwage_sh_year_ago)
	gen double d4_y_r_p = d4_ln_va_real + ln(qwage_sh) - ln(qwage_sh_year_ago)
	drop y_n_w y_r_w ln_va_nominal ln_va_real d4_ln_va_nominal d4_ln_va_real

	** put data together for both episodes
	if `base_year' == 2017 keep if q < 20244
	else keep if q >= 20244
	gen int base_year = `base_year'
	if `first' save `parts'
	else {
		append using `parts'
		save `parts', replace
	}
	local first 0

}

//------------------------------------------------------------------------------
** 2. Add controls and weights
//------------------------------------------------------------------------------

use `parts', clear

** fitted cost control
merge 1:1 state_abbr bea_code q using `dcost', keep(master match) nogen

** weight: the state-sector's previous-year value added (00b)
gen int year = floor(q/10)
merge m:1 state_abbr bea_code year using "$PROC/value_added_lagged.dta", keep(master match) nogen keepusing(wt_va)
drop year
gen double wt_beta = wt_va

** main outcome: nominal value added, same-quarter QCEW wage share. Nominal because protection works largely through
** the price a protected producer charges, and the cost term is itself a price effect
gen double d4_lgdp = d4_y_n_p

** energy control
merge m:1 bea_code q using `energy', keep(master match) nogen
replace energy = 0 if missing(energy)

** drop NY metals sector and clean
drop if bea_code == "331" & state_abbr == "NY"
drop if missing(d4_ltau) | missing(dcost)

//------------------------------------------------------------------------------
** 3. Run Regressions
//------------------------------------------------------------------------------

** separate variables by tariff episode
gen double d4_ltau_p1 = cond(q <  20244, d4_ltau, 0)
gen double d4_ltau_p2 = cond(q >= 20244, d4_ltau, 0)
gen double dcost_p1   = cond(q <  20244, dcost, 0)
gen double dcost_p2   = cond(q >= 20244, dcost, 0)
gen double energy_p1  = cond(q <  20244, energy, 0)
gen double energy_p2  = cond(q >= 20244, energy, 0)

* COVID fixed effect: one group per sector x quarter in 2020Q1-2021Q4, a single group for every other quarter
gen str40 cov_s = cond(inrange(q, 20201, 20214), bea_code + "|" + string(q), "none")
egen long covidxSector = group(cov_s)
drop cov_s

* FEs
egen long sector = group(bea_code)
egen long state = group(state_abbr)
egen long statexSector = group(bea_code state_abbr)

sort state_abbr bea_code q
save "$PROC/beta_panel.dta", replace

* results file: one row per regressor
postfile results str13 stage str13 x double(b se) long(N clusters) double(r2_within) ///
	using "$PROC/results_beta.dta", replace

reghdfe d4_lgdp d4_ltau_p1 d4_ltau_p2 dcost_p1 dcost_p2 energy_p1 energy_p2 [aw=wt_beta], absorb(sector q covidxSector state statexSector) vce(cluster sector)
matrix bhat = e(b)
matrix V1 = e(V)
local N = e(N)
local G = e(N_clust)
local r2w = e(r2_within)

local k = 0
	foreach x in d4_ltau_p1 d4_ltau_p2 dcost_p1 dcost_p2 energy_p1 energy_p2 {
		local ++k
		post results ("beta") ("`x'") (bhat[1,`k']) (sqrt(V1[`k',`k'])) (`N') (`G') (`r2w')

	}

postclose results
use "$PROC/results_beta.dta", clear
export delimited using "$TAB/results_beta.csv", replace

** covariance of (beta_e, phi_e) from the same regression, one row per episode (06_fit)
clear
set obs 2
gen str7 episode = cond(_n == 1, "2018-19", "2025-26")
gen double Vbb = .
gen double Vpp = .
gen double Vbp = .
forvalues e = 1/2 {
	replace Vbb = V1[rownumb(V1, "d4_ltau_p`e'"), colnumb(V1, "d4_ltau_p`e'")] in `e'
	replace Vpp = V1[rownumb(V1, "dcost_p`e'"), colnumb(V1, "dcost_p`e'")] in `e'
	replace Vbp = V1[rownumb(V1, "d4_ltau_p`e'"), colnumb(V1, "dcost_p`e'")] in `e'
}
save "$PROC/beta_V.dta", replace

//------------------------------------------------------------------------------
** 4. Robustness
//------------------------------------------------------------------------------

use "$PROC/beta_panel.dta", clear

** auxiliary regression: how much fitted input cost comes with a unit of own tariff
postfile aux str13 stage str13 x double(b se) long(N clusters) double(r2_within) ///
	using "$PROC/results_beta_aux.dta", replace

reghdfe dcost d4_ltau_p1 d4_ltau_p2 energy_p1 energy_p2 [aw=wt_beta] if !missing(d4_lgdp), absorb(sector q covidxSector state statexSector) vce(cluster sector)
matrix bhat = e(b)
matrix V1 = e(V)
local N = e(N)
local G = e(N_clust)
local r2w = e(r2_within)

local k = 0
	foreach x in d4_ltau_p1 d4_ltau_p2 energy_p1 energy_p2 {
		local ++k
		post aux ("aux") ("`x'") (bhat[1,`k']) (sqrt(V1[`k',`k'])) (`N') (`G') (`r2w')

	}

postclose aux

** every outcome, without (0) and with (1) the cost control; stage = outcome suffix + 0/1 (e.g. np1 = main)
postfile robust str13 stage str13 x double(b se) long(N clusters) double(r2_within) ///
	using "$PROC/results_beta_robust.dta", replace

foreach v in n r {

	foreach s in q w p {

		foreach c in 0 1 {

			if `c' == 0 local xs "d4_ltau_p1 d4_ltau_p2 energy_p1 energy_p2"
			else local xs "d4_ltau_p1 d4_ltau_p2 dcost_p1 dcost_p2 energy_p1 energy_p2"

			reghdfe d4_y_`v'_`s' `xs' [aw=wt_beta], absorb(sector q covidxSector state statexSector) vce(cluster sector)
			matrix bhat = e(b)
			matrix V1 = e(V)
			local N = e(N)
			local G = e(N_clust)
			local r2w = e(r2_within)

			local k = 0
			foreach x of local xs {
				local ++k
				post robust ("`v'`s'`c'") ("`x'") (bhat[1,`k']) (sqrt(V1[`k',`k'])) (`N') (`G') (`r2w')
			}

		}
	}
}

** main specification: without the energy control (noen), unweighted (unwt), sector and state FE in place of state x sector (altfe)
local stage1 "noen"
local xs1    "d4_ltau_p1 d4_ltau_p2 dcost_p1 dcost_p2"
local w1     "[aw=wt_beta]"
local fe1    "sector q covidxSector state statexSector"

local stage2 "unwt"
local xs2    "d4_ltau_p1 d4_ltau_p2 dcost_p1 dcost_p2 energy_p1 energy_p2"
local w2     "if !missing(wt_beta)"
local fe2    "sector q covidxSector state statexSector"

local stage3 "altfe"
local xs3    "d4_ltau_p1 d4_ltau_p2 dcost_p1 dcost_p2 energy_p1 energy_p2"
local w3     "[aw=wt_beta]"
local fe3    "sector q covidxSector state"

forvalues j = 1/3 {

	reghdfe d4_lgdp `xs`j'' `w`j'', absorb(`fe`j'') vce(cluster sector)
	matrix bhat = e(b)
	matrix V1 = e(V)
	local N = e(N)
	local G = e(N_clust)
	local r2w = e(r2_within)

	local k = 0
	foreach x of local xs`j' {
		local ++k
		post robust ("`stage`j''") ("`x'") (bhat[1,`k']) (sqrt(V1[`k',`k'])) (`N') (`G') (`r2w')
	}

}

postclose robust
use "$PROC/results_beta_robust.dta", clear
export delimited using "$TAB/results_beta_robust.csv", replace

//------------------------------------------------------------------------------
** 5. Apply Beta to tariff changes to get a fitted benefit term
//------------------------------------------------------------------------------

** save coefficients in locals
use "$PROC/results_beta.dta", clear
foreach e in 1 2 {
	qui summ b if x == "d4_ltau_p`e'"
	local beta`e' = r(mean)
}

** ben_va(s,i,q) = exp(beta_e * dtau(s,i,q)) - 1, dtau the change in the state's own tariff (01)
use "$PROC/tariff_changes.dta", clear
rename dl dtau
gen double ben_va = exp(cond(episode == "2018-19", `beta1', `beta2') * dtau) - 1
keep state_abbr bea_code q episode dtau natfill ben_va
sort episode state_abbr bea_code q
save "$PROC/fitted_benefit.dta", replace
