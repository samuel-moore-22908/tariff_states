* 08_reduced.do -- the reduced form: state x sector employment regressed directly on the three tariff channels, and
* its fitted employment changes with delta-method intervals.
*
*   d4 ln E(s,i,q) = g_t,e d4 ln(1 + t(s,i,q)) + g_c,e d4 C(s,i,q) + g_r,e d4 R(s,i,q)
*                    + sector + quarter + sector x COVID-quarter + state + error,
* with C = theta's fitted input cost and R = psi's fitted retaliation cost, both as shares of value added (cost_theta
* and ret_va in burden.dta), and one coefficient per episode e. Within an episode theta and psi only rescale C and R,
* so the coefficients absorb them: the reduced form needs no estimate of theta, beta, psi or eta to fit job changes.
* Weighted by previous-year employment, as eta; standard errors clustered by sector (and two-way, sector and state).
*
* Fitted change at the last quarter of each window, relative to the base year:
*   jobs(s,i) = (exp(g_t dtau(s,i) + g_c C(s,i) + g_r R(s,i)) - 1) x base-year employment(s,i),
* with the same tariff changes, cost and retaliation terms as the structural burden. The SE of any total is the delta
* method on the episode's three coefficients (sector-clustered covariance); interval = total -/+ 1.96 SE.
*
* Specifications (results_rf.dta):
*   main      three channels, employment-weighted
*   unwtd     three channels, unweighted
*   tauonly   own tariff alone (shows the omitted-variable bias that the structural beta's theta control removes)
*   split     each regressor split into its industry part (employment-weighted mean across states in the
*             sector-quarter) and the state's deviation from it
*   secq      sector x quarter fixed effects: identified only from differences across states within a sector-quarter
* Inputs (data/processed): eta_panel (05), beta_panel (02), burden (04), employment_annual (00b), fitted (06), results_*
* Outputs: data/processed/rf_panel.dta, rf_fitted.dta, results_rf.dta; tables/results_rf.csv, rf_fitted_us.csv,
*   rf_sectors_2025_26.csv, rf_states_2025_26.csv, rf_{state}_2025_26.csv, results_rf_vs_chain.csv,
*   tab_rf_sectors.tex, tab_rf_states.tex, tab_rf_state_{state}.tex; figures/fig_sector_compare_2025_26.pdf

do "code/stata/_common.do"
import delimited using "$REF/sector_titles.csv", clear stringcols(_all) varnames(1) encoding(utf-8)
tempfile titles
save `titles'
import delimited using "$REF/states.csv", clear stringcols(_all) varnames(1)
keep state_abbr state_name
tempfile states
save `states'

* ============================================================================ panel
tempfile r
local first 1
foreach e in 1 2 {
    local ep = cond(`e' == 1, "2018-19", "2025-26")
    use "$PROC/burden.dta", clear
    keep if episode == "`ep'"
    * year-over-year (four-quarter) difference within each state x sector cell
    egen long cellid = group(state_abbr bea_code)
    gen int tq = yq(floor(q/10), mod(q,10))
    xtset cellid tq
    gen double d4_ret_va = ret_va - L4.ret_va
    xtset, clear
    drop cellid tq
    if `e' == 1 keep if q < $SPLIT
    else keep if q >= $SPLIT
    keep state_abbr bea_code q d4_ret_va
    if `first' save `r'
    else {
        append using `r'
        save `r', replace
    }
    local first 0
}
use "$PROC/eta_panel.dta", clear
keep state_abbr bea_code q d4_ly wt_emp cov
merge 1:1 state_abbr bea_code q using "$PROC/beta_panel.dta", keep(match) nogen keepusing(d4_ltau dcost)
merge 1:1 state_abbr bea_code q using `r', keep(match) nogen
drop if missing(d4_ltau) | missing(dcost) | missing(d4_ret_va)
rename (d4_ltau dcost d4_ret_va) (xt xc xr)
* industry part: lagged-employment-weighted mean over states in the sector-quarter; state part: the deviation
foreach v in xt xc xr {
    bysort bea_code q: egen double num = total(`v' * wt_emp)
    bysort bea_code q: egen double den = total(wt_emp)
    gen double `v'N = num / den
    gen double `v'S = `v' - `v'N
    drop num den
}
* episode split: each regressor x becomes x_p1 (x before the split quarter $SPLIT, zero from it) and x_p2 (x from
* the split quarter, zero before), so each episode gets its own coefficient
foreach v in xt xc xr xtN xtS xcN xcS xrN xrS {
    gen double `v'_p1 = cond(q <  $SPLIT, `v', 0)
    gen double `v'_p2 = cond(q >= $SPLIT, `v', 0)
}
egen long sec = group(bea_code)
egen long st = group(state_abbr)
save "$PROC/rf_panel.dta", replace

