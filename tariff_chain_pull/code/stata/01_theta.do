* 01_theta.do -- the input-cost channel. Builds the state price indexes, estimates theta (all-in price-level
* response, with an energy-price control) and writes the fitted state x sector input-cost term used by beta (as a
* control) and by the burden. Run 00a_crosswalks.do and 00b_data.do first.
*
* Inputs (data/processed): component_wages.dta, component_prices.dta, state_gdp.dta, state_imports_by_sector.dta,
*   state_tariff.dta, energy_control.dta, national_sector_tariff.dta, io_input_shares.dta, io_sector_ratios.dta; code/stata/ref
* Outputs (data/processed):
*   theta_panel.dta, results_theta.dta
*   tariff_changes.dta         state x sector x quarter x episode change in ln(1 + t) from the base-year mean
*   fitted_cost.dta            state x sector x quarter x episode fitted input-cost term (share of value added)
* Results: tables/results_theta.csv

cd "C:\Users\smoor\GitHub\tariff_chain\code\stata"

do "_common.do"

* ============================================================================ reference lists
import delimited using "$REF/sector_titles.csv", clear stringcols(_all) varnames(1)
keep bea_code
tempfile secs
save `secs'
import delimited using "$REF/states.csv", clear stringcols(_all) varnames(1)
tempfile states
save `states'
* component price indexes (00b_data.do)
use "$PROC/component_prices.dta", clear
tempfile cidx
save `cidx'

* ============================================================================ state price indexes and theta
* ln P(s,i,q) = sM [ln MXP(s,i,q) + ln(1 + t(s,i,q))] + (1 - sM) ln PPI(s,i,q); sM = I / (I + Y), I = base-year state
* imports ($ millions), Y = base-year average state GDP; sM = 0 for a sector without an MXP series.
* Component weight comp_state_sh = the component's base-year wages / the state's base-year wages over all goods
* components, not renormalized, so a sector's weights sum to its share of the state's goods wages. Each component
* belongs to exactly one sector.
tempfile parts
local first 1
foreach by in 2017 2024 {
    foreach kind in ppi mxp {
        use "$PROC/component_wages.dta", clear
        keep if year == `by'
        drop year
        * the state's base-year wages over all goods components (every sector, with or without a price series)
        bysort state_abbr: egen double wages_state = total(wages)
        gen double comp_state_sh = wages / wages_state
        joinby component using `cidx'
        keep if index_type == "`kind'"
        * the sector's wages over its components with a series of this type (the series cover every quarter); a
        * component with no wages, or in a sector whose components have no wages, gets no index
        bysort state_abbr bea_code q: egen double wages_tot = total(wages)
        drop if missing(wages / wages_tot)
        gen double c = comp_state_sh * ln_price
        collapse (sum) l`kind'=c, by(state_abbr bea_code q)
        tempfile i_`kind'
        save `i_`kind''
    }
    use `i_ppi', clear
    merge 1:1 state_abbr bea_code q using `i_mxp', nogen
    preserve
    use "$PROC/state_gdp.dta", clear
    keep if floor(q/10) == `by'
    collapse (mean) Y=gdp_musd, by(state_abbr bea_code)
    tempfile Y
    save `Y'
    restore
    merge m:1 state_abbr bea_code using `Y', keep(master match) nogen
    merge m:1 state_abbr bea_code using "$PROC/state_imports_by_sector.dta", keep(master match) nogen keepusing(imports_`by')
    gen double I = imports_`by' / 1e6
    merge 1:1 state_abbr bea_code q using "$PROC/state_tariff.dta", keep(master match) nogen keepusing(tariff_`by'lines)
    rename tariff_`by'lines t
    drop if bea_code == "331" & state_abbr == "NY"     // NY primary metals (tariff-related gold hedging), dropped from every stage
    drop if missing(lppi) | missing(t)
    replace Y = 0 if missing(Y)
    replace I = 0 if missing(I)
    replace I = 0 if missing(lmxp)
    keep if I + Y > 0
    gen double sM = I / (I + Y)
    gen double wt_theta = I + Y
    gen double ltau = ln(1 + t)
    gen double lP = sM * (cond(missing(lmxp), 0, lmxp) + ltau) + (1 - sM) * lppi
    * year-over-year (four-quarter) differences within each state x sector cell
    egen long cellid = group(state_abbr bea_code)
    gen int tq = yq(floor(q/10), mod(q,10))
    xtset cellid tq
    gen double d4_lP = lP - L4.lP
    gen double d4_ltau = ltau - L4.ltau
    xtset, clear
    drop cellid tq
    if `by' == 2017 keep if q < 20244                  // 2017 lines before the split quarter, 2024Q4
    else keep if q >= 20244                       // 2024 lines from it
    gen int base_year = `by'
    keep state_abbr bea_code q base_year lppi lmxp t ltau sM wt_theta I Y lP d4_lP d4_ltau
    if `first' save `parts'
    else {
        append using `parts'
        save `parts', replace
    }
    local first 0
}

