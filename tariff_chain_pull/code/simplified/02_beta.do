//------------------------------------------------------------------------------
** BETA (AKA protection: own tariffs raise state x sector value added)
//------------------------------------------------------------------------------

cd "C:\Users\smoor\GitHub\tariff_chain"

do "code/simplified/_common.do"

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
use "$PROC/energy_control.dta", clear
keep bea_code q energy
tempfile energy
save `energy'

//------------------------------------------------------------------------------
** 1. Create the Value Added Measure for the LHS
//------------------------------------------------------------------------------

** d4 ln(state value added) = d4 ln(national value added) + change in the state's same-quarter QCEW wage share
** (the share change comes from one QCEW file); the tariff of each quarter is its episode's (2017 or 2024 lines)

use "$PROC/state_gdp.dta", clear
keep state_abbr bea_code q
merge m:1 bea_code q using "$PROC/national_value_added.dta", keep(master match) nogen keepusing(d4_ln_va_nominal)
merge 1:1 state_abbr bea_code q using "$PROC/state_quarterly_wage_shares.dta", keep(master match) nogen
merge 1:1 state_abbr bea_code q using "$PROC/state_tariff.dta", keep(master match) nogen
gen double d4_y_n_p = d4_ln_va_nominal + ln(qwage_sh) - ln(qwage_sh_year_ago)

** year-over-year (four-quarter) tariff change within each state x sector cell, on each episode's lines
egen long cellid = group(state_abbr bea_code)
gen int tq = yq(floor(q/10), mod(q,10))
xtset cellid tq
gen double d4_ltau = cond(q < 20244, ln(1 + tariff_2017lines) - ln(1 + L4.tariff_2017lines), ///
	ln(1 + tariff_2024lines) - ln(1 + L4.tariff_2024lines))
xtset, clear
drop cellid tq
tempfile parts
save `parts'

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
** 4. Apply Beta to tariff changes to get a fitted benefit term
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
keep state_abbr bea_code q episode dtau ben_va
sort episode state_abbr bea_code q
save "$PROC/fitted_benefit.dta", replace
