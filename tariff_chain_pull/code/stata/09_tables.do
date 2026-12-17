* 09_tables.do -- LaTeX tables for the paper, from the saved results (no estimation).
*
* Regression tables (b, one-way and two-way clustered SEs, t-values):
*   tab_theta.tex, tab_beta.tex, tab_beta_robust.tex, tab_psi.tex, tab_eta.tex, tab_rf.tex, tab_rf_split.tex,
*   tab_rf_vs_chain.tex
* Other tables: tab_desc.tex (regression samples), tab_burden.tex (burden at the window ends), tab_fit_summary.tex
*   (national fitted changes, structural and reduced form)
* Inputs (data/processed): results_*.dta, *_panel.dta, burden.dta, fitted.dta, rf_fitted.dta; the csv files in tables

do "code/stata/_common.do"

* Regression tables. Each section below collects one table's coefficients (addcol), saves them as tab1, tab2, ...
* and records the table's file, row labels, column heads, fixed-effects and weights footers, and whether to print the
* Kish effective N. One loop, after the reduced-form section, writes them all.

* addrows: from a results file in memory, keep one spec, set column k and map regressors to rows
cap program drop addcol
program define addcol
    syntax using/, SPec(string) COL(integer) MAP(string asis) [STage(string)]
    preserve
    use "`using'", clear
    keep if spec == "`spec'"
    if "`stage'" != "" keep if stage == "`stage'"
    gen int col = `col'
    gen int row = .
    local n : word count `map'
    forvalues j = 1(2)`n' {
        local xv : word `j' of `map'
        local rv : word `=`j'+1' of `map'
        replace row = `rv' if x == "`xv'"
    }
    keep if !missing(row)
    tempfile one
    save `one'
    restore
    append using `one'
end

* ============================================================================ theta
clear
addcol using "$PROC/results_theta.dta", spec(pooled, weighted) col(1) map(d4_ltau 1 energy 4)
addcol using "$PROC/results_theta.dta", spec(by episode, weighted) col(2) map(d4_ltau_p1 2 d4_ltau_p2 3 energy_p1 5 energy_p2 6)
tempfile tab1
save `tab1'
local file1 "$TAB/tab_theta.tex"
local rows1 `""\$\Delta_4\ln(1+t)\$, pooled" "\quad \$\times\$ 2018--19 (\$\theta_1\$)" "\quad \$\times\$ 2025--26 (\$\theta_2\$)" "Energy-price control, pooled" "\quad \$\times\$ 2018--19" "\quad \$\times\$ 2025--26""'
local cols1 `""Pooled" "By episode""'
local fe1 `""S, St, Q, C" "S, St, Q, C""'
local wt1 `""Imports + GDP" "Imports + GDP""'
local kish1 = 1

* ============================================================================ beta
clear
addcol using "$PROC/results_beta_robust.dta", spec(nominal, QCEW quarterly share, no control) col(1) map(d4_ltau_p1 1 d4_ltau_p2 2 energy_p1 7 energy_p2 8)
addcol using "$PROC/results_beta_robust.dta", spec(main, no energy control) col(2) map(d4_ltau_p1 1 d4_ltau_p2 2 dcost_p1 4 dcost_p2 5)
addcol using "$PROC/results_beta.dta", spec(by episode) col(3) map(d4_ltau_p1 1 d4_ltau_p2 2 dcost_p1 4 dcost_p2 5 energy_p1 7 energy_p2 8)
addcol using "$PROC/results_beta.dta", spec(pooled) col(4) map(d4_ltau 3 dcost 6 energy 9)
addcol using "$PROC/results_beta_aux.dta", spec(dcost on own tariff) col(5) map(d4_ltau_p1 1 d4_ltau_p2 2 energy_p1 7 energy_p2 8)
tempfile tab2
save `tab2'
local file2 "$TAB/tab_beta.tex"
local rows2 `""\$\Delta_4\ln(1+t)\$ \$\times\$ 2018--19 (\$\beta_1\$)" "\$\Delta_4\ln(1+t)\$ \$\times\$ 2025--26 (\$\beta_2\$)" "\$\Delta_4\ln(1+t)\$, pooled" "\$\Delta_4\$ fitted cost \$\times\$ 2018--19 (\$\phi_1\$)" "\$\Delta_4\$ fitted cost \$\times\$ 2025--26 (\$\phi_2\$)" "\$\Delta_4\$ fitted cost, pooled" "Energy-price control \$\times\$ 2018--19" "Energy-price control \$\times\$ 2025--26" "Energy-price control, pooled""'
local cols2 `""No cost control" "No energy control" "Main" "Pooled" "Auxiliary""'
local fe2 `""S, St, Q, C" "S, St, Q, C" "S, St, Q, C" "S, St, Q, C" "S, St, Q, C""'
local wt2 `""None" "None" "None" "None" "None""'
local kish2 = 0

