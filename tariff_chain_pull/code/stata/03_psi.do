* 03_psi.do -- retaliation channel: psi (state-sector exports on retaliation exposure) and the fitted retaliation
* term. Retaliatory rates, state exports, exposure R and export intensity xy are built in 00b_data.do.
*
* Inputs (data/processed, from 00b): retaliation_exposure_sector, export_intensity
* Outputs (data/processed):
*   psi_panel.dta
*   fitted_retaliation.dta     state x sector x quarter x episode fitted retaliation term (share of value added)
* Results: tables/results_psi.csv

do "code/stata/_common.do"

* ============================================================================ psi
* d4 ln X(s,i,q) = psi_e d4 R(s,i,q) + FE: state-sector exports on retaliation exposure (exposure R from 00b)
use "$PROC/retaliation_exposure_sector.dta", clear
keep if exports_usd > 0 & q <= 20263
gen double lx = ln(exports_usd)
* year-over-year (four-quarter) differences within each state x sector cell
egen long cellid = group(state_abbr bea_code)
gen int tq = yq(floor(q/10), mod(q,10))
xtset cellid tq
gen double d4_lx = lx - L4.lx
gen double d4_R1 = ret_exposure_2017lines - L4.ret_exposure_2017lines
gen double d4_R2 = ret_exposure_2024lines - L4.ret_exposure_2024lines
xtset, clear
drop cellid tq
drop if missing(d4_lx)
gen double d4_R = cond(q < $SPLIT, d4_R1, d4_R2)
drop if missing(d4_R)
gen int year = floor(q/10)
preserve
use "$PROC/retaliation_exposure_sector.dta", clear
gen int year = floor(q/10) + 1
collapse (sum) exp_lag=exports_usd, by(state_abbr bea_code year)
tempfile lag
save `lag'
restore
merge m:1 state_abbr bea_code year using `lag', keep(master match) nogen
keep if exp_lag > 0 & !missing(exp_lag)
drop if inlist(bea_code, $DROP_SEC) | ($DROP_CELL)
* episode split: d4_R_p1 is d4_R before the split quarter $SPLIT (zero from it), d4_R_p2 from it (zero before)
gen double d4_R_p1 = cond(q <  $SPLIT, d4_R, 0)
gen double d4_R_p2 = cond(q >= $SPLIT, d4_R, 0)
* COVID fixed effect: one group per sector x quarter in 2020Q1-2021Q4, a single group for every other quarter
gen str40 cov_s = cond(inrange(q, 20201, 20214), bea_code + "|" + string(q), "none")
egen long cov = group(cov_s)
drop cov_s
save "$PROC/psi_panel.dta", replace
egen long sec = group(bea_code)
egen long st = group(state_abbr)
* results file: one row per regressor x specification
postfile res str12 stage str60 spec str16 x double(b se se2way) long(N clusters) double(r2_within kish_n) ///
    using "$PROC/results_psi.dta", replace
* two specifications: one pooled psi, and one per episode
local spec1 "pooled"
local spec2 "by episode"
local xs1 "d4_R"
local xs2 "d4_R_p1 d4_R_p2"
forvalues j = 1/2 {
    * (a) SEs clustered by sector; keep the coefficients, the SEs and the sample statistics
    reghdfe d4_lx `xs`j'', absorb(sec q cov st) vce(cluster sec) keepsingletons
    matrix bhat = e(b)
    matrix V1 = e(V)
    local N = e(N)
    local G = e(N_clust)
    local r2w = e(r2_within)
    * (b) the same regression with SEs clustered two ways, by sector and by state
    qui reghdfe d4_lx `xs`j'', absorb(sec q cov st) vce(cluster sec st) keepsingletons
    matrix V2 = e(V)
    * one row per regressor: b, one-way SE, two-way SE (unweighted, so the effective N is N)
    local k = 0
    foreach x of local xs`j' {
        local ++k
        post res ("psi") ("`spec`j''") ("`x'") (bhat[1,`k']) (sqrt(V1[`k',`k'])) (sqrt(V2[`k',`k'])) ///
            (`N') (`G') (`r2w') (`N')
    }
}
postclose res
use "$PROC/results_psi.dta", clear
export delimited using "$TAB/results_psi.csv", replace

* ============================================================================ fitted retaliation
* ret/VA(s,i,q) = xy(s,i) [1 - exp(psi_e (R(s,i,q) - base-year mean R(s,i)))]
* xy(s,i): export intensity of the episode's base year (00b)
use "$PROC/results_psi.dta", clear
keep if spec == "by episode"
foreach k in 1 2 {
    qui summ b if x == "d4_R_p`k'"
    local psi`k' = r(mean)
}
tempfile fr
local first 1
foreach e in 1 2 {
    local by = cond(`e' == 1, 2017, 2024)
    local ep = cond(`e' == 1, "2018-19", "2025-26")
    local k = cond(`e' == 1, "ret_exposure_2017lines", "ret_exposure_2024lines")
    use "$PROC/retaliation_exposure_sector.dta", clear
    rename `k' R
    bysort state_abbr bea_code: egen double Rb = mean(cond(floor(q/10) == `by', R, .))
    gen double dR = R - Rb
    replace dR = 0 if missing(dR)
    * export intensity (xy) of the episode's base year (00b)
    gen int year = `by'
    merge m:1 state_abbr bea_code year using "$PROC/export_intensity.dta", keep(master match) nogen keepusing(export_intensity)
    drop year
    rename export_intensity xy
    gen double ret_va = cond(missing(xy), 0, xy) * (1 - exp(`psi`e'' * dR))
    keep state_abbr bea_code q dR xy ret_va
    tempfile ret
    save `ret'
    gen episode = "`ep'"
    if `first' save `fr'
    else {
        append using `fr'
        save `fr', replace
    }
    local first 0
}
use `fr', clear
keep if inrange(q, $Q0, $Q1)
sort episode state_abbr bea_code q
save "$PROC/fitted_retaliation.dta", replace
