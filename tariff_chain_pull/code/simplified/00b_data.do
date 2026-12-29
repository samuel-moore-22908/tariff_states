//------------------------------------------------------------------------------
** DATA (AKA every input of the chain: tariffs, national accounts, prices, QCEW)
//------------------------------------------------------------------------------

** quarters are yyyyq as yyyy*10+q (20251 = 2025Q1); tariffs are fractions; dollars are nominal
** run 00a_crosswalks.do first

cd "C:\Users\smoor\GitHub\tariff_chain"

do "code/simplified/_common.do"

//------------------------------------------------------------------------------
** 0. Reference lists: states, sector components
//------------------------------------------------------------------------------

import delimited using "$REF/states.csv", clear stringcols(_all) varnames(1)
levelsof state_abbr, local(STATES) clean
tempfile states
save `states'

import delimited using "$REF/sector_components.csv", clear stringcols(_all) varnames(1)
tempfile components
save `components'

//------------------------------------------------------------------------------
** 1. National duties by HS6 x partner x quarter (USITC DataWeb)
//------------------------------------------------------------------------------

** duties and customs value are kept as sums so they can be pooled before dividing

import delimited using "$RAW/usitc/effective_tariffs_hs6.csv", clear stringcols(3) varnames(1) asdouble encoding(utf-8)
gen int q = year*10 + floor((month-1)/3) + 1
collapse (sum) customs_value_usd duties_usd=calc_duty_usd, by(q hs6 country)
tempfile dataweb
save `dataweb'

** partner names -> Census country codes: strip accents and case, then fix the names the two agencies spell differently
import delimited using "$RAW/census_reference/countries.csv", clear stringcols(_all) varnames(1) asdouble
gen k = strtrim(cty_name)
gen long ord = _n
bysort k (ord): keep if _n == _N
keep k cty_code
tempfile census_names
save `census_names'

use `dataweb', clear
keep country
duplicates drop
gen k = ustrnormalize(country, "nfkd")
replace k = ustrregexra(k, "[^\x00-\x7F]", "")
replace k = upper(strtrim(subinstr(k, "`", "'", .)))
replace k = "ST " + substr(k, 7, .) if substr(k, 1, 6) == "SAINT "
replace k = "BURMA" if inlist(country, "Myanmar (Burma)", "Burma")
replace k = "CZECH REPUBLIC" if country == "Czechia (Czech Republic)"
replace k = "ESWATINI" if inlist(country, "Eswatini (Swaziland)", "Swaziland")
replace k = "FALKLAND ISLANDS (ISLAS MALVINAS)" if country == "Falkland Islands"
replace k = "GAZA STRIP ADMINISTERED BY ISRAEL" if country == "Gaza Strip"
replace k = "WEST BANK ADMINISTERED BY ISRAEL" if country == "West Bank"
replace k = "KOREA, SOUTH" if country == "South Korea"
replace k = "NAOERO" if country == "Nauru"
replace k = "CONGO" if country == "Republic of the Congo"
replace k = "SVALBARD, JAN MAYEN ISLAND" if country == "Svalbard and Jan Mayen"
replace k = "BRITISH INDIAN OCEAN TERRITORIES" if country == "British Indian Ocean Territory"
merge m:1 k using `census_names', keep(match) nogen
destring cty_code, replace
keep country cty_code
tempfile partner_codes
save `partner_codes'

** several DataWeb names can share one Census code: add them up
use `dataweb', clear
merge m:1 country using `partner_codes', keep(match) nogen
collapse (sum) customs_value_usd duties_usd, by(q hs6 cty_code)
keep if customs_value_usd > 0 & inrange(q, 20141, 20262)
save "$PROC/national_duties_hs6_partner.dta", replace

//------------------------------------------------------------------------------
** 2. State imports by HS6 x partner, 2017 and 2024 (Census)
//------------------------------------------------------------------------------

** drop HS 98-99 (special provisions, not products); sum the months

