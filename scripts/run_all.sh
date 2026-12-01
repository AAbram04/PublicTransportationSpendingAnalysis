#!/usr/bin/env bash
# Run the whole pipeline on the raw data, in order.
# Usage (from anywhere):  ./scripts/run_all.sh
# Stops at the first script that fails. Output is also saved to logs/run_all.log

# Always work from the project folder (the one that contains scripts/ and data/)
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1

RAW="data/raw/Operating_Expenses_by_Type_2020.csv"
LOG="logs/run_all.log"

# ---- Edit this list to change what runs and in what order --------------
# Format: "script name|arguments"
STEPS=(
  "01_inspect.sh|"
  "02_clean.sh|"
  "duplicates.sh|"
)
# ------------------------------------------------------------------------

mkdir -p logs
[ -s "$RAW" ] || { echo "ERROR: raw file missing or empty: $RAW" >&2; exit 1; }

# Make sure every script exists before running anything
missing=0
for step in "${STEPS[@]}"; do
  s="${step%%|*}"
  [ -f "scripts/$s" ] || { echo "ERROR: scripts/$s not found" >&2; missing=1; }
done
[ "$missing" -eq 0 ] || exit 1

exec > >(tee "$LOG") 2>&1
echo "Pipeline started: $(date '+%Y-%m-%d %H:%M:%S')"

n=${#STEPS[@]}; i=0
for step in "${STEPS[@]}"; do
  i=$((i + 1))
  s="${step%%|*}"
  args="${step#*|}"
  echo
  echo "=== [$i/$n] $s $args ==="
  # shellcheck disable=SC2086
  if ! bash "scripts/$s" $args; then
    echo
    echo "FAILED at step $i: $s. Stopping."
    exit 1
  fi
done

echo
echo "All $n steps finished: $(date '+%Y-%m-%d %H:%M:%S')"