* ============================================================================ regressions
local X "xt_p1 xt_p2 xc_p1 xc_p2 xr_p1 xr_p2"
local XS "xtN_p1 xtN_p2 xtS_p1 xtS_p2 xcN_p1 xcN_p2 xcS_p1 xcS_p2 xrN_p1 xrN_p2 xrS_p1 xrS_p2"
* five specifications: regressors, weight variable (empty = unweighted) and fixed effects of each
local spec1 "main"
local xs1 "`X'"
local wv1 "wt_emp"
local fe1 "sec q cov st"
local spec2 "unwtd"
local xs2 "`X'"
local w2 ""
local fe2 "sec q cov st"
local spec3 "tauonly"
local xs3 "xt_p1 xt_p2"
local wv3 "wt_emp"
local fe3 "sec q cov st"
local spec4 "split"
local xs4 "`XS'"
local wv4 "wt_emp"
local fe4 "sec q cov st"
local spec5 "secq"
local xs5 "`X'"
local wv5 "wt_emp"
local fe5 "sec#q st"
* results file: one row per regressor x specification
postfile res str12 stage str60 spec str16 x double(b se se2way) long(N clusters) double(r2_within kish_n) ///
    using "$PROC/results_rf.dta", replace
forvalues j = 1/5 {
    local wexp ""
    if "`wv`j''" != "" local wexp "[aw=`wv`j'']"
    * (a) SEs clustered by sector; keep the coefficients, the SEs and the sample statistics
    reghdfe d4_ly `xs`j'' `wexp', absorb(`fe`j'') vce(cluster sec) keepsingletons
    matrix bhat = e(b)
    matrix V1 = e(V)
    local N = e(N)
    local G = e(N_clust)
    local r2w = e(r2_within)
    * Kish effective sample size of the weights: (sum of w)^2 / (sum of w^2); N when unweighted
    local kish = `N'
    if "`wv`j''" != "" {
        gen double kish_w = `wv`j'' if e(sample)
        qui summ kish_w
        local s1 = r(sum)
        qui replace kish_w = kish_w^2
        qui summ kish_w
        local kish = `s1'^2 / r(sum)
        drop kish_w
    }
    * (b) the same regression with SEs clustered two ways, by sector and by state
    qui reghdfe d4_ly `xs`j'' `wexp', absorb(`fe`j'') vce(cluster sec st) keepsingletons
    matrix V2 = e(V)
    * one row per regressor: b, one-way SE, two-way SE
    local k = 0
    foreach x of local xs`j' {
        local ++k
        post res ("rf") ("`spec`j''") ("`x'") (bhat[1,`k']) (sqrt(V1[`k',`k'])) (sqrt(V2[`k',`k'])) ///
            (`N') (`G') (`r2w') (`kish')
    }
}
postclose res
use "$PROC/results_rf.dta", clear
export delimited using "$TAB/results_rf.csv", replace

* covariance of the main specification (sector clusters) for the delta method
use "$PROC/rf_panel.dta", clear
qui reghdfe d4_ly `X' [aw=wt_emp], absorb(sec q cov st) vce(cluster sec) keepsingletons
tempname bm Vm
matrix `bm' = e(b)
matrix `Vm' = e(V)
foreach e in 1 2 {
    foreach k in t c r {
        scalar g`k'`e' = `bm'[1, colnumb(`bm', "x`k'_p`e'")]
        foreach l in t c r {
            scalar V`k'`l'`e' = `Vm'[rownumb(`Vm', "x`k'_p`e'"), colnumb(`Vm', "x`l'_p`e'")]
        }
    }
}

