* 00b_data.do -- builds every dataset, variable and weight the chain needs before estimation.
* Reads the raw files (data/raw) and the crosswalks of 00a_crosswalks.do; writes data/processed. Nothing here uses an
* estimated parameter.
*
* The file follows the paper's Data section: TARIFFS, RETALIATION, VALUE ADDED / EMPLOYMENT / INPUT-OUTPUT, PRICES.
* Each block makes one dataset. Its header gives
*   Output   the file saved, what one row is, and each variable with its meaning (paper symbol in brackets)
*   How      how it is built, when not obvious from the code
*   Input    the files it reads
*   Read by  the later blocks and stages that use it
*
* Conventions: sector = one of the 23 BEA goods industries (bea_code); q = quarter code year*10 + quarter (20251 =
* 2025Q1); tariffs are fractions (0.05 = 5%) except retaliatory rates, which are percentage points; dollar values are
* nominal; shares end in _sh and regression weights start with wt_ (see _common.do).
*
* The two slow reads (QCEW quarterly files, state exports) are skipped when their outputs exist; set global REBUILD to
* 1 to redo them.

cd "C:\Users\smoor\GitHub\tariff_chain\code\stata"

do "_common.do"

* ---------------------------------------------------------------------------- reference lists
* states (abbreviation, FIPS); the goods sectors' QCEW cells; each sector's NAICS components
import delimited using "$REF/states.csv", clear stringcols(_all) varnames(1)
* temp ref_states: state abbreviation and FIPS code -> QCEW reads (FIPS -> state)
tempfile ref_states
save `ref_states'
levelsof fips, local(FIPS) clean
levelsof state_abbr, local(STATES) clean
import delimited using "$REF/sector_titles.csv", clear stringcols(_all) varnames(1)
keep bea_code
* temp ref_goods_sectors: the 23 goods sectors -> filters the QCEW cell list next
tempfile ref_goods_sectors
save `ref_goods_sectors'
* goods-sector QCEW cells: the private (own_code 5) NAICS cells of the 23 goods sectors, each in exactly one sector
import delimited using "$REF/bea71_qcew_cells.csv", clear stringcols(_all) varnames(1)
merge m:1 bea_code using `ref_goods_sectors', keep(match) nogen
assert own_code == "5" & sign == "1"
isid own_code industry_code
keep bea_code own_code industry_code
* temp ref_sector_cells: sector x QCEW cell -> state wage shares
tempfile ref_sector_cells
save `ref_sector_cells'
keep own_code industry_code
* temp ref_cell_keys: the QCEW cells only -> QCEW annual cells (which cells to keep)
tempfile ref_cell_keys
save `ref_cell_keys'
* sector -> NAICS component list (comp: component bea_code; cmap: the same keyed by p, for prefix matching)
import delimited using "$REF/sector_components.csv", clear stringcols(_all) varnames(1)
* temp ref_components: sector -> NAICS components -> QCEW quarterly, employment, prices, component wages
tempfile ref_components
save `ref_components'
rename component p
* temp ref_component_prefix: the same, keyed by NAICS prefix p -> NAICS-4 to sector (exposure, input-output)
tempfile ref_component_prefix
save `ref_component_prefix'

* ##################################################################################################################
* TARIFFS  (paper: Data / Tariffs; appendix: HS6 to industry, the state tariff) -- GOOD -SM 
* ##################################################################################################################

** find quarterly national effective tariffs from the USITC data
* ============================================================================ USITC duties and customs value
* Output   usitc_duties_hs6_partner.dta: one row per HS6 x partner country (DataWeb name) x quarter
*            customs_value_usd   U.S. imports for consumption, customs value ($)
*            duties_usd          calculated duties collected ($)
*          usitc_months_per_quarter.dta: months, the number of months of data in each quarter (a check only)
* Input    data/raw/usitc/tariffs_{year}.csv, 2015-2026, monthly
* Read by  national duties by HS6 x partner (next blocks)
tempfile usitc_by_quarter usitc_months_seen

qui import delimited using "$RAW/usitc/effective_tariffs_hs6.csv", clear  encoding(utf-8)

tostring hs6, replace 
replace hs6 = "0" + hs6 if strlen(hs6) == 5 

local first 1
forvalues y = 2015/2026 {
	
	preserve 
		keep if year == `y'
		qui gen int q = year*10 + floor((month-1)/3) + 1
		* add up the months of each quarter
		qui collapse (sum) customs_value_usd duties_usd=calc_duty_usd, by(q hs6 country)
		* temp usitc_by_quarter: this year's duties and value by HS6 x partner x quarter, appended -> saved below
		if `first' qui save `usitc_by_quarter'
		else {
			qui append using `usitc_by_quarter'
			qui save `usitc_by_quarter', replace
		}
		local first 0
		di as txt "  USITC `y' read"
	restore 	
}

use `usitc_by_quarter', clear
* save usitc_duties_hs6_partner.dta: duties and value by HS6 x DataWeb partner x quarter -> national duties
save "$PROC/usitc_duties_hs6_partner.dta", replace

keep country 
duplicates drop 

save "$RAW/usitc/countries_dataweb", replace 

* ============================================================================ partner country codes - GOOD-SM 
* Output   partner_country_codes.dta: one row per DataWeb partner name
*            country    partner name as spelled in USITC DataWeb
*            cty_code   Census country code (the code used in the Census state trade files)
* Input    data/raw/census_reference/countries.csv, data/raw/usitc/countries_dataweb.csv
* Read by  national duties by HS6 x partner
* Census list: name -> code (a repeated name keeps its last row)
import delimited using "$RAW/census_reference/countries.csv", clear stringcols(_all) varnames(1) asdouble
replace cty_name = strtrim(cty_name)
gen long ord = _n
bysort cty_name (ord): keep if _n == _N
rename cty_name k
keep k cty_code
* temp census_country_names: Census country name -> code -> matched to DataWeb names below
tempfile census_country_names
save `census_country_names'


