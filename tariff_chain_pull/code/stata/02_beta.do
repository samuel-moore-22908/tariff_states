* 02_beta.do -- protection channel: beta, the response of state x sector nominal value added to the state's own
* effective tariff, controlling for theta's fitted input-cost term; writes the fitted benefit term.
*
* Inputs (data/processed): from 00b: state_gdp, national_value_added, state_employment_shares,
*   state_quarterly_wage_shares, state_tariff, value_added_lagged, energy_control (via theta_panel);
*   from 01: tariff_changes, fitted_cost, theta_panel
* Outputs (data/processed):
*   beta_panel.dta             state x sector x quarter panel: the six value-added outcomes, d4 ln(1 + t), d4 cost
*   results_beta.dta           main specification (pooled and by episode): nominal VA, quarterly wage share,
*                              fitted-cost and energy-price controls
*   beta_V.dta                 by episode: var(beta_e), var(phi_e), cov(beta_e, phi_e), sector clusters (06_fit)
*   results_beta_aux.dta       the auxiliary regression of d4 cost on d4 ln(1 + t) (omitted-variable check)
*   results_beta_robust.dta    beta for every outcome x control combination, and three variants of the main one
*   fitted_benefit.dta         state x sector x quarter x episode fitted benefit term (share of value added)
* Results: tables/results_beta.csv, results_beta_robust.csv
*
* Outcome. BEA publishes quarterly value added by industry only for the nation, so state x sector value added is
* national sector value added VA(i,q) times a state share x(s,i,q):
*   main (d4_y_n_p, copied to d4_lgdp): x = qwage_sh, the state's share of the sector's QCEW wages paid in the same
*     quarter. Its year-ago value x(s,i,q-4) is taken from the same QCEW file (level minus published over-the-year
*     change), so d4 ln Y = d4 ln VA(i,q) + ln x(s,i,q) - ln x(s,i,q-4), and NAICS vintage or suppression changes do
*     not enter;
*   alternative (d4_y_*_q): emp_sh, the state's share of the sector's QCEW employment in the same quarter, built the
*     same way;
*   alternative (d4_y_*_w): wage_sh, the state's previous-year share of the sector's QCEW wages.
* Each comes nominal (n, the main one) and real (r, chained 2017 dollars).
*
* Estimation. Main: state x sector, quarter, state x quarter and COVID fixed effects, weighted by wt_va, the
* state-sector's value added in the previous year (00b), so beta is the response of the typical dollar of value added.
* SEs clustered by sector, and two ways by sector and state. The robustness file (results_beta_robust) holds the
* twelve outcome x control regressions (nominal or real; three state shares; with or without the cost control) and the
* main specification without the energy control, unweighted, and with sector and state fixed effects.
* Nominal value added is the main outcome: protection works largely through the price a protected producer can
* charge, which real value added removes, while the cost term is itself a price effect; nominal value added treats
* both sides of the burden alike.
*
* Regressor. d4 ln(1 + t(s,i,q)), t the state tariff (00b): the simple average of the national effective rates over
* the state's 2017 lines before the split quarter 2024Q4 and its 2024 lines from it, each difference within one set
* of lines. Each regressor is split by episode: x_p1 = x before 2024Q4 (0 from it), x_p2 = x from 2024Q4 (0 before).
*
* Energy-price control: theta's control, the sector's energy input shares times the change in the
* national oil and petroleum PPIs. Nominal value added of oil and gas, petroleum and energy-intensive sectors swings
* with oil prices, and those swings coincided with the tariff changes (the 2019 oil fall, the 2026 oil shock); without
* the control beta_2 absorbs them (0.85, t 2.47, without; 0.65, t 2.47, with; one-way sector SEs) and the within R2
* is 0.012 (0.216 with). The control's fit is not a tariff effect and does not enter the burden.
*
* Control. The year-over-year change in theta's fitted input-cost term, taken within the episode whose base year and
* theta apply to the quarter. A sector's own tariff and the tariffs on its inputs rose together (the auxiliary
* regression below measures how closely), so without the control beta absorbs part of the input-cost effect, which
* the burden then subtracts a second time. With the control, beta is protection holding the input cost fixed, and the
* coefficient phi on the cost term is how much of the fitted cost actually reaches value added; 04_burden.do scales
* the cost term by -phi accordingly.

