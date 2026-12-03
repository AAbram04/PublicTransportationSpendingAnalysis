#!/usr/bin/env bash

set -euo pipefail

RAW="data/raw/Operating_Expenses_by_Type_2020.csv"
RUNLOG="logs/run.log"

if [ ! -f "run_all.sh" ] || [ ! -d "scripts" ]; then
    echo "ERROR: run this from the project folder: ./run_all.sh" >&2
    exit 1
fi

mkdir -p logs
rm -f "$RUNLOG"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" | tee -a "$RUNLOG"; }
fail() { log "ERROR: $*"; log "Workflow FAILED"; exit 1; }

[ -s "$RAW" ] || fail "Raw file missing or empty: $RAW"

# Record the raw file's checksum so a reader can confirm they have the same data
if command -v sha256sum > /dev/null; then
    sum=$(sha256sum "$RAW")
else
    sum=$(shasum -a 256 "$RAW")   # macOS has shasum instead of sha256sum
fi
log "Workflow started"
log "Raw file SHA-256: ${sum%% *}"

# Run one script. Its output goes to the screen and to run.log.
# pipefail makes the pipeline fail when the script fails, not just when tee does.
run_step() {
    [ -x "$1" ] || fail "Script missing or not executable: $1"
    log "Running $1"
    "$1" 2>&1 | tee -a "$RUNLOG" || fail "$1 failed"
}

run_step ./scripts/01_inspect.sh
run_step ./scripts/02_clean.sh
run_step ./scripts/cost_per_hour.sh
run_step ./scripts/labor_analysis.sh
run_step ./scripts/questionable_compare.sh
run_step ./scripts/charts.sh
run_step ./scripts/03_analyze.sh

log "Workflow completed successfully"