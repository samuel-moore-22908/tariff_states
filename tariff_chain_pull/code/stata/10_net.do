* 10_net.do -- how precisely is the national net effect of the 2025-26 tariffs identified?
*
* The net change in goods employment is the difference of two large, precisely estimated effects: protection
* (own tariff) and the tariff-driven input cost. Its sign turns on one number, the employment response to the
* own tariff relative to the input cost,
*       r = g_t / (-g_c)       (reduced form)        r = beta / (-phi)       (structural chain),
* and the net is zero at a break-even r* fixed by the 2026Q2 tariff changes. This file estimates r, its break-even,
* and the national net under four versions, each with an interval that carries all of that version's estimation
* uncertainty:
*   1. structural chain: delta method on (beta_2, phi_2) jointly (same regression) and eta_2 (independent);
*   2. reduced form, unrestricted: delta method on (g_t, g_c, g_r), one-way and two-way clusters;
*   3. single index, effective rate of protection: N = theta (Y/VA) dln(1+t) - C - R, one coefficient;
*   4. single index, one-for-one: N = theta dln(1+t) - C - R, one coefficient.
* R in 3-4 is retaliation at a unit export elasticity (ret_va / -psi). The weights of 3 and 4 are tested in the
* unrestricted model with the same scaling of the own-tariff term (own = -cost, and own = -cost = -retaliation).
* A single index's interval is narrow only because its weights are imposed; that is the point of the comparison.
*
* Inputs (data/processed): rf_panel (08), rf_fitted (08), beta_panel (02), eta_panel (05), io_sector_ratios (00b),
*   parameters (04), fitted (06)
* Reallocation contrasts (tab_contrast.tex): the difference in the fitted % change between two groups of cells
*   (industries or states), with its delta-method SE under each model and each clustering.
* Leave-one-industry-out reduced form (results_loo.csv). The burden's level and its SE (results_burden_level.csv).
* Outputs: data/processed/results_index.dta; tables/results_net.csv, results_loo.csv, tab_contrast.tex, tab_index.tex, tab_net.tex, tab_index_test_{erp,one}.tex

do "code/stata/_common.do"

use "$PROC/parameters.dta", clear
local th2 = theta[2]
local ps2 = psi[2]

* ============================================================================ 1. structural chain, full uncertainty
* beta_2 and phi_2 with their covariance (one-way and two-way), from the main beta regression
use "$PROC/beta_panel.dta", clear
drop if missing(d4_ltau) | missing(dcost) | missing(d4_lgdp)
drop if inlist(bea_code, $DROP_SEC) | ($DROP_CELL)
* episode split: each regressor x becomes x_p1 (x before the split quarter $SPLIT, zero from it) and x_p2 (x from
* the split quarter, zero before)
foreach v in d4_ltau dcost energy {
    gen double `v'_p1 = cond(q <  $SPLIT, `v', 0)
    gen double `v'_p2 = cond(q >= $SPLIT, `v', 0)
}
* COVID fixed effect: one group per sector x quarter in 2020Q1-2021Q4, a single group for every other quarter
cap drop cov
gen str40 cov_s = cond(inrange(q, 20201, 20214), bea_code + "|" + string(q), "none")
egen long cov = group(cov_s)
drop cov_s
egen long sec = group(bea_code)
egen long st = group(state_abbr)
local ENP ""
if $BETA_ENERGY local ENP "energy_p1 energy_p2"
foreach c in 1 2 {
    local vce = cond(`c' == 1, "sec", "sec st")
    qui reghdfe d4_lgdp d4_ltau_p1 d4_ltau_p2 dcost_p1 dcost_p2 `ENP', absorb(sec q cov st) vce(cluster `vce') keepsingletons
    scalar sb = _b[d4_ltau_p2]
    scalar sp = _b[dcost_p2]
    scalar Vbb`c' = _se[d4_ltau_p2]^2
    scalar Vpp`c' = _se[dcost_p2]^2
    matrix VV = e(V)
    scalar Vbp`c' = VV[rownumb(VV, "d4_ltau_p2"), colnumb(VV, "dcost_p2")]
    qui nlcom _b[d4_ltau_p2] / (-_b[dcost_p2])
    matrix rb = r(b)
    matrix rV = r(V)
    scalar rS = rb[1,1]
    scalar rSse`c' = sqrt(rV[1,1])
}
use "$PROC/eta_panel.dta", clear
drop if inlist(bea_code, $DROP_SEC) | ($DROP_CELL)
* COVID fixed effect: one group per sector x quarter in 2020Q1-2021Q4, a single group for every other quarter
cap drop cov
gen str40 cov_s = cond(inrange(q, 20201, 20214), bea_code + "|" + string(q), "none")
egen long cov = group(cov_s)
drop cov_s
egen long sec = group(bea_code)
egen long st = group(state_abbr)
foreach c in 1 2 {
    local vce = cond(`c' == 1, "sec", "sec st")
    qui reghdfe d4_ly d4_B_p1 d4_B_p2 [aw=wt_emp], absorb(sec q cov st) vce(cluster `vce') keepsingletons
    scalar se_ = _b[d4_B_p2]
    scalar Vee`c' = _se[d4_B_p2]^2
}
di "structural: beta2 " sb "  phi2 " sp "  eta2 " se_ "  r = " rS " (" rSse1 ") [" rSse2 "]"

* jobs at 2026Q2 as a function of (beta, phi, eta), on the burden's own cells
use "$PROC/fitted.dta", clear
keep if episode == "2025-26" & q == 20262
cap program drop sjobs
program define sjobs, rclass
    args b p e
    tempvar B j
    gen double `B' = ln(1 + (exp(`b' * dtau) - 1) + `p' * cost_theta - ret_va)
    gen double `j' = (exp(`e' * `B') - 1) * emp_base
    qui summ `j'
    return scalar J = r(sum)
