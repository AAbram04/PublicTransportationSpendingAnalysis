#!/usr/bin/env bash
# clean the raw data into data/clean/expenses_clean.tsv
# Run from the project folder:  ./scripts/02_clean.sh
# Logs counts to logs/cleaning.log; invalid rows go to data/clean/rejected.tsv
set -euo pipefail

RAW="data/raw/Operating_Expenses_by_Type_2020.csv"
CLEAN="data/clean/expenses_clean.tsv"
TMP="data/clean/tmp.tsv"
MSG="data/clean/tmp.msg"
REJECTED="data/clean/rejected.tsv"
LOG="logs/cleaning.log"
MISSING="data/clean/missing_information.tsv"

if [ ! -f "scripts/02_clean.sh" ]; then
    echo "ERROR: run this script from the project folder: ./scripts/02_clean.sh" >&2
    exit 1
fi

mkdir -p data/clean logs
rm -f "$LOG" "$REJECTED" "$TMP" "$MSG"   # start fresh each run
touch "$REJECTED"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" | tee -a "$LOG"; }
fail() { log "ERROR: $*"; exit 1; }

# Check the input exists before doing anything
[ -s "$RAW" ] || fail "Raw file missing or empty: $RAW"
log "Raw file: $RAW ($(awk 'END { print NR - 1 }' "$RAW") data rows)"

# CSV -> TSV
# split on quotes, replace commas with tabs only outside quotes, drop the quote marks
grep -q '""' "$RAW" && fail "Raw file has escaped quotes; Step 0 cannot handle them"
grep -q "$(printf '\t')" "$RAW" && fail "Raw file already contains tabs"

awk -F'"' -v OFS='' '{ sub(/\r$/, ""); for (i = 1; i <= NF; i += 2) gsub(/,/, "\t", $i); print }' "$RAW" > "$CLEAN"

badrows=$(awk -F'\t' 'NF != 49 { n++ } END { print n + 0 }' "$CLEAN")
[ "$badrows" -eq 0 ] || fail "Step 0: $badrows rows do not have 49 fields"
log "Step 0 CSV->TSV: all $(awk 'END { print NR }' "$CLEAN") lines have 49 fields"


#Record any missing values before columns are dropped
awk -F'\t' -v OFS='\t' -v rej="$REJECTED" '
NR == 1 {
    for (i = 1; i <= NF; i++) name[i] = $i
    print; next
}
{
    bad = ""
    for (i = 8; i <= 47; i++) {
        if (i == 10 || i == 11) continue                  # Mode and TOS are text
        if (i >= 13 && i % 2 == 0) continue               # "... Questionable" flag columns
        if ($i !~ /^-?[0-9]+$/) { bad = name[i] " = \"" $i "\""; break }
    }
    if (bad != "") {
        print "Step 0b rejected: line " NR ", " $1 ": " bad > "/dev/stderr"
        print "non-numeric value: " bad, $0 > rej; n++
        next
    }
    print
}
END { print "Step 0b number columns: rejected=" n + 0 > "/dev/stderr" }
' "$CLEAN" > "$TMP" 2> "$MSG" || fail "Step 0b awk failed"
mv "$TMP" "$CLEAN"
while IFS= read -r line; do log "$line"; done < "$MSG"
awk -F '\t' -v OFS='\t' '
NR == 1 {
  field_count = NF
  for (i = 1; i <= NF; i++)
    header[i] = $i
  
  next
}

{
  rows++

  for(i = 1; i <= field_count; i++) {
    if($i == "" ||
      $i == "NA" ||
      $i == "N/A" ||
      $i == "NULL" ||
      $i == "null") {
      missing[i]++
    }
  
  }

}

END {
  print "field", \
  "missing_count", \
  "total_data_rows", \
  "missing_percentage"

  for(i = 1; i <= field_count; i++){
    percent = rows ? 100 * missing[i] / rows : 0 

    printf "%s\t%d\t%d\t%.2f%%\n", \
    header[i], \
    missing[i] + 0, \
    rows, \
    percent
  }  
}

' "$CLEAN" > "$MISSING"
log "Missing-value report created: $MISSING"

