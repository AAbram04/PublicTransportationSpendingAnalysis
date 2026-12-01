# Question: Do some types of transit cost more to run per hour, and are they worth it?

set -euo pipefail

CLEAN="data/clean/expenses_clean.tsv"
OUT="output/cost"
LOG="logs/cost_per_hour.log"
ROWS="$OUT/cost_rows.tsv"
BY_MODE="$OUT/cost_by_mode.tsv"
BY_STATE="$OUT/cost_by_state.tsv"
BY_MODE_STATE="$OUT/cost_by_mode_state.tsv"
REPORT="$OUT/cost_analysis.txt"
TMP="$OUT/tmp.tsv"
MSG="$OUT/tmp.msg"
TAB="$(printf '\t')"

if [ ! -f "scripts/cost_per_hour.sh" ]; then
    echo "ERROR: run this script from the project folder: ./scripts/cost_per_hour.sh" >&2
    exit 1
fi

mkdir -p "$OUT" logs
rm -f "$LOG" "$TMP" "$MSG"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" | tee -a "$LOG"; }
fail() { log "ERROR: $*"; exit 1; }

[ -s "$CLEAN" ] || fail "Cleaned file missing or empty: $CLEAN (run ./scripts/02_clean.sh first)"
log "Input: $CLEAN ($(awk 'END { print NR - 1 }' "$CLEAN") rows)"

while IFS= read -r name; do
    awk -F'\t' -v name="$name" 'NR == 1 { for (i = 1; i <= NF; i++) if ($i == name) found = 1; exit } END { exit !found }' "$CLEAN" \
        || fail "Required column missing: $name"
done <<'EOF'
Agency
State
Mode
TOS
Mode VOMS
Operators Wages
Reduced Reporter  Expenses
Total
Vehicle Revenue Hours
Vehicle Revenue Hours Questionable
EOF
log "Check passed: all required columns present"


#1. pick rows
# cost per hr = total op expenses / vehcile rev hrs
# all reporter types and all services are used bc every row has total
# skip row if hrs = 0, flagged Q or W, or expense categories dont sum up to total

awk -F'\t' '
NR == 1 {
    for (i = 1; i <= NF; i++) col[$i] = i
    first = col["Operators Wages"]; last = col["Reduced Reporter  Expenses"]
    print "Agency\tState\tMode\tTOS\tVehicles\tTotal\tVehicle Revenue Hours\tCost per Hour"
    next
}
{
    rows++
    total = $col["Total"] + 0
    hours = $col["Vehicle Revenue Hours"] + 0
    parts = 0
    for (i = first; i <= last; i++) parts += $i
    diff = parts - total
    if (diff < 0) diff = -diff

    if (total <= 0 || hours <= 0)                         { noservice++; next }
    if ($col["Vehicle Revenue Hours Questionable"] != "") { questionable++; next }
    if (diff > 1)                                         { mismatch++; next }

    used++
    printf "%s\t%s\t%s\t%s\t%d\t%.0f\t%.0f\t%.2f\n", $col["Agency"], $col["State"], $col["Mode"], $col["TOS"], $col["Mode VOMS"], total, hours, total / hours
}
END {
    print "Rows read: " rows + 0 > "/dev/stderr"
    print "Excluded, Total or Vehicle Revenue Hours is 0: " noservice + 0 > "/dev/stderr"
    print "Excluded, Vehicle Revenue Hours flagged questionable: " questionable + 0 > "/dev/stderr"
    print "Excluded, expense categories do not add up to Total: " mismatch + 0 > "/dev/stderr"
    print "Rows used: " used + 0 > "/dev/stderr"
}
' "$CLEAN" > "$ROWS" 2> "$MSG" || { cat "$MSG" >&2; fail "Step 1 failed"; }
while IFS= read -r line; do log "Step 1 $line"; done < "$MSG"

used=$(awk 'END { print NR - 1 }' "$ROWS")
[ "$used" -gt 0 ] || fail "No usable rows"


