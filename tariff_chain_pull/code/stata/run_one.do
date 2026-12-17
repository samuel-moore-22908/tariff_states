* run_one.do -- run one process do-file with a log:  do code/stata/run_one.do 01_beta
args f
clear all
global ROOT "`c(pwd)'"
cap mkdir "$ROOT/logs"
cap log close
log using "$ROOT/logs/`f'.log", replace text
do "$ROOT/code/stata/`f'.do"
log close
