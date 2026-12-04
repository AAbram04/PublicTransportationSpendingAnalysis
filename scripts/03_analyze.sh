#!/usr/bin/env bash
# part 3: analyze the cleaned data

set -euo pipefail

if [[ ! -f "scripts/03_analyze.sh" ]]; then
    echo "ERROR: run this script from the project folder: ./scripts/03_analyze.sh" >&2
    exit 1
fi

CLEAN="data/clean/expenses_clean.tsv"
OUT="output"
LOG="logs/analysis.log"


mkdir -p "$OUT" logs
rm -f "$LOG" 

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" | tee -a "$LOG"; }
fail() { log "ERROR: $*" >&2; exit 1;}

if [[ ! -r "$CLEAN" ]]; then
    fail "cleaned dataset has not been found. ./scripts/02_clean.sh should be run first."
fi

log "Input: $CLEAN ($(awk 'END { print NR -1 }' "$CLEAN") rows)"

# every column this script uses must exist in the header
for name in "State" "Vehicle Revenue Hours" "Primary UZA Population"; do
    awk -F '\t' -v name="$name" 'NR == 1 { for (i = 1; i <= NF; i++) if ($i == name) found = 1; exit } END { exit !found }' "$CLEAN" || fail "Required column missing: $name"
done
log "Check passed: all required columns are present"


#Compare the vehical revenue hours with Primary UZA Population by state
awk -F '\t' -v OFS='\t' '
NR == 1 {
    for (i = 1; i <= NF; i++)
        column[$i] = i
    
    state_col = column["State"]
    hours_col = column["Vehicle Revenue Hours"]
    

pop_col = column["Primary UZA Population"]     # look it up by name instead of $8

     print "state", "records", "valid_hours", "missing_hours", "invalid_hours", "total_vehicle_revenue_hours",\
        "population", "hours_per_1000_people"
    
    next
}

{
    state = $state_col
    hours = $hours_col
    population = $pop_col
    
    if (state == "")
        next
    
    records[state]++
    if(hours == "" || hours == "NA" || hours == "N/A" || hours == "NULL") {
        missing_hours[state]++
    }
    else if (hours !~ /^[0-9]+(\.[0-9]+)?$/) {
        invalid_hours[state]++
    }
    else {
        valid_hours[state]++
        total_hours[state] += hours
    }

    if (population ~ /^[0-9]+(\.[0-9]+)?$/ && population > 0) {
        # theres no area name in the data so the population number is the area id
        key = state "|" population
        if (!(key in seen_area)) {
            seen_area[key] = 1
            state_population[state] += population
        }
        # only hours from urban agencies go in the rate, rural ones have no population (0)
        if (hours ~ /^[0-9]+(\.[0-9]+)?$/)
            urban_hours[state] += hours
    }
}

END {
    for (state in records) {
        if (state_population[state] > 0) {
            population = state_population[state]
            rate = 1000 * urban_hours[state] / population
        }
        else {
            population = ""
            rate = ""
        }

        printf "%s\t%d\t%d\t%d\t%d\t%.2f\t%s\t%s\n", state, records[state], \
        valid_hours[state] + 0, missing_hours[state] + 0, invalid_hours[state] + 0,\
        total_hours[state] + 0, population, rate
    }

}
' "$CLEAN" | {
    IFS= read -r header
    printf '%s\n' "$header"
    sort -t $'\t' -k1,1
} > "$OUT/hours_vs_population.tsv" || fail "state summary failed"

#check that every cleaned row is counted once in the state table
clean_rows=$(awk 'END { print NR - 1 }' "$CLEAN")
table_rows=$(awk -F'\t' 'NR > 1 { n += $2 } END { print n + 0 }' "$OUT/hours_vs_population.tsv")
[[ "$table_rows" -eq "$clean_rows" ]] || fail "Check: state table counts $table_rows rows, cleaned file has $clean_rows"
log "Check passed: state table counts all $clean_rows rows ($(awk 'END { print NR -1}' "$OUT/hours_vs_population.tsv") states)"

#Find unusual patterns
awk -F '\t' '
NR == 1 {
    for ( i = 1; i <= NF; i++)
        column[$i] = i

    next
}

{
    state[count] = $column["state"]
    population[count] = $column["population"]
    rate[count] = $column["hours_per_1000_people"]

    if (population[count] == "" || population[count] == 0) {
        missing_population[count] = 1
    }
    else {
        valid++
        sum += rate[count]
        sum_squares += rate[count] * rate[count]
    }

    count++
}

END {
    mean = valid ? sum / valid : 0

    variance = valid ? (sum_squares / valid - mean * mean) : 0
    standard_deviation = variance > 0 ? sqrt(variance) : 0

    print "Trends and Unusual Pattern Checks"
    print "--------------------------------"

    printf "States analyzed: %d\n", count
    printf "States with valid population rates: %d\n", valid
    printf "Mean hours per 1,000 people: %.4f\n", mean
    printf "Standard deviation: %.4f\n\n", standard_deviation

    print "Potentially Unusual Rates:"

    found = 0
    for ( i = 0; i < count; i++) {
        if (missing_population[i]) {
            print "  " state[i] ": population missing; excluded from comparison"
        }
        else if (standard_deviation > 0 && (rate[i] > mean + 2 * standard_deviation || rate[i] < mean - 2 * standard_deviation)) {
            printf " %s: %.4f hours per 1,000 people\n", state[i], rate[i]
            found++
        }

    }

    if (!found)
        print " None detected."
    
    print ""
    print "Population source: Primary UZA Population"
    print "Missing population values were excluded from comparisons."

}
' "$OUT/hours_vs_population.tsv" > "$OUT/trends_and_unusual_patterns.txt" || fail "unusual patterns check has failed"

log "Report: $OUT/trends_and_unusual_patterns.txt"
log "Analysis completed successfully."