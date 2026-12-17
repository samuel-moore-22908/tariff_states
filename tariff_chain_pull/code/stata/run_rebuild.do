* run_rebuild.do -- run one do-file with REBUILD 1 (redo the slow raw reads):  do code/stata/run_rebuild.do 00b_data
args f
clear all
global ROOT "`c(pwd)'"
global REBUILD 1
cap mkdir "$ROOT/logs"
cap log close
log using "$ROOT/logs/`f'.log", replace text
do "$ROOT/code/stata/`f'.do"
log close
