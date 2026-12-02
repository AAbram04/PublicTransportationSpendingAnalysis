#!/usr/bin/env bash
# q3 - does keeping the questionable rows change the answers to q1 and q2
# run from project folder after 02_clean.sh:  ./scripts/questionable_compare.sh
# in:  data/clean/expenses_clean.tsv
# out: output/questionable/compare_by_mode.tsv, output/questionable/questionable_analysis.txt
# log: logs/questionable_compare.log
set -euo pipefail

CLEAN="data/clean/expenses_clean.tsv"
OUT="output/questionable"
LOG="logs/questionable_compare.log"
ROWS="$OUT/rows.tsv"                        # one line per usable row, with a q flag
BY_MODE="$OUT/compare_by_mode.tsv"
REPORT="$OUT/questionable_analysis.txt"
TMP="$OUT/tmp.tsv"
MSG="$OUT/tmp.msg"
TAB="$(printf '\t')"
BIG=5                                       # % change we call a real difference

# has to run from the project folder bc paths are relative
if [ ! -f "scripts/questionable_compare.sh" ]; then
    echo "ERROR: run from the project folder: ./scripts/questionable_compare.sh" >&2
    exit 1
fi

mkdir -p "$OUT" logs
rm -f "$LOG" "$TMP" "$MSG"                  # fresh every run

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" | tee -a "$LOG"; }
fail() { log "ERROR: $*"; exit 1; }

[ -s "$CLEAN" ] || fail "cleaned file missing or empty: $CLEAN (run ./scripts/02_clean.sh first)"
log "input: $CLEAN ($(awk 'END { print NR - 1 }' "$CLEAN") rows)"

# make sure every column we use is there
while IFS= read -r name; do
    awk -F'\t' -v name="$name" 'NR == 1 { for (i = 1; i <= NF; i++) if ($i == name) found = 1; exit } END { exit !found }' "$CLEAN" \
        || fail "required column missing: $name"
done <<'EOF'
Mode
TOS
Operators Wages
Other Salaries & Wages
Operators Paid Absences
Other Paid Absences
Fringe Benefits
Reduced Reporter  Expenses
Total
Vehicle Revenue Hours
Vehicle Revenue Hours Questionable
Any data questionable?
EOF
log "check passed: all columns there"

# step 1 - pull out the rows both analyses can use, keep the q flag on them
awk -F'\t' '
NR == 1 {
    for (i = 1; i <= NF; i++) col[$i] = i                      # column name -> number
    first = col["Operators Wages"]; last = col["Reduced Reporter  Expenses"]
    print "Mode\tTOS\tQuestionable\tLabor\tTotal\tHours"
    next
}
{
    total = $col["Total"] + 0
    hours = $col["Vehicle Revenue Hours"] + 0
    labor = $col["Operators Wages"] + $col["Other Salaries & Wages"] + $col["Operators Paid Absences"] + $col["Other Paid Absences"] + $col["Fringe Benefits"]
    parts = 0
    for (i = first; i <= last; i++) parts += $i                # all expense categories
    diff = parts - total; if (diff < 0) diff = -diff

    if (total <= 0 || hours <= 0) { noservice++; next }        # no service, cant do per hour
    if (diff > 1) { mismatch++; next }                         # parts dont add to total, skip same as q1

    # q = Q or W in the hours flag, or Yes in any data questionable
    q = ($col["Vehicle Revenue Hours Questionable"] != "" || $col["Any data questionable?"] == "Yes") ? "yes" : "no"
    if (q == "yes") nq++; else nok++
    if (q == "yes") flag[$col["Vehicle Revenue Hours Questionable"]]++

    printf "%s\t%s\t%s\t%.0f\t%.0f\t%.0f\n", $col["Mode"], $col["TOS"], q, labor, total, hours
}
END {
    print "skipped, total or hours is 0: " noservice + 0 > "/dev/stderr"
    print "skipped, parts dont add up to total: " mismatch + 0 > "/dev/stderr"
    print "rows kept: " nok + nq + 0 " (" nq + 0 " questionable, " nok + 0 " not)" > "/dev/stderr"
    for (f in flag) print "questionable rows with hours flag \"" f "\": " flag[f] > "/dev/stderr"
}
' "$CLEAN" > "$ROWS" 2> "$MSG" || { cat "$MSG" >&2; fail "step 1 failed"; }
while IFS= read -r line; do log "step 1 $line"; done < "$MSG"

nq=$(awk -F'\t' 'NR > 1 && $3 == "yes"' "$ROWS" | wc -l | awk '{ print $1 }')
[ "$nq" -gt 0 ] || fail "no questionable rows found, nothing to compare (check the yes/no values)"

