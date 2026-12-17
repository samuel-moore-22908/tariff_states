* 06_fit.do -- fitted employment changes by state and sector, and the tables and figures of the paper.
*
* Fitted change at the last quarter of each episode window (2019Q4, 2026Q2), relative to the base year:
*   jobs(s,i) = (exp(eta_e B(s,i,q*)) - 1) x base-year annual employment(s,i),
* eta_e = the lagged-employment-weighted, by-episode coefficient. The 95% interval of any total is the total
* -/+ 1.96 SE, with the SE from the delta method on (beta_e, phi_e, eta_e): beta and phi jointly, from their own
* regression (beta_V.dta, sector clusters), and eta independently (sector clusters). theta and psi are held fixed.
* The interval from eta alone, which treats the burden as known, would be far too narrow: the burden's sign and size
* depend on beta and phi.
* Each channel is also evaluated alone, (exp(eta_e b) - 1) x employment with b = ln(1 + ben), ln(1 - cost) or
* ln(1 - ret); the three need not add up exactly to the net change.
* Inputs (data/processed): burden, employment_annual (00b), results_* (01-05)
* Outputs: data/processed/fitted.dta; csv tables and the appendix LaTeX tables (tab_chain_*.tex) in tables; the
*   tariff-path and sector figures in figures

do "code/stata/_common.do"
import delimited using "$REF/sector_titles.csv", clear stringcols(_all) varnames(1) encoding(utf-8)
tempfile titles
save `titles'
import delimited using "$REF/states.csv", clear stringcols(_all) varnames(1)
keep state_abbr state_name
tempfile states
save `states'

