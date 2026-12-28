//------------------------------------------------------------------------------
** BURDEN (AKA net tariff effect on state x sector value added: protection minus input cost)
//------------------------------------------------------------------------------

** B = ln(1 + ben - cost): the net tariff-driven change in value added, B > 0 a net gain, B < 0 a net loss
** the cost is theta's fitted input cost scaled by -phi, phi the coefficient on that cost in the beta regression,
** so cost and protection are netted with the weights beta estimated (beta holds the fitted cost fixed)

** run from the repository root, so the later steps find code/stata/_common.do
cd "C:\Users\smoor\GitHub\tariff_chain"

do "code/stata/_common.do"

//------------------------------------------------------------------------------
** 0. Parameters: beta and phi (02), theta (01), one row per episode
//------------------------------------------------------------------------------

** beta = own tariff coefficient, phi = fitted cost coefficient, from the by-episode beta regression
use "$PROC/results_beta.dta", clear
foreach e in 1 2 {
	qui summ b if x == "d4_ltau_p`e'"
	local beta`e' = r(mean)
	qui summ b if x == "dcost_p`e'"
	local phi`e' = r(mean)
}

** theta = own tariff coefficient from the by-episode theta regression (only by-episode rows have x = d4_ltau_p1/p2)
use "$PROC/results_theta.dta", clear
foreach e in 1 2 {
	qui summ b if x == "d4_ltau_p`e'"
	local theta`e' = r(mean)
}

clear
set obs 2
gen episode = cond(_n == 1, "2018-19", "2025-26")
gen double beta = cond(_n == 1, `beta1', `beta2')
gen double theta = cond(_n == 1, `theta1', `theta2')
gen double phi = cond(_n == 1, `phi1', `phi2')
list
save "$PROC/parameters.dta", replace
export delimited using "$TAB/parameters.csv", replace

//------------------------------------------------------------------------------
** 1. Burden: combine fitted benefit (02) and fitted cost (01)
//------------------------------------------------------------------------------

** every quarter under both episodes' parameters and base years; users take each quarter from its own episode
use "$PROC/fitted_benefit.dta", clear
merge 1:1 episode state_abbr bea_code q using "$PROC/fitted_cost.dta", keep(master match) nogen
replace cost_va = 0 if missing(cost_va)

** cost_theta keeps theta's unscaled cost; cost_va is the cost scaled by -phi
rename cost_va cost_theta
gen double cost_va = -cond(episode == "2018-19", `phi1', `phi2') * cost_theta
gen double B = ln(1 + ben_va - cost_va)

keep if inrange(q, 20151, 20262)                // sample window: 2015Q1-2026Q2
drop if bea_code == "331" & state_abbr == "NY"  // NY primary metals (tariff-related gold hedging), dropped from every stage

order state_abbr bea_code q episode cost_va ben_va dtau natfill B cost_theta
sort episode state_abbr bea_code q
save "$PROC/burden.dta", replace
