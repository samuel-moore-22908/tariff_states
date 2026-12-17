* 02_beta.do -- protection channel: beta, the response of state x sector nominal value added to the state's own
* effective tariff, controlling for theta's fitted input-cost term; writes the fitted benefit term.
*
* Inputs (data/processed): from 00b: state_gdp, national_value_added, state_employment_shares,
*   state_quarterly_wage_shares, state_tariff,
*   energy_control (via theta_panel);
*   from 01: tariff_changes, fitted_cost, theta_panel
* Outputs (data/processed):
*   beta_panel.dta             state x sector x quarter panel: the six value-added outcomes, d4 ln(1 + t), d4 cost
*   fitted_benefit.dta         state x sector x quarter x episode fitted benefit term (share of value added)
*   results_beta.dta           main specification (VA_REAL, VA_SHARE, BETA_COSTCTRL in _common.do)
*   results_beta_aux.dta       the auxiliary regression of d4 cost on d4 ln(1 + t) (omitted-variable check)
*   results_beta_robust.dta    beta for every outcome x control combination
* Results: tables/results_beta.csv, results_beta_robust.csv
*
* Outcome. BEA publishes quarterly value added by industry only for the nation, so state x sector value added is
* national sector value added VA(i,q) times a state share:
*   main ("qcew"): x(s,i,q) = emp_sh, the state's share of the sector's QCEW employment in the same quarter. Its year-ago
*     value x(s,i,q-4) is taken from the same QCEW file (level minus published over-the-year change), so
*     d4 ln Y = d4 ln VA(i,q) + ln x(s,i,q) - ln x(s,i,q-4), and NAICS vintage or suppression changes do not enter;
*   alternative ("wage"): wage_sh, the state's previous-year share of the sector's QCEW wages;
*   alternative ("qwage"): qwage_sh, the state's share of the sector's QCEW wages paid in the same quarter, its
*     year-ago value from the same file, exactly as emp_sh.
* VA is in current dollars (main) or chained 2017 dollars (VA_REAL 1). Nominal value added is the main outcome:
* protection works largely through the price a protected producer can charge, which real value added removes,
* while the cost term is itself a price effect; nominal value added treats both sides of the burden alike.
*
* Regressor. d4 ln(1 + t(s,i,q)), t the state tariff (00b): the simple average of the national effective rates over
* the state's 2017 lines before the split ($SPLIT, 2024Q4) and its 2024 lines from it, each difference within one
* set of lines.
*
* Energy-price control (BETA_ENERGY, main 1): theta's control, the sector's energy input shares times the change in the
* national oil and petroleum PPIs. Nominal value added of oil and gas, petroleum and energy-intensive sectors swings
* with oil prices, and those swings coincided with the tariff changes (the 2019 oil fall, the 2026 oil shock); without
* the control beta_2 absorbs them (0.76 without, 0.48 with, at the 2025Q1 split) and the within R2 is 0.006 (0.18
* with). The control's fit is not a tariff effect and does not enter the burden.
*
* Control. The year-over-year change in theta's fitted input-cost term, taken within the episode whose base year and
* theta apply to the quarter. A sector's own tariff and the tariffs on its inputs rose together (the auxiliary
* regression below measures how closely), so without the control beta absorbs part of the input-cost effect, which
* the burden then subtracts a second time. With the control, beta is protection holding the input cost fixed, and the
* coefficient phi on the cost term is how much of the fitted cost actually reaches value added; 04_burden.do scales
* the cost term by -phi accordingly.

do "code/stata/_common.do"

* ============================================================================ fitted-cost control
use "$PROC/fitted_cost.dta", clear
egen long id = group(state_abbr bea_code episode)
gen int tq = yq(floor(q/10), mod(q,10))           // Stata quarterly date, for the lag operator
xtset id tq
gen double dcost = cost_va - L4.cost_va
xtset, clear
drop tq id
keep if (q < $SPLIT & episode == "2018-19") | (q >= $SPLIT & episode == "2025-26")
keep state_abbr bea_code q dcost
tempfile dc
save `dc'

* ============================================================================ national value added and employment shares
* national value added and the state employment shares emp_sh, emp_sh_year_ago (00b)
use "$PROC/national_value_added.dta", clear
keep bea_code q ln_va_nominal ln_va_real d4_ln_va_nominal d4_ln_va_real
tempfile natva
save `natva'
use "$PROC/state_employment_shares.dta", clear
tempfile xq
save `xq'
use "$PROC/state_quarterly_wage_shares.dta", clear
tempfile xp
save `xp'