do "code/stata/_common.do"

* ============================================================================ two helper programs
* beta_sample: on the regression sample, drop NY primary metals, split each regressor by episode and build the fixed
* effect and cluster ids. Called by the main and the robustness sections, which load the panel separately.
capture program drop beta_sample
program define beta_sample
    drop if bea_code == "331" & state_abbr == "NY"     // NY primary metals (tariff-related gold hedging), dropped from every stage
    * episode split: x_p1 = x before the split quarter 2024Q4 (0 from it), x_p2 = x from 2024Q4 (0 before), so each
    * episode gets its own coefficient
    foreach v in d4_ltau dcost energy {
        gen double `v'_p1 = cond(q <  20244, `v', 0)
        gen double `v'_p2 = cond(q >= 20244, `v', 0)
    }
    * COVID fixed effect: one group per sector x quarter in 2020Q1-2021Q4, a single group for every other quarter
    gen str40 cov_s = cond(inrange(q, 20201, 20214), bea_code + "|" + string(q), "none")
    egen long cov = group(cov_s)
    drop cov_s
    egen long sec = group(bea_code)                    // sector: fixed effect (robustness) and cluster
    egen long st = group(state_abbr)                   // state: fixed effect, interacted with quarter, and cluster
    egen long cell = group(state_abbr bea_code)        // state x sector fixed effect
end

