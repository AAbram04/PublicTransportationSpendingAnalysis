#!/usr/bin/env bash
# charts for the report, made w gnuplot from the tsv tables the analysis scripts write

set -euo pipefail

OUT="charts"
LOG="logs/charts.log"
TMP="charts/tmp"                             # data files gnuplot reads, deleted at the end
COST="output/cost/cost_by_mode.tsv"
LABOR="output/labor/labor_by_mode.tsv"
STATE="output/labor/labor_by_state.tsv"
QUEST="output/questionable/compare_by_mode.tsv"
MIN=5                                        # skip modes/states w fewer rows than this, too small to trust

# has to run from project folder bc paths are relative
if [ ! -f "scripts/charts.sh" ]; then
    echo "ERROR: run from the project folder: ./scripts/charts.sh" >&2
    exit 1
fi

mkdir -p "$OUT" logs
rm -f "$LOG"
rm -rf "$TMP"                                # leftovers from a run that died halfway
mkdir -p "$TMP"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" | tee -a "$LOG"; }
fail() { log "ERROR: $*"; rm -rf "$TMP"; exit 1; }

# no gnuplot = no charts, but dont fail the whole run over it
if ! command -v gnuplot > /dev/null; then
    log "WARNING: gnuplot not installed, skipping charts (mac: brew install gnuplot)"
    rm -rf "$TMP"
    exit 0
fi

# every input has to exist, these come from the analysis scripts
for f in "$COST" "$LABOR" "$STATE" "$QUEST"; do
    [ -s "$f" ] || fail "missing $f (run ./run_all.sh first)"
done

# pngcairo looks nicer, plain png is the fallback if this gnuplot build doesnt have it
if gnuplot -e "set terminal pngcairo" 2> /dev/null; then
    TERMINAL="pngcairo size 1000,600 font 'Arial,11'"
    WIDE="pngcairo size 1200,600 font 'Arial,11'"       # state chart has ~40 bars, needs more room
else
    TERMINAL="png size 1000,600"
    WIDE="png size 1200,600"
fi
log "gnuplot: $(gnuplot --version), terminal: ${TERMINAL%% *}"

# style shared by every chart
STYLE="set terminal $TERMINAL
set datafile separator '\t'
set style data histograms
set style fill solid 0.85 border -1
set boxwidth 0.8
set grid ytics lc rgb '#dddddd'
set border 3
set xtics nomirror
set ytics nomirror
set key top right"

# 1. cost per hour by mode (q1)
# mode, cost per hour, only modes w enough rows, already sorted high to low
awk -F'\t' -v min="$MIN" 'NR > 1 && $2 >= min { print $1 "\t" $5 }' "$COST" > "$TMP/cost.tsv"
gnuplot <<EOF || fail "chart 1 failed"
$STYLE
set output '$OUT/1_cost_per_hour_by_mode.png'
set title 'Q1: operating cost per vehicle revenue hour, by mode'
set ylabel 'dollars per hour'
set xlabel 'mode'
set style histogram clustered gap 1                     # wider bars
unset key
set yrange [0:*]
plot '$TMP/cost.tsv' using 2:xtic(1) lc rgb '#2b6cb0', \
     '' using 0:2:(sprintf('\$%.0f', \$2)) with labels offset 0,0.8 font ',9'
EOF
log "chart 1: $OUT/1_cost_per_hour_by_mode.png ($(awk 'END { print NR }' "$TMP/cost.tsv") modes)"

# 2. share of spending vs share of service hours (q1 worth it)
# mode, spending %, service hours %
awk -F'\t' -v min="$MIN" 'NR > 1 && $2 >= min { print $1 "\t" $7 "\t" $8 }' "$COST" > "$TMP/share.tsv"
gnuplot <<EOF || fail "chart 2 failed"
$STYLE
set output '$OUT/2_spending_vs_service_share.png'
set title 'Q1: share of all spending vs share of all service hours, by mode'
set ylabel 'percent of total'
set xlabel 'mode'
set style histogram clustered gap 1
set key top left                                        # top right sits on the bus bars
set yrange [0:*]
plot '$TMP/share.tsv' using 2:xtic(1) title 'share of spending' lc rgb '#c05621', \
     '' using 3 title 'share of service hours' lc rgb '#2b6cb0'
