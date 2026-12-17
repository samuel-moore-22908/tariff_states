* 07_figures.do -- maps and state x sector figures. Reads the outputs of 04-06; estimates nothing.
*
* Inputs:  data/raw/census_shapes/cb_2023_us_state_20m.shp (code/pull/pull_census_shapes.py)
*          data/processed/fitted.dta, burden.dta
* Outputs (figures/):
*   fig_map_jobs_2025_26.pdf        fitted job change by state, 2026Q2, % of base-year goods employment
*   fig_map_burden.pdf              employment-weighted burden B by state, 2019Q4 and 2026Q2 (one scale)
*   fig_map_retaliation.pdf         retaliation cost by state, 2019Q4 and 2025Q2 (% of value added)
*   fig_heat_state_sector.pdf       51 states x the chain's sectors: each sector's contribution to the state's job change
*   fig_state_decomp_2025_26.pdf    each state's job change split into benefit, cost and retaliation terms
* Requires spmap (ssc install spmap).

do "code/stata/_common.do"
graph set window fontface "Helvetica"

* palette (RGB). Diverging: red = loss, gray midpoint, blue = gain. Sequential: the red arm.
local R5 "127 29 30"
local R4 "184 48 47"
local R3 "229 83 79"
local R2 "244 154 150"
local R1 "252 213 211"
local MID "239 239 239"
local B1 "204 227 253"
local B2 "132 185 243"
local B3 "51 140 237"
local B4 "27 100 190"
local B5 "14 61 126"
local INK "25 25 25"
local INK2 "102 102 102"
* categorical slots 1-3 (benefit, cost, retaliation)
local C1 "37 125 224"
local C2 "244 114 48"
local C3 "0 184 148"

* ============================================================================ state boundaries, projected
* Lower 48: Albers equal-area conic (29.5N, 45.5N; origin 37.5N, 96W). Alaska and Hawaii: their own Albers
* projections, moved below the Southwest; Alaska shrunk to a quarter of the lower-48 width, Hawaii at true scale.
cap program drop albers
program define albers
    syntax if, lon0(real) lat1(real) lat2(real) lat0(real)
    local d = _pi / 180
    local n = (sin(`lat1' * `d') + sin(`lat2' * `d')) / 2
    local C = cos(`lat1' * `d')^2 + 2 * `n' * sin(`lat1' * `d')
    local r0 = sqrt(`C' - 2 * `n' * sin(`lat0' * `d')) / `n'
    tempvar rho th
    qui gen double `rho' = sqrt(`C' - 2 * `n' * sin(_Y * `d')) / `n' `if'
    qui gen double `th' = `n' * (_X - `lon0') * `d' `if'
    qui replace px = `rho' * sin(`th') `if'
    qui replace py = `r0' - `rho' * cos(`th') `if'
end

local here "`c(pwd)'"
qui cd "$PROC"
spshape2dta "$RAW/census_shapes/cb_2023_us_state_20m.shp", replace saving(us_states_raw)
qui cd "`here'"
use "$PROC/us_states_raw.dta", clear
destring STATEFP, gen(fips)
keep if fips <= 56
rename STUSPS state_abbr
keep _ID state_abbr fips
save "$PROC/map_states.dta", replace