* robustness: one row per outcome x control, columns beta_1, beta_2, phi_2
use "$PROC/results_beta_robust.dta", clear
gen str3 vs = substr(stage, 1, 2)
gen byte ctl = real(substr(stage, 3, 1))
gen int ord = 0
replace ord = 1 if vs == "nq"
replace ord = 2 if vs == "nw"
replace ord = 3 if vs == "np"
replace ord = 4 if vs == "rq"
replace ord = 5 if vs == "rw"
replace ord = 6 if vs == "rp"
tempname fh
file open `fh' using "$TAB/tab_beta_robust.tex", write replace
file write `fh' "\begin{tabular}{llcccccc}" _n "\toprule" _n ///
    "Value added & Share & \multicolumn{2}{c}{\$\beta_1\$ (2018--19)} & \multicolumn{2}{c}{\$\beta_2\$ (2025--26)} & \multicolumn{2}{c}{\$\phi_2\$ (2025--26)} \\" _n ///
    "\cmidrule(lr){3-4}\cmidrule(lr){5-6}\cmidrule(lr){7-8}" _n ///
    " & & b (SE) [SE2] & \$t\$ & b (SE) [SE2] & \$t\$ & b (SE) [SE2] & \$t\$ \\" _n "\midrule" _n
foreach c in 0 1 {
    local hd = cond(`c' == 0, "\multicolumn{8}{l}{\emph{Without the fitted-cost control}} \\", "\multicolumn{8}{l}{\emph{With the fitted-cost control}} \\")
    file write `fh' "`hd'" _n
    forvalues o = 1/6 {
        local va = cond(`o' <= 3, "Nominal", "Real")
        local sh = cond(mod(`o', 3) == 1, "Employment, quarter", cond(mod(`o', 3) == 2, "Wages, prior year", "Wages, quarter"))
        if `o' == 1 & `c' == 1 local sh "`sh' (main)"
        local line "`va' & `sh'"
        foreach xv in d4_ltau_p1 d4_ltau_p2 dcost_p2 {
            qui summ b if ord == `o' & ctl == `c' & x == "`xv'", meanonly
            if r(N) == 0 {
                local line "`line' & & "
                continue
            }
            local bb = r(mean)
            qui summ se if ord == `o' & ctl == `c' & x == "`xv'", meanonly
            local s1 = r(mean)
            qui summ se2way if ord == `o' & ctl == `c' & x == "`xv'", meanonly
            local s2 = r(mean)
            local b_ : di %6.3f `bb'
            local s1_ : di %5.3f `s1'
            local s2_ : di %5.3f `s2'
            local t1 : di %5.2f `bb'/`s1'
            local t2 : di %5.2f `bb'/`s2'
            local line "`line' & `=strtrim("`b_'")' (`=strtrim("`s1_'")') [`=strtrim("`s2_'")'] & `=strtrim("`t1'")' / `=strtrim("`t2'")'"
        }
        file write `fh' "`line' \\" _n
    }
}
file write `fh' "\bottomrule" _n "\end{tabular}" _n
file close `fh'

