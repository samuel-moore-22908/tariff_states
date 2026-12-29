//------------------------------------------------------------------------------
** CROSSWALKS (AKA HS10 product -> NAICS industry -> goods sector)
//------------------------------------------------------------------------------

** outputs: hs6_sector.dta, hs4_sector.dta, hs2_sector.dta, one goods sector per HS code
** (the sector with the largest share of the code's 2024 imports for consumption)

cd "C:\Users\smoor\GitHub\tariff_chain"

do "code/simplified/_common.do"

//------------------------------------------------------------------------------
** 0. Goods sectors: the NAICS components of each of the 23 sectors
//------------------------------------------------------------------------------

import delimited using "$REF/sector_components.csv", clear stringcols(_all) varnames(1)
tempfile components
save `components'

//------------------------------------------------------------------------------
** 1. HS10 -> NAICS -> sector (Census import concordance)
//------------------------------------------------------------------------------

** a trailing X marks a code Census cannot split further: drop it before matching
** match the NAICS code on its first four digits (motor vehicles, other transportation), else its first three
** NAICS codes outside the goods sectors (910 scrap, 930 used goods, 990 special) get no sector

import delimited using "$RAW/census_reference/impconcord22.csv", clear stringcols(_all) varnames(1) asdouble
keep if commodity != "" & naics != ""
rename commodity hs10
gen long ord = _n
gen naics_trim = ustrregexra(naics, "X+$", "")

gen component = substr(naics_trim, 1, 4)
merge m:1 component using `components', keep(master match) nogen
rename bea_code bea_4digit
replace component = substr(naics_trim, 1, 3)
merge m:1 component using `components', keep(master match) nogen
replace bea_code = bea_4digit if bea_4digit != ""

keep hs10 naics bea_code ord
tempfile hs10_sector
save `hs10_sector'

//------------------------------------------------------------------------------
** 2. 2024 imports by HS6 x sector
//------------------------------------------------------------------------------

** an HS10 code with 2024 imports but missing from the concordance takes the NAICS code most common among the
** concordance's HS10 codes of its HS6 (ties: the first in concordance order)

use `hs10_sector', clear
gen str6 hs6 = substr(hs10, 1, 6)
preserve
	keep naics bea_code
	duplicates drop
	tempfile naics_sector
	save `naics_sector'
restore
collapse (count) n=ord (min) first=ord, by(hs6 naics)
gsort hs6 -n first
by hs6: keep if _n == 1
keep hs6 naics
rename naics naics_modal
tempfile hs6_modal
save `hs6_modal'

import delimited using "$RAW/census_reference/hs10_imp_2024.csv", clear stringcols(1) varnames(1) asdouble
keep if value > 0
rename commodity hs10
merge 1:1 hs10 using `hs10_sector', keep(master match) nogen keepusing(naics)
gen str6 hs6 = substr(hs10, 1, 6)
merge m:1 hs6 using `hs6_modal', keep(master match) nogen
replace naics = naics_modal if naics == ""
merge m:1 naics using `naics_sector', keep(master match) nogen
drop if inlist(substr(hs6, 1, 2), "98", "99") | bea_code == ""
collapse (sum) value, by(hs6 bea_code)
tempfile imports_hs6
save `imports_hs6'

//------------------------------------------------------------------------------
** 3. One sector per HS6, HS4 and HS2 code: the sector with the most 2024 imports
//------------------------------------------------------------------------------

foreach k in 6 4 2 {
	use `imports_hs6', clear
	gen str`k' code = substr(hs6, 1, `k')
	collapse (sum) value, by(code bea_code)
	gsort code -value
	by code: keep if _n == 1
	rename code hs`k'
	keep hs`k' bea_code
	save "$PROC/hs`k'_sector.dta", replace
}