use "$PROC/results_eta.dta", clear
keep if spec == "by episode, lagged weights"
foreach k in 1 2 {
    qui summ b if x == "d4_B_p`k'"
    local eta`k' = r(mean)
    qui summ se if x == "d4_B_p`k'"
    local se`k' = r(mean)
}

use "$PROC/parameters.dta", clear
foreach k in 1 2 {
    local beta`k' = beta[`k']
}
use "$PROC/beta_V.dta", clear
foreach k in 1 2 {
    foreach v in Vbb Vpp Vbp {
        local `v'`k' = `v'[`k']
    }
}

tempfile fit
local first 1
foreach e in 1 2 {
    local by = cond(`e' == 1, 2017, 2024)
    local qe = cond(`e' == 1, 20194, 20262)
    local ep = cond(`e' == 1, "2018-19", "2025-26")
    use "$PROC/burden.dta", clear
    keep if episode == "`ep'" & q == `qe'
    gen int year = `by'
    merge 1:1 state_abbr bea_code year using "$PROC/employment_annual.dta", keep(master match) nogen keepusing(employment)
    rename employment emp_base
    replace emp_base = 0 if missing(emp_base)
    gen double eta = `eta`e''
    gen double eta_se = `se`e''
    gen double jobs = (exp(eta * B) - 1) * emp_base
    * delta-method gradients of jobs: B = ln(D), D = 1 + (exp(beta dtau) - 1) + phi cost_theta - ret_va
    gen double D = exp(B)
    gen double g_e = emp_base * exp(eta * B) * B
    gen double g_b = emp_base * exp(eta * B) * eta * (dtau * exp(`beta`e'' * dtau) / D)
    gen double g_p = emp_base * exp(eta * B) * eta * (cost_theta / D)
    replace g_p = 0 if !$BETA_COSTCTRL
    drop D
    gen double Vbb = `Vbb`e''
    gen double Vpp = `Vpp`e''
    gen double Vbp = `Vbp`e''
    gen double Vee = eta_se^2
    gen double prot = (exp(eta * ln(1 + ben_va)) - 1) * emp_base
    gen double cost = (exp(eta * ln(1 - cost_va)) - 1) * emp_base
    gen double ret = (exp(eta * ln(1 - ret_va)) - 1) * emp_base
    gen int window_end = `qe'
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

* ============================================================================ totals
cap program drop fullse
program define fullse
    gen double se = sqrt(g_b^2*Vbb + g_p^2*Vpp + 2*g_b*g_p*Vbp + g_e^2*Vee)
    gen double se_eta = abs(g_e) * sqrt(Vee)
    gen double lo = jobs - 1.96 * se
    gen double hi = jobs + 1.96 * se
    gen double pct = 100 * jobs / emp_base
    drop g_b g_p g_e Vbb Vpp Vbp Vee
end
cap program drop totals
program define totals
    * collapse fitted.dta (in memory) by `by'; interval = total -/+ 1.96 delta-method SE (beta, phi, eta)
    syntax, by(varlist)
    collapse (sum) jobs g_b g_p g_e emp_base prot cost ret (first) Vbb Vpp Vbp Vee, by(`by')
    fullse
end

use "$PROC/fitted.dta", clear
totals, by(episode)
list
export delimited using "$TAB/fitted_us.csv", replace

use "$PROC/fitted.dta", clear
keep if episode == "2025-26"
totals, by(state_abbr state_name)
gsort jobs
export delimited using "$TAB/fitted_states_2025_26.csv", replace
tempfile st
save `st'

use "$PROC/fitted.dta", clear
keep if episode == "2025-26"
* employment-weighted burden components by sector
foreach v in cost_va ben_va ret_va B {
    gen double w_`v' = `v' * emp_base
}
collapse (sum) jobs g_b g_p g_e emp_base prot cost ret w_cost_va w_ben_va w_ret_va w_B (first) Vbb Vpp Vbp Vee, by(bea_code title)
foreach v in cost_va ben_va ret_va B {
    gen double `v' = w_`v' / emp_base
    drop w_`v'
}
fullse
gsort jobs
export delimited using "$TAB/fitted_sectors_2025_26.csv", replace
tempfile sec
save `sec'

* burden summary at the window end (employment-weighted means; share of employment with B > 0, a net gain)
use "$PROC/fitted.dta", clear
gen byte neg = B > 0
foreach v in cost_va ben_va ret_va B neg {
    gen double w_`v' = `v' * emp_base
}
collapse (sum) w_* emp_base, by(episode window_end)
foreach v in cost_va ben_va ret_va B neg {
    gen double `v' = w_`v' / emp_base
    drop w_`v'
}
list
export delimited using "$TAB/burden_summary.csv", replace

* ============================================================================ appendix tables (structural)
* industries summed across states; states summed across industries; the industries of each focus state
* Each table's rows are saved first (tab1, tab2, ...), with its file, first-column head and total interval; the
* loop at the end writes them all.
use `sec', clear
gen str60 label = title
tempfile tab1
save `tab1'
local file1 "$TAB/tab_chain_sectors.tex"
local head1 "Industry"
local totci1 ""
use `st', clear
gen str40 label = state_name
tempfile tab2
save `tab2'
local file2 "$TAB/tab_chain_states.tex"
local head2 "State"
local totci2 ""
local ntab = 2
foreach s of global FOCUS_STATES {
    use "$PROC/fitted.dta", clear
    keep if episode == "2025-26" & state_abbr == "`s'"
    totals, by(state_abbr bea_code title)
    gsort jobs
    export delimited using "$TAB/fitted_`s'_2025_26.csv", replace
    use `st', clear
    keep if state_abbr == "`s'"
    local l : di %9.0fc lo[1]
    local h : di %9.0fc hi[1]
    local ci "[`=strtrim("`l'")', `=strtrim("`h'")']"
    import delimited using "$TAB/fitted_`s'_2025_26.csv", clear varnames(1) encoding(utf-8)
    gen str60 label = title
    local ++ntab
    tempfile tab`ntab'
    save `tab`ntab''
    local file`ntab' "$TAB/tab_chain_state_`s'.tex"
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

* ============================================================================ figures
set scheme s2color
graph set window fontface "Helvetica"

* national import tariff (mean over the chain's 20 sectors, on the 2017 and 2024 base-year lines) and retaliation exposure
use "$PROC/national_sector_tariff.dta", clear
drop if inlist(bea_code, $DROP_SEC)
merge m:1 bea_code using `titles', keep(match) nogen
collapse (mean) tariff_2017lines tariff_2024lines, by(q)
replace tariff_2017lines = 100 * tariff_2017lines
replace tariff_2024lines = 100 * tariff_2024lines
keep if q <= $Q1
gen int tq = yq(floor(q/10), mod(q,10))           // Stata quarterly date for the time axis
format tq %tq
twoway (line tariff_2017lines tq, lcolor(navy) lwidth(medthick)) (line tariff_2024lines tq, lcolor(navy*0.45) lwidth(medthick) lpattern(dash)), ///
    ytitle("Percent") xtitle("") title("Mean sector import tariff", size(medium)) ///
    legend(order(1 "2017 import lines" 2 "2024 import lines") ring(0) pos(11) cols(1) region(lcolor(none)) size(small)) ///
    xlabel(`=yq(2015,1)'(8)`=yq(2026,1)', format(%tqCY)) graphregion(color(white))
graph export "$FIG/fig_tariff_path.pdf", replace

use "$PROC/retaliation_exposure_sector.dta", clear
keep if q <= $Q1
drop if inlist(bea_code, $DROP_SEC) | ($DROP_CELL)
gen double R = cond(q < $SPLIT, ret_exposure_2017lines, ret_exposure_2024lines)
collapse (mean) R [aw=exports_usd], by(q)
replace R = 100 * R
gen int tq = yq(floor(q/10), mod(q,10))           // Stata quarterly date for the time axis
format tq %tq
twoway line R tq, lcolor(maroon) lwidth(medthick) ///
    ytitle("Log points x 100") xtitle("") title("Export-weighted retaliation exposure", size(medium)) ///
    xlabel(`=yq(2015,1)'(8)`=yq(2026,1)', format(%tqCY)) graphregion(color(white)) legend(off)
graph export "$FIG/fig_retaliation_path.pdf", replace

* fitted jobs by sector, 2025-26 (thousands)
use `sec', clear
gsort jobs
gen int ord = _n
* value labels: each value of ord shows the title of the rows that carry it
cap label drop ord_l
forvalues i = 1/`=_N' {
    local v = ord[`i']
    local t = title[`i']
    label define ord_l `v' `"`t'"', modify
}
label values ord ord_l
foreach v in jobs lo hi {
    gen double k_`v' = `v' / 1000
}
qui summ k_lo
local xmin = 5 * floor(r(min) / 5)
qui summ k_hi
local xmax = 5 * ceil(r(max) / 5)
twoway (rbar k_lo k_hi ord, horizontal barwidth(0.25) color(gs11)) ///
       (scatter ord k_jobs, msymbol(D) mcolor(navy) msize(small)), ///
    ylabel(1/`=_N', valuelabel angle(0) labsize(small) nogrid) ytitle("") xline(0, lcolor(gs8)) ///
    xlabel(`xmin'(5)`xmax', labsize(small)) xtitle("Fitted change in jobs (thousands), 2026Q2 vs 2024", size(small)) ///
    legend(off) graphregion(color(white)) plotregion(margin(small)) ysize(6) xsize(8)
graph export "$FIG/fig_jobs_sector_2025_26.pdf", replace