use "$RAW/usitc/countries_dataweb", clear 
* DataWeb names: strip accents, upper-case, then hand-match the names Census spells differently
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
merge m:1 k using `census_country_names', keep(match) nogen
destring cty_code, replace
keep country cty_code
* save partner_country_codes.dta: DataWeb partner name -> Census code -> national duties
save "$PROC/partner_country_codes.dta", replace

* ============================================================================ national duties by HS6 x partner
* Output   national_duties_hs6_partner.dta: one row per HS6 x Census partner code x quarter, 2014Q1-$Q1
*            customs_value_usd, duties_usd   as above
* How      Duties and value are kept as sums, not divided, so they can be pooled over partners or HS codes before the
*          effective rate = duties / customs value is formed (in the state tariff block).
* Input    usitc_duties_hs6_partner.dta, partner_country_codes.dta
* Read by  state tariff
use "$PROC/usitc_duties_hs6_partner.dta", clear
merge m:1 country using "$PROC/partner_country_codes.dta", keep(match) nogen
* several DataWeb names can share one Census code: add them up
collapse (sum) customs_value_usd duties_usd, by(q hs6 cty_code)
keep if customs_value_usd > 0 & inrange(q, 20141, 20262)
* save national_duties_hs6_partner.dta: duties and value by HS6 x Census partner x quarter -> state tariff
save "$PROC/national_duties_hs6_partner.dta", replace

* ============================================================================ state imports by HS6 x partner
* Output   state_imports_hs6_partner.dta: one row per state x HS6 x partner x base year (2017, 2024)
*            imports_usd   the state's general imports over the year ($); HS chapters 98-99 dropped
* Input    data/raw/census_imports/imp_{ST}_{2017,2024}.csv
* Read by  state imports by sector; state tariff lines (which lines a state imported)
tempfile state_imports_all
local first 1
foreach by in 2017 2024 {
    foreach st of local STATES {
        qui import delimited using "$RAW/census_imports/imp_`st'_`by'.csv", clear stringcols(3) varnames(1) asdouble
        * drop HS 98-99 (special provisions, not products) and empty rows; sum the months
        qui keep if !inlist(substr(hs6, 1, 2), "98", "99") & gen_val_mo > 0
        qui collapse (sum) imports_usd=gen_val_mo, by(state_abbr hs6 cty_code)
        qui gen int year = `by'
        * temp state_imports_all: each state's base-year imports by HS6 x partner, appended state by state
        if `first' qui save `state_imports_all'
        else {
            qui append using `state_imports_all'
            qui save `state_imports_all', replace
        }
        local first 0
    }
    di as txt "  state imports `by' read"
}

** HS6 --> BEA sector crosswalk. matches HS6 then HS4, then HS2 GOOD -SM 

