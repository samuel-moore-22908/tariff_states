//------------------------------------------------------------------------------
* AUTHOR:  SAM MOORE
* PURPOSE: Counterfactual state effective tariff rates
*          Follows "Counterfactual Methods":
*            N  = diag(h^N) A = B diag(c^N)
*            PM^s = B diag(c^s)      state partner margin, national sector mix within partner
*            SM^s = diag(h^s) A      state sector margin,  national partner mix within sector
*            tau^s_PM = 100 * sum(PM^s .* T),   tau^s_SM = 100 * sum(SM^s .* T)
*          Reads matrices saved as .dta in ./matrix by the build script
//------------------------------------------------------------------------------

clear all
set more off

global ROOT = "C:\Users\G1SAM03\FRBC Dropbox\Sam Moore\tariff_states"
global RAW  = "$ROOT\out"
global FIG  = "$ROOT\figures"
global MAT  "`c(pwd)'/matrix"

//------------------------------------------------------------------------------
* Mata helpers
//------------------------------------------------------------------------------

mata:
mata clear

// load a matrix dta (hs6 + c#### columns). Fills rl (rows) and cl (cols).
real matrix loadmat(string scalar fn, transmorphic rl, transmorphic cl)
{
    stata(`"use ""' + fn + `"", clear"')
    rl = st_sdata(., "hs6")
    cl = st_varname(2..st_nvar())
    return(st_data(., cl))
}

// place T (labels Trl, Tcl) onto the grid (rl, cl). Unmatched cells = 0.
real matrix align(real matrix T, string colvector Trl, string rowvector Tcl,
                  string colvector rl,  string rowvector cl)
{
    transmorphic A
    real colvector ri, keepr
    real rowvector ci, keepc
    real scalar i
    real matrix out

    A = asarray_create()
    asarray_notfound(A, 0)
    for (i=1; i<=rows(rl); i++) asarray(A, rl[i], i)
    ri = J(rows(Trl), 1, 0)
    for (i=1; i<=rows(Trl); i++) ri[i] = asarray(A, Trl[i])

    A = asarray_create()
    asarray_notfound(A, 0)
    for (i=1; i<=cols(cl); i++) asarray(A, cl[i], i)
    ci = J(1, cols(Tcl), 0)
    for (i=1; i<=cols(Tcl); i++) ci[i] = asarray(A, Tcl[i])

    keepr = selectindex(ri)
    keepc = selectindex(ci)
    out = J(rows(rl), cols(cl), 0)
    out[ri[keepr], ci[keepc]] = T[keepr, keepc]
    return(out)
}
end

//------------------------------------------------------------------------------
* Months available  (filenames are lowercased by : dir on Windows)
//------------------------------------------------------------------------------

local nfiles : dir "$MAT" files "N_*.dta"
local months
foreach f of local nfiles {
    local f = lower("`f'")
    local m = substr("`f'", 3, strlen("`f'") - 6)      // drop "n_" and ".dta"
    local months `months' `m'
}
local months : list sort months

** make matrices for the CFL counterdactual exercises 

tempname res
postfile `res' str40 state double(date tau tauN tau_PM tau_SM) ///
    using "$RAW/cf_tariffs_long", replace

foreach m of local months {

    * ---- national objects for month m (all H x C) ----
    mata: N  = loadmat("$MAT/N_`m'.dta",   Nrl=., Ncl=.)       // national import shares
    mata: A  = loadmat("$MAT/CgH_`m'.dta", Arl=., Acl=.)       // P(partner | sector), rows sum to 1
    mata: B  = loadmat("$MAT/HgC_`m'.dta", Brl=., Bcl=.)       // P(sector | partner), cols sum to 1
    mata: T0 = loadmat("$MAT/T_`m'.dta",   Trl=., Tcl=.)       // tariff schedule (rates)
    mata: T  = align(T0, Trl, Tcl, Nrl, Ncl)                   // on the same H x C grid as N

    mata: H = rows(N)
    mata: C = cols(N)

    * national margins:  h^N = N 1_C  (H x 1),  c^N = N' 1_H  (C x 1)
    mata: hN = N  * J(C, 1, 1)
    mata: cN = N' * J(H, 1, 1)

    * national effective rate, in pp
    mata: tauN = 100 * sum(N :* T)

    * ---- states ----
    local sfiles : dir "$MAT" files "S_*_`m'.dta"
    foreach f of local sfiles {
			
        local f = lower("`f'")
        local s = substr("`f'", 3, strlen("`f'") - 2 - strlen("_`m'.dta"))   // drop "s_" and "_m.dta"

        mata: S = loadmat("$MAT/`f'", Srl=., Scl=.)             // state import shares, H x C

        * state margins:  h^s = S^s 1_C,  c^s = S^s' 1_H
        mata: hs = S  * J(C, 1, 1)                                // H x 1, sector shares
        mata: cs = S' * J(H, 1, 1)                                // C x 1, partner shares

        * counterfactual joint matrices
        mata: PM = B * diag(cs)                                   // PM^s = B diag(c^s)
        mata: SM = hs :* A                                        // SM^s = diag(h^s) A

        * element-wise tariff weighting, summed over all cells, in pp
        mata: st_numscalar("r_tau",    100 * sum(S  :* T))        // actual state rate
        mata: st_numscalar("r_tau_PM", 100 * sum(PM :* T))        // tau^s_PM
        mata: st_numscalar("r_tau_SM", 100 * sum(SM :* T))        // tau^s_SM
        mata: st_numscalar("r_tauN",   tauN)

        post `res' ("`s'") (`m') (r_tau) (r_tauN) (r_tau_PM) (r_tau_SM)
    }
	
}
postclose `res'

//------------------------------------------------------------------------------
* Results
//------------------------------------------------------------------------------

use "$RAW/cf_tariffs_long", clear
format date %tm

gen double gap      = tau    - tauN
gen double partner  = tau_PM - tauN
gen double sector   = tau_SM - tauN
gen double interact = gap - partner - sector

label var tau    "actual state effective rate (p.p.)"
label var tauN   "national effective rate (p.p.)"
label var tau_PM "PM^s: state partner margin, national sector mix within partner (p.p.)"
label var tau_SM "SM^s: state sector margin, national partner mix within sector (p.p.)"

compress
save "$RAW/cf_tariffs", replace

//------------------------------------------------------------------------------
* Plot: change in effective rates, Jan 2025 -> Oct 2025
//------------------------------------------------------------------------------

use "$RAW/cf_tariffs", clear
drop if inlist(state, "pr", "xx", "vi")
replace state = upper(state)

* change relative to base month (Jan 2025 = 780)
foreach v of varlist tau tau_PM tau_SM {
    gen temp = `v' if date == 780
    bys state: egen baseline = min(temp)
    gen delta_`v' = `v' - baseline
    drop temp baseline
}