* post_two_ways: run one regression twice, SEs clustered by sector (shown) and by sector and state (quietly), and
* post one row per regressor to the open postfile named in to(): b, the one-way SE, the two-way SE, N, the number of
* sector clusters, the within R2 and the Kish effective sample size of the weights.
*   syntax: post_two_ways y x1 x2 ... [aw=w] [if], to(postfile) stage(str) spec(str) absorb(fixed effects)
capture program drop post_two_ways
program define post_two_ways
    syntax varlist(numeric min=2) [if] [aweight], to(name) stage(string) spec(string) absorb(string)
    gettoken y xs : varlist
    local wgt = cond("`weight'" == "", "", "[`weight'`exp']")
    * (a) SEs clustered by sector; keep the coefficients, the SEs and the sample statistics
    reghdfe `y' `xs' `wgt' `if', absorb(`absorb') vce(cluster sec) keepsingletons
    matrix bhat = e(b)
    matrix V1 = e(V)
    local N = e(N)
    local G = e(N_clust)
    local r2w = e(r2_within)
    * Kish effective sample size of the weights: (sum of w)^2 / (sum of w^2); N when unweighted
    if "`weight'" == "" gen double kish_w = 1 if e(sample)
    else gen double kish_w `exp' if e(sample)
    qui summ kish_w
    local sum_w = r(sum)
    qui replace kish_w = kish_w^2
    qui summ kish_w
    local kish = `sum_w'^2 / r(sum)
    drop kish_w
    * (b) the same regression with SEs clustered two ways, by sector and by state
    qui reghdfe `y' `xs' `wgt' `if', absorb(`absorb') vce(cluster sec st) keepsingletons
    matrix V2 = e(V)
    * one row per regressor, in the order given
    local k = 0
    foreach x of local xs {
        local ++k
        post `to' ("`stage'") ("`spec'") ("`x'") (bhat[1,`k']) (sqrt(V1[`k',`k'])) (sqrt(V2[`k',`k'])) ///
            (`N') (`G') (`r2w') (`kish')
    }
end

* ============================================================================ fitted-cost control
* dcost(s,i,q) = cost_va(s,i,q) - cost_va(s,i,q-4): the year-over-year change in theta's fitted input-cost term
* (01), taken within one episode, then each quarter keeps the episode that applies to it
use "$PROC/fitted_cost.dta", clear
egen long cell_episode = group(state_abbr bea_code episode)
gen int tq = yq(floor(q/10), mod(q,10))           // Stata quarterly date, for the lag operator
xtset cell_episode tq
gen double dcost = cost_va - L4.cost_va
xtset, clear
drop tq cell_episode
* the 2018-19 episode (base year 2017) before the split quarter 2024Q4, the 2025-26 episode (base year 2024) from it
keep if (q < 20244 & episode == "2018-19") | (q >= 20244 & episode == "2025-26")
keep state_abbr bea_code q dcost
tempfile dcost_by_quarter
save `dcost_by_quarter'

* ============================================================================ energy-price control
* theta's control (the sector's energy input shares x the change in the national oil and petroleum PPIs), one value
* per sector x quarter
use "$PROC/theta_panel.dta", clear
collapse (mean) energy, by(bea_code q)
tempfile energy_by_sector
save `energy_by_sector'

* ============================================================================ panel
* Built once per base year's tariff lines (2017 lines before 2024Q4, 2024 lines from it), then stacked.
* Six outcomes d4_y_{n,r}_{q,w,p}: nominal (n) or real (r) national value added x the quarter's QCEW employment
* share (q) / the previous-year wage share (w) / the quarter's QCEW wage share (p)
foreach base in 2017 2024 {
    * (1) state x sector x quarter: previous-year wage share, national value added, the quarter's QCEW shares
    use "$PROC/state_gdp.dta", clear
    keep state_abbr bea_code q wage_sh
    merge m:1 bea_code q using "$PROC/national_value_added.dta", keep(master match) nogen ///
        keepusing(ln_va_nominal ln_va_real d4_ln_va_nominal d4_ln_va_real)
    merge 1:1 state_abbr bea_code q using "$PROC/state_employment_shares.dta", keep(master match) nogen      // emp_sh, emp_sh_year_ago
    merge 1:1 state_abbr bea_code q using "$PROC/state_quarterly_wage_shares.dta", keep(master match) nogen  // qwage_sh, qwage_sh_year_ago
    gen double y_n_w = ln_va_nominal + ln(wage_sh)
    gen double y_r_w = ln_va_real + ln(wage_sh)

    * (2) the state tariff on this base year's lines; beta is an elasticity w.r.t. (1 + t), like theta
    merge 1:1 state_abbr bea_code q using "$PROC/state_tariff.dta", keep(master match) nogen keepusing(tariff_`base'lines)
    rename tariff_`base'lines t
    gen double ltau = ln(1 + t)

    * (3) year-over-year (four-quarter) differences within each state x sector cell
    egen long cell_id = group(state_abbr bea_code)
    gen int tq = yq(floor(q/10), mod(q,10))
    xtset cell_id tq
    gen double d4_ltau = ltau - L4.ltau
    gen double d4_y_n_w = y_n_w - L4.y_n_w
    gen double d4_y_r_w = y_r_w - L4.y_r_w
    xtset, clear
    drop cell_id tq

    * (4) outcomes with a same-quarter QCEW share: the share change is measured within one QCEW file
    gen double d4_y_n_q = d4_ln_va_nominal + ln(emp_sh) - ln(emp_sh_year_ago)       // employment share
    gen double d4_y_r_q = d4_ln_va_real + ln(emp_sh) - ln(emp_sh_year_ago)
    gen double d4_y_n_p = d4_ln_va_nominal + ln(qwage_sh) - ln(qwage_sh_year_ago)   // wage share
    gen double d4_y_r_p = d4_ln_va_real + ln(qwage_sh) - ln(qwage_sh_year_ago)
    drop y_n_w y_r_w ln_va_nominal ln_va_real d4_ln_va_nominal d4_ln_va_real

    * (5) keep the quarters these lines apply to: 2017 lines before the split quarter 2024Q4, 2024 lines from it
    if `base' == 2017 keep if q < 20244
    else keep if q >= 20244
    gen int base_year = `base'
    tempfile panel_`base'
    save `panel_`base''
}
* stack the two parts (2024 part first, as master, so variable labels come from it)
use `panel_2024', clear
append using `panel_2017'