end
sjobs `=sb' `=sp' `=se_'
scalar JS = r(J)
local h = 1e-4
foreach k in b p e {
    local b1 = sb
    local p1 = sp
    local e1 = se_
    local b2 = sb
    local p2 = sp
    local e2 = se_
    if "`k'" == "b" {
        local b1 = sb + `h'
        local b2 = sb - `h'
    }
    if "`k'" == "p" {
        local p1 = sp + `h'
        local p2 = sp - `h'
    }
    if "`k'" == "e" {
        local e1 = se_ + `h'
        local e2 = se_ - `h'
    }
    sjobs `b1' `p1' `e1'
    local up = r(J)
    sjobs `b2' `p2' `e2'
    scalar G`k' = (`up' - r(J)) / (2 * `h')
}
foreach c in 1 2 {
    scalar JSse`c' = sqrt(Gb^2*Vbb`c' + Gp^2*Vpp`c' + 2*Gb*Gp*Vbp`c' + Ge^2*Vee`c')
}
* the interval from eta alone, as reported with the structural fitted values
scalar JSeta = abs(Ge) * sqrt(Vee1)
di "structural net " JS "  SE full " JSse1 " [" JSse2 "]  SE from eta alone " JSeta

* ============================================================================ 2-4. reduced form and single indexes
use "$PROC/parameters.dta", clear
local th1 = theta[1]
local ps1 = psi[1]
use "$PROC/rf_panel.dta", clear
merge m:1 bea_code using "$PROC/io_sector_ratios.dta", keep(master match) nogen keepusing(inputs_per_va)
gen byte p2 = q >= $SPLIT
gen double th = cond(p2, `th2', `th1')
gen double ps = cond(p2, `ps2', `ps1')
gen double xo  = th * (1 + inputs_per_va) * xt        // own-price gain as a share of VA, output/VA accounting
gen double xs  = th * xt                     // own-price gain, one-for-one
gen double xra = xr / (-ps)                  // retaliation at a unit export elasticity
gen double Ne  = xo - xc - xra
gen double Ns  = xs - xc - xra
* episode split, as above
foreach v in xo xs xra Ne Ns {
    gen double `v'_p1 = cond(q <  $SPLIT, `v', 0)
    gen double `v'_p2 = cond(q >= $SPLIT, `v', 0)
}

* ---- reduced form: r with its delta SE, and the net's two-way delta SE
foreach c in 1 2 {
    local vce = cond(`c' == 1, "sec", "sec st")
    qui reghdfe d4_ly xt_p1 xt_p2 xc_p1 xc_p2 xr_p1 xr_p2 [aw=wt_emp], absorb(sec q cov st) vce(cluster `vce') keepsingletons
    matrix VR`c' = e(V)
    matrix bR = e(b)
    qui nlcom _b[xt_p2] / (-_b[xc_p2])
    matrix rb = r(b)
    matrix rV = r(V)
    scalar rR = rb[1,1]
    scalar rRse`c' = sqrt(rV[1,1])
}

* ---- the weight tests and the single indexes (posted for tab_index)
local stage1 "unres_erp"
local spec1 "unrestricted, ERP scaling"
local xs1 "xo_p1 xo_p2 xc_p1 xc_p2 xra_p1 xra_p2"
local stage2 "index_erp"
local spec2 "single index, ERP"
local xs2 "Ne_p1 Ne_p2"
local stage3 "unres_one"
local spec3 "unrestricted, one-for-one scaling"
local xs3 "xs_p1 xs_p2 xc_p1 xc_p2 xra_p1 xra_p2"
local stage4 "index_one"
local spec4 "single index, one-for-one"
local xs4 "Ns_p1 Ns_p2"
postfile res str12 stage str60 spec str16 x double(b se se2way) long(N clusters) double(r2_within kish_n) ///
    using "$PROC/results_index.dta", replace
forvalues j = 1/4 {
    * (a) SEs clustered by sector; keep the coefficients, the SEs and the sample statistics
    reghdfe d4_ly `xs`j'' [aw=wt_emp], absorb(sec q cov st) vce(cluster sec) keepsingletons
    matrix bhat = e(b)
    matrix V1 = e(V)
    local N = e(N)
    local G = e(N_clust)
    local r2w = e(r2_within)
    * Kish effective sample size of the weights: (sum of w)^2 / (sum of w^2)
    gen double kish_w = wt_emp if e(sample)
    qui summ kish_w
    local s1 = r(sum)
    qui replace kish_w = kish_w^2
    qui summ kish_w
    local kish = `s1'^2 / r(sum)
    drop kish_w
    * (b) the same regression with SEs clustered two ways, by sector and by state
    qui reghdfe d4_ly `xs`j'' [aw=wt_emp], absorb(sec q cov st) vce(cluster sec st) keepsingletons
    matrix V2 = e(V)
    * one row per regressor: b, one-way SE, two-way SE
    local k = 0
    foreach x of local xs`j' {
        local ++k
        post res ("`stage`j''") ("`spec`j''") ("`x'") (bhat[1,`k']) (sqrt(V1[`k',`k'])) (sqrt(V2[`k',`k'])) ///
            (`N') (`G') (`r2w') (`kish')
    }
}
postclose res
foreach m in e s {
    local o = cond("`m'" == "e", "xo", "xs")
    foreach c in 1 2 {
        local vce = cond(`c' == 1, "sec", "sec st")
        qui reghdfe d4_ly `o'_p1 `o'_p2 xc_p1 xc_p2 xra_p1 xra_p2 [aw=wt_emp], absorb(sec q cov st) vce(cluster `vce') keepsingletons
        qui test `o'_p2 + xc_p2 = 0
        scalar F1`m'`c' = r(F)
        scalar P1`m'`c' = r(p)
        qui test (`o'_p2 + xc_p2 = 0) (`o'_p2 + xra_p2 = 0)
        scalar F2`m'`c' = r(F)
        scalar P2`m'`c' = r(p)
        local N = cond("`m'" == "e", "Ne", "Ns")
        qui reghdfe d4_ly `N'_p1 `N'_p2 [aw=wt_emp], absorb(sec q cov st) vce(cluster `vce') keepsingletons
        scalar g`m' = _b[`N'_p2]
        scalar g`m'se`c' = _se[`N'_p2]
    }
}

* ---- fitted national net at 2026Q2
use "$PROC/rf_fitted.dta", clear
keep if ep == 2
merge m:1 bea_code using "$PROC/io_sector_ratios.dta", keep(master match) nogen keepusing(inputs_per_va)
* reduced form, unrestricted: two-way delta SE (the one-way SE is in rf_fitted_us.csv)
qui summ jobs
scalar JR = r(sum)
foreach v in d_t d_c d_r {
    qui summ `v'
    scalar S`v' = r(sum)
}
matrix gR = (Sd_t, Sd_c, Sd_r)
foreach c in 1 2 {
    matrix Vs = (VR`c'[rownumb(VR`c',"xt_p2"), colnumb(VR`c',"xt_p2")], VR`c'[rownumb(VR`c',"xt_p2"), colnumb(VR`c',"xc_p2")], VR`c'[rownumb(VR`c',"xt_p2"), colnumb(VR`c',"xr_p2")] \ ///
                 VR`c'[rownumb(VR`c',"xc_p2"), colnumb(VR`c',"xt_p2")], VR`c'[rownumb(VR`c',"xc_p2"), colnumb(VR`c',"xc_p2")], VR`c'[rownumb(VR`c',"xc_p2"), colnumb(VR`c',"xr_p2")] \ ///
                 VR`c'[rownumb(VR`c',"xr_p2"), colnumb(VR`c',"xt_p2")], VR`c'[rownumb(VR`c',"xr_p2"), colnumb(VR`c',"xc_p2")], VR`c'[rownumb(VR`c',"xr_p2"), colnumb(VR`c',"xr_p2")])
    matrix q = gR * Vs * gR'
    scalar JRse`c' = sqrt(q[1,1])
    matrix VsR`c' = Vs
}
* break-even r*: the net is zero (to first order) when g_t x sum(d_t) = -g_c x sum(d_c)
scalar rstar = Sd_c / Sd_t
* employment-weighted means of the 2026Q2 terms
gen double Le = `th2' * (1 + inputs_per_va) * dtau - cost_theta - ret_va / (-`ps2')
gen double Ls = `th2' * dtau - cost_theta - ret_va / (-`ps2')
foreach v in dtau cost_theta Le Ls {
    qui summ `v' [aw=emp_base]
    scalar M`v' = r(mean)
}
qui summ emp_base
scalar E0 = r(sum)
foreach m in e s {
    local L = cond("`m'" == "e", "Le", "Ls")
    tempvar j
    gen double `j' = (exp(g`m' * `L') - 1) * emp_base
    qui summ `j'
    scalar J`m' = r(sum)
    drop `j'
    foreach c in 1 2 {
        foreach k in lo hi {
            local g = cond("`k'" == "lo", g`m' - 1.96 * g`m'se`c', g`m' + 1.96 * g`m'se`c')
            gen double `j' = (exp(`g' * `L') - 1) * emp_base
            qui summ `j'
            scalar J`m'`k'`c' = r(sum)
            drop `j'
        }
        scalar J`m'L`c' = min(J`m'lo`c', J`m'hi`c')
        scalar J`m'H`c' = max(J`m'lo`c', J`m'hi`c')
    }
}