# step 2 - cost per hour by mode, without vs with the questionable rows
awk -F'\t' '
NR == 1 { next }
{
    m = $1
    Tw[m] += $5; Hw[m] += $6; Nw[m]++                          # with = every row
    if ($3 == "no") { To[m] += $5; Ho[m] += $6; No[m]++ }      # without = drop questionable
    else Nq[m]++
}
END {
    for (m in Nw) {
        without = (Ho[m] > 0) ? To[m] / Ho[m] : 0              # mode could be all questionable
        with = Tw[m] / Hw[m]
        change = (without > 0) ? 100 * (with - without) / without : 0
        printf "%s\t%d\t%d\t%.2f\t%.2f\t%.1f\n", m, Nw[m], Nq[m] + 0, without, with, change
    }
}' "$ROWS" | sort -t "$TAB" -k3,3nr -k1,1 > "$TMP"
{ printf 'Mode\tRows With\tQuestionable Rows\tCost per Hour Without\tCost per Hour With\tChange %%\n'; cat "$TMP"; } > "$BY_MODE"
rm -f "$TMP"
log "step 2 compared $(awk 'END { print NR - 1 }' "$BY_MODE") modes"

# step 3 - check the counts line up
rows=$(awk 'END { print NR - 1 }' "$ROWS")
sums=$(awk -F'\t' 'NR > 1 { n += $2; q += $3 } END { print n, q }' "$BY_MODE")
[ "$sums" = "$rows $nq" ] || fail "check: mode table has rows/questionable = $sums, expected $rows $nq"
log "check passed: mode table covers all $rows rows and all $nq questionable rows"

# step 4 - report
{
    echo "Q3: DOES INCLUDING QUESTIONABLE DATA CHANGE THE RESULTS"
    echo "======================================================="
    echo "questionable = hours flagged Q or W, or \"Any data questionable?\" = Yes"
    echo "same rows as q1 otherwise (total and hours > 0, parts add up to total)"
    echo "\"real difference\" = change of $BIG% or more"
    echo

    # how many and where
    awk -F'\t' 'NR > 1 { n++; if ($3 == "yes") { q++; m[$1]++ } }
        END {
            printf "questionable rows: %d of %d usable rows (%.1f%%)\n", q, n, 100 * q / n
            printf "by mode:"; for (k in m) printf " %s=%d", k, m[k]; print ""
        }' "$ROWS"
    echo

    # overall cost per hour (q1 overall number)
    awk -F'\t' 'NR > 1 { tw += $5; hw += $6; if ($3 == "no") { to += $5; ho += $6 } }
        END {
            a = to / ho; b = tw / hw
            printf "OVERALL COST PER HOUR (Q1)\n"
            printf "  without: $%.2f   with: $%.2f   change: %+.2f%%\n", a, b, 100 * (b - a) / a
        }' "$ROWS"
    echo

    # labor share, same filter as q2 (directly operated, has a labor breakdown)
    awk -F'\t' 'NR > 1 && $2 == "DO" && $4 > 0 {
            lw += $4; tw += $5; hw += $6; nw++
            if ($3 == "no") { lo += $4; to += $5; ho += $6 } else nq++
        }
        END {
            printf "LABOR (Q2) - directly operated rows w/ a labor breakdown, %d rows, %d questionable\n", nw, nq
            printf "  labor share  without: %.2f%%   with: %.2f%%   change: %+.2f points\n", 100 * lo / to, 100 * lw / tw, 100 * lw / tw - 100 * lo / to
            printf "  labor per hr without: $%.2f   with: $%.2f   change: %+.2f%%\n", lo / ho, lw / hw, 100 * (lw / hw - lo / ho) / (lo / ho)
        }' "$ROWS"
    echo

    # per mode, only the ones that actually have questionable rows
    echo "COST PER HOUR BY MODE, MODES THAT HAVE QUESTIONABLE ROWS"
    printf "  %-4s %6s %6s %12s %12s %9s\n" "Mode" "Rows" "Quest" "Without" "With" "Change"
    awk -F'\t' -v big="$BIG" 'NR > 1 && $3 > 0 {
        c = $6; if (c < 0) c = -c
        printf "  %-4s %6d %6d %12.2f %12.2f %+8.1f%%%s\n", $1, $2, $3, $4, $5, $6, (c >= big ? "  <- real difference" : "")
    }' "$BY_MODE"
    echo

    # did the ranking of modes move at all
    without=$(awk -F'\t' 'NR > 1 && $4 > 0 { print $1 "\t" $4 }' "$BY_MODE" | sort -t "$TAB" -k2,2nr | awk '{ printf "%s ", $1 }')
    with=$(awk -F'\t' 'NR > 1 && $4 > 0 { print $1 "\t" $5 }' "$BY_MODE" | sort -t "$TAB" -k2,2nr | awk '{ printf "%s ", $1 }')
    echo "MODE RANKING BY COST PER HOUR (highest first)"
    echo "  without: $without"
    echo "  with:    $with"
    if [ "$without" = "$with" ]; then echo "  same order both ways"; else echo "  order changes"; fi
} > "$REPORT"

rm -f "$MSG"
log "report: $REPORT"
log "questionable compare finished"