* attach the fitted-cost control, the weight and the energy-price control
merge 1:1 state_abbr bea_code q using `dcost_by_quarter', keep(master match) nogen
* beta's weight: the state-sector's previous-year value added (wt_va, 00b)
gen int year = floor(q/10)
merge m:1 state_abbr bea_code year using "$PROC/value_added_lagged.dta", keep(master match) nogen keepusing(wt_va)
drop year
gen double wt_beta = wt_va
* the main outcome: nominal value added (n) with the quarter's QCEW wage share (p)
gen double d4_lgdp = d4_y_n_p
merge m:1 bea_code q using `energy_by_sector', keep(master match) nogen
replace energy = 0 if missing(energy)               // no energy control for the sector-quarter: no oil-price effect
sort state_abbr bea_code q
save "$PROC/beta_panel.dta", replace

* ============================================================================ beta
* sample: the tariff change and the cost control observed (the regressions also require the outcome and the
* weight, through their if-condition)
drop if missing(d4_ltau) | missing(dcost)
beta_sample

* results file: one row per regressor x specification
postfile res str12 stage str60 spec str16 x double(b se se2way) long(N clusters) double(r2_within kish_n) ///
    using "$PROC/results_beta.dta", replace
* (1) one pooled beta, and (2) one per episode; both control for the fitted input cost and energy prices
post_two_ways d4_lgdp d4_ltau dcost energy [aw=wt_beta] if !missing(d4_lgdp) & wt_beta < ., ///
    to(res) stage(beta) spec(pooled) absorb(cell q cov st#q)
post_two_ways d4_lgdp d4_ltau_p1 d4_ltau_p2 dcost_p1 dcost_p2 energy_p1 energy_p2 [aw=wt_beta] if !missing(d4_lgdp) & wt_beta < ., ///
    to(res) stage(beta) spec(by episode) absorb(cell q cov st#q)

* (3) covariance of (beta_e, phi_e) from the by-episode regression, sector clusters: the structural intervals in
* 06_fit and 10_net carry the uncertainty of beta and phi jointly. Saved below as beta_V.dta, one row per episode.
qui reghdfe d4_lgdp d4_ltau_p1 d4_ltau_p2 dcost_p1 dcost_p2 energy_p1 energy_p2 [aw=wt_beta] if !missing(d4_lgdp) & wt_beta < ., absorb(cell q cov st#q) vce(cluster sec) keepsingletons
matrix VB = e(V)

postclose res
use "$PROC/results_beta.dta", clear
export delimited using "$TAB/results_beta.csv", replace

* beta_V.dta: one row per episode with the elements of VB for that episode's beta and phi
clear
set obs 2
gen str7 episode = cond(_n == 1, "2018-19", "2025-26")
gen double Vbb = .                                  // var(beta_e)
gen double Vpp = .                                  // var(phi_e)
gen double Vbp = .                                  // cov(beta_e, phi_e)
forvalues e = 1/2 {
    replace Vbb = VB[rownumb(VB, "d4_ltau_p`e'"), colnumb(VB, "d4_ltau_p`e'")] in `e'
    replace Vpp = VB[rownumb(VB, "dcost_p`e'"), colnumb(VB, "dcost_p`e'")] in `e'
    replace Vbp = VB[rownumb(VB, "d4_ltau_p`e'"), colnumb(VB, "dcost_p`e'")] in `e'
}
save "$PROC/beta_V.dta", replace

* ============================================================================ omitted-variable check and robustness
* sample: as in the main section, and also the weight observed
use "$PROC/beta_panel.dta", clear
drop if missing(d4_ltau) | missing(dcost) | missing(wt_beta)
beta_sample

* auxiliary regression on the main sample: how much fitted input cost comes with a unit of own tariff
postfile aux str12 stage str60 spec str16 x double(b se se2way) long(N clusters) double(r2_within kish_n) ///
    using "$PROC/results_beta_aux.dta", replace
post_two_ways dcost d4_ltau_p1 d4_ltau_p2 energy_p1 energy_p2 [aw=wt_beta] if !missing(d4_lgdp), ///
    to(aux) stage(aux) spec(dcost on own tariff) absorb(cell q cov st#q)
postclose aux

* robustness, fifteen regressions, all by episode with the energy-price control unless stated:
*   every outcome (nominal/real x the quarter's employment share / previous-year wage share / the quarter's wage
*   share), each without and with the cost control (stage = outcome suffix + 0 or 1);
*   then the main specification without the energy-price control (shows what that control removes), unweighted,
*   and with sector and state fixed effects in place of state x sector
postfile rob str12 stage str60 spec str16 x double(b se se2way) long(N clusters) double(r2_within kish_n) ///
    using "$PROC/results_beta_robust.dta", replace
foreach v in n r {
    local value_added = cond("`v'" == "n", "nominal", "real")
    foreach s in q w p {
        if "`s'" == "q" local share "QCEW quarterly share"
        if "`s'" == "w" local share "wage share"
        if "`s'" == "p" local share "QCEW quarterly wage share"
        post_two_ways d4_y_`v'_`s' d4_ltau_p1 d4_ltau_p2 energy_p1 energy_p2 [aw=wt_beta], ///
            to(rob) stage(`v'`s'0) spec("`value_added', `share', no control") absorb(cell q cov st#q)
        post_two_ways d4_y_`v'_`s' d4_ltau_p1 d4_ltau_p2 dcost_p1 dcost_p2 energy_p1 energy_p2 [aw=wt_beta], ///
            to(rob) stage(`v'`s'1) spec("`value_added', `share', control") absorb(cell q cov st#q)
    }
}
post_two_ways d4_lgdp d4_ltau_p1 d4_ltau_p2 dcost_p1 dcost_p2 [aw=wt_beta], ///
    to(rob) stage(noen) spec("main, no energy control") absorb(cell q cov st#q)
post_two_ways d4_lgdp d4_ltau_p1 d4_ltau_p2 dcost_p1 dcost_p2 energy_p1 energy_p2, ///
    to(rob) stage(unwt) spec("main, unweighted") absorb(cell q cov st#q)
post_two_ways d4_lgdp d4_ltau_p1 d4_ltau_p2 dcost_p1 dcost_p2 energy_p1 energy_p2 [aw=wt_beta], ///
    to(rob) stage(altfe) spec("main, sector and state FE") absorb(sec q cov st st#q)
postclose rob
use "$PROC/results_beta_robust.dta", clear
export delimited using "$TAB/results_beta_robust.csv", replace

* ============================================================================ fitted benefit
* ben_va(s,i,q) = exp(beta_e * dtau(s,i,q)) - 1, dtau the change in the state's own tariff in the sector (01,
* tariff_changes), beta_e the episode's coefficient from the by-episode regression

* beta for each episode: the coefficient on d4_ltau_p1 (episode 1, 2018-19) and d4_ltau_p2 (episode 2, 2025-26)
use "$PROC/results_beta.dta", clear
keep if spec == "by episode"
foreach e in 1 2 {
    qui summ b if x == "d4_ltau_p`e'"
    local beta`e' = r(mean)
}

use "$PROC/tariff_changes.dta", clear
rename dl dtau
gen double ben_va = exp(cond(episode == "2018-19", `beta1', `beta2') * dtau) - 1
keep state_abbr bea_code q episode dtau natfill ben_va
sort episode state_abbr bea_code q
save "$PROC/fitted_benefit.dta", replace