use "$PROC/us_states_raw_shp.dta", clear
gen long ord = _n
merge m:1 _ID using "$PROC/map_states.dta", keep(match) keepusing(state_abbr) nogen
sort ord
replace _X = _X - 360 if _X > 0 & !missing(_X) & state_abbr == "AK"
gen double px = .
gen double py = .
gen byte l48 = !inlist(state_abbr, "AK", "HI")
albers if l48, lon0(-96) lat1(29.5) lat2(45.5) lat0(37.5)
albers if state_abbr == "AK", lon0(-154) lat1(55) lat2(65) lat0(50)
albers if state_abbr == "HI", lon0(-157) lat1(8) lat2(18) lat0(13)
qui summ px if l48
local xmin = r(min)
local W = r(max) - r(min)
qui summ py if l48
local ymin = r(min)
qui summ px if state_abbr == "AK"
local akx = r(min)
local s = 0.22 * `W' / (r(max) - r(min))
qui summ py if state_abbr == "AK"
local aky = r(min)
replace px = `xmin' + 0.02 * `W' + (px - `akx') * `s' if state_abbr == "AK"
replace py = `ymin' - 0.04 * `W' + (py - `aky') * `s' if state_abbr == "AK"
qui summ px if state_abbr == "HI"
local hix = r(min)
qui summ py if state_abbr == "HI"
local hiy = r(min)
replace px = `xmin' + 0.27 * `W' + (px - `hix') if state_abbr == "HI"
replace py = `ymin' - 0.02 * `W' + (py - `hiy') if state_abbr == "HI"
replace _X = px
replace _Y = py
keep _ID _X _Y rec_header shape_order
sort _ID shape_order
save "$PROC/map_states_shp.dta", replace

* map helper: choropleth of `var' with custom breaks and a list of fill colors
cap program drop statemap
program define statemap
    syntax varname, breaks(numlist) colors(string asis) labels(string asis) [title(string) legtitle(string) ///
        legpos(string) NOLEGend name(string) opts(string asis) lsize(real 2.6) tsize(real 3.6)]
    if "`legpos'" == "" local legpos "pos(5) ring(0)"
    local lgd = cond("`nolegend'" != "", "off", "on")
    local k : word count `breaks'
    local k = `k' - 1
    local oc ""
    forvalues j = 1/`k' {
        local oc `oc' white
    }
    local lab ""
    local j = 1
    foreach l of local labels {
        local ++j
        local lab `lab' label(`j' "`l'")
    }
    spmap `varlist' using "$PROC/map_states_shp.dta", id(_ID) clmethod(custom) clbreaks(`breaks') ///
        fcolor(`colors') ocolor(`oc') osize(vthin ..) ndfcolor(gs14) ///
        legenda(`lgd') legorder(lohi) legend(`legpos' size(`lsize') symxsize(`=1.15*`lsize'') symysize(`=0.85*`lsize'') rowgap(0.6) ///
        region(lcolor(none) fcolor(none)) subtitle(`"`legtitle'"', size(`lsize') color("25 25 25")) `lab') ///
        title(`"`title'"', size(`tsize') color("25 25 25") pos(11) span) ///
        graphregion(color(white) margin(1 1 1 1)) plotregion(margin(0 0 0 0)) `name' `opts'
end


* legend strip: a row of color keys with labels below, for a shared legend under combined figures
cap program drop legstrip
program define legstrip
    syntax, colors(string asis) labels(string asis) name(string) [title(string) lsize(real 2.6) fysize(real 22)]
    local k : word count `colors'
    local plots ""
    forvalues j = 1/`k' {
        local c : word `j' of `colors'
        local l : word `j' of `labels'
        local plots `plots' (scatteri 0 `j' (6) "`l'", msymbol(S) msize(`=1.6*`lsize'') mcolor("`c'") ///
            mlcolor(none) mlabcolor("102 102 102") mlabsize(`lsize') mlabgap(1.2))
    }
    twoway `plots', xscale(off range(0.4 `=`k'+0.6')) yscale(off range(-1.6 0.6)) legend(off) ///
        ylabel(none, nogrid) xlabel(none, nogrid) ///
        title(`"`title'"', size(`lsize') color("25 25 25")) graphregion(color(white) margin(0 0 0 0)) ///
        plotregion(style(none) margin(0 0 0 0)) fysize(`fysize') name(`name', replace) nodraw
end


* stepped legend strip: adjacent color keys with the class breaks printed at the joins
cap program drop legsteps
program define legsteps
    syntax, colors(string asis) breaks(string) name(string) [title(string) lsize(real 2.2) fysize(real 11)]
    local k : word count `colors'
    local plots ""
    forvalues j = 1/`k' {
        local c : word `j' of `colors'
        local plots `plots' (scatteri 0.5 `=`j'-0.5' 0.5 `=`j'+0.5' 1.5 `=`j'+0.5' 1.5 `=`j'-0.5', recast(area) ///
            fcolor("`c'") fintensity(100) lcolor(white) lwidth(thin))
    }
    local lab ""
    local j = 1
    foreach b of local breaks {
        local lab `lab' `=`j'+0.5' "`b'"
        local ++j
    }
    twoway `plots', xscale(noline range(0.4 `=`k'+0.6')) yscale(off range(0.4 1.6)) legend(off) ///
        xlabel(`lab', labsize(`lsize') labcolor("102 102 102") tlcolor("102 102 102") tlength(0.6) nogrid) ///
        ylabel(none, nogrid) xtitle("") title(`"`title'"', size(`lsize') color("25 25 25")) ///
        graphregion(color(white) margin(0 0 0 0)) plotregion(style(none) margin(0 0 0 0)) ///
        fysize(`fysize') name(`name', replace) nodraw
end

* ============================================================================ state-level series
use "$PROC/fitted.dta", clear
keep if episode == "2025-26"
collapse (sum) jobs emp_base, by(state_abbr)
gen double pct = 100 * jobs / emp_base
tempfile stjobs
save `stjobs'

use "$PROC/fitted.dta", clear
foreach v in B ret_va {
    gen double w_`v' = `v' * emp_base
}
collapse (sum) w_B w_ret_va emp_base, by(state_abbr episode)
gen double Bp = 100 * w_B / emp_base
gen byte e = cond(episode == "2018-19", 19, 26)
keep state_abbr e Bp
reshape wide Bp, i(state_abbr) j(e)
rename (Bp19 Bp26) (B19 B26)
tempfile stB
save `stB'

* retaliation cost at 2019Q4 and at the 2025Q2 spike, weighted by base-year employment of the episode
use "$PROC/fitted.dta", clear
keep state_abbr bea_code episode emp_base
tempfile wts
save `wts'
use "$PROC/burden.dta", clear
* burden.dta holds every quarter under both episodes' parameters: take each quarter from its own episode
keep if (q == 20194 & episode == "2018-19") | (q == 20252 & episode == "2025-26")
keep state_abbr bea_code q episode ret_va
merge m:1 state_abbr bea_code episode using `wts', keep(match) nogen
gen double ret_emp = ret_va * emp_base
collapse (sum) ret_emp emp_base, by(state_abbr q)
gen double rp = 100 * ret_emp / emp_base
keep state_abbr q rp
reshape wide rp, i(state_abbr) j(q)
tempfile stR
save `stR'
list if inlist(state_abbr, "MI", "IA", "WA", "LA", "KY", "CA"), noobs

* ============================================================================ maps
use "$PROC/map_states.dta", clear
merge 1:1 state_abbr using `stjobs', keep(match) nogen
merge 1:1 state_abbr using `stB', keep(match) nogen
merge 1:1 state_abbr using `stR', keep(match) nogen
sort _ID
summ pct B19 B26 rp20194 rp20252

* fitted job change, 2025-26
statemap pct, breaks(-.2 0 .2 .4 .6 .8) ///
    colors("`R1'" "`B1'" "`B2'" "`B3'" "`B4'") ///
    labels("-0.2 to 0" "0 to +0.2" "+0.2 to +0.4" "+0.4 to +0.6" "+0.6 to +0.8") ///
    legtitle("% of 2024 goods" "employment") legpos("pos(3) ring(1)") opts(xsize(7.5) ysize(4.3))
graph export "$FIG/fig_map_jobs_2025_26.pdf", replace

* burden, two episodes on one scale (B x 100, % of value added; positive = net gain, blue)
local bb "-3 -2 -1 -.25 .25 1 2 3"
local bc `""`R3'" "`R2'" "`R1'" "`MID'" "`B2'" "`B3'" "`B4'""'
local bl `""-3 to -2" "-2 to -1" "-1 to -0.25" "-0.25 to +0.25" "+0.25 to +1" "+1 to +2" "+2 to +3""'
statemap B19, breaks(`bb') colors(`bc') labels(`bl') title("2018-19 episode, 2019Q4") nolegend lsize(3.8) tsize(4.6) name(name(m19, replace))
statemap B26, breaks(`bb') colors(`bc') labels(`bl') title("2025-26 episode, 2026Q2") nolegend lsize(3.8) tsize(4.6) name(name(m26, replace))
graph combine m19 m26, cols(2) graphregion(color(white) margin(0 0 0 0)) imargin(0 0 0 0) name(top, replace) nodraw
legstrip, colors(`bc') labels(`bl') title("B, % of value added (positive = net gain)") lsize(4.2) fysize(26) name(lg)
graph combine top lg, cols(1) xsize(10) ysize(4.4) graphregion(color(white) margin(0 0 0 0)) imargin(0 0 0 0)
graph export "$FIG/fig_map_burden.pdf", replace