# 2. group + summarize
awk -F'\t' 'NR > 1' "$ROWS" | sort -t "$TAB" -k3,3 -k8,8n | awk -F'\t' '
{ T[$3] += $6; H[$3] += $7; V[$3] += $5; N[$3]++; val[$3 "|" N[$3]] = $8; allT += $6; allH += $7 }
END {
    for (m in N) {
        k = N[m]
        med = (k % 2) ? val[m "|" (k + 1) / 2] : (val[m "|" k / 2] + val[m "|" k / 2 + 1]) / 2
        printf "%s\t%d\t%.0f\t%.0f\t%.2f\t%.2f\t%.1f\t%.1f\t%.2f\t%.0f\n", m, k, T[m], H[m], T[m] / H[m], med, 100 * T[m] / allT, 100 * H[m] / allH, (T[m] / allT) / (H[m] / allH), (V[m] > 0 ? H[m] / V[m] : 0)
    }
}' | sort -t "$TAB" -k5,5nr > "$TMP"
{ printf 'Mode\tRows\tTotal $\tRevenue Hours\tCost per Hour\tMedian Cost per Hour\tSpending Share %%\tService Share %%\tCost Index\tHours per Vehicle\n'; cat "$TMP"; } > "$BY_MODE"

# By state
awk -F'\t' 'NR > 1 { T[$2] += $6; H[$2] += $7; N[$2]++ }
END { for (s in N) printf "%s\t%d\t%.0f\t%.0f\t%.2f\n", s, N[s], T[s], H[s], T[s] / H[s] }' "$ROWS" \
    | sort -t "$TAB" -k5,5nr > "$TMP"
{ printf 'State\tRows\tTotal $\tRevenue Hours\tCost per Hour\n'; cat "$TMP"; } > "$BY_STATE"

# By mode + state (one point per pair; use for a chart of cost per hour vs hours)
awk -F'\t' 'NR > 1 { g = $3 "\t" $2; T[g] += $6; H[g] += $7; N[g]++ }
END { for (g in N) printf "%s\t%d\t%.0f\t%.0f\t%.2f\n", g, N[g], T[g], H[g], T[g] / H[g] }' "$ROWS" \
    | sort -t "$TAB" -k1,1 -k6,6nr > "$TMP"
{ printf 'Mode\tState\tRows\tTotal $\tRevenue Hours\tCost per Hour\n'; cat "$TMP"; } > "$BY_MODE_STATE"
rm -f "$TMP"

log "Step 2 groups: $(awk 'END { print NR - 1 }' "$BY_MODE") modes, $(awk 'END { print NR - 1 }' "$BY_STATE") states, $(awk 'END { print NR - 1 }' "$BY_MODE_STATE") mode+state pairs"

# 3: verification 
row_sums=$(awk -F'\t' 'NR > 1 { n++; t += $6; h += $7 } END { printf "%d %.0f %.0f", n, t, h }' "$ROWS")
for table in "$BY_MODE" "$BY_STATE"; do
    sums=$(awk -F'\t' 'NR > 1 { n += $2; t += $3; h += $4 } END { printf "%d %.0f %.0f", n, t, h }' "$table")
    [ "$sums" = "$row_sums" ] || fail "Check: $table totals ($sums) do not match rows ($row_sums)"
done
sums=$(awk -F'\t' 'NR > 1 { n += $3; t += $4; h += $5 } END { printf "%d %.0f %.0f", n, t, h }' "$BY_MODE_STATE")
[ "$sums" = "$row_sums" ] || fail "Check: $BY_MODE_STATE totals ($sums) do not match rows ($row_sums)"
log "Check passed: mode, state and mode+state tables add up to the rows used (rows, total, hours)"

shares=$(awk -F'\t' 'NR > 1 { s += $7; h += $8 } END { printf "%.0f %.0f", s, h }' "$BY_MODE")
[ "$shares" = "100 100" ] || fail "Check: spending and service shares add up to $shares, expected 100 100"
log "Check passed: spending and service shares each add up to 100%"

