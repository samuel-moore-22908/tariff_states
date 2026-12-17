* 00a_crosswalks.do -- the crosswalks of the chain: HS10 product -> NAICS industry -> goods sector and its HS6
* version (imports); HS6 -> NAICS-4 industry (exports).
*
* Inputs: code/stata/ref/sector_titles.csv, bea71_qcew_cells.csv; data/raw/census_reference/impconcord22.csv,
*   hs10_imp_2024.csv (the HS6 shares), expconcord22.csv, hs10_exp_2024.csv (the export shares)
* Outputs (data/processed):
*   hs10_naics_sector.dta      hs10 naics bea_code: one row per HS10 code of the Census import concordance, in the
*                              concordance's order; bea_code is blank for NAICS codes outside the goods sectors
*                              (910 scrap, 930 used goods, 990 special classification)
*   hs6_sector.dta             hs6 bea_code xw_sh: xw_sh = share of the HS6 code's 2024 imports in the sector
*   hs4_sector.dta, hs2_sector.dta   the same at HS4 and HS2 (for HS6 codes with no 2024 imports)
*   hs6_naics4_export_shares.dta   hs6 naics4 xw_sh: share of the HS6 code's 2024 exports in each NAICS-4 industry

cd "C:\Users\smoor\GitHub\tariff_chain\code\stata"

do "_common.do"

* ============================================================================ NAICS -> goods sector
* The goods sectors' NAICS codes: the private (own_code 5) QCEW cells of the 23 goods sectors in BEA's 71-industry
* list. Thirty are 3-digit industries; motor vehicles (3361-3363) and other transportation equipment (3364-3366,
* 3369) are split at 4 digits. Each code belongs to exactly one sector. (BEA's own NAICS lists for the 71 industries
* give the same sector for every NAICS code in the concordance.)
import delimited using "$REF/sector_titles.csv", clear stringcols(_all) varnames(1)
keep bea_code
* temp goods_sectors: the 23 goods sectors -> filters the QCEW cell list next
tempfile goods_sectors
save `goods_sectors'
import delimited using "$REF/bea71_qcew_cells.csv", clear stringcols(_all) varnames(1)
merge m:1 bea_code using `goods_sectors', keep(match) nogen
assert own_code == "5" & sign == "1"
isid industry_code
keep bea_code industry_code
gen byte len = strlen(industry_code)
* temp sector_naics_codes: each goods sector's NAICS codes (3 or 4 digits, len) -> HS10 -> sector matching below
tempfile sector_naics_codes
save `sector_naics_codes'

* ============================================================================ HS10 -> NAICS -> sector
* HS10 -> NAICS: the Census import concordance, one 6-digit NAICS code per HS10 code. A trailing X marks a code
* Census cannot split below that level (e.g. 31135X); the X is dropped before matching.
* NAICS -> sector: the longest leading part of the NAICS code that is a goods-sector code (4 digits, then 3).
import delimited using "$RAW/census_reference/impconcord22.csv", clear stringcols(_all) varnames(1) asdouble
keep if commodity != "" & naics != ""
isid commodity
rename commodity hs10
gen n = ustrregexra(naics, "X+$", "")
gen str6 bea_code = ""
foreach L in 4 3 {
    gen str`L' industry_code = substr(n, 1, `L')
    preserve
    use `sector_naics_codes', clear
    keep if len == `L'
    keep industry_code bea_code
    rename bea_code b
    * temp naics_codes_len: the sector codes of this length -> matched to the first L digits of each NAICS code
    tempfile naics_codes_len
    save `naics_codes_len'
    restore
    merge m:1 industry_code using `naics_codes_len', keep(master match) nogen
    replace bea_code = b if bea_code == "" & b != ""
    drop b industry_code
}
keep hs10 naics bea_code
compress
* save hs10_naics_sector.dta: HS10 -> NAICS -> sector -> HS6 -> sector below
save "$PROC/hs10_naics_sector.dta", replace

