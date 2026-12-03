# Data Dictionary

Raw file: data/raw/Operating_Expenses_by_Type_2020.csv
4,369 rows (one per agency + mode + type of service), 49 columns, comma separated.
Cleaned file: data/clean/expenses_clean.tsv, 4,368 rows, 33 columns, tab separated.
Blank and zero counts below are from the raw file (output/inspection.txt section 3).
All money columns are US dollars for 2020.

## Agency fields

| Field | Meaning | Type | Blank | Zero | Notes |
|---|---|---|---|---|---|
| Agency | transit agency name | text | 0 | | 39 have extra spaces, NTD 90012 listed as both "San Joaquin..." and " SanJoaquin..." |
| City | agency's city | text | 5 | | 16 have extra spaces |
| State | 2 letter state or territory code | text | 0 | | 1 invalid ("MQ"), fixed to MD in cleaning |
| Legacy NTD ID | old 4 character agency id | text | 907 | | 130 lost leading zeros, padded in cleaning, blanks flagged |
| NTD ID | current agency id, used as the agency key | text | 0 | | 178 lost leading zeros, padded in cleaning |
| Organization Type | kind of organization (city, independent authority, non-profit, tribe...) | text | 0 | | 13 values |
| Reporter Type | how much detail the agency reports (Full, Reduced, Rural...) | text | 0 | | only Full Reporters break costs into categories |
| Primary UZA Population | population of the census urban area the agency mainly serves | number | 0 | 2,290 | 0 = rural, no urban area |
| Agency VOMS | vehicles the agency runs at peak service, all modes | number | 0 | 604 | |

## Service fields

| Field | Meaning | Type | Blank | Zero | Notes |
|---|---|---|---|---|---|
| Mode | type of transit (codes below) | text | 0 | | 18 codes |
| TOS | type of service, who runs it (codes below) | text | 0 | | |
| Mode VOMS | vehicles at peak service for this mode | number | 0 | 655 | |
| Vehicle Revenue Hours | hours vehicles spent in passenger service | number | 0 | 655 | 1 row holds "No" (line 3065, shifted row), rejected in cleaning |

## Expense fields (dollars)

| Field | Meaning | Zero |
|---|---|---|
| Operators Wages | pay for drivers / operators | 3,733 |
| Other Salaries & Wages | pay for everyone else (mechanics, admin...) | 3,055 |
| Operators Paid Absences | vacation / sick pay for operators | 3,744 |
| Other Paid Absences | vacation / sick pay for other staff | 3,074 |
| Fringe Benefits | health insurance, pensions, payroll taxes | 3,056 |
| Services | outside services (contracts, consultants) | 3,147 |
| Fuel and Lube | fuel and lubricants | 3,365 |
| Tires | tires | 3,607 |
| Other Materials & Supplies | parts and supplies | 3,092 |
| Utilities | electricity, water, phone | 3,091 |
| Casualty and Liability | insurance and claims | 3,135 |
| Taxes | taxes | 3,923 |
| Purchased Transportation in Report | paid to a contractor to run service | 3,687 |
| Miscellaneous | anything else | 3,333 |
| Reduced Reporter  Expenses | one total for agencies that don't break costs out (header has a double space) | 1,973 |
| Total | total operating expense | 637 |
| Purchased Transportation Reported Separately | contractor cost reported outside Total | 4,318 |

None of the expense columns are blank. The zeros are real: Rural and Reduced reporters
put everything in "Reduced Reporter Expenses" and leave the categories at 0.
Labor (used in Q2) = Operators Wages + Other Salaries & Wages + Operators Paid Absences
+ Other Paid Absences + Fringe Benefits.
In 51 rows the categories don't add up to Total (47 PT, 3 TX, 1 shifted row).

## Questionable flag columns

| Field | Meaning | Notes |
|---|---|---|
| ... Questionable (17 columns, one after each expense column and Total) | flag if NTD questioned that value | blank in all 4,369 rows, dropped in cleaning. one header is misspelled "Casuality and Liability Questionable" |
| Vehicle Revenue Hours Questionable | flag on the hours value | 44 filled: 17 "Q", 27 "W", kept for Q3 |
| Any data questionable? | Yes / No for the whole row | 3,701 No, 44 Yes, 624 blank, kept for Q3 |

## Added in cleaning

| Field | Meaning |
|---|---|
| Legacy ID Missing | Yes if Legacy NTD ID is blank, No otherwise |

## Mode codes
HR Heavy Rail, LR Light Rail, CR Commuter Rail, MB Bus, RB Bus Rapid Transit,
CB Commuter Bus, DR Demand Response (paratransit), FB Ferryboat, SR Streetcar,
TB Trolleybus, VP Vanpool, YR Hybrid Rail, MG Monorail / Automated Guideway,
IP Inclined Plane, CC Cable Car, TR Aerial Tramway, PB Publico, AR Alaska Railroad.

## TOS (type of service)
DO Directly Operated by the agency, PT Purchased Transportation (contracted out),
TX Taxi, TN Transportation Network Company (e.g. Uber / Lyft).