* ============================================================================ panel
* six outcomes: d4_y_{n,r}_{q,w,p} = nominal/real national VA x the quarter's QCEW employment share (q) / the
* previous-year wage share (w) / the quarter's QCEW wage share (p)
tempfile parts
local first 1
foreach by in 2017 2024 {
    local yy = mod(`by', 100)
    use "$PROC/state_gdp.dta", clear
    keep state_abbr bea_code q wage_sh
    merge m:1 bea_code q using `natva', keep(master match) nogen
    merge 1:1 state_abbr bea_code q using `xq', keep(master match) nogen
    merge 1:1 state_abbr bea_code q using `xp', keep(master match) nogen
    gen double y_n_w = ln_va_nominal + ln(wage_sh)
    gen double y_r_w = ln_va_real + ln(wage_sh)
    merge 1:1 state_abbr bea_code q using "$PROC/state_tariff.dta", keep(master match) nogen keepusing(tariff_`by'lines)
    rename tariff_`by'lines t
    gen double ltau = ln(1 + t)                      // beta is an elasticity w.r.t. (1 + t), like theta and psi
    * year-over-year (four-quarter) differences within each state x sector cell
    egen long cellid = group(state_abbr bea_code)
    gen int tq = yq(floor(q/10), mod(q,10))
    xtset cellid tq
    gen double d4_y_n_w = y_n_w - L4.y_n_w
    gen double d4_y_r_w = y_r_w - L4.y_r_w
    gen double d4_ltau = ltau - L4.ltau
    xtset, clear
    drop cellid tq
    rename (d4_y_n_w d4_y_r_w) (d4_y_n_w0 d4_y_r_w0)
    gen double d4_y_n_w = d4_y_n_w0
    gen double d4_y_r_w = d4_y_r_w0
    gen double d4_y_n_q = d4_ln_va_nominal + ln(emp_sh) - ln(emp_sh_year_ago)   // share change measured within one QCEW file
    gen double d4_y_r_q = d4_ln_va_real + ln(emp_sh) - ln(emp_sh_year_ago)
    gen double d4_y_n_p = d4_ln_va_nominal + ln(qwage_sh) - ln(qwage_sh_year_ago)   // same-quarter wage share
    gen double d4_y_r_p = d4_ln_va_real + ln(qwage_sh) - ln(qwage_sh_year_ago)
    drop d4_y_n_w0 d4_y_r_w0 y_n_w y_r_w ln_va_nominal ln_va_real d4_ln_va_nominal d4_ln_va_real
    if `by' == 2017 keep if q < $SPLIT
    else keep if q >= $SPLIT
    gen int base_year = `by'
    if `first' save `parts'
    else {
        append using `parts'
        save `parts', replace
    }
    local first 0
}
use `parts', clear
merge 1:1 state_abbr bea_code q using `dc', keep(master match) nogen
* the main outcome
local vk = cond($VA_REAL, "r", "n")
local sk = cond("$VA_SHARE" == "wage", "w", cond("$VA_SHARE" == "qwage", "p", "q"))
gen double d4_lgdp = d4_y_`vk'_`sk'
* energy-price control (theta's): the sector's energy input shares x the change in the national oil and petroleum PPIs
preserve
use "$PROC/theta_panel.dta", clear
collapse (mean) energy, by(bea_code q)
tempfile en
save `en'
restore
merge m:1 bea_code q using `en', keep(master match) nogen
replace energy = 0 if missing(energy)
sort state_abbr bea_code q
save "$PROC/beta_panel.dta", replace

* ============================================================================ beta
drop if missing(d4_ltau) | missing(dcost)
drop if inlist(bea_code, $DROP_SEC) | ($DROP_CELL)
* episode split: each regressor x becomes x_p1 (x before the split quarter $SPLIT, zero from it) and x_p2 (x from
* the split quarter, zero before), so each episode gets its own coefficient
foreach v in d4_ltau dcost energy {
    gen double `v'_p1 = cond(q <  $SPLIT, `v', 0)
    gen double `v'_p2 = cond(q >= $SPLIT, `v', 0)
}
* COVID fixed effect: one group per sector x quarter in 2020Q1-2021Q4, a single group for every other quarter
gen str40 cov_s = cond(inrange(q, 20201, 20214), bea_code + "|" + string(q), "none")
egen long cov = group(cov_s)
drop cov_s
egen long sec = group(bea_code)
egen long st = group(state_abbr)
local EN ""
local ENP ""
if $BETA_ENERGY {
    local EN "energy"
    local ENP "energy_p1 energy_p2"
}

* results file: one row per regressor x specification
postfile res str12 stage str60 spec str16 x double(b se se2way) long(N clusters) double(r2_within kish_n) ///
    using "$PROC/results_beta.dta", replace
* two specifications: one pooled beta, and one per episode
local spec1 "pooled"
local spec2 "by episode"
local xs1 "d4_ltau dcost `EN'"
local xs2 "d4_ltau_p1 d4_ltau_p2 dcost_p1 dcost_p2 `ENP'"
if !$BETA_COSTCTRL {
    local xs1 "d4_ltau `EN'"
    local xs2 "d4_ltau_p1 d4_ltau_p2 `ENP'"
}
forvalues j = 1/2 {
    * (a) SEs clustered by sector; keep the coefficients, the SEs and the sample statistics
    reghdfe d4_lgdp `xs`j'' if !missing(d4_lgdp), absorb(sec q cov st) vce(cluster sec) keepsingletons
    matrix bhat = e(b)
    matrix V1 = e(V)
    local N = e(N)
    local G = e(N_clust)
    local r2w = e(r2_within)
    local kish = `N'                                 // unweighted: the effective sample size is N
    * (b) the same regression with SEs clustered two ways, by sector and by state
    qui reghdfe d4_lgdp `xs`j'' if !missing(d4_lgdp), absorb(sec q cov st) vce(cluster sec st) keepsingletons
    matrix V2 = e(V)
    * one row per regressor: b, one-way SE, two-way SE
    local k = 0
    foreach x of local xs`j' {
        local ++k
        post res ("beta") ("`spec`j''") ("`x'") (bhat[1,`k']) (sqrt(V1[`k',`k'])) (sqrt(V2[`k',`k'])) ///
            (`N') (`G') (`r2w') (`kish')
    }
}
* covariance of (beta_e, phi_e) from the by-episode regression, sector clusters: the structural intervals in
* 06_fit and 10_net carry the uncertainty of beta and phi jointly (zero for phi when it is not estimated)
if $BETA_COSTCTRL qui reghdfe d4_lgdp d4_ltau_p1 d4_ltau_p2 dcost_p1 dcost_p2 `ENP' if !missing(d4_lgdp), absorb(sec q cov st) vce(cluster sec) keepsingletons
else qui reghdfe d4_lgdp d4_ltau_p1 d4_ltau_p2 `ENP' if !missing(d4_lgdp), absorb(sec q cov st) vce(cluster sec) keepsingletons
matrix VB = e(V)
preserve
clear
set obs 2
gen str7 episode = cond(_n == 1, "2018-19", "2025-26")
gen double Vbb = .
gen double Vpp = 0
gen double Vbp = 0
forvalues e = 1/2 {
    replace Vbb = VB[rownumb(VB, "d4_ltau_p`e'"), colnumb(VB, "d4_ltau_p`e'")] in `e'
    if $BETA_COSTCTRL {
        replace Vpp = VB[rownumb(VB, "dcost_p`e'"), colnumb(VB, "dcost_p`e'")] in `e'
        replace Vbp = VB[rownumb(VB, "d4_ltau_p`e'"), colnumb(VB, "dcost_p`e'")] in `e'
    }
}
save "$PROC/beta_V.dta", replace
restore
postclose res
use "$PROC/results_beta.dta", clear
export delimited using "$TAB/results_beta.csv", replace

* ============================================================================ omitted-variable check and robustness
use "$PROC/beta_panel.dta", clear
drop if missing(d4_ltau) | missing(dcost)
drop if inlist(bea_code, $DROP_SEC) | ($DROP_CELL)
* episode split: each regressor x becomes x_p1 (x before the split quarter $SPLIT, zero from it) and x_p2 (x from
* the split quarter, zero before), so each episode gets its own coefficient
foreach v in d4_ltau dcost energy {
    gen double `v'_p1 = cond(q <  $SPLIT, `v', 0)
    gen double `v'_p2 = cond(q >= $SPLIT, `v', 0)
}
* COVID fixed effect: one group per sector x quarter in 2020Q1-2021Q4, a single group for every other quarter
gen str40 cov_s = cond(inrange(q, 20201, 20214), bea_code + "|" + string(q), "none")
egen long cov = group(cov_s)
drop cov_s
egen long sec = group(bea_code)
egen long st = group(state_abbr)
local ENP ""
if $BETA_ENERGY local ENP "energy_p1 energy_p2"
* auxiliary regression on the main sample: how much fitted input cost comes with a unit of own tariff
postfile aux str12 stage str60 spec str16 x double(b se se2way) long(N clusters) double(r2_within kish_n) ///
    using "$PROC/results_beta_aux.dta", replace
local xs "d4_ltau_p1 d4_ltau_p2 `ENP'"
* (a) SEs clustered by sector
reghdfe dcost `xs' if !missing(d4_lgdp), absorb(sec q cov st) vce(cluster sec) keepsingletons
matrix bhat = e(b)
matrix V1 = e(V)
local N = e(N)
local G = e(N_clust)
local r2w = e(r2_within)
* (b) SEs clustered by sector and state
qui reghdfe dcost `xs' if !missing(d4_lgdp), absorb(sec q cov st) vce(cluster sec st) keepsingletons
matrix V2 = e(V)
local k = 0
foreach x of local xs {
    local ++k
    post aux ("aux") ("dcost on own tariff") ("`x'") (bhat[1,`k']) (sqrt(V1[`k',`k'])) (sqrt(V2[`k',`k'])) ///
        (`N') (`G') (`r2w') (`N')
}
postclose aux

* beta for every outcome (nominal/real x quarter's employment share / previous-year wage share / quarter's wage
* share) with and without the control, then the main specification without the energy-price control (shows what that
* control removes): thirteen regressions
local n = 0
foreach v in n r {
    foreach s in q w p {
        local lab = cond("`v'" == "n", "nominal", "real") + cond("`s'" == "q", ", QCEW quarterly share", cond("`s'" == "w", ", wage share", ", QCEW quarterly wage share"))
        local ++n
        local y`n' "d4_y_`v'_`s'"
        local xs`n' "d4_ltau_p1 d4_ltau_p2 `ENP'"
        local stage`n' "`v'`s'0"
        local spec`n' "`lab', no control"
        local ++n
        local y`n' "d4_y_`v'_`s'"
        local xs`n' "d4_ltau_p1 d4_ltau_p2 dcost_p1 dcost_p2 `ENP'"
        local stage`n' "`v'`s'1"
        local spec`n' "`lab', control"
    }
}
local ++n
local y`n' "d4_lgdp"
local xs`n' "d4_ltau_p1 d4_ltau_p2 dcost_p1 dcost_p2"
local stage`n' "noen"
local spec`n' "main, no energy control"
postfile rob str12 stage str60 spec str16 x double(b se se2way) long(N clusters) double(r2_within kish_n) ///
    using "$PROC/results_beta_robust.dta", replace
forvalues j = 1/`n' {
    * (a) SEs clustered by sector
    reghdfe `y`j'' `xs`j'', absorb(sec q cov st) vce(cluster sec) keepsingletons
    matrix bhat = e(b)
    matrix V1 = e(V)
    local N = e(N)
    local G = e(N_clust)
    local r2w = e(r2_within)
    * (b) SEs clustered by sector and state
    qui reghdfe `y`j'' `xs`j'', absorb(sec q cov st) vce(cluster sec st) keepsingletons
    matrix V2 = e(V)
    local k = 0
    foreach x of local xs`j' {
        local ++k
        post rob ("`stage`j''") ("`spec`j''") ("`x'") (bhat[1,`k']) (sqrt(V1[`k',`k'])) (sqrt(V2[`k',`k'])) ///
            (`N') (`G') (`r2w') (`N')
    }
}
postclose rob
use "$PROC/results_beta_robust.dta", clear
export delimited using "$TAB/results_beta_robust.csv", replace

* ============================================================================ fitted benefit
* ben/VA(s,i,q) = exp(beta_e dl(s,i,q)) - 1, dl the change in the state's own tariff in the sector
use "$PROC/results_beta.dta", clear
keep if spec == "by episode"
foreach k in 1 2 {
    qui summ b if x == "d4_ltau_p`k'"
    local beta`k' = r(mean)
}
use "$PROC/tariff_changes.dta", clear
rename dl dtau
gen double ben_va = exp(cond(episode == "2018-19", `beta1', `beta2') * dtau) - 1
keep state_abbr bea_code q episode dtau natfill ben_va
sort episode state_abbr bea_code q
save "$PROC/fitted_benefit.dta", replace
