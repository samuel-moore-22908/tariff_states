//------------------------------------------------------------------------------
* RPPE figure template: line plot and labelled scatter with scheme-rppe
*
* The scheme sets size (800 px at 300 dpi), 7 pt black text, colours, 1 pt
* lines, inside ticks, no gridlines and a legend below. A few things a scheme
* cannot do are passed as options (see "per-graph options" below).
* Run from the folder holding scheme-rppe.scheme and the rppe .style files,
* or put those files in your PERSONAL ado folder.
//------------------------------------------------------------------------------

clear all
set more off

adopath + "`c(pwd)'"                     // finds scheme-rppe.scheme here
graph set window fontface "Arial"        // fonts are not part of a scheme
set scheme rppe

* ---- per-graph options --------------------------------------------------------
* y-axis title above the axis, left-aligned with the y-axis numbers:
*   title("<y title>") ytitle("") + yscale(titlegap(-2)) (in $RPPE_Y)
global RPPE_Y   "ytitle("") yscale(titlegap(-2))"
global RPPE_EXP "width(800) replace"     // graph export ..., $RPPE_EXP

* x-axis date labels: first year four digits, later ones ’yy
* (and four digits again for the first label in the 2000s)
cap program drop rppe_month_labels
program define rppe_month_labels, rclass
    args mfirst mlast step
    local months "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec"
    local out
    local first = 1
    local prevyy = .
    forvalues m = `mfirst'(`step')`mlast' {
        local yy = year(dofm(`m'))
        local mo : word `=month(dofm(`m'))' of `months'
        if `first' | (`yy' >= 2000 & `prevyy' < 2000) {
            local out `"`out' `m' "`mo' `yy'""'
        }
        else {
            local out `"`out' `m' "`mo' ’`=substr(string(`yy'), 3, 2)'""'
        }
        local first = 0
        local prevyy = `yy'
    }
    return local labels `"`out'"'
end

//------------------------------------------------------------------------------
* Example 1: line plot over months (no x title for dates)
//------------------------------------------------------------------------------

clear
set obs 24
gen date = ym(2025, 1) + _n - 1
format date %tm
gen a = 10 + 5*sin(_n/3)
gen b = 6 + 0.3*_n

rppe_month_labels `=ym(2025,1)' `=ym(2026,12)' 6
local xlab `"`r(labels)'"'

twoway (line a date) (line b date, lpattern(dash)), ///
    title("effective tariff rate (percent)") $RPPE_Y ///
    xtitle("") xlabel(`xlab') ///
    plotregion(margin(l=4 r=1 t=1 b=1)) /// keeps "Jan 2025" inside the y-label edge
    legend(order(1 "Series one" 2 "Series two"))

graph export "rppe_example_line.png", $RPPE_EXP

//------------------------------------------------------------------------------
* Example 2: labelled scatter (state abbreviations as markers, dashed fit)
//------------------------------------------------------------------------------

clear
set obs 50
set seed 1
gen str2 state = substr("ALAKAZARCACOCTDEFLGAHIIDILINIAKSKYLAMEMDMAMIMNMSMOMTNENVNHNJNMNYNCNDOHOKORPARISCSDTNTXUTVTVAWAWVWIWY", 2*_n - 1, 2)
gen x = runiform()*20
gen y = 0.08*x + rnormal()*0.4

twoway (lfit y x, range(0 20) lpattern(dash)) ///
       (scatter y x, msymbol(none) mlabel(state) mlabposition(0) ///
                     mlabcolor("62 137 225")), ///
    title("increase in tariff burden (percent of GDP)") $RPPE_Y ///
    xtitle("increase in effective rate (percentage points)") ///
    xlabel(0(5)20) ylabel(, format(%3.1f)) ///
    legend(off) xsize(2.6667) ysize(2.6667)

graph export "rppe_example_scatter.png", $RPPE_EXP
