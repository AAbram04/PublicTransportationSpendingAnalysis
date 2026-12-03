# Cleaning Journal

All steps are in scripts/02_clean.sh, in the order below. Each run rebuilds
data/clean/expenses_clean.tsv from the raw CSV and never touches the raw file.
Each run writes its counts to logs/cleaning.log and puts rejected rows in
data/clean/rejected.tsv with the reason.

## Step 0: CSV to TSV conversion
- Observation: some fields (Agency, Organization Type) have commas inside quotes,
  e.g. "Subsidiary Unit of a Transit Agency, Reporting Separately". Splitting on
  commas would shift the columns.
- Observation: 4,369 lines end with a Windows carriage return (\r). The \r stuck to
  the last column, so "No" was "No\r" and blank values held "\r".
- Decision: convert to tab-separated. awk splits each line on quote marks, turns
  commas outside quotes into tabs, keeps commas inside quotes, and drops the quote
  marks. The same awk command strips the \r at the end of each line.
- Justification: every later step can use awk -F'\t'. Plain awk works on mac and
  linux, no gawk needed. Before the \r fix, checks like == "No" or == "Yes"
  matched 0 rows.
- Safety checks (the script stops if either fails): no escaped quotes ("") and no
  tab characters in the raw file.
- Verification: all 4,370 lines (header + 4,369 rows) have 49 fields, 0 malformed
  rows. "Any data questionable?" shows 3,701 No, 44 Yes, 624 blank. Before the \r
  fix the missing-value report counted 1 blank.

## Step 0b: Reject shifted rows (non-numeric values in number columns)
- Observation: line 3065 (Wabash County Commissioners) has 49 fields but no Total
  value, so every value after it slid 2 columns left. "No" landed in Vehicle
  Revenue Hours and the hours (9045) in Purchased Transportation Reported
  Separately. A field count can't catch this.
- Decision: every number column (populations, VOMS, expense columns, Total, hours)
  has to hold digits, with a leading minus allowed. The script sends rows that fail
  to rejected.tsv along with the column and value that failed.
- Justification: we can't tell which value is missing, so we set the row aside
  instead of guessing.
- Verification: 1 row rejected (line 3065), clean 4,368 + rejected 1 = raw 4,369.
- Note: this step has to run before Step 2. It checks columns by position, and
  Step 2 moves them. When we put it after Step 2 by mistake it rejected every row.
  The row-count check still balanced, but the next script failed with
  "No usable rows", and that's how we caught it.

## Missing-value report (Sashvatha)
- Runs right after Step 0b, before Step 2 drops any columns, so it covers all 49
  original columns.
- Counts blank / NA / N/A / NULL values per column and writes
  data/clean/missing_information.tsv (field, missing count, total rows, percent).
- Report only, it doesn't change the data.

## Step 1: NTD ID / Legacy NTD ID standardization
- Observation: 130 Legacy IDs and 178 NTD IDs had 1-4 digits because they lost their
  leading zeros (King County shows "1", should be 0001 / 00001). 907 Legacy IDs are
  blank, 569 of them Reduced Asset Reporters. NTD ID is never blank, and each NTD ID
  has one Legacy ID value.
- Decision:
  - pad numeric IDs with zeros: Legacy to 4 digits, NTD to 5
  - leave rural (7R03-017) and tribal (6T02) formats alone
  - leave blank Legacy IDs blank and add a "Legacy ID Missing" (Yes/No) column
  - send any ID that doesn't match a valid format to rejected.tsv with the reason
  - find the columns by header name, not position
- Justification: NTD ID is complete and unique per agency, so we use it as the
  agency key. Nothing in the data says what a blank Legacy ID should be, and
  filling one in would mean making it up.
- Interpretation (the data doesn't prove this): the blank Legacy IDs may be newer
  agencies that never got one.
- Verification: 0 short IDs left, all IDs match a valid format, 0 rows rejected.
- Open question: in 29 rows the Legacy ID doesn't follow the usual NTD pattern
  (5222 --> 50519, Minnesota agencies). We left them unchanged.

## Step 1b: Invalid state codes
- Observation: line 63, Maryland Transit Administration, has State "MQ". Adam's
  check_states.sh found it first, and output/inspection.txt reports it now.
- Decision: for an invalid state, use the state from the same agency's other rows
  (matched by NTD ID), as long as they agree on one valid state. If they don't,
  the script sends the row to rejected.tsv with the reason.
- Justification: the typo doesn't tell you the state (MQ could be MD, MA, MI, MN, MO
  or MS), and neither does the city, since cities share names. The agency's own rows
  do: NTD ID 30034 is "MD" on all its other rows.
- Valid codes: 50 states + DC + PR, GU, AS, VI, MP.
- Verification: 1 fixed (MQ --> MD), 0 rejected. We tested with a fake invalid state
  on an agency that has one row. That row went to rejected.tsv, and clean +
  rejected still equaled raw.

## Step 2: Drop empty columns
- Observation: 17 of 49 columns are blank in all 4,369 rows. All 17 are
  "Questionable" flag columns (Operators Wages Questionable, Total Questionable, etc).
- Decision: drop any column that is blank in every row. awk reads the file twice
  to find them instead of using a fixed list, and the script logs each dropped
  column name to logs/cleaning.log.
- Kept: Vehicle Revenue Hours Questionable (44 values: 27 "W", 17 "Q") and
  Any data questionable? (Yes/No, 624 blank). These hold data, and Q3 needs them.
- Not dropped: columns that are mostly zero (Operators Wages has 3,733 zeros).
  The zeros are real values. Reduced and Rural reporters put one total in
  "Reduced Reporter Expenses" instead of the breakdown.
- Verification: 17 columns dropped, 33 left (49 - 17 + 1 added flag), every row
  has 33 fields.

## Step 3: Final verification
The script stops with an error (exit status 1) if any check fails, so you never
get a bad cleaned file without an error. Checks:
1. the cleaned file has 33 columns
2. cleaned rows + rejected rows = raw rows (4,368 + 1 = 4,369), so no row goes missing
3. no blank NTD IDs, no NTD ID under 5 digits or numeric Legacy ID under 4 digits,
   and "Legacy ID Missing" is Yes when the Legacy ID is blank and No otherwise
4. no column is blank in every row
5. every state code is valid
- Tested: we changed the expected column count to 34, and the script stopped with
  "ERROR: Check: expected 34 columns, found 33" and exit status 1.

## Testing
- Missing input: we renamed the raw CSV and ran the script --> "ERROR: Raw file
  missing or empty", exit status 1, no cleaned file.
- Rerun: we ran the script twice in a row --> same results both times (4,368 rows,
  33 columns, 1 rejected). Each run rebuilds from the raw file and starts a new log.
- Raw file: SHA-256 still starts with a815d3f3 after every run.