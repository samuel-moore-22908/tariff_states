* _common.do -- directories, episode dates and specification switches shared by the process do-files.
* Every other step is written out in the do-file where it happens.
* Run from the repository root (master.do sets ROOT).

global ROOT "C:\Users\smoor\GitHub\tariff_chain"
global RAW  "$ROOT/data/raw"
global PROC "$ROOT/data/processed"
global TAB  "$ROOT/tables"
global FIG  "$ROOT/figures"
global REF  "$ROOT/code/stata/ref"
cap mkdir "$PROC"
cap mkdir "$TAB"
cap mkdir "$FIG"

* episodes: base years, last quarter of each window, and the split quarter (yyyyq as yyyy*10+q)
global SPLIT 20244
global Q0 20151
global Q1 20262
* ---------------------------------------------------------------------------------------------
* specification switches. The values below are the paper's main specification; the alternatives are kept so the
* robustness results can be reproduced (02_beta.do estimates the value-added alternatives in every run).
global DROP_THETA `""none""'                 // sectors excluded from theta only
global VA_REAL 0                             // beta's outcome: 0 nominal value added (main); 1 real (chained 2017 $)
global VA_SHARE "qcew"                       // state share of national VA: "qcew" the quarter's QCEW employment share (main); "wage" previous-year QCEW wage share; "qwage" the quarter's QCEW wage share
global BETA_COSTCTRL 1                       // 1 (main): beta controls for theta's fitted input cost, and the burden scales that cost by -phi; 0: no control, cost enters x1
global BETA_ENERGY 1                         // 1 (main): beta includes theta's energy-price control (nominal VA of energy-intensive sectors moves with oil prices)
global THETA_GROUPED 0                       // 1: separate theta for the THETA_METALS group; 0 (main): one pooled theta
global THETA_METALS `""331", "332""'         // theta group 'metals', used only when THETA_GROUPED is 1
global DROP_SEC `""none""'                   // sectors dropped from every estimation and the burden
global DROP_CELL `"bea_code == "331" & state_abbr == "NY""'   // New York primary metals (tariff-related gold hedging): dropped from every stage
global FOCUS_STATES "MI CA"                  // states with industry-level appendix tables

* ---------------------------------------------------------------------------------------------
* weights and shares. A share (_sh) sums to 1 within its group; a weight (wt_) is what an average or a regression
* is weighted by. Each name means one thing everywhere in the chain.
*   xw_sh      crosswalk share: share of HS code h's 2024 trade in sector i (imports) or NAICS-4 industry
*              (exports), both from 00a; splits an HS6 code across the sectors of its HS10 lines
*   wage_sh    state's share of the sector's national wages in a year (QCEW, suppression filled); turns national
*              value added into state GDP
*   mix_sh     NAICS component's share of the state-sector's base-year wages; weights the component price indexes
*              in theta's price index
*   emp_sh     state's share of the sector's national employment in a quarter (QCEW); turns national value added
*              into state value added in beta's main outcome (x in the paper)
*   qwage_sh   state's share of the sector's national wages paid in a quarter (QCEW); the same-quarter wage
*              alternative to emp_sh in beta's outcome
*   input_sh   input sector g's share of sector i's intermediate inputs (2017 Use table; a(g,i) in the paper)
*   wt_line    tariff line weight = xw_sh: each HS6 x partner line the state imported in the base year counts once
*              (simple average, not import-weighted); xw_sh only splits an HS6 code across sectors
*   wt_theta   theta regression weight: base-year state imports + GDP of the state-sector (I + Y)
*   wt_emp     eta and reduced-form regression weight: the state-sector's employment in the previous year
*   imports_2017, imports_2024   state-sector base-year imports ($): I in theta; weights the national sector tariff
*   exp_lag    state-sector exports in the previous year (03): sample filter only, not a weight
*
* Every prepared dataset and its variables are described in the block headers of 00b_data.do.

set more off
set varabbrev off