* ============================================================================ psi and eta
clear
addcol using "$PROC/results_psi.dta", spec(pooled) col(1) map(d4_R 1)
addcol using "$PROC/results_psi.dta", spec(by episode) col(2) map(d4_R_p1 2 d4_R_p2 3)
tempfile tab3
save `tab3'
local file3 "$TAB/tab_psi.tex"
local rows3 `""\$\Delta_4 R\$, pooled" "\quad \$\times\$ 2018--19 (\$\psi_1\$)" "\quad \$\times\$ 2025--26 (\$\psi_2\$)""'
local cols3 `""Pooled" "By episode""'
local fe3 `""S, St, Q, C" "S, St, Q, C""'
local wt3 `""None" "None""'
local kish3 = 0
clear
addcol using "$PROC/results_eta.dta", spec(by episode, unweighted) col(1) map(d4_B_p1 1 d4_B_p2 2)
addcol using "$PROC/results_eta.dta", spec(by episode, lagged weights) col(2) map(d4_B_p1 1 d4_B_p2 2)
tempfile tab4
save `tab4'
local file4 "$TAB/tab_eta.tex"
local rows4 `""\$\Delta_4 B\$ \$\times\$ 2018--19 (\$\eta_1\$)" "\$\Delta_4 B\$ \$\times\$ 2025--26 (\$\eta_2\$)""'
local cols4 `""Unweighted" "Main""'
local fe4 `""S, St, Q, C" "S, St, Q, C""'
local wt4 `""None" "Lagged emp.""'
local kish4 = 1

* ============================================================================ reduced form
clear
local m "xt_p1 1 xt_p2 2 xc_p1 3 xc_p2 4 xr_p1 5 xr_p2 6"
addcol using "$PROC/results_rf.dta", spec(main) col(1) map(`m')
addcol using "$PROC/results_rf.dta", spec(unwtd) col(2) map(`m')
addcol using "$PROC/results_rf.dta", spec(tauonly) col(3) map(`m')
addcol using "$PROC/results_rf.dta", spec(secq) col(4) map(`m')
tempfile tab5
save `tab5'
local file5 "$TAB/tab_rf.tex"
local rows5 `""Own tariff \$\times\$ 2018--19 (\$\gamma^t_1\$)" "Own tariff \$\times\$ 2025--26 (\$\gamma^t_2\$)" "Input cost \$\times\$ 2018--19 (\$\gamma^c_1\$)" "Input cost \$\times\$ 2025--26 (\$\gamma^c_2\$)" "Retaliation \$\times\$ 2018--19 (\$\gamma^r_1\$)" "Retaliation \$\times\$ 2025--26 (\$\gamma^r_2\$)""'
local cols5 `""Main" "Unweighted" "Own tariff only" "Sector \$\times\$ quarter FE""'
local fe5 `""S, St, Q, C" "S, St, Q, C" "S, St, Q, C" "S \$\times\$ Q, St""'
local wt5 `""Lagged emp." "None" "Lagged emp." "Lagged emp.""'
local kish5 = 1
clear
addcol using "$PROC/results_rf.dta", spec(split) col(1) map(xtN_p1 1 xtN_p2 2 xcN_p1 3 xcN_p2 4 xrN_p1 5 xrN_p2 6)
addcol using "$PROC/results_rf.dta", spec(split) col(2) map(xtS_p1 1 xtS_p2 2 xcS_p1 3 xcS_p2 4 xrS_p1 5 xrS_p2 6)
tempfile tab6
save `tab6'
local file6 "$TAB/tab_rf_split.tex"
local rows6 `""Own tariff \$\times\$ 2018--19" "Own tariff \$\times\$ 2025--26" "Input cost \$\times\$ 2018--19" "Input cost \$\times\$ 2025--26" "Retaliation \$\times\$ 2018--19" "Retaliation \$\times\$ 2025--26""'
local cols6 `""Industry part" "State part""'
local fe6 `""'
local wt6 `""'
local kish6 = 1

* ============================================================================ write the six regression tables
forvalues j = 1/6 {
    use `tab`j'', clear
    * -------- write the table: data in memory has col (1..K), row (1..R), b, se, se2way, N, clusters, r2_within, kish_n.
    * Each coefficient prints as b, then (one-way SE) [two-way SE], then t = b/SE one-way / two-way.
    local K : word count `cols`j''
    local R : word count `rows`j''
    tempname fh
    file open `fh' using "`file`j''", write replace
    local spec "l"
    forvalues k = 1/`K' {
        local spec "`spec'c"
    }
    file write `fh' "\begin{tabular}{`spec'}" _n "\toprule" _n
    * header: column titles, then column numbers
    local h ""
    forvalues k = 1/`K' {
        local hk : word `k' of `cols`j''
        local h `"`h' & `hk'"'
    }
    file write `fh' `"`h' \\"' _n
    local h ""
    forvalues k = 1/`K' {
        local h "`h' & (`k')"
    }
    file write `fh' "`h' \\" _n "\midrule" _n
    * body: three lines per regressor row (coefficient; SEs; t-values), blank cells where a column lacks the row
    forvalues r = 1/`R' {
        local lab : word `r' of `rows`j''
        local l1 `"`lab'"'
        local l2 ""
        local l3 ""
        forvalues k = 1/`K' {
            qui count if col == `k' & row == `r'
            if r(N) == 0 {
                local l1 "`l1' & "
                local l2 "`l2' & "
                local l3 "`l3' & "
                continue
            }
            qui summ b if col == `k' & row == `r', meanonly
            local bb = r(mean)
            qui summ se if col == `k' & row == `r', meanonly
            local s1 = r(mean)
            qui summ se2way if col == `k' & row == `r', meanonly
            local s2 = r(mean)
            local b_ : di %7.3f `bb'
            local s1_ : di %6.3f `s1'
            local s2_ : di %6.3f `s2'
            local t1_ : di %5.2f `bb'/`s1'
            local t2_ : di %5.2f `bb'/`s2'
            local l1 "`l1' & `=strtrim("`b_'")'"
            local l2 "`l2' & {\footnotesize (`=strtrim("`s1_'")') [`=strtrim("`s2_'")']}"
            local l3 "`l3' & {\footnotesize \(t\) = `=strtrim("`t1_'")' / `=strtrim("`t2_'")'}"
        }
        file write `fh' `"`l1' \\"' _n "`l2' \\" _n "`l3' \\[3pt]" _n
    }
    * footer: sample statistics of each column (the effective N only for weighted tables), then the FE and weight rows
    file write `fh' "\midrule" _n
    foreach stat in N clusters r2_within kish_n {
        if "`stat'" == "kish_n" & !`kish`j'' continue
        local lab = cond("`stat'" == "N", "Observations", cond("`stat'" == "clusters", "Sector clusters", ///
            cond("`stat'" == "r2_within", "Within \(R^2\)", "Effective N (Kish)")))
        local l "`lab'"
        forvalues k = 1/`K' {
            qui summ `stat' if col == `k', meanonly
            if r(N) == 0 local v ""
            else if "`stat'" == "r2_within" local v : di %6.4f r(mean)
            else local v : di %9.0fc r(mean)
            local l "`l' & `=strtrim("`v'")'"
        }
        file write `fh' "`l' \\" _n
    }
    foreach opt in fe wt {
        if `"``opt'`j''"' == "" continue
        local lab = cond("`opt'" == "fe", "Fixed effects", "Weights")
        local l "`lab'"
        forvalues k = 1/`K' {
            local v : word `k' of ``opt'`j''
            local l "`l' & {\footnotesize `v'}"
        }
        file write `fh' "`l' \\" _n
    }
    file write `fh' "\bottomrule" _n "\end{tabular}" _n
    file close `fh'
}