use `parts', clear
drop if missing(d4_lP) | missing(d4_ltau)
keep if inrange(q, 20151, 20262)                // sample window: 2015Q1-2026Q2
merge m:1 bea_code q using "$PROC/energy_control.dta", keep(master match) nogen
replace energy = 0 if missing(energy)
* episode split: each regressor x becomes x_p1 (x before the split quarter 2024Q4, zero from it) and x_p2 (x from
* the split quarter, zero before), so each episode gets its own coefficient
gen double d4_ltau_p1 = cond(q <  20244, d4_ltau, 0)
gen double d4_ltau_p2 = cond(q >= 20244, d4_ltau, 0)
gen double energy_p1  = cond(q <  20244, energy, 0)
gen double energy_p2  = cond(q >= 20244, energy, 0)
* COVID fixed effect: one group per sector x quarter in 2020Q1-2021Q4, a single group for every other quarter
gen str40 cov_s = cond(inrange(q, 20201, 20214), bea_code + "|" + string(q), "none")
egen long cov = group(cov_s)
drop cov_s
save "$PROC/theta_panel.dta", replace

egen long sec = group(bea_code)
egen long st = group(state_abbr)
* results file: one row per regressor x specification
postfile res str12 stage str60 spec str16 x double(b se se2way) long(N clusters) double(r2_within kish_n) ///
    using "$PROC/results_theta.dta", replace
* two specifications: one pooled pass-through, and one per episode
local spec1 "pooled, weighted"
local spec2 "by episode, weighted"
local xs1 "d4_ltau energy"
local xs2 "d4_ltau_p1 d4_ltau_p2 energy_p1 energy_p2"
forvalues j = 1/2 {
    * (a) SEs clustered by sector; keep the coefficients, the SEs and the sample statistics
    reghdfe d4_lP `xs`j'' [aw=wt_theta], absorb(sec q cov st st#q) vce(cluster sec) keepsingletons
    matrix bhat = e(b)
    matrix V1 = e(V)
    local N = e(N)
    local G = e(N_clust)
    local r2w = e(r2_within)
    * Kish effective sample size of the weights: (sum of w)^2 / (sum of w^2)
    gen double kish_w = wt_theta if e(sample)
    qui summ kish_w
    local s1 = r(sum)
    qui replace kish_w = kish_w^2
    qui summ kish_w
    local kish = `s1'^2 / r(sum)
    drop kish_w
    * (b) the same regression with SEs clustered two ways, by sector and by state
    qui reghdfe d4_lP `xs`j'' [aw=wt_theta], absorb(sec q cov st st#q) vce(cluster sec st) keepsingletons
    matrix V2 = e(V)
    * one row per regressor: b, one-way SE, two-way SE
    local k = 0
    foreach x of local xs`j' {
        local ++k
        post res ("theta") ("`spec`j''") ("`x'") (bhat[1,`k']) (sqrt(V1[`k',`k'])) (sqrt(V2[`k',`k'])) ///
            (`N') (`G') (`r2w') (`kish')
    }
}
postclose res
use "$PROC/results_theta.dta", clear
export delimited using "$TAB/results_theta.csv", replace

* ============================================================================ tariff changes and the fitted cost term
* Two episodes: e = 1 "2018-19" (base year 2017), e = 2 "2025-26" (base year 2024). For each episode:
*
*   tariff change   dl(s,g,q) = ln(1 + t(s,g,q)) - ln(1 + tbar(s,g))
*                   t = the state's tariff on the episode's base-year lines (tariff_2017lines or tariff_2024lines),
*                   tbar = its mean over the quarters of the base year. Where the state change is missing (the state
*                   had no base-year lines in sector g), dl is the national sector tariff's change, built the same way
*                   from national_sector_tariff.dta; where that is missing too, dl = 0. natfill = 1 marks every cell
*                   without a state change.
*
*   fitted cost     cost_va(s,i,q) = inputs_per_va(i) * sum_g input_sh(g,i) * theta_e * dl(s,g,q)
*                   (II/VA(i) sum_g a(g,i) theta_e dl(s,g,q) in the paper): theta's fitted rise in sector i's input
*                   prices, as a share of its value added. theta_e is the episode's pass-through, one for all inputs.

* theta for each episode: the coefficient on d4_ltau_p1 (episode 1) and d4_ltau_p2 (episode 2) from the by-episode
* regression above
use "$PROC/results_theta.dta", clear
keep if spec == "by episode, weighted"
foreach e in 1 2 {
    qui summ b if x == "d4_ltau_p`e'"
    local theta`e' = r(mean)
    * stop if the coefficient was not found: a renamed spec or regressor would otherwise give a zero cost silently
    if missing(`theta`e'') {
        display as error "theta for episode `e' (d4_ltau_p`e', spec by episode, weighted) not found in results_theta.dta"
        exit 9
    }
}