use `state_imports_all', clear
* save state_imports_hs6_partner.dta: state imports by HS6 x partner x base year -> state imports by sector, state tariff lines
save "$PROC/state_imports_hs6_partner.dta", replace

* HS6 -> sector for every HS6 code in the state import files: the HS6 crosswalk (hs6_sector.dta, 00a); a code absent
* from it takes its HS4's shares, then its HS2's (hs4_sector, hs2_sector). Result: hs6 bea_code xw_sh.
keep hs6
duplicates drop
* temp import_hs6_codes: every HS6 code in the state import files -> matched to the crosswalk below
tempfile import_hs6_codes xw_hs6_codes xw_hs6_direct xw_hs4_fallback
save `import_hs6_codes'
use "$PROC/hs6_sector.dta", clear
keep hs6
duplicates drop
gen byte inx = 1
* temp xw_hs6_codes: the HS6 codes the crosswalk covers -> which codes need a fallback
save `xw_hs6_codes'
use `import_hs6_codes', clear
merge 1:1 hs6 using `xw_hs6_codes', keep(master match) nogen
preserve
keep if inx == 1
merge 1:m hs6 using "$PROC/hs6_sector.dta", keep(match) nogen keepusing(bea_code xw_sh)
keep hs6 bea_code xw_sh
* temp xw_hs6_direct: crosswalk shares of the covered codes -> appended into hs6_to_sector_xw
save `xw_hs6_direct'
restore
keep if missing(inx)
keep hs6
gen str4 hs4 = substr(hs6, 1, 4)
joinby hs4 using "$PROC/hs4_sector.dta", unmatched(master)
preserve
keep if _merge == 3
keep hs6 bea_code xw_sh
* temp xw_hs4_fallback: HS4 shares for codes not in the HS6 crosswalk -> appended into hs6_to_sector_xw
save `xw_hs4_fallback'
restore
keep if _merge == 1
keep hs6
gen str2 hs2 = substr(hs6, 1, 2)
joinby hs2 using "$PROC/hs2_sector.dta"
keep hs6 bea_code xw_sh
append using `xw_hs4_fallback'
append using `xw_hs6_direct'
* temp hs6_to_sector_xw: HS6 -> sector shares (xw_sh) for every state-import code -> state imports by sector, state tariff lines

save "$PROC/hs6_to_sector_xw", replace 

* ============================================================================ state imports by sector
* Output   state_imports_by_sector.dta: one row per state x sector
*            imports_2017, imports_2024   the state's imports in the sector in the base year ($) [I_si]
* How      Each HS6 code's imports are split across sectors by the crosswalk share xw_sh.
* Input    state_imports_hs6_partner.dta, HS6 -> sector crosswalk (above)
* Read by  01_theta (I in the import share I/(I+Y) and in the weight wt_theta = I+Y); national sector tariff (weights)
use "$PROC/state_imports_hs6_partner.dta", clear
collapse (sum) imports_usd, by(state_abbr year hs6)
* split each HS6 code's imports across its sectors by xw_sh
joinby hs6 using "$PROC/hs6_to_sector_xw"
replace imports_usd = imports_usd * xw_sh
collapse (sum) imports_=imports_usd, by(state_abbr bea_code year)
reshape wide imports_, i(state_abbr bea_code) j(year)
* save state_imports_by_sector.dta: imports_2017, imports_2024 by state x sector -> 01_theta, national sector tariff
save "$PROC/state_imports_by_sector.dta", replace

* GOOD -SM 

* ============================================================================ state tariff lines (wt_line)
* Output   state_tariff_lines.dta: one row per state x base year x sector x HS6 x partner (a "line")
*            wt_line   the line's weight in the state tariff = xw_sh, the HS6 code's crosswalk share in the sector
* How      A line is an HS6 x partner pair the state imported in the base year. Each line counts once whatever its
*          import value (simple average); xw_sh only splits an HS6 code that maps to several sectors.
* Input    state_imports_hs6_partner.dta, HS6 -> sector crosswalk (above)
* Read by  state tariff
use "$PROC/state_imports_hs6_partner.dta", clear
* one row per line the state imported (import value is dropped: each line counts once)
keep state_abbr year hs6 cty_code
duplicates drop
joinby hs6 using "$PROC/hs6_to_sector_xw"
rename xw_sh wt_line
keep state_abbr year bea_code hs6 cty_code wt_line
* save state_tariff_lines.dta: the state's lines and wt_line -> state tariff
save "$PROC/state_tariff_lines.dta", replace

* GOOD -SM 

* ============================================================================ state tariff
* Output   state_tariff.dta: one row per state x sector x quarter, $Q0-$Q1
*            tariff_2017lines   the state's tariff on its 2017 import lines (fraction) [t_siq, 2018-19 episode]
*            tariff_2024lines   the same on its 2024 lines                           [t_siq, 2025-26 episode]
* How      For each line, the national effective rate = duties / customs value of that HS6 x partner in the quarter.
*          A line with no U.S. imports that quarter takes, in order: its HS4 x partner rate, its HS6 all-partner rate,
*          its HS4 all-partner rate, its own last observed rate. The state tariff is the wt_line-weighted mean of
*          the line rates.
* Input    national_duties_hs6_partner.dta, state_tariff_lines.dta
* Read by  01_theta (regressor, price index, tariff changes); 02_beta (regressor); national sector tariff
* Mata: fillmat puts rates in an id x quarter matrix; fallback applies the rate fallbacks; linemean takes the
* weighted mean over each state-sector's lines

/*
mata:
real matrix fillmat(real scalar n, real scalar nq)
{
    real matrix M, X
    real scalar k
    M = J(n, nq, .)
    X = st_data(., ("id", "qi", "eff_rate"))
    for (k = 1; k <= rows(X); k++) M[X[k, 1], X[k, 2]] = X[k, 3]
    return(M)
}
// rate of every cell in every quarter: own rate; else HS4 x partner; else HS6 (all partners); else HS4;
// else the cell's own most recent rate (carried forward)
real matrix fallback(real matrix RC, real matrix R4C, real matrix R6, real matrix R4,
                     real colvector i4c, real colvector i6, real colvector i4)
{
    real matrix R
    real colvector col, alt, carry, m, u
    real scalar q
    R = J(rows(RC), cols(RC), .)
    carry = J(rows(RC), 1, .)
    for (q = 1; q <= cols(RC); q++) {
        col = RC[., q]
        alt = R4C[i4c, q]
        m = selectindex(col :>= .)
        if (rows(m)) col[m] = alt[m]
        alt = R6[i6, q]
        m = selectindex(col :>= .)
        if (rows(m)) col[m] = alt[m]
        alt = R4[i4, q]
        m = selectindex(col :>= .)
        if (rows(m)) col[m] = alt[m]
        m = selectindex(col :>= .)
        if (rows(m)) col[m] = carry[m]
        R[., q] = col
        u = selectindex(RC[., q] :< .)
        if (rows(u)) carry[u] = RC[u, q]
    }
    return(R)
}
// groups (sorted gid) x quarters: sum of wt x rate / sum of wt over the lines with a rate
real matrix linemean(real matrix RATE, real colvector cid, real colvector gid, real colvector wt)
{
    real matrix info, T
    real colvector r, ok
    real scalar q
    info = panelsetup(gid, 1)
    T = J(rows(info), cols(RATE), .)
    for (q = 1; q <= cols(RATE); q++) {
        r = RATE[cid, q]
        ok = (r :< .)
        r = editmissing(r, 0)
        T[., q] = panelsum(wt :* r, info) :/ panelsum(wt :* ok, info)
    }
    return(T)
}
end

*/ 

foreach by in 2017 2024 {
    * this base year's lines
    use "$PROC/state_tariff_lines.dta", clear
    keep if year == `by'
    drop year
    gen hs4 = substr(hs6, 1, 4)
    * temp lines_base_year: this base year's lines (state, sector, HS6, partner, wt_line) -> the line mean below
    tempfile lines_base_year
    save `lines_base_year'
    * cells (HS6 x partner) and their HS4 x partner, HS6 and HS4 ids
    keep hs6 hs4 cty_code
    duplicates drop
    sort hs6 cty_code
    gen long cid = _n
    egen long h4c = group(hs4 cty_code)
    egen long h6 = group(hs6)
    egen long h4 = group(hs4)
    local C = _N
    * temp rate_cells: each HS6 x partner cell with its id at every fallback level -> rate matrices
    tempfile rate_cells
    save `rate_cells'
    * national rates with a quarter index
    use "$PROC/national_duties_hs6_partner.dta", clear
    preserve
    keep q
    duplicates drop
    sort q
    gen int qi = _n
    local NQ = _N
    * temp quarter_index: quarter q -> column qi of the Mata rate matrices
    tempfile quarter_index
    save `quarter_index'
    restore
    merge m:1 q using `quarter_index', nogen
    gen str4 hs4 = substr(hs6, 1, 4)
    * temp natl_duties_qi: national duties with qi and HS4 -> the four rate tables
    tempfile natl_duties_qi
    save `natl_duties_qi'
    * the four rate tables as id x quarter matrices (Mata): cell, HS4 x partner, HS6, HS4
    use `natl_duties_qi', clear
    merge m:1 hs6 cty_code using `rate_cells', keep(match) nogen keepusing(cid)
    gen double eff_rate = duties_usd / customs_value_usd
    rename cid id
    mata: RC = fillmat(`C', `NQ')
    foreach lev in h4c h6 h4 {
        use `rate_cells', clear
        if "`lev'" == "h4c" local k "hs4 cty_code"
        if "`lev'" == "h6"  local k "hs6"
        if "`lev'" == "h4"  local k "hs4"
        keep `k' `lev'
        duplicates drop
        local n = _N
        * temp level_ids: ids of this fallback level -> attached to the pooled duties
        tempfile level_ids
        save `level_ids'
        use `natl_duties_qi', clear
        collapse (sum) customs_value_usd duties_usd, by(qi `k')
        merge m:1 `k' using `level_ids', keep(match) nogen
        gen double eff_rate = duties_usd / customs_value_usd
        rename `lev' id
        mata: R_`lev' = fillmat(`n', `NQ')
    }
    * every cell's rate in every quarter, with the fallbacks applied
    use `rate_cells', clear
    mata: RATE = fallback(RC, R_h4c, R_h6, R_h4, st_data(., "h4c"), st_data(., "h6"), st_data(., "h4"))
    mata: mata drop RC R_h4c R_h6 R_h4
    * state x sector tariff: wt_line-weighted mean over the base-year lines with a rate in the quarter
    use `lines_base_year', clear
    merge m:1 hs6 cty_code using `rate_cells', keep(match) nogen keepusing(cid)
    egen long gid = group(state_abbr bea_code)
    sort gid
    mata: T = linemean(RATE, st_data(., "cid"), st_data(., "gid"), st_data(., "wt_line"))
    mata: mata drop RATE
    * write the Mata result T (state-sector x quarter) back to Stata, one row per state-sector-quarter
    keep gid state_abbr bea_code
    duplicates drop
    sort gid
    expand `NQ'
    bysort gid: gen int qi = _n
    sort gid qi
    gen double tariff_`by'lines = .
    mata: st_store(., "tariff_`by'lines", vec(T'))
    mata: mata drop T
    merge m:1 qi using `quarter_index', keep(match) nogen
    keep if inrange(q, 20151, 20262) & !missing(tariff_`by'lines)
    keep state_abbr bea_code q tariff_`by'lines
    * temp state_tariff_`by': the state tariff on this base year's lines -> merged into state_tariff.dta below
    tempfile state_tariff_`by'
    save `state_tariff_`by''
    di as txt "  state tariff on `by' lines done"
}
use `state_tariff_2017', clear

merge 1:1 state_abbr bea_code q using `state_tariff_2024', nogen
* save state_tariff.dta: tariff_2017lines, tariff_2024lines by state x sector x quarter -> 01_theta, 02_beta, national sector tariff
save "$PROC/state_tariff.dta", replace

* GOOD - SM 

* ============================================================================ national sector tariff
* Output   national_sector_tariff.dta: one row per sector x quarter
*            tariff_2017lines, tariff_2024lines   import-weighted mean of the state tariffs in the sector (fraction)
* Input    state_tariff.dta, state_imports_by_sector.dta
* Read by  01_theta (a state with no base-year imports in a sector takes this tariff's change); 06_fit (figure)
use "$PROC/state_tariff.dta", clear
merge m:1 state_abbr bea_code using "$PROC/state_imports_by_sector.dta", keep(master match) nogen
* import-weighted mean over the states that have both a tariff and base-year imports in the sector
foreach by in 2017 2024 {
    gen double tariff_x_imp`by' = tariff_`by'lines * imports_`by' if !missing(tariff_`by'lines) & !missing(imports_`by')
    gen double imp_with_tariff`by' = imports_`by' if !missing(tariff_`by'lines) & !missing(imports_`by')
}
collapse (sum) tariff_x_imp* imp_with_tariff*, by(bea_code q)
foreach by in 2017 2024 {
    gen double tariff_`by'lines = tariff_x_imp`by' / imp_with_tariff`by'
}
keep bea_code q tariff_2017lines tariff_2024lines
* save national_sector_tariff.dta: import-weighted national tariff by sector x quarter -> 01_theta, 06_fit
save "$PROC/national_sector_tariff.dta", replace



* ##################################################################################################################
* VALUE ADDED, EMPLOYMENT AND INPUT-OUTPUT STRUCTURE  (paper: Data / Value added, employment and input-output)
* ##################################################################################################################

* ============================================================================ national value added
* Output   national_value_added.dta: one row per sector x quarter
*            va_nominal_musd    national value added, current $ millions, SAAR [VA_iq]
*            ln_va_nominal      ln of va_nominal_musd
*            ln_va_real         ln of value added in chained 2017 $
*            d4_ln_va_nominal, d4_ln_va_real   four-quarter (year-over-year) changes of the two
* Input    data/raw/bea_gdp/va_quarterly.csv, rva_quarterly.csv
* Read by  state GDP; 02_beta (the value-added outcome)
import delimited using "$RAW/bea_gdp/va_quarterly.csv", clear stringcols(1) varnames(1) asdouble
gen int q = year*10 + quarter
rename va va_nominal_musd
keep bea_code q va_nominal_musd
* temp va_nominal: nominal value added by sector x quarter -> merged with real value added
tempfile va_nominal
save `va_nominal'
import delimited using "$RAW/bea_gdp/rva_quarterly.csv", clear stringcols(1) varnames(1) asdouble
gen int q = year*10 + quarter
rename rva va_real_musd
keep bea_code q va_real_musd
merge 1:1 bea_code q using `va_nominal', nogen
gen double ln_va_nominal = ln(va_nominal_musd)
gen double ln_va_real = ln(va_real_musd)
* year-over-year (four-quarter) differences within each sector
egen long cellid = group(bea_code)
gen int tq = yq(floor(q/10), mod(q,10))
xtset cellid tq
gen double d4_ln_va_nominal = ln_va_nominal - L4.ln_va_nominal
gen double d4_ln_va_real = ln_va_real - L4.ln_va_real
xtset, clear
drop cellid tq
keep bea_code q va_nominal_musd ln_va_nominal ln_va_real d4_ln_va_nominal d4_ln_va_real
* save national_value_added.dta: national value added by sector x quarter -> state GDP, 02_beta
save "$PROC/national_value_added.dta", replace

* GOOD -SM 

** import and clean annual QCEW. use NAICS --> NIPA crosswalk (limited to goods)
** Feeds into state level industry weights
* ============================================================================ QCEW annual cells
* Output   qcew_annual_cells.dta: one row per state x NAICS code x year, 2014-2025, private ownership
*            employment     annual average employment
*            wages          total annual wages as published ($; missing if suppressed)
*            supp           1 = the cell is suppressed
*            wages_filled   wages with suppressed cells filled
*            wage_fill      how: 0 published, 1 residual from the parent, 2 own previous years, 3 national average
* Input    data/raw/qcew/{year}a_{fips}000.csv
* Read by  state wage shares; employment (annual); component wages
* Rows kept: the private (own_code 5) rows of the goods NAICS hierarchy: the 2-digit sectors 11, 21 and 31-33
* (agglvl 54), their 3-digit industries (agglvl 55, all of them, goods or not, so the sums below are complete), and
* the 4-digit industries of 336 (agglvl 56), the only goods cells below 3 digits
tempfile qcew_annual_raw
local first 1
forvalues y = 2014/2025 {
    foreach f of local FIPS {
        cap confirm file "$RAW/qcew/`y'a_`f'000.csv"
        if _rc continue
        qui import delimited using "$RAW/qcew/`y'a_`f'000.csv", clear stringcols(_all) varnames(1) asdouble
        qui keep own_code industry_code agglvl_code disclosure_code annual_avg_emplvl total_annual_wages
        qui keep if own_code == "5"
        qui keep if (agglvl_code == "54" & inlist(industry_code, "11", "21", "31-33")) ///
                  | (agglvl_code == "55" & inlist(substr(industry_code, 1, 2), "11", "21", "31", "32", "33")) ///
                  | (agglvl_code == "56" & substr(industry_code, 1, 3) == "336")
        qui gen fips = "`f'"
        qui gen int year = `y'
        * temp qcew_annual_raw: each state-year's QCEW rows, appended
        if `first' qui save `qcew_annual_raw'
        else {
            qui append using `qcew_annual_raw'
            qui save `qcew_annual_raw', replace
        }
        local first 0
    }
    di as txt "  QCEW annual `y' read"
}
use `qcew_annual_raw', clear
merge m:1 fips using `ref_states', keep(match) nogen keepusing(state_abbr)
destring annual_avg_emplvl total_annual_wages, gen(employment wages) force
gen byte supp = trim(disclosure_code) == "N"
replace wages = . if supp                            // suppressed cells are published as zero
keep state_abbr year own_code industry_code agglvl_code employment wages supp

* ---- suppressed wages, filled cell by cell (state x NAICS code x year), before any crosswalk to BEA sectors
** Suppression fix: (NAICS 3 - sum of published NAICS 4) / n(suppressed NAICS 4)
* wages_filled = published wages, or for a suppressed cell (wage_fill):
*   1  residual: (parent wages - sum of its published children) / number of its suppressed children, the same
*      amount to each suppressed child. Parents: 11, 21, 31-33 for the 3-digit industries; 336 (published, or
*      filled this way from 31-33) for its 4-digit industries;
*   2  where the parent is suppressed too, previous years: the cell's last published wages, grown from that year at
*      the NAICS code's national rate (total wages of the code over the states published in both years);
*   3  no earlier published year either: the national average, the mean wages of the NAICS code-year over the states
*      that publish it.
* parent of each 3- and 4-digit row
gen str5 parent = ""
replace parent = "11"    if agglvl_code == "55" & substr(industry_code, 1, 2) == "11"
replace parent = "21"    if agglvl_code == "55" & substr(industry_code, 1, 2) == "21"
replace parent = "31-33" if agglvl_code == "55" & inlist(substr(industry_code, 1, 2), "31", "32", "33")
replace parent = "336"   if agglvl_code == "56"

* -- fills 2 and 3 (prelim), used where the residual is not available (the parent is suppressed)
* 2. previous years: last published year (y0) and wages (w0) of each cell
egen long cellid = group(state_abbr own_code industry_code)
sort cellid year
by cellid: gen int y0 = year if !supp
by cellid: replace y0 = y0[_n-1] if missing(y0) & _n > 1
by cellid: gen double w0 = wages if !supp
by cellid: replace w0 = w0[_n-1] if missing(w0) & _n > 1
*    national growth of the NAICS code from y0 to the suppressed year, over states published in both years
preserve
keep if !supp
keep state_abbr own_code industry_code year wages
* temp wages_published: published wages by state x code x year -> national growth for fill 2
tempfile wages_published
save `wages_published'
restore
preserve
keep if supp & !missing(y0)
keep own_code industry_code y0 year
duplicates drop
* temp suppressed_pairs: (code, last published year, suppressed year) -> growth over each pair
tempfile suppressed_pairs
save `suppressed_pairs'
use `wages_published', clear
rename (year wages) (y0 pub0)
joinby own_code industry_code y0 using `suppressed_pairs'                  // each state's wages in y0, for every pair
merge m:1 state_abbr own_code industry_code year using `wages_published', keep(match) nogen   // ... and in the later year
collapse (sum) pub0 pub1=wages, by(own_code industry_code y0 year)
gen double growth = pub1 / pub0
keep own_code industry_code y0 year growth
* temp natl_wage_growth: national growth of each code between the pair's years -> fill 2
tempfile natl_wage_growth
save `natl_wage_growth'
restore
merge m:1 own_code industry_code y0 year using `natl_wage_growth', keep(master match) nogen
gen double prelim = w0 * growth if supp & !missing(w0) & !missing(growth)
gen byte pfill = 2 if !missing(prelim)
* 3. national average
bysort own_code industry_code year: egen double wnat = mean(cond(supp, ., wages))
replace pfill = 3 if supp & missing(pfill)
replace prelim = wnat if pfill == 3
replace prelim = 0 if supp & missing(prelim)                    // a code no state publishes

* -- fill 1, the residual, top-down: 3-digit industries from their 2-digit sector, then 336's 4-digit industries
gen double wages_filled = wages if !supp
gen byte wage_fill = 0 if !supp
foreach lev in 55 56 {
    * parent wages (for 336: published, or filled from 31-33 in the first pass)
    preserve
    if "`lev'" == "55" keep if agglvl_code == "54"
    else keep if industry_code == "336"
    keep state_abbr year industry_code wages_filled
    rename (industry_code wages_filled) (parent wpar)
    * temp parent_wages: wages of each parent (2-digit sector or 336) -> residual fill 1
    tempfile parent_wages
    save `parent_wages'
    restore
    merge m:1 state_abbr year parent using `parent_wages', keep(master match) nogen
    gen byte kid = agglvl_code == "`lev'"
    bysort state_abbr year parent: egen double pubkids = total(cond(kid & !supp, wages, 0))
    bysort state_abbr year parent: egen double nsupp = total(kid & supp)
    gen double resid = max(wpar - pubkids, 0) if kid & supp & !missing(wpar)
    replace wages_filled = resid / nsupp if !missing(resid)
    replace wage_fill = 1 if !missing(resid)
    drop wpar kid pubkids nsupp resid
}
* -- fills 2 and 3 where the parent was suppressed
replace wage_fill = pfill if supp & missing(wage_fill)
replace wages_filled = prelim if inlist(wage_fill, 2, 3)
drop cellid y0 w0 growth wnat prelim pfill parent
* keep the goods cells of the crosswalk
merge m:1 own_code industry_code using `ref_cell_keys', keep(match) nogen
tab wage_fill
* save qcew_annual_cells.dta: wages (filled) and employment by state x NAICS cell x year -> wage shares, employment, component wages
save "$PROC/qcew_annual_cells.dta", replace

* GOOD -SM 



** Find state level wage shares for each industry. This will eventually help us weight
** national GDP data to the state level
* ============================================================================ state wage shares (wage_sh)
* Output   state_wage_shares.dta: one row per state x sector x year
*            wages      the state's wages in the sector ($, suppression filled)
*            wage_sh    the state's share of national sector wages
*            any_supp   1 = at least one of the sector's NAICS cells was filled
* Input    qcew_annual_cells.dta
* Read by  state GDP; export intensity; 02_beta (wage-share outcome, robustness)
use "$PROC/qcew_annual_cells.dta", clear
* NAICS cells -> sector, then the state's share of the national sector total
merge m:1 own_code industry_code using `ref_sector_cells', keep(match) nogen
collapse (sum) wages=wages_filled (max) any_supp=supp, by(state_abbr bea_code year)
bysort bea_code year: egen double tot = total(wages)
gen double wage_sh = wages / tot
keep state_abbr bea_code year wages any_supp wage_sh
* save state_wage_shares.dta: wage_sh by state x sector x year -> state GDP, export intensity, 02_beta
save "$PROC/state_wage_shares.dta", replace

* GOOD - SM  

* ============================================================================ state GDP
* Output   state_gdp.dta: one row per state x sector x quarter, $Q0-$Q1
*            gdp_musd   state sector value added = national value added x the state's previous-year wage share
*                       ($ millions, SAAR) [Y_si in the import share]
*            ln_gdp     ln of gdp_musd
* Input    national_value_added.dta, state_wage_shares.dta
* Read by  01_theta (Y = base-year mean gdp_musd, in the import share I/(I+Y) and in wt_theta); 02_beta (sample)
use "$PROC/national_value_added.dta", clear
keep bea_code q va_nominal_musd
gen int year = floor(q/10) - 1                       // previous year's wage shares
joinby bea_code year using "$PROC/state_wage_shares.dta"
keep if wage_sh > 0
replace year = floor(q/10)
gen double gdp_musd = va_nominal_musd * wage_sh * 1e3
gen double ln_gdp = ln(gdp_musd)
keep state_abbr bea_code q gdp_musd ln_gdp va_nominal_musd wage_sh
* save state_gdp.dta: gdp_musd by state x sector x quarter -> 01_theta, 02_beta
save "$PROC/state_gdp.dta", replace

* >>> ADDED FOR BETA ============================================================ lagged value added (wt_va)
* Output   value_added_lagged.dta: one row per state x sector x year
*            wt_va   the state-sector's value added in the previous year: mean of gdp_musd over that year's four
*                    quarters ($ millions, SAAR); beta's regression weight
* Input    state_gdp.dta
* Read by  02_beta (weight wt_beta)
use "$PROC/state_gdp.dta", clear
gen int year = floor(q/10) + 1                       // year y gets year y-1's value added
collapse (mean) wt_va=gdp_musd, by(state_abbr bea_code year)
keep if wt_va > 0 & !missing(wt_va)
* save value_added_lagged.dta: wt_va by state x sector x year -> 02_beta
save "$PROC/value_added_lagged.dta", replace
* <<< END ADDED FOR BETA

* GOOD - SM  

* ============================================================================ QCEW quarterly cells
* Output   qcew_quarterly_cells.dta: one row per state x NAICS component x quarter, 2015Q1-$Q1, private ownership
*            month1-3_emplvl              employment in each month of the quarter
*            oty_month1-3_emplvl_chg      published change from the same month a year earlier
*            disclosure_code              "N" = suppressed
*          naics4_universe.dta: naics4, the private NAICS-4 goods industries that appear in QCEW (used to collapse
*            the input-output table)
* Input    data/raw/qcew/{year}q{quarter}_{fips}000.csv
* Read by  employment; input-output
cap confirm file "$PROC/qcew_quarterly_cells.dta"
local have_q = (_rc == 0)
cap confirm file "$PROC/naics4_universe.dta"
local have_q = `have_q' & (_rc == 0)
if !`have_q' | "$REBUILD" == "1" {
tempfile qcew_quarterly_raw naics4_seen
local first 1
forvalues y = 2015/2026 {
    forvalues k = 1/4 {
        if `y'*10 + `k' > 20262 continue
        foreach f of local FIPS {
            cap confirm file "$RAW/qcew/`y'q`k'_`f'000.csv"
            if _rc continue
            qui import delimited using "$RAW/qcew/`y'q`k'_`f'000.csv", clear stringcols(_all) varnames(1) asdouble
            qui keep if own_code == "5"
            * >>> ADDED FOR BETA: quarterly wages and their over-the-year change (for state_quarterly_wage_shares).
            * >>> An existing qcew_quarterly_cells.dta lacks them: run this file once with global REBUILD 1.
            qui keep own_code industry_code agglvl_code disclosure_code month1_emplvl month2_emplvl month3_emplvl ///
                oty_month1_emplvl_chg oty_month2_emplvl_chg oty_month3_emplvl_chg ///
                total_qtrly_wages oty_total_qtrly_wages_chg
            * <<< END ADDED FOR BETA
            preserve
            qui keep if agglvl_code == "56" & inlist(substr(industry_code, 1, 2), "11", "21", "31", "32", "33")
            qui keep industry_code
            * temp naics4_seen: NAICS-4 goods codes seen in any file, appended
            if `first' qui save `naics4_seen'
            else {
                qui append using `naics4_seen'
                qui duplicates drop
                qui save `naics4_seen', replace
            }
            restore
            rename industry_code component
            qui merge m:1 component using `ref_components', keep(match) nogen
            qui gen fips = "`f'"
            qui gen int q = `y'*10 + `k'
            * temp qcew_quarterly_raw: each state-quarter's component rows, appended
            if `first' qui save `qcew_quarterly_raw'
            else {
                qui append using `qcew_quarterly_raw'
                qui save `qcew_quarterly_raw', replace
            }
            local first 0
        }
        di as txt "  QCEW `y'Q`k' read"
    }
}
use `naics4_seen', clear
rename industry_code naics4
duplicates drop
* save naics4_universe.dta: the NAICS-4 goods industries in QCEW -> input-output
save "$PROC/naics4_universe.dta", replace
use `qcew_quarterly_raw', clear
merge m:1 fips using `ref_states', keep(match) nogen keepusing(state_abbr)
drop fips
* save qcew_quarterly_cells.dta: monthly employment by state x component x quarter -> employment
save "$PROC/qcew_quarterly_cells.dta", replace
}

* GOOD -SM 

* ============================================================================ employment
* Output   employment_quarterly.dta: one row per state x sector x quarter
*            employment            private employment, mean of the three months, summed over the sector's NAICS
*                                  components [E_siq]
*            employment_year_ago   the same a year earlier, from the same file (level minus the published
*                                  over-the-year change), so NAICS revisions between vintages do not enter
*          employment_annual.dta: one row per state x sector x year
*            employment   annual average employment; supp = 1 if a component was suppressed
* How      A sector-quarter with any suppressed component is dropped.
* Input    qcew_quarterly_cells.dta, qcew_annual_cells.dta
* Read by  state employment shares; lagged employment; 05_eta (outcome); 06_fit, 08_reduced (base-year employment)
use "$PROC/qcew_quarterly_cells.dta", clear
* e1-e3 = monthly levels; p1-p3 = year-ago levels (level - published over-the-year change)
forvalues k = 1/3 {
    destring month`k'_emplvl oty_month`k'_emplvl_chg, gen(e`k' c`k') force
    gen double p`k' = e`k' - c`k'
}
egen double employment = rowmean(e1 e2 e3)
egen double employment_year_ago = rowmean(p1 p2 p3)
gen byte supp = strtrim(disclosure_code) == "N" | missing(employment)
collapse (sum) employment employment_year_ago (max) supp, by(state_abbr bea_code q)
keep if !supp & employment > 0
drop supp
* save employment_quarterly.dta: employment by state x sector x quarter -> employment shares, 05_eta
save "$PROC/employment_quarterly.dta", replace

* annual employment by state x sector
use "$PROC/qcew_annual_cells.dta", clear
keep if own_code == "5"
rename industry_code component
merge m:1 component using `ref_components', keep(match) nogen
collapse (sum) employment (max) supp, by(state_abbr bea_code year)
* save employment_annual.dta: employment by state x sector x year -> lagged employment, 06_fit, 08_reduced
save "$PROC/employment_annual.dta", replace

* GOOD- SM 

* ============================================================================ state employment shares (emp_sh)
* Output   state_employment_shares.dta: one row per state x sector x quarter
*            emp_sh            the state's share of national sector employment [x_siq]
*            emp_sh_year_ago   the same share a year earlier, from the year-ago levels of the same file
* Input    employment_quarterly.dta
* Read by  02_beta: state value added Y = national VA x emp_sh, so d4 ln Y = d4 ln VA + ln emp_sh - ln emp_sh_year_ago
use "$PROC/employment_quarterly.dta", clear
bysort bea_code q: egen double tot = total(employment)
bysort bea_code q: egen double tot_ya = total(employment_year_ago)
gen double emp_sh = employment / tot
gen double emp_sh_year_ago = employment_year_ago / tot_ya
keep if emp_sh > 0 & emp_sh_year_ago > 0
keep state_abbr bea_code q emp_sh emp_sh_year_ago
* save state_employment_shares.dta: emp_sh by state x sector x quarter -> 02_beta
save "$PROC/state_employment_shares.dta", replace

* >>> ADDED FOR BETA ============================================================ state quarterly wage shares (qwage_sh)
* Output   state_quarterly_wage_shares.dta: one row per state x sector x quarter
*            qwage_sh            the state's share of national sector wages paid in the quarter (QCEW)
*            qwage_sh_year_ago   the same share a year earlier, from the year-ago levels of the same file
* How      Built like emp_sh: wages of the sector's NAICS components summed by state; the year-ago level is the
*          level minus the published over-the-year change; a sector-quarter with any suppressed component is
*          dropped (no filling).
* Input    qcew_quarterly_cells.dta (needs total_qtrly_wages, oty_total_qtrly_wages_chg: see the QCEW read)
* Read by  02_beta: the main outcome, d4 ln Y = d4 ln VA + ln qwage_sh - ln qwage_sh_year_ago
use "$PROC/qcew_quarterly_cells.dta", clear
destring total_qtrly_wages oty_total_qtrly_wages_chg, gen(wq cq) force
gen double wages_q = wq
gen double wages_q_year_ago = wq - cq
gen byte supp = strtrim(disclosure_code) == "N" | missing(wages_q) | missing(wages_q_year_ago)
collapse (sum) wages_q wages_q_year_ago (max) supp, by(state_abbr bea_code q)
keep if !supp & wages_q > 0
bysort bea_code q: egen double tot = total(wages_q)
bysort bea_code q: egen double tot_ya = total(wages_q_year_ago)
gen double qwage_sh = wages_q / tot
gen double qwage_sh_year_ago = wages_q_year_ago / tot_ya
keep if qwage_sh > 0 & qwage_sh_year_ago > 0
keep state_abbr bea_code q qwage_sh qwage_sh_year_ago
* save state_quarterly_wage_shares.dta: qwage_sh by state x sector x quarter -> 02_beta
save "$PROC/state_quarterly_wage_shares.dta", replace
* <<< END ADDED FOR BETA

* GOOD- SM 

* ============================================================================ lagged employment (wt_emp)
* Output   employment_lagged.dta: one row per state x sector x year
*            wt_emp   the state-sector's annual employment in the previous year (regression weight)
* Input    employment_annual.dta
* Read by  05_eta (weight; a cell without it uses its current employment), and through the eta panel 08_reduced,
*          10_net
use "$PROC/employment_annual.dta", clear
replace year = year + 1                              // year y gets year y-1's employment
rename employment wt_emp
keep state_abbr bea_code year wt_emp
* save employment_lagged.dta: wt_emp by state x sector x year -> 05_eta
save "$PROC/employment_lagged.dta", replace

* GOOD- SM 

* ============================================================================ input-output (2017 Use table)
* Output   io_sector_ratios.dta: one row per sector
*            intermediate_inputs   intermediate inputs bought by the sector ($ millions)
*            value_added           the sector's value added ($ millions)
*            inputs_per_va         intermediate_inputs / value_added [II_i / VA_i]
*            exports_per_output    exports / gross output of the sector's commodities
*          io_input_shares.dta: one row per sector (buyer) x input sector (seller)
*            input_sector   the goods sector supplying the input [g]
*            input_sh       the buyer's purchases from input_sector / its intermediate inputs [a_gi]
* Input    data/raw/bea_io/use_2017_detail.csv; naics4_universe.dta
* Read by  01_theta (fitted input cost: input_sh, inputs_per_va); 10_net (inputs_per_va); energy control
*          (input_sh); export intensity (exports_per_output)
* A detail code (row or column) whose first four digits are a NAICS-4 goods industry of the universe maps to it;
* another goods detail code maps to every universe industry with the same first three digits not claimed by a
* direct match (a column mapped to several industries counts in full for each). Users and commodity groups are then
* put in sectors (a group by its first code).
import delimited using "$RAW/bea_io/use_2017_detail.csv", clear stringcols(_all) varnames(nonames) asdouble
gen long r = _n
* column codes from rows 5-6 (labels, codes); two unlabelled totals are named from their labels
preserve
keep if r == 5 | r == 6
reshape long v, i(r) j(col)
gen key = cond(r == 5, "label", "code")
drop r
reshape wide v, i(col) j(key) string
rename (vcode vlabel) (code label)
replace code = strtrim(code)
replace code = "T007" if code == "" & strtrim(label) == "Total Commodity Output"
replace code = "T019" if code == "" & strtrim(label) == "Total Final Uses (GDP)"
keep col code
* temp io_column_codes: Use-table column number -> commodity / user code -> attached to each cell
tempfile io_column_codes
save `io_column_codes'
restore
keep if r >= 7
rename v1 row
replace row = strtrim(row)
drop v2
reshape long v, i(r) j(col)
destring v, gen(val) force
replace val = 0 if missing(val)
drop v
merge m:1 col using `io_column_codes', keep(match) nogen
drop if col <= 2
* temp io_cells: the Use table long (row code x column code x value) -> everything below
tempfile io_cells
save `io_cells'

* detail code -> NAICS-4 users of the universe
cap program drop detail_map
program define detail_map
    * in memory: variable code (unique). out: code naics4 (one row per mapped industry)
    args uni
    keep if inlist(substr(code, 1, 2), "11", "21", "31", "32", "33") & ustrregexm(substr(code, 1, 3), "^[0-9]{3}$")
    gen naics4 = substr(code, 1, 4)
    merge m:1 naics4 using `uni', keep(master match)
    gen byte direct = _merge == 3
    drop _merge
    * temp codes_all: goods codes with a direct-match flag
    tempfile codes_all codes_direct
    save `codes_all'
    keep if direct
    keep code naics4
    * temp codes_direct: codes whose first four digits are a universe industry
    save `codes_direct'
    use `uni', clear
    merge 1:m naics4 using `codes_direct', keep(master) nogen
    gen n3 = substr(naics4, 1, 3)
    keep naics4 n3
    * temp naics4_unclaimed: universe industries no code matches directly -> targets of the 3-digit codes
    tempfile naics4_unclaimed
    save `naics4_unclaimed'
    use `codes_all', clear
    keep if !direct
    keep code
    gen n3 = substr(code, 1, 3)
    joinby n3 using `naics4_unclaimed'
    keep code naics4
    append using `codes_direct'
end

use "$PROC/naics4_universe.dta", clear
* temp naics4_list: the NAICS-4 goods universe -> detail_map
tempfile naics4_list
save `naics4_list'
use `io_cells', clear
keep code
duplicates drop
detail_map `naics4_list'
rename code ccode
recast str55 ccode 
* temp io_column_map: column code -> its NAICS-4 user(s)
tempfile io_column_map
save `io_column_map'
use `io_cells', clear
keep row
duplicates drop
rename row code
detail_map `naics4_list'
sort code naics4
by code: gen grp = naics4 if _n == 1
by code: replace grp = grp[_n-1] + "+" + naics4 if _n > 1
by code: replace grp = grp[_N]
by code: keep if _n == 1
keep code grp
rename code row
* temp io_row_groups: row code -> commodity group (its NAICS-4 industries joined by +)
tempfile io_row_groups
save `io_row_groups'

* users: column sums by NAICS-4 user (a multi-mapped column counts for each of its industries)
use `io_cells', clear
rename code ccode
recast str55 ccode 
joinby ccode using `io_column_map'
collapse (sum) use=val, by(naics4 row)
* temp use_by_naics4: Use-table sums by NAICS-4 user x row -> user totals and flows
tempfile use_by_naics4
save `use_by_naics4'
keep if inlist(row, "T005", "T006")
gen v = cond(row == "T005", "ii", "va")
drop row
reshape wide use, i(naics4) j(v) string
rename (useii useva) (ii va)
* temp user_totals: intermediate inputs and value added by NAICS-4 user -> sector totals
tempfile user_totals
save `user_totals'
use `use_by_naics4', clear
merge m:1 row using `io_row_groups', keep(match) nogen
collapse (sum) use, by(naics4 grp)
* temp flows_naics4: purchases by NAICS-4 user x commodity group -> input shares
tempfile flows_naics4
save `flows_naics4'
* commodity groups: imports (F050), exports (F040), output (T007)
use `io_cells', clear
keep if substr(code, 1, 4) == "F050" | substr(code, 1, 4) == "F040" | code == "T007"
merge m:1 row using `io_row_groups', keep(match) nogen
gen v = cond(substr(code, 1, 4) == "F050", "M", cond(substr(code, 1, 4) == "F040", "X", "Y"))
collapse (sum) val, by(grp v)
reshape wide val, i(grp) j(v) string
rename (valM valX valY) (M X Y)
replace M = -M
* temp commodity_totals: imports, exports, output by commodity group -> exports_per_output
tempfile commodity_totals
save `commodity_totals'

* sectors: user sector of a NAICS-4 code, commodity sector of a group (its first code)
cap program drop to_sector
program define to_sector
    args var out cm
    gen p = `var'
    merge m:1 p using `cm', keep(master match) nogen
    rename bea_code `out'_4
    replace p = substr(`var', 1, 3)
    merge m:1 p using `cm', keep(master match) nogen
    gen `out' = cond(`out'_4 != "", `out'_4, bea_code)
    drop `out'_4 bea_code p
end
use `user_totals', clear
to_sector naics4 bea `ref_component_prefix'
keep if bea != ""
* user sectors: intermediate inputs (T005) and value added (T006)
collapse (sum) ii va, by(bea)
gen double iiva = ii / va
* temp user_sector_totals: intermediate inputs and value added by sector -> io_sector_ratios
tempfile user_sector_totals
save `user_sector_totals'
use `commodity_totals', clear
gen first = substr(grp, 1, strpos(grp + "+", "+") - 1)
to_sector first g `ref_component_prefix'
keep if g != ""
* commodity sectors: exports / output
collapse (sum) X Y, by(g)
gen double xy_io = X / Y
rename g bea
keep bea xy_io
merge 1:1 bea using `user_sector_totals', nogen
rename bea bea_code
rename (ii va iiva xy_io) (intermediate_inputs value_added inputs_per_va exports_per_output)
* save io_sector_ratios.dta: inputs_per_va, exports_per_output by sector -> 01_theta, 10_net, export intensity
save "$PROC/io_sector_ratios.dta", replace
use `flows_naics4', clear
to_sector naics4 bea `ref_component_prefix'
gen first = substr(grp, 1, strpos(grp + "+", "+") - 1)
to_sector first g `ref_component_prefix'
keep if bea != "" & g != ""
* input shares: buyer sector x seller sector flow / the buyer's intermediate inputs
collapse (sum) flow=use, by(bea g)
rename bea bea_code
merge m:1 bea_code using "$PROC/io_sector_ratios.dta", keep(match) nogen keepusing(intermediate_inputs)
gen double input_sh = flow / intermediate_inputs
rename g input_sector
keep bea_code input_sector input_sh
* save io_input_shares.dta: input_sh by sector x input sector -> 01_theta, energy control
save "$PROC/io_input_shares.dta", replace

* FINE - SM 

* ##################################################################################################################
* PRICES  (paper: Methodology / price index and energy control; appendix: price indexes, energy control)
* ##################################################################################################################

* ============================================================================ component prices (MXP, PPI)
* Output   component_prices.dta: one row per NAICS component x index type x quarter
*            index_type   "mxp" (BLS import price index by NAICS) or "ppi" (producer price index)
*            ln_price     ln of the quarterly index relative to its first quarter
* How      Only series that cover 2014Q1-$Q1 are kept.
* Input    data/raw/bls_prices/prices_monthly.csv, ei_series.csv (list of MXP series)
* Read by  01_theta (the all-in price index, components weighted by mix_sh)
* Component -> series: MXP = unadjusted import-by-NAICS series (index IZ), the last listed per NAICS code;
* PPI = PCU{n}--{n}-- (farm products: WPU01 crops, WPU013 livestock)
import delimited using "$RAW/bls_prices/prices_monthly.csv", clear stringcols(1) varnames(1) asdouble
gen int q = year*10 + floor((month-1)/3) + 1
collapse (mean) v=value, by(series_id q)
bysort series_id (q): gen double ln_price = ln(v / v[1])
bysort series_id: egen int qmin = min(q)
bysort series_id: egen int qmax = max(q)
keep if qmin <= 20141 & qmax >= 20262
keep series_id q ln_price
* temp price_series: ln price by BLS series x quarter -> matched to components
tempfile price_series
save `price_series'
import delimited using "$RAW/bls_prices/ei_series.csv", clear stringcols(_all) varnames(1) asdouble
keep if index_code == "IZ" & seasonal == "U"
gen component = ustrregexs(1) if ustrregexm(substr(series_id, 6, .), "^([0-9]+)")
gen long ord = _n
bysort component (ord): keep if _n == _N
merge 1:m component using `ref_components', keep(match) nogen
keep component series_id
gen index_type = "mxp"
* temp mxp_series: component -> MXP series id -> appended to the PPI list
tempfile mxp_series
save `mxp_series'
use `ref_components', clear
gen series_id = "PCU" + substr(component + "------", 1, 6) + substr(component + "------", 1, 6)
replace series_id = "WPU01" if component == "111"
replace series_id = "WPU013" if component == "112"
gen index_type = "ppi"
keep component series_id index_type
append using `mxp_series'
joinby series_id using `price_series'
keep component index_type q ln_price

* save component_prices.dta: ln_price by component x index type x quarter -> 01_theta
save "$PROC/component_prices.dta", replace

* GOOD - SM

* ============================================================================ component wages
* Output   component_wages.dta: one row per state x NAICS component x base year (2017, 2024)
*            wages   the component's wages in the state ($, suppression filled; 0 if not reported)
* Input    qcew_annual_cells.dta
* Read by  01_theta, which forms mix_sh = the component's share of the state-sector's wages among the components
*          with a price series that quarter (formed there because which components have a series varies)
use "$PROC/qcew_annual_cells.dta", clear
keep if own_code == "5" & inlist(year, 2017, 2024)
rename industry_code component
merge m:1 component using `ref_components', keep(match) nogen
keep state_abbr year bea_code component wages_filled
rename wages_filled wages
* temp component_wages_reported: reported component wages -> merged onto the full grid
tempfile component_wages_reported
save `component_wages_reported'
* full state x component x base-year grid; 0 wages where the state does not report the component
use `ref_states', clear
keep state_abbr
cross using `ref_components'
expand 2
bysort state_abbr component: gen int year = cond(_n == 1, 2017, 2024)
merge 1:1 state_abbr year component using `component_wages_reported', keep(master match) nogen keepusing(wages)
replace wages = 0 if missing(wages)
keep state_abbr year bea_code component wages
* save component_wages.dta: wages by state x component x base year -> 01_theta
save "$PROC/component_wages.dta", replace

* GOOD - SM 

* ============================================================================ energy control
* Output   energy_control.dta: one row per sector x quarter
*            energy   sum over g in {211 oil and gas, 324 petroleum products} of input_sh(g, sector) x the
*                     four-quarter change in g's national log PPI [E_iq]; absorbs oil-price swings
* Input    data/raw/bls_prices/prices_monthly.csv (PCU211---211---, PCU324---324---), io_input_shares.dta
* Read by  01_theta, 02_beta (control)
import delimited using "$RAW/bls_prices/prices_monthly.csv", clear stringcols(1) varnames(1) asdouble
keep if inlist(series_id, "PCU211---211---", "PCU324---324---")
gen int q = year*10 + floor((month-1)/3) + 1
collapse (mean) v=value, by(series_id q)
gen input_sector = substr(series_id, 4, 3)
gen double lv = ln(v)
* year-over-year (four-quarter) difference within each price series
egen long cellid = group(input_sector)
gen int tq = yq(floor(q/10), mod(q,10))
xtset cellid tq
gen double d4_lv = lv - L4.lv
xtset, clear
drop cellid tq
keep input_sector q d4_lv
joinby input_sector using "$PROC/io_input_shares.dta"
gen double c = input_sh * d4_lv
collapse (sum) energy=c, by(bea_code q)
* save energy_control.dta: energy by sector x quarter -> 01_theta, 02_beta
save "$PROC/energy_control.dta", replace

* GOOD - SM 