EOF
log "chart 2: $OUT/2_spending_vs_service_share.png"

# 3. labor vs everything else per hour, by mode (q2)
# mode, labor per hour, non labor per hour, sorted by labor high to low already
awk -F'\t' -v min="$MIN" 'NR > 1 && $2 >= min { print $1 "\t" $7 "\t" $8 }' "$LABOR" > "$TMP/labor.tsv"
gnuplot <<EOF || fail "chart 3 failed"
$STYLE
set output '$OUT/3_labor_vs_other_cost_by_mode.png'
set title 'Q2: labor vs other operating cost per vehicle revenue hour, by mode (directly operated)'
set ylabel 'dollars per hour'
set xlabel 'mode'
set style histogram rowstacked
set yrange [0:*]
plot '$TMP/labor.tsv' using 2:xtic(1) title 'labor' lc rgb '#2f855a', \
     '' using 3 title 'everything else' lc rgb '#a0aec0'
EOF
log "chart 3: $OUT/3_labor_vs_other_cost_by_mode.png"

# 4. labor per hour by state (q2)
# state, labor per hour, only states w enough rows, sorted high to low already
awk -F'\t' -v min="$MIN" 'NR > 1 && $2 >= min { print $1 "\t" $7 }' "$STATE" > "$TMP/state.tsv"
gnuplot <<EOF || fail "chart 4 failed"
$STYLE
set terminal $WIDE
set output '$OUT/4_labor_per_hour_by_state.png'
set title 'Q2: labor cost per vehicle revenue hour, by state ($MIN+ directly operated rows)'
set ylabel 'dollars per hour'
set xlabel 'state'
set xtics rotate by -90 font ',9'
set style histogram clustered gap 1                     # wider bars
unset key
set yrange [0:*]
plot '$TMP/state.tsv' using 2:xtic(1) lc rgb '#2f855a'
EOF
log "chart 4: $OUT/4_labor_per_hour_by_state.png ($(awk 'END { print NR }' "$TMP/state.tsv") states)"

# 5. with vs without questionable rows (q3) 
# mode, cost per hour without, cost per hour with, only modes that have questionable rows
awk -F'\t' 'NR > 1 && $3 > 0 { print $1 "\t" $4 "\t" $5 }' "$QUEST" > "$TMP/quest.tsv"
[ -s "$TMP/quest.tsv" ] || fail "no modes w questionable rows in $QUEST"
gnuplot <<EOF || fail "chart 5 failed"
$STYLE
set output '$OUT/5_questionable_with_vs_without.png'
set title 'Q3: cost per vehicle revenue hour with vs without the questionable rows'
set ylabel 'dollars per hour'
set xlabel 'mode (only modes that have questionable rows)'
set style histogram clustered gap 1
set yrange [0:*]
plot '$TMP/quest.tsv' using 2:xtic(1) title 'without questionable rows' lc rgb '#2b6cb0', \
     '' using 3 title 'with questionable rows' lc rgb '#c05621'
EOF
log "chart 5: $OUT/5_questionable_with_vs_without.png"

# check every chart actually got made and isnt empty
for f in "$OUT"/1_*.png "$OUT"/2_*.png "$OUT"/3_*.png "$OUT"/4_*.png "$OUT"/5_*.png; do
    [ -s "$f" ] || fail "chart missing or empty: $f"
done
log "check passed: $(ls "$OUT"/*.png | wc -l | awk '{ print $1 }') charts made"

rm -rf "$TMP"
log "charts finished"