# 1: standardize NTD ID, Legacy NTD ID
awk -F'\t' -v OFS='\t' -v rej="$REJECTED" '
NR == 1 { for (i = 1; i <= NF; i++) col[$i] = i; L = col["Legacy NTD ID"]; N = col["NTD ID"]; print $0, "Legacy ID Missing"; next }
{
  if ($L ~ /^[0-9][0-9]?[0-9]?$/) { while (length($L) < 4) $L = "0" $L; padL++ }
  if ($N ~ /^[0-9][0-9]?[0-9]?[0-9]?$/) { while (length($N) < 5) $N = "0" $N; padN++ }
  if ($L == "") { miss = "Yes"; nmiss++ } else miss = "No"
  if ($L != "" && $L !~ /^[0-9][0-9][0-9][0-9]$/ && $L !~ /^[0-9][A-Z][0-9][0-9]$/ && $L !~ /^[0-9][A-Z][0-9][0-9]-[0-9][0-9][0-9]$/) { print "bad Legacy NTD ID", $0 > rej; bad++; next }
  if ($N !~ /^[0-9][0-9][0-9][0-9][0-9]$/ && $N !~ /^[0-9][A-Z][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9]$/ && $N !~ /^[A-Z][0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9]$/) { print "bad NTD ID", $0 > rej; bad++; next }
  print $0, miss
}
END { print "Step 1 IDs: padded Legacy=" padL+0 ", padded NTD=" padN+0 ", missing Legacy (flagged)=" nmiss+0 ", rejected=" bad+0 > "/dev/stderr" }
' "$CLEAN" > "$TMP" 2> "$MSG" || fail "Step 1 awk failed"
mv "$TMP" "$CLEAN"
log "$(cat "$MSG")"

# 1 cont. invalid state codes
# agencies (same NTD ID) appear on multiple rows, depending on mode. if row has invalid state --> use the state from that agency's other rows, if they all agree on exactly one valid state, otherwise send row to rejected.tsv. Pass 1 (FNR == NR): learn each NTD ID's valid state(s). Pass 2: fix and print.
awk -F'\t' -v OFS='\t' -v rej="$REJECTED" '
FNR == 1 { for (i = 1; i <= NF; i++) col[$i] = i; S = col["State"]; N = col["NTD ID"] }
FNR == NR {
    if (FNR > 1 && $S ~ /^(AL|AK|AZ|AR|CA|CO|CT|DE|FL|GA|HI|ID|IL|IN|IA|KS|KY|LA|ME|MD|MA|MI|MN|MS|MO|MT|NE|NV|NH|NJ|NM|NY|NC|ND|OH|OK|OR|PA|RI|SC|SD|TN|TX|UT|VT|VA|WA|WV|WI|WY|DC|PR|GU|AS|VI|MP)$/) {
        key = $N "\t" $S
        if (!(key in seen)) { seen[key] = 1; nstates[$N]++; state[$N] = $S }
    }
    next
}
FNR == 1 { print; next }
$S !~ /^(AL|AK|AZ|AR|CA|CO|CT|DE|FL|GA|HI|ID|IL|IN|IA|KS|KY|LA|ME|MD|MA|MI|MN|MS|MO|MT|NE|NV|NH|NJ|NM|NY|NC|ND|OH|OK|OR|PA|RI|SC|SD|TN|TX|UT|VT|VA|WA|WV|WI|WY|DC|PR|GU|AS|VI|MP)$/ {
    if (nstates[$N] == 1) {
        print "Step 1 cont fixed state: line " FNR ", " $1 " (NTD ID " $N "): " $S " -> " state[$N] > "/dev/stderr"
        $S = state[$N]; fixed++
    } else {
        print "Step 1 cont rejected: line " FNR ", " $1 " (NTD ID " $N "): invalid state " $S ", no single valid state for this agency" > "/dev/stderr"
        print "invalid state", $0 > rej; bad++
        next
    }
}
{ print }
END { print "Step 1 cont states: fixed=" fixed + 0 ", rejected=" bad + 0 > "/dev/stderr" }
' "$CLEAN" "$CLEAN" > "$TMP" 2> "$MSG" || fail "Step 1b awk failed"
mv "$TMP" "$CLEAN"
while IFS= read -r line; do log "$line"; done < "$MSG"

