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
* component price indexes (00b_data.do), without the components of the sectors excluded from theta
use "$PROC/component_prices.dta", clear
drop if inlist(component, $DROP_THETA)
tempfile cidx
save `cidx'

* ============================================================================ state price indexes and theta
* ln P(s,i,q) = sM [ln MXP(s,i,q) + ln(1 + t(s,i,q))] + (1 - sM) ln PPI(s,i,q), component indexes weighted by the
* state's base-year wage mix (mix_sh) over the components that have a series; sM = I / (I + Y), I = base-year state imports
* ($ millions), Y = base-year average state GDP; sM = 0 for a sector without an MXP series.
tempfile parts
local first 1
foreach by in 2017 2024 {
    local yy = mod(`by', 100)
    foreach kind in ppi mxp {
        use "$PROC/component_wages.dta", clear
        keep if year == `by'
        drop year
        joinby component using `cidx'
        keep if index_type == "`kind'"
        bysort state_abbr bea_code q: egen double wages_tot = total(wages)
        gen double mix_sh = wages / wages_tot
        drop if missing(mix_sh)
        gen double c = mix_sh * ln_price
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
    drop if inlist(bea_code, $DROP_THETA)
    drop if inlist(bea_code, $DROP_SEC) | ($DROP_CELL)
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
    if `by' == 2017 keep if q < $SPLIT
    else keep if q >= $SPLIT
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
keep if inrange(q, $Q0, $Q1)
merge m:1 bea_code q using "$PROC/energy_control.dta", keep(master match) nogen
replace energy = 0 if missing(energy)
* episode split: each regressor x becomes x_p1 (x before the split quarter $SPLIT, zero from it) and x_p2 (x from
* the split quarter, zero before), so each episode gets its own coefficient
* grouped theta (THETA_GROUPED 1): one pass-through for the metals group, one for all other sectors
if $THETA_GROUPED {
    gen byte metal = inlist(bea_code, $THETA_METALS)
    gen double d4_ltau_met = d4_ltau * metal
    replace d4_ltau = d4_ltau * (1 - metal)
    gen double d4_ltau_met_p1 = cond(q <  $SPLIT, d4_ltau_met, 0)
    gen double d4_ltau_met_p2 = cond(q >= $SPLIT, d4_ltau_met, 0)
}
gen double d4_ltau_p1 = cond(q <  $SPLIT, d4_ltau, 0)
gen double d4_ltau_p2 = cond(q >= $SPLIT, d4_ltau, 0)
gen double energy_p1  = cond(q <  $SPLIT, energy, 0)
gen double energy_p2  = cond(q >= $SPLIT, energy, 0)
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
if $THETA_GROUPED {
    local xs1 "d4_ltau d4_ltau_met energy"
    local xs2 "d4_ltau_p1 d4_ltau_p2 d4_ltau_met_p1 d4_ltau_met_p2 energy_p1 energy_p2"
}
forvalues j = 1/2 {
    * (a) SEs clustered by sector; keep the coefficients, the SEs and the sample statistics
    reghdfe d4_lP `xs`j'' [aw=wt_theta], absorb(sec q cov st) vce(cluster sec) keepsingletons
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
    qui reghdfe d4_lP `xs`j'' [aw=wt_theta], absorb(sec q cov st) vce(cluster sec st) keepsingletons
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
* dl(s,g,q) = ln(1 + t(s,g,q)) - ln(1 + base-year mean t(s,g)), t the state tariff on the episode's base-year lines
* (tariff_2017lines or tariff_2024lines); where a state had no base-year imports in sector g, the national sector
* tariff's change (national_sector_tariff.dta).
* Fitted cost/VA(s,i,q) = II/VA(i) sum_g a(g,i) theta_eg dl(s,g,q): theta's fitted price change for each input, with
* theta_eg the pass-through of input g's group (metals or other).
use "$PROC/results_theta.dta", clear
keep if spec == "by episode, weighted"
foreach k in 1 2 {
    qui summ b if x == "d4_ltau_p`k'"
    local theta`k' = r(mean)
    qui summ b if x == "d4_ltau_met_p`k'"
    local thetam`k' = cond(r(N) > 0, r(mean), `theta`k'')
}
tempfile tch fc
local first 1
foreach e in 1 2 {
    local by = cond(`e' == 1, 2017, 2024)
    local yy = mod(`by', 100)
    local ep = cond(`e' == 1, "2018-19", "2025-26")
    * state tariff changes on the full state x sector x quarter grid, national change where a state has no base-year lines
    use "$PROC/national_sector_tariff.dta", clear
    keep bea_code q tariff_`by'lines
    drop if missing(tariff_`by'lines)
    bysort bea_code: egen double tb = mean(cond(floor(q/10) == `by', tariff_`by'lines, .))
    gen double dln = ln(1 + tariff_`by'lines) - ln(1 + tb)
    keep bea_code q dln
    tempfile natdl
    save `natdl'
    keep q
    duplicates drop
    cross using `secs'
    cross using `states'
    keep state_abbr bea_code q
    merge m:1 bea_code q using `natdl', keep(master match) nogen
    merge 1:1 state_abbr bea_code q using "$PROC/state_tariff.dta", keep(master match) nogen keepusing(tariff_`by'lines)
    bysort state_abbr bea_code: egen double tb = mean(cond(floor(q/10) == `by', tariff_`by'lines, .))
    gen double dl = ln(1 + tariff_`by'lines) - ln(1 + tb)
    gen byte natfill = missing(dl)
    replace dl = dln if missing(dl)
    replace dl = 0 if missing(dl)
    keep state_abbr bea_code q dl natfill
    compress
    tempfile dlst
    save `dlst'
    gen episode = "`ep'"
    if `first' save `tch'
    else {
        append using `tch'
        save `tch', replace
    }
    use `dlst', clear
    * input cost: theta x the state's input-tariff changes, weighted by the national input shares
    rename bea_code input_sector
    drop natfill
    joinby input_sector using "$PROC/io_input_shares.dta"
    gen double c = input_sh * cond(inlist(input_sector, $THETA_METALS), `thetam`e'', `theta`e'') * dl
    collapse (sum) c, by(state_abbr bea_code q)
    merge m:1 bea_code using "$PROC/io_sector_ratios.dta", keep(match) nogen keepusing(inputs_per_va)
    gen double cost_va = c * inputs_per_va
    keep state_abbr bea_code q cost_va
    gen episode = "`ep'"
    if `first' save `fc'
    else {
        append using `fc'
        save `fc', replace
    }
    local first 0
}
use `tch', clear
keep if inrange(q, $Q0, $Q1)
sort episode state_abbr bea_code q
save "$PROC/tariff_changes.dta", replace
use `fc', clear
keep if inrange(q, $Q0, $Q1)
sort episode state_abbr bea_code q
save "$PROC/fitted_cost.dta", replace