* ============================================================================ why a precise eta gives an imprecise net
* the national burden, to first order: benefit - cost = beta x mean dtau + phi x mean C (employment-weighted, 2026Q2),
* with its SE from (beta, phi) jointly; times eta it gives the structural net in % of employment
preserve
clear
set obs 1
gen double ben = sb * Mdtau
gen double ben_se = Mdtau * sqrt(Vbb1)
gen double cost = -sp * Mcost_theta
gen double cost_se = Mcost_theta * sqrt(Vpp1)
gen double corr_bp = Vbp1 / sqrt(Vbb1 * Vpp1)
gen double netva = ben - cost
gen double netva_se = sqrt(Mdtau^2 * Vbb1 + Mcost_theta^2 * Vpp1 + 2 * Mdtau * Mcost_theta * Vbp1)
gen double netva_lo = netva - 1.96 * netva_se
gen double netva_hi = netva + 1.96 * netva_se
gen double eta = se_
gen double eta_se = sqrt(Vee1)
gen double jobs_eta_only_lo = JS - 1.96 * JSeta
gen double jobs_eta_only_hi = JS + 1.96 * JSeta
list, noobs
export delimited using "$TAB/results_burden_level.csv", replace
restore

* ============================================================================ outputs
clear
set obs 4
gen str40 version = ""
gen double r = .
gen double r_se = .
gen double r_se2 = .
gen double net = .
gen double lo = .
gen double hi = .
gen double lo2 = .
gen double hi2 = .
replace version = "structural" in 1
replace r = rS in 1
replace r_se = rSse1 in 1
replace r_se2 = rSse2 in 1
replace net = JS in 1
replace lo = JS - 1.96*JSse1 in 1
replace hi = JS + 1.96*JSse1 in 1
replace lo2 = JS - 1.96*JSse2 in 1
replace hi2 = JS + 1.96*JSse2 in 1
replace version = "rf_unrestricted" in 2
replace r = rR in 2
replace r_se = rRse1 in 2
replace r_se2 = rRse2 in 2
replace net = JR in 2
replace lo = JR - 1.96*JRse1 in 2
replace hi = JR + 1.96*JRse1 in 2
replace lo2 = JR - 1.96*JRse2 in 2
replace hi2 = JR + 1.96*JRse2 in 2
replace version = "index_erp" in 3
replace net = Je in 3
replace lo = JeL1 in 3
replace hi = JeH1 in 3
replace lo2 = JeL2 in 3
replace hi2 = JeH2 in 3
replace version = "index_one" in 4
replace r = `th2' in 4
replace net = Js in 4
replace lo = JsL1 in 4
replace hi = JsH1 in 4
replace lo2 = JsL2 in 4
replace hi2 = JsH2 in 4
gen double pct = 100 * net / E0
gen double rstar = rstar
gen double g = .
replace g = ge in 3
replace g = gs in 4
gen double g_se = .
replace g_se = gese1 in 3
replace g_se = gsse1 in 4
gen double g_se2 = .
replace g_se2 = gese2 in 3
replace g_se2 = gsse2 in 4
gen double F1 = .
gen double p1 = .
gen double F2 = .
gen double p2 = .
foreach m in e s {
    local row = cond("`m'" == "e", 3, 4)
    replace F1 = F1`m'1 in `row'
    replace p1 = P1`m'1 in `row'
    replace F2 = F2`m'1 in `row'
    replace p2 = P2`m'1 in `row'
}
gen double se_eta_only = JSeta in 1
gen double mean_dtau = Mdtau
gen double mean_cost = Mcost_theta
gen double mean_Le = MLe
gen double mean_Ls = MLs
list version r r_se net lo hi lo2 hi2 pct g g_se p1 p2, noobs
export delimited using "$TAB/results_net.csv", replace

