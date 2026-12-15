//------------------------------------------------------------------------------
* AUTHOR: SAM MOORE 
* DATE: 10/15/2026
* PURPOSE: Make a motivating figure 
//------------------------------------------------------------------------------

clear all
set more off

global ROOT = "C:\Users\G1SAM03\FRBC Dropbox\Sam Moore\tariff_states"
global SHP  = "$ROOT\data"
global RAW  = "$ROOT\out"
global FIG  = "$ROOT\figures"

cap mkdir "$FIG"

//------------------------------------------------------------------------------
* Load in clean data 
//------------------------------------------------------------------------------

use "$RAW\tariff_sector_state", clear

** collapse to HS2 x country x month
gen hs2  = substr(hs6, 1, 2)
gen duty = con_val_usd * effective_rate

collapse (sum) con_val_usd duty, by(date country cty_code hs2)

gen effective_rate = 100 * duty / con_val_usd                // pp

* national (trade-weighted) average rate by month, in pp
bys date: egen tot_duty = total(duty)
bys date: egen tot_val  = total(con_val_usd)
gen average_duty = 100 * tot_duty / tot_val
drop tot_duty tot_val

drop if date < 780 

//------------------------------------------------------------------------------
* Motivation: China vs. Canada; Mineral fuels (HS 27) vs. Iron & steel (HS 72)
//------------------------------------------------------------------------------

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

* x-axis labels every 6 months: the first label and the first label in the
* 2000s have four-digit years ("Jan 2025"), later ones two digits ("Jul ’25")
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

* label text (sentence case)
local l_avg  "National average"
local l_ca27 "Canada: mineral fuels"
local l_ca72 "Canada: iron & steel"
local l_cn27 "China: mineral fuels"
local l_cn72 "China: iron & steel"

qui sum date
local mfirst = r(min)
local mlast  = r(max)
rppe_month_labels `mfirst' `mlast' 6
local xlab `"`r(labels)'"'

* full text width, like Chicago Fed Letter figures: 6.5 in at 300 dpi
* (1950 px), still 7 pt text. titlegap(-1.3) (not -2) keeps the y title
* aligned with the y-axis numbers at this taller size.
global FIG1W = 6.5

* x axis is dates -> no x title. plotregion margin(l=2) keeps the first
* x label ("Jan 2025") from sticking out past the y-axis numbers.
twoway ///
    (line average_duty   date, lcolor(black) lwidth(1pt)) ///
    (line effective_rate date if country == "Canada" & hs2 == "27", ///
        lcolor("$C_RED")  lwidth(1pt) lpattern(dash)) ///
    (line effective_rate date if country == "Canada" & hs2 == "72", ///
        lcolor("$C_RED")  lwidth(1pt) lpattern(solid)) ///
    (line effective_rate date if country == "China"  & hs2 == "27", ///
        lcolor("$C_BLUE") lwidth(1pt) lpattern(dash)) ///
    (line effective_rate date if country == "China"  & hs2 == "72", ///
        lcolor("$C_BLUE") lwidth(1pt) lpattern(solid)), ///
    xline(783, lcolor("$C_GRAY") lwidth(0.5pt) lpattern(dash)) ///
    text(80 783 "April 2, 2025 tariff announcement", placement(e) size(7pt) color(black)) ///
    title("effective tariff rate (percent)", $YTTL) ///
    ytitle("") xtitle("") ///
    xlabel(`xlab', $AXIS) ///
    ylabel(0(20)80, $YAXIS) ///
    xscale($XSC) yscale(lcolor(black) lwidth(0.5pt) titlegap(-1.3) range(0 82)) ///
    legend(order(1 "`l_avg'" 2 "`l_ca27'" 3 "`l_ca72'" 4 "`l_cn27'" 5 "`l_cn72'") ///
           rows(1) position(6) size(7pt) color(black) symxsize(8) keygap(1) ///
           colgap(4) region(lcolor(none) color(white))) ///
    graphregion(color(white) lcolor(white) margin(l=1 r=1 t=1 b=1)) ///
    plotregion(color(white) lcolor(none) margin(l=2 r=1 t=1 b=1)) ///
    xsize($FIG1W) ysize(3.4) ///
    name(motivation, replace)

graph export "$FIG\fig1.png", width(`=round($FIG1W*300)') replace
