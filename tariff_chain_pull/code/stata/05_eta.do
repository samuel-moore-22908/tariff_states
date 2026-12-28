* 05_eta.do -- employment response to the burden, eta.
*
* Inputs (data/processed): employment_quarterly, employment_lagged (00b), burden (04)
* Outputs (data/processed): eta_panel.dta
* Results: tables/results_eta.csv

do "code/stata/_common.do"

* ============================================================================ eta
* d4 ln E = eta_1 d4 B^(1) + eta_2 d4 B^(2) + state + quarter + sector + sector x COVID-quarter + state x sector effects,
* (the same fixed effects as beta), weighted by the
* previous year's annual employment (current employment where that is missing); d4 B within each episode's burden
tempfile b
local first 1
foreach e in 1 2 {
    local ep = cond(`e' == 1, "2018-19", "2025-26")
    use "$PROC/burden.dta", clear
    keep if episode == "`ep'"
    * year-over-year (four-quarter) difference within each state x sector cell
    egen long cellid = group(state_abbr bea_code)
    gen int tq = yq(floor(q/10), mod(q,10))
    xtset cellid tq
    gen double d4_B = B - L4.B
    xtset, clear
    drop cellid tq
    if `e' == 1 keep if q < $SPLIT
    else keep if q >= $SPLIT
    keep state_abbr bea_code q B d4_B
    if `first' save `b'
    else {
        append using `b'
        save `b', replace
    }
    local first 0
}
use "$PROC/employment_quarterly.dta", clear
gen double d4_ly = ln(employment) - ln(employment_year_ago) if employment_year_ago > 0
merge 1:1 state_abbr bea_code q using `b', keep(match) nogen
drop if missing(d4_ly) | missing(d4_B)
gen int year = floor(q/10)
merge m:1 state_abbr bea_code year using "$PROC/employment_lagged.dta", keep(master match) nogen   // wt_emp (00b)
replace wt_emp = employment if !(wt_emp > 0) | missing(wt_emp)
keep if inrange(q, $Q0, $Q1)
* episode split: d4_B_p1 is d4_B before the split quarter $SPLIT (zero from it), d4_B_p2 from it (zero before)
gen double d4_B_p1 = cond(q <  $SPLIT, d4_B, 0)
gen double d4_B_p2 = cond(q >= $SPLIT, d4_B, 0)
* COVID fixed effect: one group per sector x quarter in 2020Q1-2021Q4, a single group for every other quarter
gen str40 cov_s = cond(inrange(q, 20201, 20214), bea_code + "|" + string(q), "none")
egen long cov = group(cov_s)
drop cov_s
save "$PROC/eta_panel.dta", replace

egen long sec = group(bea_code)
egen long st = group(state_abbr)
egen long statexSector = group(state_abbr bea_code)
* results file: one row per regressor x specification
postfile res str12 stage str60 spec str16 x double(b se se2way) long(N clusters) double(r2_within kish_n) ///
    using "$PROC/results_eta.dta", replace
* two specifications: unweighted, and weighted by lagged employment (wt_emp; main)
local spec1 "by episode, unweighted"
local spec2 "by episode, lagged weights"
local wt1 ""
local wt2 "[aw=wt_emp]"
forvalues j = 1/2 {
    * (a) SEs clustered by sector; keep the coefficients, the SEs and the sample statistics
    reghdfe d4_ly d4_B_p1 d4_B_p2 `wt`j'', absorb(st q sec cov statexSector) vce(cluster sec)
    matrix bhat = e(b)
    matrix V1 = e(V)
    local N = e(N)
    local G = e(N_clust)
    local r2w = e(r2_within)
    * Kish effective sample size of the weights: (sum of w)^2 / (sum of w^2); N when unweighted
    local kish = `N'
    if `j' == 2 {
        gen double kish_w = wt_emp if e(sample)
        qui summ kish_w
        local s1 = r(sum)
        qui replace kish_w = kish_w^2
        qui summ kish_w
        local kish = `s1'^2 / r(sum)
        drop kish_w
    }
    * (b) the same regression with SEs clustered two ways, by sector and by state
    qui reghdfe d4_ly d4_B_p1 d4_B_p2 `wt`j'', absorb(st q sec cov statexSector) vce(cluster sec st)
    matrix V2 = e(V)
    * one row per regressor: b, one-way SE, two-way SE
    local k = 0
    foreach x in d4_B_p1 d4_B_p2 {
        local ++k
        post res ("eta") ("`spec`j''") ("`x'") (bhat[1,`k']) (sqrt(V1[`k',`k'])) (sqrt(V2[`k',`k'])) ///
            (`N') (`G') (`r2w') (`kish')
    }
}
postclose res
use "$PROC/results_eta.dta", clear
export delimited using "$TAB/results_eta.csv", replace
