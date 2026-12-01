#!/usr/bin/env bash
# Usage: ./scripts/split_questionable.sh input.(csv|tsv) [output_dir]
#
# Splits a data file into two files based on the "Any data questionable?"
# column (a row is also treated as questionable if any individual
# "... Questionable" column has a value in it):
#   <name>_no_questionable.<ext>    rows with NO questionable data
#   <name>_questionable_only.<ext>  rows WITH questionable data
# Works on comma-separated (.csv) or tab-separated (.tsv) files; the delimiter
# is chosen from the file extension. Both outputs keep the header row, and rows
# are copied exactly as they appear in the input. Output goes next to the input
# file unless you give an output_dir. The input file is never modified.

file="$1"
if [[ -z "$file" || ! -f "$file" ]]; then
  echo "Usage: $0 input.csv|input.tsv [output_dir]" >&2
  exit 1
fi

outdir="${2:-$(dirname "$file")}"
mkdir -p "$outdir" || exit 1

name="$(basename "$file")"
ext="${name##*.}"
base="${name%.*}"
if [[ "${ext,,}" == "tsv" ]]; then delim="tab"; else delim="comma"; fi

clean="$outdir/${base}_no_questionable.${ext}"
quest="$outdir/${base}_questionable_only.${ext}"

awk -v clean="$clean" -v quest="$quest" -v delim="$delim" '
# Split one line into f[1..nf]. Tab files: plain split. CSV files: respect
# "quoted, fields" and "" escapes.
function parse(line,    i, c, inq, cur) {
  if (delim == "tab") { nf = split(line, f, "\t"); return }
  nf = 0; cur = ""; inq = 0
  for (i = 1; i <= length(line); i++) {
    c = substr(line, i, 1)
    if (inq) {
      if (c == "\"") {
        if (substr(line, i + 1, 1) == "\"") { cur = cur "\""; i++ }
        else inq = 0
      } else cur = cur c
    } else if (c == "\"") inq = 1
    else if (c == ",") { f[++nf] = cur; cur = "" }
    else cur = cur c
  }
  f[++nf] = cur
}

{
  line = $0
  sub(/\r$/, "", line)
  parse(line)

  if (NR == 1) {                         # header row: find the questionable columns
    for (i = 1; i <= nf; i++) {
      h = tolower(f[i]); gsub(/^[ \t]+|[ \t\r]+$/, "", h)
      if (h == "any data questionable?") anycol = i
      else if (h ~ /questionable$/)      qcols[++nq] = i
    }
    if (!anycol && !nq) {
      print "Error: no questionable columns found in header." > "/dev/stderr"
      exit 2
    }
    print $0 > clean
    print $0 > quest
    next
  }

  isq = 0
  if (anycol) {
    v = tolower(f[anycol]); gsub(/^[ \t]+|[ \t\r]+$/, "", v)
    if (v == "yes") isq = 1
  }
  for (k = 1; k <= nq && !isq; k++) {
    v = f[qcols[k]]; gsub(/^[ \t]+|[ \t\r]+$/, "", v)
    if (v != "") isq = 1
  }

  if (isq) { print $0 > quest; nquest++ }
  else     { print $0 > clean; nclean++ }
}
END {
  printf "Rows without questionable data: %d  -> %s\n", nclean, clean
  printf "Questionable rows:              %d  -> %s\n", nquest, quest
}' "$file"
