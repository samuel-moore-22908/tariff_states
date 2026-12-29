//------------------------------------------------------------------------------
** FIT (AKA fitted job changes by state and sector from the burden B and eta)
//------------------------------------------------------------------------------

** jobs = (exp(eta x B) - 1) x base-year employment, at each episode's window end:
** 2018-19 at 2019Q4 against 2017, 2025-26 at 2026Q2 against 2024
** SE by the delta method on (beta, phi, eta): beta and phi jointly (beta_V, 02), eta on its own (05); theta held fixed
** each channel is also evaluated alone (prot, cost), so the two need not add up to the net

** run from the repository root, so the later steps find code/stata/_common.do
cd "C:\Users\smoor\GitHub\tariff_chain"

do "code/simplified/_common.do"

//------------------------------------------------------------------------------
** 0. Labels and parameters: eta (05), beta (04), beta-phi covariance (02)
//------------------------------------------------------------------------------

import delimited using "$REF/sector_titles.csv", clear stringcols(_all) varnames(1) encoding(utf-8)
tempfile titles
save `titles'

import delimited using "$REF/states.csv", clear stringcols(_all) varnames(1)
keep state_abbr state_name
tempfile states
save `states'

use "$PROC/results_eta.dta", clear
foreach e in 1 2 {
	qui summ b if x == "d4_B_p`e'"
	local eta`e' = r(mean)
	qui summ se if x == "d4_B_p`e'"
	local se`e' = r(mean)
}

use "$PROC/parameters.dta", clear
foreach e in 1 2 {
	local beta`e' = beta[`e']
}

use "$PROC/beta_V.dta", clear
foreach e in 1 2 {
	foreach v in Vbb Vpp Vbp {
		local `v'`e' = `v'[`e']
	}
}

//------------------------------------------------------------------------------
** 1. Fitted jobs by state x sector at each episode's window end
//------------------------------------------------------------------------------

tempfile fit
local first 1
foreach e in 1 2 {

	local base_year  = cond(`e' == 1, 2017, 2024)
	local window_end = cond(`e' == 1, 20194, 20262)
	local episode    = cond(`e' == 1, "2018-19", "2025-26")

	use "$PROC/burden.dta", clear
	keep if episode == "`episode'" & q == `window_end'

	** base-year annual employment (00b), zero where missing
	gen int year = `base_year'
	merge 1:1 state_abbr bea_code year using "$PROC/employment_annual.dta", keep(master match) nogen keepusing(employment)
	rename employment emp_base
	replace emp_base = 0 if missing(emp_base)

	gen double eta = `eta`e''
	gen double eta_se = `se`e''
	gen double jobs = (exp(eta * B) - 1) * emp_base

	** gradients of jobs in eta, beta, phi: B = ln(D), D = 1 + (exp(beta dtau) - 1) + phi cost_theta
	gen double D = exp(B)
	gen double g_e = emp_base * exp(eta * B) * B
	gen double g_b = emp_base * exp(eta * B) * eta * (dtau * exp(`beta`e'' * dtau) / D)
	gen double g_p = emp_base * exp(eta * B) * eta * (cost_theta / D)
	drop D
	gen double Vbb = `Vbb`e''
	gen double Vpp = `Vpp`e''
	gen double Vbp = `Vbp`e''
	gen double Vee = eta_se^2

	** each channel alone
	gen double prot = (exp(eta * ln(1 + ben_va)) - 1) * emp_base
	gen double cost = (exp(eta * ln(1 - cost_va)) - 1) * emp_base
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
save "$PROC/fitted.dta", replace

//------------------------------------------------------------------------------
** 2. Totals: nation, states, sectors; burden summary
//------------------------------------------------------------------------------

** each total sums jobs, employment, channels and gradients; the SE combines the summed gradients
** interval = total -/+ 1.96 SE

** nation, by episode
use "$PROC/fitted.dta", clear
collapse (sum) jobs g_b g_p g_e emp_base prot cost (first) Vbb Vpp Vbp Vee, by(episode)
gen double se = sqrt(g_b^2*Vbb + g_p^2*Vpp + 2*g_b*g_p*Vbp + g_e^2*Vee)
gen double lo = jobs - 1.96 * se
gen double hi = jobs + 1.96 * se
gen double pct = 100 * jobs / emp_base
drop g_b g_p g_e Vbb Vpp Vbp Vee
list
export delimited using "$TAB/fitted_us.csv", replace

** states, 2025-26
use "$PROC/fitted.dta", clear
keep if episode == "2025-26"
collapse (sum) jobs g_b g_p g_e emp_base prot cost (first) Vbb Vpp Vbp Vee, by(state_abbr state_name)
gen double se = sqrt(g_b^2*Vbb + g_p^2*Vpp + 2*g_b*g_p*Vbp + g_e^2*Vee)
gen double lo = jobs - 1.96 * se
gen double hi = jobs + 1.96 * se
gen double pct = 100 * jobs / emp_base
drop g_b g_p g_e Vbb Vpp Vbp Vee
gsort jobs
export delimited using "$TAB/fitted_states_2025_26.csv", replace

** sectors, 2025-26, with employment-weighted burden components
use "$PROC/fitted.dta", clear
keep if episode == "2025-26"
foreach v in cost_va ben_va B {
	gen double w_`v' = `v' * emp_base
}
collapse (sum) jobs g_b g_p g_e emp_base prot cost w_cost_va w_ben_va w_B (first) Vbb Vpp Vbp Vee, by(bea_code title)
foreach v in cost_va ben_va B {
	gen double `v' = w_`v' / emp_base
	drop w_`v'
}
gen double se = sqrt(g_b^2*Vbb + g_p^2*Vpp + 2*g_b*g_p*Vbp + g_e^2*Vee)
gen double lo = jobs - 1.96 * se
gen double hi = jobs + 1.96 * se
gen double pct = 100 * jobs / emp_base
drop g_b g_p g_e Vbb Vpp Vbp Vee
gsort jobs
export delimited using "$TAB/fitted_sectors_2025_26.csv", replace

** burden summary at the window end: employment-weighted means, neg = share of employment with B > 0 (a net gain)
use "$PROC/fitted.dta", clear
gen byte neg = B > 0
foreach v in cost_va ben_va B neg {
	gen double w_`v' = `v' * emp_base
}
collapse (sum) w_* emp_base, by(episode window_end)
foreach v in cost_va ben_va B neg {
	gen double `v' = w_`v' / emp_base
	drop w_`v'
}
list
export delimited using "$TAB/burden_summary.csv", replace