local n 0
foreach base_year in 2017 2024 {
	foreach st of local STATES {
		qui import delimited using "$RAW/census_imports/imp_`st'_`base_year'.csv", clear stringcols(3) varnames(1) asdouble
		qui keep if !inlist(substr(hs6, 1, 2), "98", "99") & gen_val_mo > 0
		qui collapse (sum) imports_usd=gen_val_mo, by(state_abbr hs6 cty_code)
		qui gen int year = `base_year'
		local ++n
		tempfile imp`n'
		qui save `imp`n''
	}
}
clear
forvalues i = 1/`n' {
	append using `imp`i''
}

** each HS6 code to its sector (00a); a code not in the 2024 data takes its HS4's sector, then its HS2's
gen str4 hs4 = substr(hs6, 1, 4)
gen str2 hs2 = substr(hs6, 1, 2)
merge m:1 hs6 using "$PROC/hs6_sector.dta", keep(master match) nogen
rename bea_code bea6
merge m:1 hs4 using "$PROC/hs4_sector.dta", keep(master match) nogen
rename bea_code bea4
merge m:1 hs2 using "$PROC/hs2_sector.dta", keep(master match) nogen
replace bea_code = bea4 if bea4 != ""
replace bea_code = bea6 if bea6 != ""
drop if bea_code == ""
keep state_abbr year hs6 cty_code bea_code imports_usd
save "$PROC/state_imports_hs6_partner.dta", replace

** base-year imports by state x sector (01_theta: import share and weight)
collapse (sum) imports_=imports_usd, by(state_abbr bea_code year)
reshape wide imports_, i(state_abbr bea_code) j(year)
save "$PROC/state_imports_by_sector.dta", replace

//------------------------------------------------------------------------------
** 3. State tariff: national rates averaged over each state's base-year lines
//------------------------------------------------------------------------------

** a line is an HS6 x partner pair the state imported in the base year; each line counts once
** a line with no U.S. imports in a quarter takes, in order: its HS4 x partner rate, its HS6 rate over all
** partners, its HS4 rate over all partners, its own last rate

** pooled national rates for the fallbacks
use "$PROC/national_duties_hs6_partner.dta", clear
gen str4 hs4 = substr(hs6, 1, 4)
levelsof q, local(QUARTERS)
local NQ : word count `QUARTERS'
tempfile natl
save `natl'
foreach level in "hs4 cty_code" "hs6" "hs4" {
	use `natl', clear
	collapse (sum) customs_value_usd duties_usd, by(`level' q)
	local name = subinstr("`level'", " ", "_", .)
	gen double rate_`name' = duties_usd / customs_value_usd
	keep `level' q rate_`name'
	tempfile rate_`name'
	save `rate_`name''
}

foreach base_year in 2017 2024 {

	** the base year's lines
	use "$PROC/state_imports_hs6_partner.dta", clear
	keep if year == `base_year'
	keep state_abbr bea_code hs6 cty_code
	tempfile lines
	save `lines'

	** every line's rate in every quarter
	keep hs6 cty_code
	duplicates drop
	gen str4 hs4 = substr(hs6, 1, 4)
	expand `NQ'
	bysort hs6 cty_code: gen int q = real(word("`QUARTERS'", _n))
	merge 1:1 hs6 cty_code q using `natl', keep(master match) nogen keepusing(customs_value_usd duties_usd)
	gen double rate_own = duties_usd / customs_value_usd
	merge m:1 hs4 cty_code q using `rate_hs4_cty_code', keep(master match) nogen
	merge m:1 hs6 q using `rate_hs6', keep(master match) nogen
	merge m:1 hs4 q using `rate_hs4', keep(master match) nogen
	sort hs6 cty_code q
	by hs6 cty_code: gen double rate_last = rate_own[_n-1]
	by hs6 cty_code: replace rate_last = rate_last[_n-1] if missing(rate_last) & _n > 1
	gen double rate = rate_own
	foreach r in rate_hs4_cty_code rate_hs6 rate_hs4 rate_last {
		replace rate = `r' if missing(rate)
	}
	keep if inrange(q, 20151, 20262)
	keep hs6 cty_code q rate
	reshape wide rate, i(hs6 cty_code) j(q)

	** state x sector: mean over the lines with a rate
	merge 1:m hs6 cty_code using `lines', keep(match) nogen
	collapse (mean) rate*, by(state_abbr bea_code)
	reshape long rate, i(state_abbr bea_code) j(q)
	rename rate tariff_`base_year'lines
	drop if missing(tariff_`base_year'lines)
	tempfile tariff`base_year'
	save `tariff`base_year''
}
use `tariff2017', clear
merge 1:1 state_abbr bea_code q using `tariff2024', nogen
save "$PROC/state_tariff.dta", replace

//------------------------------------------------------------------------------
** 4. National value added (BEA GDP by industry, nominal, SAAR)
//------------------------------------------------------------------------------

import delimited using "$RAW/bea_gdp/va_quarterly.csv", clear stringcols(1) varnames(1) asdouble
gen int q = year*10 + quarter
rename va va_nominal_musd
egen long cellid = group(bea_code)
gen int tq = yq(year, quarter)
xtset cellid tq
gen double d4_ln_va_nominal = ln(va_nominal_musd) - ln(L4.va_nominal_musd)
keep bea_code q va_nominal_musd d4_ln_va_nominal
save "$PROC/national_value_added.dta", replace

//------------------------------------------------------------------------------
** 5. Input-output structure (BEA 2017 detailed Use table)
//------------------------------------------------------------------------------

** a detail code goes to the sector of its first four digits (motor vehicles, other transportation), else of
** its first three; codes outside the goods sectors get none. T005 = intermediate inputs, T006 = value added

import delimited using "$RAW/bea_io/use_2017_detail.csv", clear stringcols(_all) varnames(nonames)
gen long r = _n

** column codes (row 6); a column without a code keeps its label (row 5)
preserve
	keep if r == 6
	drop r
	gen byte one = 1
	reshape long v, i(one) j(col)
	rename v code
	replace code = strtrim(code)
	keep col code
	tempfile column_codes
	save `column_codes'
restore

keep if r >= 7
rename v1 row
replace row = strtrim(row)
drop v2
reshape long v, i(r) j(col)
destring v, gen(val) force
replace val = 0 if missing(val)
merge m:1 col using `column_codes', keep(match) nogen

** user sector (column) and input sector (row)
foreach side in code row {
	gen component = substr(`side', 1, 4)
	merge m:1 component using `components', keep(master match) nogen
	rename bea_code s4
	replace component = substr(`side', 1, 3)
	merge m:1 component using `components', keep(master match) nogen
	replace bea_code = s4 if s4 != ""
	rename bea_code sector_`side'
	drop component s4
}
keep if sector_code != ""

** intermediate inputs and value added of each sector
preserve
	keep if inlist(row, "T005", "T006")
	collapse (sum) val, by(row sector_code)
	reshape wide val, i(sector_code) j(row) string
	rename (sector_code valT005 valT006) (bea_code intermediate_inputs value_added)
	gen double inputs_per_va = intermediate_inputs / value_added
	save "$PROC/io_sector_ratios.dta", replace
restore

** share of each sector's intermediate inputs bought from each goods sector
keep if sector_row != ""
collapse (sum) flow=val, by(sector_code sector_row)
rename (sector_code sector_row) (bea_code input_sector)
merge m:1 bea_code using "$PROC/io_sector_ratios.dta", keep(match) nogen keepusing(intermediate_inputs)
gen double input_sh = flow / intermediate_inputs
keep if input_sh > 0
keep bea_code input_sector input_sh
save "$PROC/io_input_shares.dta", replace

//------------------------------------------------------------------------------
** 6. Component prices (BLS PPI and import price indexes by NAICS)
//------------------------------------------------------------------------------

** only series covering 2014Q1-2026Q2; PPI = PCU{n}--{n}-- (farms: WPU01 crops, WPU013 livestock);
** import prices = the unadjusted import-by-NAICS series (index IZ), the last listed per NAICS code

import delimited using "$RAW/bls_prices/prices_monthly.csv", clear stringcols(1) varnames(1) asdouble
gen int q = year*10 + floor((month-1)/3) + 1
collapse (mean) v=value, by(series_id q)
bysort series_id (q): gen double ln_price = ln(v / v[1])
bysort series_id: egen int qmin = min(q)
bysort series_id: egen int qmax = max(q)
keep if qmin <= 20141 & qmax >= 20262
keep series_id q ln_price
tempfile price_series
save `price_series'

import delimited using "$RAW/bls_prices/ei_series.csv", clear stringcols(_all) varnames(1) asdouble
keep if index_code == "IZ" & seasonal == "U"
gen component = ustrregexs(1) if ustrregexm(substr(series_id, 6, .), "^([0-9]+)")
gen long ord = _n
bysort component (ord): keep if _n == _N
merge 1:m component using `components', keep(match) nogen
keep component series_id
gen index_type = "mxp"
tempfile mxp_series
save `mxp_series'

use `components', clear
gen series_id = "PCU" + substr(component + "------", 1, 6) + substr(component + "------", 1, 6)
replace series_id = "WPU01" if component == "111"
replace series_id = "WPU013" if component == "112"
gen index_type = "ppi"
keep component series_id index_type
append using `mxp_series'
joinby series_id using `price_series'
keep component index_type q ln_price
save "$PROC/component_prices.dta", replace

//------------------------------------------------------------------------------
** 7. Energy control: oil and gas, petroleum products PPIs x Use-table input shares
//------------------------------------------------------------------------------

import delimited using "$RAW/bls_prices/prices_monthly.csv", clear stringcols(1) varnames(1) asdouble
keep if inlist(series_id, "PCU211---211---", "PCU324---324---")
gen int q = year*10 + floor((month-1)/3) + 1
collapse (mean) v=value, by(series_id q)
gen input_sector = substr(series_id, 4, 3)
egen long cellid = group(input_sector)
gen int tq = yq(floor(q/10), mod(q,10))
xtset cellid tq
gen double d4_lv = ln(v) - ln(L4.v)
keep input_sector q d4_lv
joinby input_sector using "$PROC/io_input_shares.dta"
gen double c = input_sh * d4_lv
collapse (sum) energy=c, by(bea_code q)
save "$PROC/energy_control.dta", replace

//------------------------------------------------------------------------------
** 8. QCEW quarterly: private employment and wages by state x NAICS component
//------------------------------------------------------------------------------

** every quarterly file, 2015Q1-2026Q2; suppressed cells (disclosure N) are published as zero

local files : dir "$RAW/qcew" files "*q*_*000.csv"
local n 0
foreach f of local files {
	local q = real(substr("`f'", 1, 4))*10 + real(substr("`f'", 6, 1))
	if `q' > 20262 continue
	qui import delimited using "$RAW/qcew/`f'", clear stringcols(_all) varnames(1) asdouble
	qui keep if own_code == "5"
	qui keep industry_code disclosure_code month1_emplvl month2_emplvl month3_emplvl ///
		oty_month1_emplvl_chg oty_month2_emplvl_chg oty_month3_emplvl_chg total_qtrly_wages oty_total_qtrly_wages_chg
	rename industry_code component
	qui merge m:1 component using `components', keep(match) nogen
	qui gen fips = substr("`f'", 8, 2)
	qui gen int q = `q'
	local ++n
	tempfile qcew`n'
	qui save `qcew`n''
}
clear
forvalues i = 1/`n' {
	append using `qcew`i''
}
merge m:1 fips using `states', keep(match) nogen keepusing(state_abbr)

** levels, year-ago levels (level less the published over-the-year change, same file)
forvalues k = 1/3 {
	destring month`k'_emplvl oty_month`k'_emplvl_chg, gen(e`k' c`k') force
	gen double p`k' = e`k' - c`k'
}
egen double employment = rowmean(e1 e2 e3)
egen double employment_year_ago = rowmean(p1 p2 p3)
destring total_qtrly_wages oty_total_qtrly_wages_chg, gen(wages cw) force
gen double wages_year_ago = wages - cw
gen byte supp = strtrim(disclosure_code) == "N"
keep state_abbr bea_code component q employment employment_year_ago wages wages_year_ago supp
save "$PROC/qcew_quarterly_cells.dta", replace

//------------------------------------------------------------------------------
** 9. Outcomes: employment and wage shares, sector-quarters with no suppressed component
//------------------------------------------------------------------------------

** employment (05_eta outcome)
use "$PROC/qcew_quarterly_cells.dta", clear
replace supp = 1 if missing(employment)
collapse (sum) employment employment_year_ago (max) supp, by(state_abbr bea_code q)
keep if !supp & employment > 0
drop supp
save "$PROC/employment_quarterly.dta", replace

** state share of national sector wages in the quarter and a year earlier (02_beta outcome)
use "$PROC/qcew_quarterly_cells.dta", clear
replace supp = 1 if missing(wages) | missing(wages_year_ago)
collapse (sum) wages wages_year_ago (max) supp, by(state_abbr bea_code q)
keep if !supp & wages > 0
bysort bea_code q: egen double tot = total(wages)
bysort bea_code q: egen double tot_ya = total(wages_year_ago)
gen double qwage_sh = wages / tot
gen double qwage_sh_year_ago = wages_year_ago / tot_ya
keep if qwage_sh > 0 & qwage_sh_year_ago > 0
keep state_abbr bea_code q qwage_sh qwage_sh_year_ago
save "$PROC/state_quarterly_wage_shares.dta", replace

//------------------------------------------------------------------------------
** 10. Levels and weights: published components summed (suppressed components left out)
//------------------------------------------------------------------------------

use "$PROC/qcew_quarterly_cells.dta", clear
replace employment = . if supp
replace wages = 0 if supp | missing(wages)
gen byte published = !supp & !missing(employment)
collapse (sum) employment wages published, by(state_abbr bea_code q)
replace employment = . if published == 0
tempfile state_sector_q
save `state_sector_q'

** state GDP = national value added x the state's share of national sector wages, same quarter
use `state_sector_q', clear
keep if wages > 0
bysort bea_code q: egen double tot = total(wages)
gen double wage_sh = wages / tot
merge m:1 bea_code q using "$PROC/national_value_added.dta", keep(match) nogen keepusing(va_nominal_musd)
gen double gdp_musd = va_nominal_musd * wage_sh * 1e3
keep state_abbr bea_code q gdp_musd va_nominal_musd wage_sh
save "$PROC/state_gdp.dta", replace

** lagged value added (02_beta weight): mean of last year's quarters
gen int year = floor(q/10) + 1
collapse (mean) wt_va=gdp_musd, by(state_abbr bea_code year)
keep if wt_va > 0 & !missing(wt_va)
save "$PROC/value_added_lagged.dta", replace

** annual employment (05_fit, 06_reduced base year) and lagged employment (04_eta weight)
use `state_sector_q', clear
gen int year = floor(q/10)
collapse (mean) employment, by(state_abbr bea_code year)
drop if missing(employment)
save "$PROC/employment_annual.dta", replace
replace year = year + 1
rename employment wt_emp
save "$PROC/employment_lagged.dta", replace

** base-year component wages (01_theta: weights of the component price indexes)
use "$PROC/qcew_quarterly_cells.dta", clear
gen int year = floor(q/10)
keep if inlist(year, 2017, 2024)
replace wages = 0 if supp | missing(wages)
collapse (sum) wages, by(state_abbr bea_code component year)
save "$PROC/component_wages.dta", replace
