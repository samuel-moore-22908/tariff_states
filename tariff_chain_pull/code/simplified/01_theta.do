//------------------------------------------------------------------------------
** THETA (AKA tariffs pass through to input prices)
//------------------------------------------------------------------------------

cd "C:\Users\smoor\GitHub\tariff_chain"

do "code/simplified/_common.do"

//------------------------------------------------------------------------------
** 0. Reference lists and load data 
//------------------------------------------------------------------------------

** sector and state lists 

import delimited using "$REF/sector_titles.csv", clear stringcols(_all) varnames(1)
keep bea_code
tempfile sectors 
save `sectors'

import delimited using "$REF/states.csv", clear stringcols(_all) varnames(1)
tempfile states 
save `states'

** load price data 

use "$PROC/component_prices.dta", clear 

tempfile prices_raw
save `prices_raw'

//------------------------------------------------------------------------------
** 1. Create the Price Measure for the LHS 
//------------------------------------------------------------------------------

tempfile parts
local first 1
foreach base_year in 2017 2024 { 
	
	foreach measure in ppi mxp { 
		
		** bring in state level wage weights 
		use "$PROC/component_wages", clear 
		
		keep if year == `base_year'
		drop year 
		
		** add prices (Joinby bc we are applying national indices to all states)
		joinby component using `prices_raw'
		keep if index_type == "`measure'"
		
		** create a weight for the collapse from PPI componets to BEA codes
		bys state_abbr bea_code q: egen wages_tot = total(wages)
		gen wage_shr = wages / wages_tot
		
		gen c = ln_price * wage_shr 
		collapse (sum) ln_wtd_`measure' = c, by(state_abbr bea_code q)
		
		** save
		tempfile i_`measure'
		save `i_`measure''
		
		
	}
	
	use `i_ppi', clear 
	merge 1:1 state_abbr bea_code q using `i_mxp', nogen 
	
	** Bring in wage weighted State GDP by sector as a base year weight (00b_data)
	preserve 
	
		use "$PROC/state_gdp.dta", clear
		keep if floor(q/10) == `base_year'
		collapse (mean) Y_base=gdp_musd, by(state_abbr bea_code)
		
		tempfile Y_base
		save `Y_base'
		
	restore 
	
	** combine prices and GDP
	merge m:1 state_abbr bea_code using `Y_base', keep(master match) nogen
	
	** add state imports 
	merge m:1 state_abbr bea_code using "$PROC/state_imports_by_sector.dta", keep(master match) nogen keepusing(imports_`base_year')
	gen double I_base = imports_`base_year' / 1e6
	
	** add tariffs 
    merge 1:1 state_abbr bea_code q using "$PROC/state_tariff.dta", keep(master match) nogen keepusing(tariff_`base_year'lines)
	rename tariff_`base_year'lines t
	
	** drop NY metals sector and clean 
	drop if bea_code == "331" & state_abbr == "NY"
	drop if missing(ln_wtd_ppi) | missing(t)
	drop if missing(Y_base)
    replace I_base = 0 if missing(I_base)
    replace I_base = 0 if missing(ln_wtd_mxp)
    keep if I_base + Y_base > 0
	
	** generate the price measure 
	gen double sM = I_base / (I_base + Y_base)
    gen double wt_theta = I_base + Y_base
    gen double ltau = ln(1 + t)
    gen double lP = sM * (cond(missing(ln_wtd_mxp), 0, ln_wtd_mxp) + ltau) + (1 - sM) * ln_wtd_ppi
	
	** year-over-year (four-quarter) differences within each state x sector cell
    egen long cellid = group(state_abbr bea_code)
    gen int tq = yq(floor(q/10), mod(q,10))
    xtset cellid tq
    gen double d4_lP = lP - L4.lP
    gen double d4_ltau = ltau - L4.ltau
    xtset, clear
    drop cellid tq
	
	** put data together for both episodes 
	if `base_year' == 2017 keep if q < 20244
    else keep if q >= 20244
    gen int base_year = `base_year'
    keep state_abbr bea_code q base_year ln_wtd_ppi ln_wtd_mxp t ltau sM wt_theta I_base Y_base lP d4_lP d4_ltau
    if `first' save `parts'
    else {
        append using `parts'
        save `parts', replace
    }
    local first 0
	
}

//------------------------------------------------------------------------------
** 2. Add control for energy prices 
//------------------------------------------------------------------------------

