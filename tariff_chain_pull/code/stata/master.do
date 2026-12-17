* master.do -- runs the tariff chain end to end. Run from the repository root:
*     "C:\Program Files\Stata18\StataMP-64.exe" /e do code/stata/master.do
* Requires reghdfe and ftools (ssc install reghdfe; ssc install ftools).
* The Python pulls (code/pull/run_pulls.py) must have been run first.

clear all
set maxvar 10000
global ROOT "`c(pwd)'"
global REBUILD 1
cap mkdir "$ROOT/logs"
foreach f in 00a_crosswalks 00b_data 01_theta 02_beta 03_psi 04_burden 05_eta 06_fit 07_figures 08_reduced 09_tables 10_net {
    cap log close
    log using "$ROOT/logs/`f'.log", replace text
    do "$ROOT/code/stata/`f'.do"
    log close
}