* month we care about (Oct 2025 = 789)
keep if date == 789

//------------------------------------------------------------------------------
* RPPE figure style (Arial 7 pt, black text, no gridlines, inside ticks,
* 1 pt data lines, Chicago Fed palette, 800 px wide PNG at 300 dpi).
* Labelled scatters and maps also follow Chicago Fed Insights, "What Parts of
* the United States Trade the Most?" (2025): state abbreviations as markers,
* dashed fit line, units in parentheses, unlabelled white-to-navy map.
//------------------------------------------------------------------------------

graph set window fontface "Arial"
set scheme s1mono

global FIGW   = 800/300                   // inches: 800 px at 300 dpi
global C_BLUE "62 137 225"                // Dodger Blue
global C_RED  "142 0 0"                   // Red
global C_GRAY "98 100 97"                 // Dark Gray
global AXIS   "nogrid labsize(7pt) labcolor(black) tposition(inside) tlcolor(black) tlwidth(0.5pt) tlength(4pt)"
global YAXIS  "$AXIS angle(0)"            // horizontal, right-aligned labels
* y-axis title sits above the axis, left-aligned with the y-axis numbers:
* it is drawn as a span title at the graph's left edge, and titlegap(-2)
* removes the space Stata keeps for the (empty) rotated ytitle, so the
* widest y label starts at that same edge
global YTTL   "span position(11) justification(left) size(7pt) color(black) margin(zero)"
global XSC    "lcolor(black) lwidth(0.5pt)"
global YSC    "lcolor(black) lwidth(0.5pt) titlegap(-2)"
global GROPTS "graphregion(color(white) lcolor(white) margin(l=3 r=3 t=1 b=1)) plotregion(color(white) lcolor(none) margin(small))"

* one PNG per panel (fig3a, fig3b), no panel titles in the PNGs.
* State abbreviations are the markers (Dodger Blue); the 45-degree line is a
* dashed Dark Gray reference line.
local yti_tau_PM "change in partner-mix rate (percentage points)"
local yti_tau_SM "change in sector-mix rate (percentage points)"
local fn_tau_PM  "fig3a"
local fn_tau_SM  "fig3b"

corr delta_tau_PM delta_tau_SM delta_tau

foreach v in tau_PM tau_SM {

    twoway ///
        (function y = x, range(0 20) lcolor("$C_GRAY") lpattern(dash) lwidth(0.5pt)) ///
        (scatter delta_`v' delta_tau, ///
            msymbol(none) mlabel(state) mlabposition(0) ///
            mlabcolor("$C_BLUE") mlabsize(7pt)), ///
        title("`yti_`v''", $YTTL) ///
        ytitle("") ///
        xtitle("change in actual effective rate (percentage points)", size(7pt) color(black)) ///
        xlabel(0(5)20, $AXIS) ///
        ylabel(0(5)20, $YAXIS) ///
        xscale($XSC) yscale($YSC) ///
        legend(off) $GROPTS ///
        xsize($FIGW) ysize($FIGW) ///
        name(g_`v', replace)

    graph export "$FIG/`fn_`v''.png", width(800) replace
}
