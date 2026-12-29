//------------------------------------------------------------------------------
** REDUCED FORM (AKA state x sector employment regressed directly on the two tariff channels)
//------------------------------------------------------------------------------

** d4 ln E = g_t,e d4 ln(1+t) + g_c,e d4 C + sector + quarter + COVID x sector + state + state x quarter effects
** C = theta's fitted input cost as a share of value added (cost_theta, 04), one coefficient per episode e
** weighted by the state-sector's previous-year employment, as eta; SEs clustered by sector
** jobs = (exp(g_t dtau + g_c C) - 1) x base-year employment at each episode's window end, SE by the delta method

** run from the repository root, so the later steps find code/stata/_common.do
cd "C:\Users\smoor\GitHub\tariff_chain"

do "code/simplified/_common.do"


//------------------------------------------------------------------------------
** 0. Labels
//------------------------------------------------------------------------------

import delimited using "$REF/sector_titles.csv", clear stringcols(_all) varnames(1) encoding(utf-8)
tempfile titles
save `titles'

import delimited using "$REF/states.csv", clear stringcols(_all) varnames(1)
keep state_abbr state_name
tempfile states
save `states'

//------------------------------------------------------------------------------
** 1. Panel: eta's sample (05) with the tariff and cost changes (02)
//------------------------------------------------------------------------------

use "$PROC/eta_panel.dta", clear
keep state_abbr bea_code q d4_ly wt_emp cov
merge 1:1 state_abbr bea_code q using "$PROC/beta_panel.dta", keep(match) nogen keepusing(d4_ltau dcost)
drop if missing(d4_ltau) | missing(dcost)
rename (d4_ltau dcost) (xt xc)

** separate each regressor by tariff episode: 2018-19 before 2024Q4, 2025-26 from it
foreach v in xt xc {
	gen double `v'_p1 = cond(q <  20244, `v', 0)
	gen double `v'_p2 = cond(q >= 20244, `v', 0)
}
save "$PROC/rf_panel.dta", replace

//------------------------------------------------------------------------------
** 2. Run Regressions
//------------------------------------------------------------------------------

* FEs
rename cov covidxSector
egen long sector = group(bea_code)
egen long state = group(state_abbr)

* results file: one row per regressor
postfile results str13 stage str13 x double(b se) long(N clusters) double(r2_within) ///
	using "$PROC/results_rf.dta", replace

** SEs clustered by sector
reghdfe d4_ly xt_p1 xt_p2 xc_p1 xc_p2 [aw=wt_emp], absorb(sector q covidxSector state state#q) vce(cluster sector) keepsingletons
foreach x in xt_p1 xt_p2 xc_p1 xc_p2 {
	post results ("rf") ("`x'") (_b[`x']) (_se[`x']) (e(N)) (e(N_clust)) (e(r2_within))
}

** coefficients and covariance of each episode's two channels, for the delta method
matrix V = e(V)
foreach e in 1 2 {
	scalar gt`e' = _b[xt_p`e']
	scalar gc`e' = _b[xc_p`e']
	scalar Vtt`e' = V["xt_p`e'", "xt_p`e'"]
	scalar Vcc`e' = V["xc_p`e'", "xc_p`e'"]
	scalar Vtc`e' = V["xt_p`e'", "xc_p`e'"]
}

postclose results
use "$PROC/results_rf.dta", clear
export delimited using "$TAB/results_rf.csv", replace

//------------------------------------------------------------------------------
** 3. Fitted jobs by state x sector at each episode's window end
//------------------------------------------------------------------------------

tempfile fit
local first 1
foreach e in 1 2 {

	local base_year  = cond(`e' == 1, 2017, 2024)
	local window_end = cond(`e' == 1, 20194, 20262)
	local episode    = cond(`e' == 1, "2018-19", "2025-26")

	** tariff change and theta's unscaled cost (04)
	use "$PROC/burden.dta", clear
	keep if episode == "`episode'" & q == `window_end'
	keep state_abbr bea_code q episode dtau cost_theta

	** base-year annual employment (00b), zero where missing
	gen int year = `base_year'
	merge 1:1 state_abbr bea_code year using "$PROC/employment_annual.dta", keep(master match) nogen keepusing(employment)
	rename employment emp_base
	replace emp_base = 0 if missing(emp_base)

	gen double xb = gt`e' * dtau + gc`e' * cost_theta
	gen double jobs = (exp(xb) - 1) * emp_base

	** each channel alone
	gen double prot = (exp(gt`e' * dtau) - 1) * emp_base
	gen double cost = (exp(gc`e' * cost_theta) - 1) * emp_base

	** derivatives of jobs in (g_t, g_c), for the SE of any total; the episode's covariance
	gen double d_t = emp_base * exp(xb) * dtau
	gen double d_c = emp_base * exp(xb) * cost_theta
	gen double Vtt = Vtt`e'
	gen double Vcc = Vcc`e'
	gen double Vtc = Vtc`e'
	gen int window_end = `window_end'

	if `first' save `fit'
	else {
		append using `fit'
		save `fit', replace
	}
	local first 0

}

use `fit', clear
merge m:1 bea_code using `titles', keep(master match) nogen
merge m:1 state_abbr using `states', keep(master match) nogen
save "$PROC/rf_fitted.dta", replace

//------------------------------------------------------------------------------
** 4. Totals: nation, states, sectors
//------------------------------------------------------------------------------

** each total sums jobs, employment, channels and the derivatives
** SE by the delta method on the episode's two coefficients; interval = total -/+ 1.96 SE

** nation, by episode
use "$PROC/rf_fitted.dta", clear
collapse (sum) jobs emp_base prot cost d_t d_c (first) Vtt Vcc Vtc, by(episode)
gen double se = sqrt(d_t^2*Vtt + d_c^2*Vcc + 2*d_t*d_c*Vtc)
gen double lo = jobs - 1.96 * se
gen double hi = jobs + 1.96 * se
gen double pct = 100 * jobs / emp_base
drop d_t d_c Vtt Vcc Vtc
list
export delimited using "$TAB/rf_fitted_us.csv", replace

** states, 2025-26
use "$PROC/rf_fitted.dta", clear
keep if episode == "2025-26"
collapse (sum) jobs emp_base prot cost d_t d_c (first) Vtt Vcc Vtc, by(state_abbr state_name)
gen double se = sqrt(d_t^2*Vtt + d_c^2*Vcc + 2*d_t*d_c*Vtc)
gen double lo = jobs - 1.96 * se
gen double hi = jobs + 1.96 * se
gen double pct = 100 * jobs / emp_base
drop d_t d_c Vtt Vcc Vtc
gsort jobs
export delimited using "$TAB/rf_states_2025_26.csv", replace

** sectors, 2025-26
use "$PROC/rf_fitted.dta", clear
keep if episode == "2025-26"
collapse (sum) jobs emp_base prot cost d_t d_c (first) Vtt Vcc Vtc, by(bea_code title)
gen double se = sqrt(d_t^2*Vtt + d_c^2*Vcc + 2*d_t*d_c*Vtc)
gen double lo = jobs - 1.96 * se
gen double hi = jobs + 1.96 * se
gen double pct = 100 * jobs / emp_base
drop d_t d_c Vtt Vcc Vtc
gsort jobs
export delimited using "$TAB/rf_sectors_2025_26.csv", replace