* ============================================================================ HS6 -> sector
* An HS6 code holds several HS10 lines, which can be in different sectors, so HS6 -> sector is a set of shares:
* xw_sh(h,i) = share of HS6 h's 2024 imports for consumption on HS10 lines in sector i (sums to 1 over i for each h).
* HS10 codes with 2024 imports but not in the concordance take the NAICS code most common among the concordance's
* HS10 codes of their HS6 (ties: the first in concordance order). HS 98-99 and NAICS codes outside the goods sectors
* are left out, so the shares are over goods-sector imports.
use "$PROC/hs10_naics_sector.dta", clear
gen long ord = _n
gen str6 hs6 = substr(hs10, 1, 6)
preserve
keep naics bea_code
duplicates drop
isid naics
* temp naics_to_sector: NAICS code -> sector -> applied to the 2024 HS10 import lines below
tempfile naics_to_sector
save `naics_to_sector'
restore
collapse (count) n=ord (min) first=ord, by(hs6 naics)
gsort hs6 -n first
by hs6: keep if _n == 1
keep hs6 naics
rename naics naics_modal
* temp hs6_modal_naics: each HS6 code's most common NAICS code -> for 2024 HS10 codes missing from the concordance
tempfile hs6_modal_naics
save `hs6_modal_naics'
import delimited using "$RAW/census_reference/hs10_imp_2024.csv", clear stringcols(1) varnames(1) asdouble
keep if value > 0
rename commodity hs10
merge 1:1 hs10 using "$PROC/hs10_naics_sector.dta", keep(master match) nogen keepusing(naics)
gen str6 hs6 = substr(hs10, 1, 6)
merge m:1 hs6 using `hs6_modal_naics', keep(master match) nogen
replace naics = naics_modal if naics == ""
drop naics_modal
merge m:1 naics using `naics_to_sector', keep(master match) nogen
replace bea_code = "" if inlist(substr(hs6, 1, 2), "98", "99")
keep if bea_code != ""
collapse (sum) value, by(hs6 bea_code)
* temp imports_hs6_sector: 2024 imports by HS6 x sector -> the HS6, HS4 and HS2 shares below
tempfile imports_hs6_sector
save `imports_hs6_sector'

* the same shares at HS4 and HS2, for HS6 codes with no 2024 imports
foreach k in 4 2 {
    use `imports_hs6_sector', clear
    gen str`k' hs`k' = substr(hs6, 1, `k')
    collapse (sum) value, by(hs`k' bea_code)
    bysort hs`k': egen double tot = total(value)
    gen double xw_sh = value / tot
    keep hs`k' bea_code xw_sh
    * save hs4_sector.dta / hs2_sector.dta: xw_sh by HS4 (HS2) x sector -> 00b (fallback for HS6 codes not in hs6_sector)
    save "$PROC/hs`k'_sector.dta", replace
}
use `imports_hs6_sector', clear
bysort hs6: egen double tot = total(value)
gen double xw_sh = value / tot
keep hs6 bea_code xw_sh
* save hs6_sector.dta: xw_sh by HS6 x sector -> 00b (state imports by sector, state tariff lines)
save "$PROC/hs6_sector.dta", replace

* ============================================================================ HS6 -> NAICS-4, exports
* xw_sh(h,j) = share of HS6 h's 2024 exports whose HS10 (Schedule B) codes map to goods NAICS-4 industry j, through
* the Census export concordance (first row per code; codes outside 11, 21, 31-33 left out)
import delimited using "$RAW/census_reference/expconcord22.csv", clear stringcols(_all) varnames(1) asdouble
keep if commodity != "" & naics != ""
gen long ord = _n
bysort commodity (ord): keep if _n == 1
keep commodity naics
* temp export_concordance: Schedule B code -> NAICS -> applied to 2024 national exports below
tempfile export_concordance
save `export_concordance'
import delimited using "$RAW/census_reference/hs10_exp_2024.csv", clear stringcols(1) varnames(1) asdouble
keep if value > 0
merge 1:1 commodity using `export_concordance', keep(match) nogen
gen str6 hs6 = substr(commodity, 1, 6)
gen str4 naics4 = substr(naics, 1, 4)
keep if inlist(substr(naics4, 1, 2), "11", "21", "31", "32", "33")
collapse (sum) value, by(hs6 naics4)
bysort hs6: egen double tot = total(value)
gen double xw_sh = value / tot
keep hs6 naics4 xw_sh
* save hs6_naics4_export_shares.dta: xw_sh by HS6 x NAICS-4 -> 00b (state exports, retaliation exposure)
save "$PROC/hs6_naics4_export_shares.dta", replace