# 4: human-readable report 
{
    echo "COST PER VEHICLE REVENUE HOUR BY MODE (Q1)"
    echo "=========================================="
    echo "Cost per hour = Total operating expense / Vehicle Revenue Hours"
    echo "Rows used: $used agency + mode + service-type rows. Exclusions and counts: $LOG"
    echo

    awk -F'\t' 'NR > 1 { T += $6; H += $7 } END {
        printf "OVERALL: $%.0f total over %.0f vehicle revenue hours = $%.2f per hour\n", T, H, T / H }' "$ROWS"
    echo

    echo "BY MODE (sorted by cost per hour; * = fewer than 5 rows, treat with caution)"
    echo "Cost index = share of spending / share of service hours (1.0 = even)"
    awk -F'\t' 'BEGIN {
        name["HR"] = "Heavy Rail";   name["LR"] = "Light Rail";        name["CR"] = "Commuter Rail"
        name["MB"] = "Bus";          name["RB"] = "Bus Rapid Transit"; name["CB"] = "Commuter Bus"
        name["DR"] = "Demand Resp."; name["FB"] = "Ferryboat";         name["SR"] = "Streetcar"
        name["TB"] = "Trolleybus";   name["VP"] = "Vanpool";           name["MG"] = "Monorail/Guideway"
        name["YR"] = "Hybrid Rail";  name["CC"] = "Cable Car";         name["IP"] = "Inclined Plane"
        name["TR"] = "Aerial Tram";  name["PB"] = "Publico";           name["AR"] = "Alaska Railroad"
        printf "  %-4s %-18s %5s %9s %9s %8s %8s %6s\n", "Code", "Mode", "Rows", "Cost/hr", "Median", "Spend%", "Hours%", "Index"
    }
    NR > 1 { printf "  %-4s %-18s %5d %9.2f %9.2f %7.1f%% %7.1f%% %6.2f%s\n", $1, ($1 in name ? name[$1] : "Other"), $2, $5, $6, $7, $8, $9, ($2 < 5 ? " *" : "") }' "$BY_MODE"
    echo

    echo "COST PER HOUR, MODES WITH 5+ ROWS (each # = \$50/hr)"
    awk -F'\t' 'NR > 1 && $2 >= 5 {
        bar = ""; for (i = 0; i < $5 / 50; i++) bar = bar "#"
        printf "  %-3s %8.0f  %s\n", $1, $5, bar }' "$BY_MODE"
    echo

    echo "COMPARED WITH BUS (MB), MODES WITH 5+ ROWS"
    awk -F'\t' 'NR > 1 && $1 == "MB" { bus = $5 }
        NR > 1 && $2 >= 5 { k++; code[k] = $1; rate[k] = $5 }
        END { for (i = 1; i <= k; i++) if (code[i] != "MB") printf "  %-3s costs %.1fx as much per hour as bus\n", code[i], rate[i] / bus }' "$BY_MODE"
    echo

    echo "BY STATE (states with at least 20 rows)"
    awk -F'\t' 'NR > 1 && $2 >= 20' "$BY_STATE" > "$TMP"
    echo "  Highest cost per hour:"
    awk -F'\t' 'NR <= 5 { printf "    %-3s $%8.2f/hr   rows %d\n", $1, $5, $2 }' "$TMP"
    echo "  Lowest cost per hour:"
    sort -t "$TAB" -k5,5n "$TMP" | awk -F'\t' 'NR <= 5 { printf "    %-3s $%8.2f/hr   rows %d\n", $1, $5, $2 }'
    rm -f "$TMP"
    echo

    echo "ARE THE EXPENSIVE MODES WORTH IT?"
    echo "  This dataset has no ridership, so it cannot measure cost per passenger."
    echo "  What it can show is how much of the money each mode takes compared with"
    echo "  how much of the service hours it provides:"
    awk -F'\t' 'NR > 1 && $2 >= 5 && ($9 >= 1.5 || $9 <= 0.6) {
        printf "    %-3s takes %5.1f%% of spending for %5.1f%% of service hours (index %.2f)\n", $1, $7, $8, $9 }' "$BY_MODE"
    echo "  A rail or ferry vehicle hour can carry many more people than a bus or van hour,"
    echo "  so a high cost per hour does not by itself mean poor value."
} > "$REPORT"

rm -f "$MSG"
log "Report: $REPORT"
log "Cost per hour analysis finished"