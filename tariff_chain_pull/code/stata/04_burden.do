* 04_burden.do -- the burden: combines the fitted state x sector terms of the three channels.
*
* Inputs (data/processed): fitted_cost (01), fitted_benefit (02), fitted_retaliation (03), results_theta/beta/psi
* Outputs (data/processed): parameters.dta; burden.dta (state x sector x quarter x episode: cost/VA, benefit/VA,
*   retaliation/VA, B). Results: tables/parameters.csv
*
* B = ln(1 + ben - cost - ret): the net tariff-driven change in value added, B > 0 a net gain, B < 0 a net loss.
* The cost term is theta's fitted input cost scaled by -phi_e, the coefficient on that
* cost in the beta regression, so the burden nets cost against protection with the weights the regression estimated
* (beta is the protection effect holding the fitted cost fixed). cost_theta keeps the unscaled term.
* burden.dta holds every quarter under both episodes' parameters and base years; users take each quarter from its
* own episode.

do "code/stata/_common.do"

* ============================================================================ parameters
use "$PROC/results_beta.dta", clear
keep if spec == "by episode"
foreach k in 1 2 {
    qui summ b if x == "d4_ltau_p`k'"
    local beta`k' = r(mean)
    qui summ b if x == "dcost_p`k'"
    local phi`k' = cond(r(N) > 0, r(mean), -1)          // no cost control in beta (BETA_COSTCTRL 0): cost enters x1
}
use "$PROC/results_theta.dta", clear
keep if spec == "by episode, weighted"
foreach k in 1 2 {
    qui summ b if x == "d4_ltau_p`k'"
    local theta`k' = r(mean)
    qui summ b if x == "d4_ltau_met_p`k'"
    local thetam`k' = cond(r(N) > 0, r(mean), `theta`k'')
}
use "$PROC/results_psi.dta", clear
keep if spec == "by episode"
foreach k in 1 2 {
    qui summ b if x == "d4_R_p`k'"
    local psi`k' = r(mean)
}
clear
set obs 2
gen episode = cond(_n == 1, "2018-19", "2025-26")
gen double beta = cond(_n == 1, `beta1', `beta2')
gen double theta = cond(_n == 1, `theta1', `theta2')
gen double theta_metals = cond(_n == 1, `thetam1', `thetam2')
gen double psi = cond(_n == 1, `psi1', `psi2')
gen double phi = cond(_n == 1, `phi1', `phi2')
list
save "$PROC/parameters.dta", replace
export delimited using "$TAB/parameters.csv", replace

* ============================================================================ burden
use "$PROC/fitted_benefit.dta", clear
merge 1:1 episode state_abbr bea_code q using "$PROC/fitted_cost.dta", keep(master match) nogen
merge 1:1 episode state_abbr bea_code q using "$PROC/fitted_retaliation.dta", keep(master match) nogen
replace cost_va = 0 if missing(cost_va)
replace dR = 0 if missing(dR)
replace ret_va = 0 if missing(ret_va)
rename cost_va cost_theta
gen double cost_va = -cond(episode == "2018-19", `phi1', `phi2') * cost_theta
gen double B = ln(1 + ben_va - cost_va - ret_va)
keep if inrange(q, $Q0, $Q1)
drop if inlist(bea_code, $DROP_SEC) | ($DROP_CELL)
order state_abbr bea_code q episode cost_va ben_va ret_va dtau natfill dR xy B cost_theta
sort episode state_abbr bea_code q
save "$PROC/burden.dta", replace