use `parts', clear
drop if missing(d4_lP) | missing(d4_ltau)
keep if inrange(q, 20151, 20262)
merge m:1 bea_code q using "$PROC/energy_control.dta", keep(master match) nogen
replace energy = 0 if missing(energy)

//------------------------------------------------------------------------------
** 3. Run Regressions
//------------------------------------------------------------------------------

** separate varaib;es by tariff episode 
gen double d4_ltau_p1 = cond(q <  20244, d4_ltau, 0)
gen double d4_ltau_p2 = cond(q >= 20244, d4_ltau, 0)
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

save "$PROC/theta_panel.dta", replace

* results file: one row per regressor x specification
postfile results str13 stage str13 x double(b se) long(N clusters) double(r2_within) ///
    using "$PROC/results_theta.dta", replace
	
reghdfe d4_lP d4_ltau_p1 d4_ltau_p2 energy_p1 energy_p2 [aw=wt_theta], absorb(sector q covidxSector state statexSector) vce(cluster sector) 
matrix bhat = e(b)
matrix V1 = e(V)
local N = e(N)
local G = e(N_clust)
local r2w = e(r2_within)

local k = 0
    foreach x of varlist d4_ltau_p1 d4_ltau_p2 energy_p1 energy_p2 {
        local ++k
		post results ("theta") ("`x'") (bhat[1,`k']) (sqrt(V1[`k',`k'])) (`N') (`G') (`r2w') 
		
	} 		

postclose results
use "$PROC/results_theta.dta", clear
export delimited using "$TAB/results_theta.csv", replace

//------------------------------------------------------------------------------
** 4. Apply Theta to tariff changes to get a fitted cost term 
//------------------------------------------------------------------------------

** save coefficients in locals 

use "$PROC/results_theta.dta", clear
foreach e in 1 2 {
    qui summ b if x == "d4_ltau_p`e'"
    local theta`e' = r(mean)

}

** amek the fitted terms for each tariff episode 

foreach e in 1 2 {
    local base_year = cond(`e' == 1, 2017, 2024)
    local episode   = cond(`e' == 1, "2018-19", "2025-26")
    local tariff    tariff_`base_year'lines            // the episode's tariff series: tariff on the base-year lines

    * State tariff change relative to the base-year mean, on a full state x sector x quarter grid
    * (a state-sector with no base-year imports has no tariff of its own: zero change)
    use "$PROC/state_tariff.dta", clear
    keep q
    duplicates drop
    cross using `sectors'
    cross using `states'
    keep state_abbr bea_code q
    merge 1:1 state_abbr bea_code q using "$PROC/state_tariff.dta", keep(master match) nogen keepusing(`tariff')
    bysort state_abbr bea_code: egen double t_base_mean = mean(cond(floor(q/10) == `base_year', `tariff', .))
    gen double dl = ln(1 + `tariff') - ln(1 + t_base_mean)
    replace dl = 0 if missing(dl)
    keep state_abbr bea_code q dl
    compress
    tempfile dl_episode
    save `dl_episode'

    gen episode = "`episode'"
    tempfile changes_`e'
    save `changes_`e''

	* Make the fitted cost: cost_va(s,i,q) = inputs_per_va(i) * sum_g input_sh(g,i) * theta_e * dl(s,g,q)
	* input_sh(g,i) measures each sectors sensitivity to price chnages in ither sectors (share of intermediate goods from other sectors)
	* inputs_per_va(i) measures the share of intermediate inputs used in each sector 
    use `dl_episode', clear
    rename bea_code input_sector
    joinby input_sector using "$PROC/io_input_shares.dta"     // one row per state x input g x using sector i x quarter
    gen double cost_inputs = input_sh * `theta`e'' * dl
    collapse (sum) cost_inputs, by(state_abbr bea_code q)
    merge m:1 bea_code using "$PROC/io_sector_ratios.dta", keep(match) nogen keepusing(inputs_per_va)
    gen double cost_va = cost_inputs * inputs_per_va
    keep state_abbr bea_code q cost_va

    * this episode's rows of fitted_cost.dta
    gen episode = "`episode'"
    tempfile cost_`e'
    save `cost_`e''
}

* stack the two episodes, keep the sample window and save
use `changes_1', clear
append using `changes_2'
keep if inrange(q, 20151, 20262)                // sample window: 2015Q1-2026Q2
sort episode state_abbr bea_code q
save "$PROC/tariff_changes.dta", replace

use `cost_1', clear
append using `cost_2'
keep if inrange(q, 20151, 20262)                // sample window: 2015Q1-2026Q2
sort episode state_abbr bea_code q
save "$PROC/fitted_cost.dta", replace