* retaliation cost (% of value added), sequential
local rb "0 .1 .25 .5 1 10"
local rc `""`R1'" "`R2'" "`R3'" "`R4'" "`R5'""'
local rl `""0 to 0.1" "0.1 to 0.25" "0.25 to 0.5" "0.5 to 1" "above 1""'
statemap rp20194, breaks(`rb') colors(`rc') labels(`rl') title("2019Q4") nolegend lsize(3.8) tsize(4.6) name(name(r19, replace))
statemap rp20252, breaks(`rb') colors(`rc') labels(`rl') title("2025Q2 (China at 125%)") nolegend lsize(3.8) tsize(4.6) name(name(r25, replace))
graph combine r19 r25, cols(2) graphregion(color(white) margin(0 0 0 0)) imargin(0 0 0 0) name(top, replace) nodraw
legstrip, colors(`rc') labels(`rl') title("Retaliation cost, % of value added") lsize(4.2) fysize(26) name(lg)
graph combine top lg, cols(1) xsize(10) ysize(4.4) graphregion(color(white) margin(0 0 0 0)) imargin(0 0 0 0)
graph export "$FIG/fig_map_retaliation.pdf", replace

* ============================================================================ heatmap: state x sector contributions, 2025-26
use "$PROC/fitted.dta", clear
keep if episode == "2025-26"
bysort state_abbr: egen double se = total(emp_base)
bysort state_abbr: egen double sj = total(jobs)
gen double c = 100 * jobs / se
gen double spct = 100 * sj / se
bysort bea_code: egen double nj = total(jobs)
* short sector names
gen str24 short = ""
local codes 111CA 113FF 211 212 311FT 313TT 315AL 321 322 323 324 325 326 327 331 332 333 334 335 3361MV 3364OT 337 339
local names `""Farms" "Forestry, fishing" "Oil and gas" "Mining" "Food, bev., tobacco" "Textile mills" "Apparel, leather" "Wood" "Paper" "Printing" "Petroleum, coal" "Chemicals" "Plastics, rubber" "Nonmetallic minerals" "Primary metals" "Fabricated metals" "Machinery" "Computers, electronics" "Electrical equipment" "Motor vehicles" "Other transport eq." "Furniture" "Misc. manufacturing""'
forvalues j = 1/23 {
    local cd : word `j' of `codes'
    local nm : word `j' of `names'
    replace short = "`nm'" if bea_code == "`cd'"
}
assert short != ""
* rows: states by total change (largest loss at the bottom); columns: sectors by national change (losses left)
egen int col = group(nj bea_code)
egen int row = group(spct state_abbr)
* value labels: each value of col shows the short of the rows that carry it
cap label drop col_l
forvalues i = 1/`=_N' {
    local v = col[`i']
    local t = short[`i']
    label define col_l `v' `"`t'"', modify
}
label values col col_l
qui summ col
local nc = r(max)
* y-axis labels written out (the axis takes its labels from y0, not row); state totals printed at the right
local ylab ""
forvalues r = 1/51 {
    qui levelsof state_abbr if row == `r', local(ab) clean
    local ylab `ylab' `r' "`ab'"
}
bysort row: gen byte first = _n == 1
gen str8 tot = string(spct, "%5.2f") if first
replace tot = "+" + tot if spct > 0 & first
gen double xt = `nc' + 0.9
gen double y0 = row - 0.45
gen double y1 = row + 0.45
gen byte bin = 1 if c < -.1
replace bin = 2 if c >= -.1 & c < -.05
replace bin = 3 if c >= -.05 & c < -.02
replace bin = 4 if c >= -.02 & c < -.005
replace bin = 5 if c >= -.005 & c <= .005
replace bin = 6 if c > .005 & c <= .02
replace bin = 7 if c > .02 & c <= .05
replace bin = 8 if c > .05 & c <= .1
replace bin = 9 if c > .1
local hc `""`R5'" "`R4'" "`R3'" "`R2'" "`MID'" "`B2'" "`B3'" "`B4'" "`B5'""'
local hl `""< -0.1" "-0.1 to -0.05" "-0.05 to -0.02" "-0.02 to -0.005" "-0.005 to +0.005" "+0.005 to +0.02" "+0.02 to +0.05" "+0.05 to +0.1" "> +0.1""'
local plots ""
local ord ""
local k = 0
forvalues b = 1/9 {
    qui count if bin == `b'
    if r(N) {
        local ++k
        local col : word `b' of `hc'
        local plots `plots' (rbar y0 y1 col if bin == `b', barwidth(0.9) fcolor("`col'") fintensity(100) lwidth(none))
        local lab : word `b' of `hl'
        local ord `ord' `k' "`lab'"
    }
}
twoway `plots' (scatter row xt if first, msymbol(none) mlabel(tot) mlabpos(3) mlabgap(0) mlabsize(2.2) ///
        mlabcolor("`INK2'")), ///
    ylabel(`ylab', angle(0) labsize(2.2) noticks nogrid labgap(0.4)) yscale(noline range(0.4 53)) ///
    xlabel(1/`nc', valuelabel angle(55) labsize(2.4) noticks nogrid labgap(0.4)) xscale(noline range(0.4 `=`nc'+2.6')) ///
    text(52.1 `=`nc'+1.6' "Total", size(2.2) color("`INK2'") placement(c)) ///
    ytitle("") xtitle("") legend(off) graphregion(color(white)) plotregion(margin(0 0 0 0)) name(hm, replace) nodraw
legsteps, colors(`hc') breaks("-0.1 -0.05 -0.02 -0.005 +0.005 +0.02 +0.05 +0.1") ///
    title("Sector's contribution to the state's change, % of state goods employment") lsize(2.2) fysize(10) name(lg)
graph combine hm lg, cols(1) xsize(7) ysize(9.6) graphregion(color(white) margin(0 0 2 0)) imargin(0 0 0 0)
graph export "$FIG/fig_heat_state_sector.pdf", replace

* ============================================================================ state decomposition, 2025-26
* Linear contributions to the fitted change, % of state goods employment: eta x term x employment, summed over
* sectors. Benefit raises employment, cost and retaliation lower it (eta > 0). The marker is the exact fitted change.
use "$PROC/fitted.dta", clear
keep if episode == "2025-26"
gen double c_ben = eta * ben_va * emp_base
gen double c_cost = -eta * cost_va * emp_base
gen double c_ret = -eta * ret_va * emp_base
collapse (sum) c_ben c_cost c_ret jobs emp_base, by(state_abbr)
foreach v in c_ben c_cost c_ret jobs {
    replace `v' = 100 * `v' / emp_base
}
egen int row = group(jobs state_abbr)
* value labels: each value of row shows the state_abbr of the rows that carry it
cap label drop row_l
forvalues i = 1/`=_N' {
    local v = row[`i']
    local t = state_abbr[`i']
    label define row_l `v' `"`t'"', modify
}
label values row row_l
gen double zero = 0
gen double cr = c_cost + c_ret
list state_abbr c_ben c_cost c_ret jobs in 1/5, noobs
egen double lo_ = rowmin(c_ben cr jobs)
egen double hi_ = rowmax(c_ben cr jobs)
qui summ lo_
local xmin = 0.5 * floor(r(min) / 0.5)
qui summ hi_
local xmax = 0.5 * ceil(r(max) / 0.5)
twoway (rbar zero c_ben row, horizontal barwidth(0.72) fcolor("`C1'") fintensity(100) lwidth(none)) ///
       (rbar zero c_cost row, horizontal barwidth(0.72) fcolor("`C2'") fintensity(100) lwidth(none)) ///
       (rbar c_cost cr row, horizontal barwidth(0.72) fcolor("`C3'") fintensity(100) lwidth(none)) ///
       (scatter row jobs, msymbol(D) msize(1.1) mcolor("`INK'") mlcolor(white) mlwidth(vthin)), ///
    ylabel(1/51, valuelabel angle(0) labsize(1.7) noticks nogrid labgap(0.4)) yscale(noline range(0.4 51.6)) ///
    xlabel(`xmin'(0.5)`xmax', labsize(2.2) format(%3.1f) grid glcolor(gs14) glwidth(vthin)) xline(0, lcolor("`INK2'") lwidth(thin)) ///
    xtitle("Contribution to fitted change, % of 2024 goods employment", size(2.3)) ytitle("") ///
    legend(order(1 "Protection benefit" 2 "Input cost" 3 "Retaliation" 4 "Net fitted change") rows(1) pos(12) ///
    size(2.2) symxsize(3) region(lcolor(none))) graphregion(color(white)) plotregion(margin(1 1 0 0)) xsize(7) ysize(9)
graph export "$FIG/fig_state_decomp_2025_26.pdf", replace