# 2. drop 100% blank columns
# FNR==NR is true only for the first file: pass 1 records which columns have a value,
# pass 2 prints only those columns
awk -F'\t' -v OFS='\t' '
FNR == NR { if (FNR > 1) for (i = 1; i <= NF; i++) if ($i != "") used[i] = 1; next }
FNR == 1  { for (i = 1; i <= NF; i++) if (!(i in used)) { print "Step 2 dropped empty column: " $i > "/dev/stderr"; d++ }
            print "Step 2 empty columns dropped: " d+0 > "/dev/stderr" }
{ out = ""; for (i = 1; i <= NF; i++) if (i in used) out = (out == "" ? $i : out OFS $i); print out }
' "$CLEAN" "$CLEAN" > "$TMP" 2> "$MSG" || fail "Step 2 awk failed"
mv "$TMP" "$CLEAN"
while IFS= read -r line; do log "$line"; done < "$MSG"

ncols=$(awk -F'\t' 'NR == 1 { print NF }' "$CLEAN")
badrows=$(awk -F'\t' -v n="$ncols" 'NF != n { b++ } END { print b + 0 }' "$CLEAN")
[ "$badrows" -eq 0 ] || fail "Step 2: $badrows rows do not have $ncols fields"
log "Step 2 columns remaining: $ncols"

# step 3: final verification
# any failed check stops the script with an error (exit 1)
EXPECTED_COLS=33
raw_rows=$(awk 'END { print NR - 1 }' "$RAW")
clean_rows=$(awk 'END { print NR - 1 }' "$CLEAN")
rej_rows=$(awk 'END { print NR }' "$REJECTED")
total_rows=$(awk 'END { print NR - 1 }' "$CLEAN" "$REJECTED")   # clean + rejected, minus 1 header

[ "$ncols" -eq "$EXPECTED_COLS" ] || fail "Check: expected $EXPECTED_COLS columns, found $ncols"
log "Check passed: $ncols columns"

[ "$total_rows" -eq "$raw_rows" ] || fail "Check: clean ($clean_rows) + rejected ($rej_rows) != raw ($raw_rows)"
log "Check passed: clean ($clean_rows) + rejected ($rej_rows) = raw ($raw_rows)"

problems=$(awk -F'\t' '
NR == 1 { for (i = 1; i <= NF; i++) col[$i] = i; L = col["Legacy NTD ID"]; N = col["NTD ID"]; M = col["Legacy ID Missing"]; next }
{
  if ($N == "")                          print "line " NR ": blank NTD ID"
  if ($N ~ /^[0-9][0-9]?[0-9]?[0-9]?$/)  print "line " NR ": NTD ID not padded: " $N
  if ($L ~ /^[0-9][0-9]?[0-9]?$/)        print "line " NR ": Legacy ID not padded: " $L
  if ($M != "Yes" && $M != "No")         print "line " NR ": bad Legacy ID Missing value: " $M
  if (($L == "") != ($M == "Yes"))       print "line " NR ": Legacy ID Missing flag does not match"
}' "$CLEAN")
[ -z "$problems" ] || { echo "$problems" >> "$LOG"; fail "Check: ID problems found (listed in log)"; }
log "Check passed: all IDs padded, no blank NTD IDs, Legacy ID Missing flag correct"

empty=$(awk -F'\t' 'NR > 1 { for (i = 1; i <= NF; i++) if ($i != "") used[i] = 1 }
                    END { for (i = 1; i <= NF; i++) if (!(i in used)) n++; print n + 0 }' "$CLEAN")
[ "$empty" -eq 0 ] || fail "Check: $empty empty columns remain"
log "Check passed: no empty columns remain"


badstates=$(awk -F'\t' 'NR == 1 { for (i = 1; i <= NF; i++) if ($i == "State") S = i; next }
    $S !~ /^(AL|AK|AZ|AR|CA|CO|CT|DE|FL|GA|HI|ID|IL|IN|IA|KS|KY|LA|ME|MD|MA|MI|MN|MS|MO|MT|NE|NV|NH|NJ|NM|NY|NC|ND|OH|OK|OR|PA|RI|SC|SD|TN|TX|UT|VT|VA|WA|WV|WI|WY|DC|PR|GU|AS|VI|MP)$/ { n++ }
    END { print n + 0 }' "$CLEAN")
[ "$badstates" -eq 0 ] || fail "Check: $badstates rows still have an invalid state code"
log "Check passed: every state code is valid"

rm -f "$MSG"
log "Rows after cleaning: $clean_rows; rejected: $rej_rows"
log "Cleaning finished: $CLEAN"



# reject rows with non nums values in number columns
