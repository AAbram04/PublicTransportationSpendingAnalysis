Public Transportation Spending Analysis
CS 131 Big Data - team project

TEAM MEMBERS
  Adam Abramyan, Sameer Indrayan, Sashvatha Anandh, Sai Akshaya Buddharaju

WHAT IT DOES
  takes the 2020 NTD operating expenses data (transit agencies in the US),
  cleans it, and answers 3 questions:
    q1  do some kinds of transit cost more to run per hour, and are they worth it
    q2  how much of the cost is labor, and does it change by mode and state
    q3  does keeping the questionable rows change the answers
  also looks at transit service per person by state (03_analyze.sh)

DATA
  the dataset is NOT included. put the csv here before running:
      data/raw/Operating_Expenses_by_Type_2020.csv
  source: https://www.apta.com/news-research/public-transit-statistics/national-transit-database-tables/
  sha-256 of the file we used: a815d3f36cb3c2f7ce7a0670fb9655efa25eaba212eef79366be7c20423b471f
  the raw file is only read, never changed

HOW TO RUN
  from the project folder:
      ./run_all.sh
  0 = worked, 1 = something failed (check logs/run.log)
  safe to run again, it rebuilds everything from the raw file
  needs bash, awk, sed, grep, sort, uniq, cut, wc
  charts need gnuplot (mac: brew install gnuplot), skipped if its not installed

SCRIPTS (run_all.sh runs them in this order)
  scripts/01_inspect.sh             checks the raw data, finds problems
  scripts/02_clean.sh               cleans the data
  scripts/cost_per_hour.sh          q1
  scripts/labor_analysis.sh         q2
  scripts/questionable_compare.sh   q3
  scripts/charts.sh                 makes the charts
  scripts/03_analyze.sh             service per person by state

WHERE TO LOOK
  output/inspection.txt                           problems found in the raw data
  data/clean/expenses_clean.tsv                   cleaned data
  data/clean/rejected.tsv                         rows we took out + why
  output/cost/cost_analysis.txt                   q1 answer
  output/labor/labor_analysis.txt                 q2 answer
  output/questionable/questionable_analysis.txt   q3 answer
  output/trends_and_unusual_patterns.txt          service per person by state
  charts/                                         5 charts for the report
  logs/                                           a log for every step, run.log has the whole run

FOLDERS
  run_all.sh   runs everything
  scripts/     all the scripts
  data/        raw and cleaned data
  output/      results
  charts/      charts
  logs/        logs
  docs/        data dictionary, cleaning journal, notes
  report.pdf   the report