* ---- tab_net.tex: the four versions
tempname fh
file open `fh' using "$TAB/tab_net.tex", write replace
file write `fh' "\begin{tabular}{llrrrr}" _n "\toprule" _n
file write `fh' " & Response ratio \(r\) & Net jobs & \multicolumn{2}{c}{95\% interval} & \% of \\" _n
file write `fh' "Version & own tariff / input cost & 2026Q2 & industry clusters & two-way & employment \\" _n "\midrule" _n
local lab1 "Structural chain"
local lab2 "Reduced form, unrestricted"
local lab3 "Single index: effective rate of protection"
local lab4 "Single index: one-for-one"
forvalues i = 1/4 {
    local rr : di %5.2f r[`i']
    if `i' <= 2 {
        local s1 : di %4.2f r_se[`i']
        local rr "`=strtrim("`rr'")' (`=strtrim("`s1'")')"
    }
    else if `i' == 4 local rr "`=strtrim("`rr'")' (imposed: \(\theta\))"
    else local rr "rejected"
    local n : di %9.0fc net[`i']
    local a : di %9.0fc lo[`i']
    local b : di %9.0fc hi[`i']
    local c : di %9.0fc lo2[`i']
    local d : di %9.0fc hi2[`i']
    local pc : di %5.2f pct[`i']
    file write `fh' "`lab`i'' & `rr' & `=strtrim("`n'")' & [`=strtrim("`a'")', `=strtrim("`b'")'] & [`=strtrim("`c'")', `=strtrim("`d'")'] & `=strtrim("`pc'")' \\" _n
}
local rs : di %4.2f rstar
file write `fh' "\midrule" _n "\multicolumn{6}{l}{\footnotesize Break-even \(r^*\) (net = 0 at the 2026Q2 tariff changes): `=strtrim("`rs'")'.} \\" _n
file write `fh' "\bottomrule" _n "\end{tabular}" _n
file close `fh'

* ---- tab_index.tex: weight tests and single indexes (2025-26 coefficients)
use "$PROC/results_index.dta", clear
gen int col = .
replace col = 1 if stage == "unres_erp"
replace col = 2 if stage == "index_erp"
replace col = 3 if stage == "unres_one"
replace col = 4 if stage == "index_one"
gen int row = .
replace row = 1 if inlist(x, "xo_p2", "xs_p2")
replace row = 2 if x == "xc_p2"
replace row = 3 if x == "xra_p2"
replace row = 4 if inlist(x, "Ne_p2", "Ns_p2")
keep if !missing(row)
local file "$TAB/tab_index.tex"
local rows `""Own-price gain \$\theta\,\Delta_4\ln(1+t)\$ (scaled)" "Input cost \$\Delta_4 C\$" "Retaliation \$\Delta_4 R\$ (unit elasticity)" "Single index \$\Delta_4 N\$""'
local cols `""Unrestricted" "Index" "Unrestricted" "Index""'
local fe `""S, St, Q, C" "S, St, Q, C" "S, St, Q, C" "S, St, Q, C""'
local wt `""Lagged emp." "Lagged emp." "Lagged emp." "Lagged emp.""'
local kish = 1
* -------- write the table: data in memory has col (1..K), row (1..R), b, se, se2way, N, clusters, r2_within, kish_n.
* Each coefficient prints as b, then (one-way SE) [two-way SE], then t = b/SE one-way / two-way.
local K : word count `cols'
local R : word count `rows'
tempname fh
file open `fh' using "`file'", write replace
local spec "l"
forvalues k = 1/`K' {
    local spec "`spec'c"
}
file write `fh' "\begin{tabular}{`spec'}" _n "\toprule" _n
* header: column titles, then column numbers
local h ""
forvalues k = 1/`K' {
    local hk : word `k' of `cols'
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
    local lab : word `r' of `rows'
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
    if "`stat'" == "kish_n" & !`kish' continue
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
    if `"``opt''"' == "" continue
    local lab = cond("`opt'" == "fe", "Fixed effects", "Weights")
    local l "`lab'"
    forvalues k = 1/`K' {
        local v : word `k' of ``opt''
        local l "`l' & {\footnotesize `v'}"
    }
    file write `fh' "`l' \\" _n
}
file write `fh' "\bottomrule" _n "\end{tabular}" _n
file close `fh'
* the weight tests, one line each, for the table notes
foreach m in e s {
    tempname fi
    local nm = cond("`m'" == "e", "erp", "one")
    file open `fi' using "$TAB/tab_index_test_`nm'.tex", write replace
    local f1 : di %5.2f F1`m'1
    local p1 : di %6.4f P1`m'1
    local f2 : di %5.2f F2`m'1
    local p2 : di %6.4f P2`m'1
    local f3 : di %5.2f F1`m'2
    local p3 : di %6.4f P1`m'2
    file write `fi' "own \(=\) \(-\)cost: \(F\) = `=strtrim("`f1'")', \(p\) = `=strtrim("`p1'")' (two-way: \(F\) = `=strtrim("`f3'")', \(p\) = `=strtrim("`p3'")'); own \(=\) \(-\)cost \(=\) \(-\)retaliation: \(F\) = `=strtrim("`f2'")', \(p\) = `=strtrim("`p2'")'%" _n
    file close `fi'
}

* ============================================================================ reallocation contrasts
* difference in the fitted % change of employment between group 1 and group 2 (grp), delta method:
*   d = 100 (J1/E1 - J2/E2), gradient wrt each parameter = 100 (G1/E1 - G2/E2), G = summed cell gradients
cap program drop contrast
program define contrast, rclass
    args gvars V
    local k = 0
    foreach g in 1 2 {
        qui summ emp_base if grp == `g'
        local E`g' = r(sum)
        qui summ jobs if grp == `g'
        local J`g' = r(sum)
    }
    local n : word count `gvars'
    matrix G = J(1, `n', 0)
    local i = 0
    foreach v of local gvars {
        local ++i
        qui summ `v' if grp == 1
        local a = r(sum)
        qui summ `v' if grp == 2
        matrix G[1, `i'] = 100 * (`a' / `E1' - r(sum) / `E2')
    }
    matrix q = G * `V' * G'
    return scalar d = 100 * (`J1' / `E1' - `J2' / `E2')
    return scalar se = sqrt(q[1,1])
end

* structural covariance of (beta, phi, eta), one-way and two-way
foreach c in 1 2 {
    matrix VS`c' = (Vbb`c', Vbp`c', 0 \ Vbp`c', Vpp`c', 0 \ 0, 0, Vee`c')
}
tempname ph
postfile `ph' str60 label double(ds ss1 ss2 dr sr1 sr2) using "$PROC/results_contrast.dta", replace
local A1 `"bea_code == "3361MV""'
local B1 `"bea_code == "332""'
local L1 "Motor vehicles vs fabricated metals"
local A2 `"bea_code == "3361MV""'
local B2 `"bea_code == "334""'
local L2 "Motor vehicles vs computers and electronics"
local A3 `"bea_code == "311FT""'
local B3 `"bea_code == "334""'
local L3 "Food manufacturing vs computers and electronics"
local A4 `"state_abbr == "MI""'
local B4 `"state_abbr == "CA""'
local L4 "Michigan vs California"
local A5 `"inlist(state_abbr, "MI", "KY", "AL", "IN")"'
local B5 `"!inlist(state_abbr, "MI", "KY", "AL", "IN")"'
local L5 "Auto states (MI, KY, AL, IN) vs all other states"
forvalues k = 1/5 {
    use "$PROC/fitted.dta", clear
    keep if episode == "2025-26"
    gen byte grp = cond(`A`k'', 1, cond(`B`k'', 2, .))
    contrast "g_b g_p g_e" VS1
    local ds = r(d)
    local ss1 = r(se)
    contrast "g_b g_p g_e" VS2
    local ss2 = r(se)
    use "$PROC/rf_fitted.dta", clear
    keep if ep == 2
    gen byte grp = cond(`A`k'', 1, cond(`B`k'', 2, .))
    contrast "d_t d_c d_r" VsR1
    local dr = r(d)
    local sr1 = r(se)
    contrast "d_t d_c d_r" VsR2
    local sr2 = r(se)
    post `ph' ("`L`k''") (`ds') (`ss1') (`ss2') (`dr') (`sr1') (`sr2')
}
postclose `ph'
use "$PROC/results_contrast.dta", clear
list, noobs
export delimited using "$TAB/results_contrast.csv", replace
tempname fc
file open `fc' using "$TAB/tab_contrast.tex", write replace
file write `fc' "\begin{tabular}{lcc}" _n "\toprule" _n
file write `fc' "Difference in fitted change (percentage points of employment) & Structural chain & Reduced form \\" _n "\midrule" _n
forvalues i = 1/`=_N' {
    local l = label[`i']
    foreach m in s r {
        local d : di %6.2f d`m'[`i']
        local a : di %5.2f s`m'1[`i']
        local b : di %5.2f s`m'2[`i']
        local t1 : di %5.2f d`m'[`i'] / s`m'1[`i']
        local t2 : di %5.2f d`m'[`i'] / s`m'2[`i']
        local x`m' "`=strtrim("`d'")'"
        local y`m' "{\footnotesize (`=strtrim("`a'")') [`=strtrim("`b'")']}"
        local z`m' "{\footnotesize \(t\) = `=strtrim("`t1'")' / `=strtrim("`t2'")'}"
    }
    file write `fc' "`l' & `xs' & `xr' \\" _n " & `ys' & `yr' \\" _n " & `zs' & `zr' \\[3pt]" _n
}
file write `fc' "\bottomrule" _n "\end{tabular}" _n
file close `fc'

* ============================================================================ leave one industry out
* the reduced form's 2025-26 coefficients with each industry dropped in turn (results_loo.csv)
use "$PROC/rf_panel.dta", clear
tempname pl
postfile `pl' str8 dropped double(gt gt_se gc gc_se) using "$PROC/results_loo.dta", replace
levelsof bea_code, local(S)
foreach s of local S {
    qui reghdfe d4_ly xt_p1 xt_p2 xc_p1 xc_p2 xr_p1 xr_p2 [aw=wt_emp] if bea_code != "`s'", absorb(sec q cov st) vce(cluster sec) keepsingletons
    post `pl' ("`s'") (_b[xt_p2]) (_se[xt_p2]) (_b[xc_p2]) (_se[xc_p2])
}
postclose `pl'
use "$PROC/results_loo.dta", clear
gen double gt_t = gt / gt_se
gen double gc_t = gc / gc_se
list, noobs
export delimited using "$TAB/results_loo.csv", replace