* reduced form vs the coefficients the chain implies
import delimited using "$TAB/results_rf_vs_chain.csv", clear varnames(1)
sort ep
file open `fh' using "$TAB/tab_rf_vs_chain.tex", write replace
file write `fh' "\begin{tabular}{lcccc}" _n "\toprule" _n ///
    " & \multicolumn{2}{c}{2018--19} & \multicolumn{2}{c}{2025--26} \\" _n "\cmidrule(lr){2-3}\cmidrule(lr){4-5}" _n ///
    "Employment coefficient on & Chain-implied & Reduced form & Chain-implied & Reduced form \\" _n "\midrule" _n
foreach k in t c r {
    local lab = cond("`k'" == "t", "Own tariff (\$\eta\beta\$)", cond("`k'" == "c", "Input cost (\$\eta\phi\$)", "Retaliation (\$-\eta\$)"))
    local l1 "`lab'"
    local l2 ""
    forvalues e = 1/2 {
        local im : di %6.3f imp_`k'[`e']
        local bb : di %6.3f b`k'[`e']
        local s1 : di %5.3f se`k'[`e']
        local t1 : di %5.2f b`k'[`e']/se`k'[`e']
        local t2 : di %5.2f b`k'[`e']/se2way`k'[`e']
        local l1 "`l1' & `=strtrim("`im'")' & `=strtrim("`bb'")'"
        local l2 "`l2' & & {\footnotesize (`=strtrim("`s1'")'), \(t\) = `=strtrim("`t1'")' / `=strtrim("`t2'")'}"
    }
    file write `fh' "`l1' \\" _n "`l2' \\[2pt]" _n
}
file write `fh' "\midrule" _n
forvalues e = 1/2 {
    local et`e' : di %6.3f eta[`e']
    local bt`e' : di %6.3f beta[`e']
    local ph`e' : di %6.3f phi[`e']
}
file write `fh' "\multicolumn{5}{l}{\footnotesize Chain parameters: \$\eta\$ = `=strtrim("`et1'")', `=strtrim("`et2'")'; \$\beta\$ = `=strtrim("`bt1'")', `=strtrim("`bt2'")'; \$\phi\$ = `=strtrim("`ph1'")', `=strtrim("`ph2'")' (2018--19, 2025--26).} \\" _n
file write `fh' "\bottomrule" _n "\end{tabular}" _n
file close `fh'

* ============================================================================ descriptive statistics
* regression samples: mean and SD by period (before / from the split quarter $SPLIT), unweighted
cap program drop dline
program define dline
    syntax varname, LABel(string) FH(name)
    local l "`label'"
    foreach p in 1 2 {
        if `p' == 1 qui summ `varlist' if q < $SPLIT
        else qui summ `varlist' if q >= $SPLIT
        local n : di %9.0fc r(N)
        local m : di %7.4f r(mean)
        local s : di %7.4f r(sd)
        local l "`l' & `=strtrim("`n'")' & `=strtrim("`m'")' & `=strtrim("`s'")'"
    }
    file write `fh' "`l' \\" _n