* ============================================================================ fitted values
* cells at the last quarter of each window: tariff change, unscaled theta cost, retaliation cost, base employment
tempfile fit
local first 1
foreach e in 1 2 {
    local by = cond(`e' == 1, 2017, 2024)
    local qe = cond(`e' == 1, 20194, 20262)
    local ep = cond(`e' == 1, "2018-19", "2025-26")
    use "$PROC/burden.dta", clear
    keep if episode == "`ep'" & q == `qe'
    keep state_abbr bea_code q episode dtau cost_theta ret_va
    gen int year = `by'
    merge 1:1 state_abbr bea_code year using "$PROC/employment_annual.dta", keep(master match) nogen keepusing(employment)
    rename employment emp_base
    replace emp_base = 0 if missing(emp_base)
    gen double xb = gt`e' * dtau + gc`e' * cost_theta + gr`e' * ret_va
    gen double jobs = (exp(xb) - 1) * emp_base
    gen double prot = (exp(gt`e' * dtau) - 1) * emp_base
    gen double cost = (exp(gc`e' * cost_theta) - 1) * emp_base
    gen double ret = (exp(gr`e' * ret_va) - 1) * emp_base
    * delta-method gradient of jobs with respect to (g_t, g_c, g_r)
    gen double d_t = emp_base * exp(xb) * dtau
    gen double d_c = emp_base * exp(xb) * cost_theta
    gen double d_r = emp_base * exp(xb) * ret_va
    gen int window_end = `qe'
    gen byte ep = `e'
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

* rftotals: collapse rf_fitted (in memory) by `by'; SE by the delta method; interval = total -/+ 1.96 SE
cap program drop rftotals
program define rftotals
    syntax, by(varlist)
    collapse (sum) jobs prot cost ret emp_base d_t d_c d_r (first) ep, by(`by')
    gen double se = .
    foreach e in 1 2 {
        replace se = sqrt(d_t^2*Vtt`e' + d_c^2*Vcc`e' + d_r^2*Vrr`e' + 2*d_t*d_c*Vtc`e' + 2*d_t*d_r*Vtr`e' ///
            + 2*d_c*d_r*Vcr`e') if ep == `e'
    }
    gen double lo = jobs - 1.96 * se
    gen double hi = jobs + 1.96 * se
    gen double pct = 100 * jobs / emp_base
    drop d_t d_c d_r
end

use "$PROC/rf_fitted.dta", clear
rftotals, by(episode)
list
export delimited using "$TAB/rf_fitted_us.csv", replace

use "$PROC/rf_fitted.dta", clear
keep if ep == 2
rftotals, by(bea_code title)
gsort jobs
export delimited using "$TAB/rf_sectors_2025_26.csv", replace
* Each appendix table's rows are saved (tab1, tab2, ...) with its file, first-column head and total interval; the
* loop below the focus states writes them all.
gen str60 label = title
tempfile tab1
save `tab1'
local file1 "$TAB/tab_rf_sectors.tex"
local head1 "Industry"
local totci1 ""
keep bea_code jobs lo hi
rename (jobs lo hi) (rf_jobs rf_lo rf_hi)
tempfile rfsec
save `rfsec'

use "$PROC/rf_fitted.dta", clear
keep if ep == 2
rftotals, by(state_abbr state_name)
gsort jobs
export delimited using "$TAB/rf_states_2025_26.csv", replace
tempfile rfst
save `rfst'
gen str40 label = state_name
tempfile tab2
save `tab2'
local file2 "$TAB/tab_rf_states.tex"
local head2 "State"
local totci2 ""
local ntab = 2

foreach s of global FOCUS_STATES {
    use `rfst', clear
    keep if state_abbr == "`s'"
    local l : di %9.0fc lo[1]
    local h : di %9.0fc hi[1]
    local ci "[`=strtrim("`l'")', `=strtrim("`h'")']"
    use "$PROC/rf_fitted.dta", clear
    keep if ep == 2 & state_abbr == "`s'"
    rftotals, by(bea_code title)
    gsort jobs
    export delimited using "$TAB/rf_`s'_2025_26.csv", replace
    gen str60 label = title
    local ++ntab
    tempfile tab`ntab'
    save `tab`ntab''
    local file`ntab' "$TAB/tab_rf_state_`s'.tex"
    local head`ntab' "Industry"
    local totci`ntab' "`ci'"
}
* write the tables: one row per industry or state in the saved sort order, then a total row (sums; the interval of
* the total is totci, given only for the focus states). prot, cost and ret are each channel evaluated alone, so they
* need not add up exactly to the net.
forvalues j = 1/`ntab' {
    use `tab`j'', clear
    tempname fh
    file open `fh' using "`file`j''", write replace
    file write `fh' "\begin{tabular}{lrrrrrrr}" _n "\toprule" _n ///
        "`head`j'' & Employment & Protection & Input cost & Retaliation & Net & 95\% interval & \% \\" _n ///
        " & 2024 & \multicolumn{3}{c}{(each channel alone)} & & & \\" _n "\midrule" _n
    forvalues i = 1/`=_N' {
        local a = label[`i']
        local e : di %10.0fc emp_base[`i']
        local p : di %9.0fc prot[`i']
        local c : di %9.0fc cost[`i']
        local r : di %9.0fc ret[`i']
        local n : di %9.0fc jobs[`i']
        local l : di %9.0fc lo[`i']
        local h : di %9.0fc hi[`i']
        local pc : di %6.2f 100*jobs[`i']/emp_base[`i']
        file write `fh' "`a' & `=strtrim("`e'")' & `=strtrim("`p'")' & `=strtrim("`c'")' & `=strtrim("`r'")' & `=strtrim("`n'")' & [`=strtrim("`l'")', `=strtrim("`h'")'] & `=strtrim("`pc'")' \\" _n
    }
    foreach v in emp_base prot cost ret jobs {
        qui summ `v', meanonly
        local T_`v' = r(sum)
    }
    local e : di %10.0fc `T_emp_base'
    local p : di %9.0fc `T_prot'
    local c : di %9.0fc `T_cost'
    local r : di %9.0fc `T_ret'
    local n : di %9.0fc `T_jobs'
    local pc : di %6.2f 100*`T_jobs'/`T_emp_base'
    file write `fh' "\midrule" _n "Total & `=strtrim("`e'")' & `=strtrim("`p'")' & `=strtrim("`c'")' & `=strtrim("`r'")' & `=strtrim("`n'")' & `totci`j'' & `=strtrim("`pc'")' \\" _n
    file write `fh' "\bottomrule" _n "\end{tabular}" _n
    file close `fh'
}

* ============================================================================ reduced form vs the structural chain
* The chain implies employment coefficients: B ~ beta dtau + phi C - R, so d4 ln E = eta d4 B gives
* eta beta on the own tariff, eta phi on C and -eta on R.
use "$PROC/parameters.dta", clear
gen byte ep = cond(episode == "2018-19", 1, 2)
tempfile par
save `par'
use "$PROC/results_eta.dta", clear
keep if spec == "by episode, lagged weights"
gen byte ep = real(substr(x, -1, 1))
keep ep b
rename b eta
merge 1:1 ep using `par', nogen
gen double imp_t = eta * beta
gen double imp_c = eta * phi
gen double imp_r = -eta
keep ep episode eta beta phi imp_t imp_c imp_r
tempfile imp
save `imp'
use "$PROC/results_rf.dta", clear
keep if spec == "main"
gen byte ep = real(substr(x, -1, 1))
gen str1 k = substr(x, 2, 1)
keep ep k b se se2way
reshape wide b se se2way, i(ep) j(k) string
merge 1:1 ep using `imp', nogen
export delimited using "$TAB/results_rf_vs_chain.csv", replace

* ============================================================================ figure: sector totals, chain vs reduced form
import delimited using "$TAB/fitted_sectors_2025_26.csv", clear varnames(1) encoding(utf-8) stringcols(1)
keep bea_code title jobs lo hi
merge 1:1 bea_code using `rfsec', nogen
gsort rf_jobs
gen int ord = _n
* value labels: each value of ord shows the title of the rows that carry it
cap label drop ord_l
forvalues i = 1/`=_N' {
    local v = ord[`i']
    local t = title[`i']
    label define ord_l `v' `"`t'"', modify
}
label values ord ord_l
foreach v in jobs lo hi rf_jobs rf_lo rf_hi {
    replace `v' = `v' / 1000
}
gen double ordc = ord + 0.18
gen double ordr = ord - 0.18
label values ordc ord_l
label values ordr ord_l
egen double mn = rowmin(lo rf_lo)
egen double mx = rowmax(hi rf_hi)
qui summ mn
local xmin = 5 * floor(r(min) / 5)
qui summ mx
local xmax = 5 * ceil(r(max) / 5)
twoway (rspike lo hi ordc, horizontal lcolor(navy*0.5)) (scatter ordc jobs, msymbol(D) mcolor(navy) msize(small)) ///
       (rspike rf_lo rf_hi ordr, horizontal lcolor(maroon*0.5)) (scatter ordr rf_jobs, msymbol(O) mcolor(maroon) msize(small)), ///
    ylabel(1/`=_N', valuelabel angle(0) labsize(vsmall) nogrid) ytitle("") xline(0, lcolor(gs8)) ///
    xlabel(`xmin'(10)`xmax', labsize(small)) xtitle("Fitted change in jobs (thousands), 2026Q2 vs 2024", size(small)) ///
    legend(order(2 "Structural chain" 4 "Reduced form") rows(1) pos(6) size(small) region(lcolor(none))) ///
    graphregion(color(white)) plotregion(margin(small)) ysize(7) xsize(8)
graph export "$FIG/fig_sector_compare_2025_26.pdf", replace