foreach e in 1 2 {
    local base_year = cond(`e' == 1, 2017, 2024)
    local episode   = cond(`e' == 1, "2018-19", "2025-26")
    local tariff    tariff_`base_year'lines            // the episode's tariff series: tariff on the base-year lines

    * (1) national change by sector x quarter: ln(1 + t) - ln(1 + base-year mean t)
    use "$PROC/national_sector_tariff.dta", clear
    keep bea_code q `tariff'
    drop if missing(`tariff')
    bysort bea_code: egen double t_base_mean = mean(cond(floor(q/10) == `base_year', `tariff', .))
    gen double dl_nat = ln(1 + `tariff') - ln(1 + t_base_mean)
    keep bea_code q dl_nat
    tempfile nat_change
    save `nat_change'

    * (2) the full grid: every state x sector, for each quarter of the national series
    keep q
    duplicates drop
    cross using `secs'
    cross using `states'
    keep state_abbr bea_code q

    * (3) the state change, same formula with the state tariff; attach the national change for the fill
    merge m:1 bea_code q using `nat_change', keep(master match) nogen
    merge 1:1 state_abbr bea_code q using "$PROC/state_tariff.dta", keep(master match) nogen keepusing(`tariff')
    bysort state_abbr bea_code: egen double t_base_mean = mean(cond(floor(q/10) == `base_year', `tariff', .))
    gen double dl = ln(1 + `tariff') - ln(1 + t_base_mean)

    * (4) fill: the state change; where missing, the national change; where that is missing too, 0
    gen byte natfill = missing(dl)
    replace dl = dl_nat if missing(dl)
    replace dl = 0 if missing(dl)
    keep state_abbr bea_code q dl natfill
    compress
    tempfile dl_episode
    save `dl_episode'

    * this episode's rows of tariff_changes.dta
    gen episode = "`episode'"
    tempfile changes_`e'
    save `changes_`e''

    * (5) fitted cost: theta x each input sector's tariff change, weighted by the national input shares, summed over
    * the inputs g of each using sector i, then scaled by sector i's intermediate inputs per unit of value added
    use `dl_episode', clear
    drop natfill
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