end
* period labels from the split quarter
local sy = floor($SPLIT / 10)
local sq = mod($SPLIT, 10)
local SPLITLAB "`sy'Q`sq'"
local py = cond(`sq' == 1, `sy' - 1, `sy')
local pq = cond(`sq' == 1, 4, `sq' - 1)
local p1end "`py'Q`pq'"
file open `fh' using "$TAB/tab_desc.tex", write replace
file write `fh' "\begin{tabular}{lrrrrrr}" _n "\toprule" _n ///
    " & \multicolumn{3}{c}{2016Q1--`p1end'} & \multicolumn{3}{c}{`SPLITLAB'--2026Q2} \\" _n ///
    "\cmidrule(lr){2-4}\cmidrule(lr){5-7}" _n " & N & Mean & SD & N & Mean & SD \\" _n "\midrule" _n
file write `fh' "\multicolumn{7}{l}{\emph{\$\theta\$ sample: state price index}} \\" _n
use "$PROC/theta_panel.dta", clear
dline d4_lP, label("\quad \$\Delta_4\ln P\$") fh(`fh')
dline d4_ltau, label("\quad \$\Delta_4\ln(1+t)\$") fh(`fh')
dline energy, label("\quad Energy-price control") fh(`fh')
file write `fh' "\multicolumn{7}{l}{\emph{\$\beta\$ sample: value added}} \\" _n
use "$PROC/beta_panel.dta", clear
drop if missing(d4_lgdp) | missing(d4_ltau) | missing(dcost)
drop if ($DROP_CELL)
dline d4_lgdp, label("\quad \$\Delta_4\ln Y\$ (nominal, QCEW share)") fh(`fh')
dline d4_ltau, label("\quad \$\Delta_4\ln(1+t)\$") fh(`fh')
dline dcost, label("\quad \$\Delta_4\$ fitted input cost") fh(`fh')
file write `fh' "\multicolumn{7}{l}{\emph{\$\psi\$ sample: exports}} \\" _n
use "$PROC/psi_panel.dta", clear
keep if q <= $Q1
dline d4_lx, label("\quad \$\Delta_4\ln X\$") fh(`fh')
dline d4_R, label("\quad \$\Delta_4 R\$") fh(`fh')
file write `fh' "\multicolumn{7}{l}{\emph{\$\eta\$ and reduced-form sample: employment}} \\" _n
use "$PROC/rf_panel.dta", clear
dline d4_ly, label("\quad \$\Delta_4\ln E\$") fh(`fh')
dline xt, label("\quad \$\Delta_4\ln(1+t)\$") fh(`fh')
dline xc, label("\quad \$\Delta_4 C\$ (fitted input cost)") fh(`fh')
dline xr, label("\quad \$\Delta_4 R^{VA}\$ (fitted retaliation cost)") fh(`fh')
use "$PROC/eta_panel.dta", clear
dline d4_B, label("\quad \$\Delta_4 B\$ (burden)") fh(`fh')
file write `fh' "\bottomrule" _n "\end{tabular}" _n
file close `fh'

* ============================================================================ burden at the window ends
use "$PROC/fitted.dta", clear
gen byte neg = B > 0
foreach v in dtau cost_theta cost_va ben_va ret_va B neg {
    gen double w_`v' = `v' * emp_base
}
collapse (sum) w_* emp_base, by(episode window_end)
foreach v in dtau cost_theta cost_va ben_va ret_va B neg {
    gen double `v' = w_`v' / emp_base
}
sort episode
file open `fh' using "$TAB/tab_burden.tex", write replace
file write `fh' "\begin{tabular}{lcccccccc}" _n "\toprule" _n ///
    "Episode & Quarter & \$\Delta\ln(1+t)\$ & \$\theta\$ cost & Cost (\$-\phi\times\$) & Benefit & Retaliation & \$B\$ & Emp.\ with \$B>0\$ \\" _n ///
    " & & & \multicolumn{4}{c}{(\% of value added)} & & \\" _n "\midrule" _n
forvalues i = 1/2 {
    local ep = episode[`i']
    local qq = cond(window_end[`i'] == 20194, "2019Q4", "2026Q2")
    local a : di %6.4f dtau[`i']
    local b : di %5.2f 100*cost_theta[`i']
    local c : di %5.2f 100*cost_va[`i']
    local d : di %5.2f 100*ben_va[`i']
    local e : di %5.2f 100*ret_va[`i']
    local f : di %7.4f B[`i']
    local g : di %5.0f 100*neg[`i']
    file write `fh' "`=subinstr("`ep'", "-", "--", 1)' & `qq' & `=strtrim("`a'")' & `=strtrim("`b'")' & `=strtrim("`c'")' & `=strtrim("`d'")' & `=strtrim("`e'")' & `=strtrim("`f'")' & `=strtrim("`g'")'\% \\" _n
}
file write `fh' "\bottomrule" _n "\end{tabular}" _n
file close `fh'

* ============================================================================ national fitted changes
import delimited using "$TAB/fitted_us.csv", clear varnames(1)
sort episode
tempfile ch
save `ch'
use "$PROC/fitted.dta", clear
collapse (sum) prot cost ret, by(episode)
merge 1:1 episode using `ch', nogen
gen str20 model = "Structural chain"
tempfile chain
save `chain'
import delimited using "$TAB/rf_fitted_us.csv", clear varnames(1)
gen str20 model = "Reduced form"
append using `chain'
gen byte mo = cond(model == "Structural chain", 1, 2)
sort mo episode
file open `fh' using "$TAB/tab_fit_summary.tex", write replace
file write `fh' "\begin{tabular}{llrrrrrr}" _n "\toprule" _n ///
    "Model & Episode & Protection & Input cost & Retaliation & Net & 95\% interval & \% \\" _n ///
    " & & \multicolumn{3}{c}{(each channel alone)} & & & \\" _n "\midrule" _n
forvalues i = 1/`=_N' {
    local mm = model[`i']
    local ep = subinstr(episode[`i'], "-", "--", 1)
    local p : di %9.0fc prot[`i']
    local c : di %9.0fc cost[`i']
    local r : di %9.0fc ret[`i']
    local j : di %9.0fc jobs[`i']
    local l : di %9.0fc lo[`i']
    local h : di %9.0fc hi[`i']
    local pc : di %6.2f pct[`i']
    if `i' == 3 file write `fh' "\midrule" _n
    file write `fh' "`mm' & `ep' & `=strtrim("`p'")' & `=strtrim("`c'")' & `=strtrim("`r'")' & `=strtrim("`j'")' & [`=strtrim("`l'")', `=strtrim("`h'")'] & `=strtrim("`pc'")' \\" _n
}
file write `fh' "\bottomrule" _n "\end{tabular}" _n
file close `fh'
