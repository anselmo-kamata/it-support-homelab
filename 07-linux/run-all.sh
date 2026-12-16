#!/usr/bin/env bash
# Reproduces every scenario and saves the real terminal output as evidence.
cd "$(dirname "$0")"
mkdir -p evidence
for n in 1 2 3 4 5 6; do
  bash scenarios.sh break "$n"
  { echo "# Scenario $n - $(hostname) - $(date '+%Y-%m-%d %H:%M')"; echo; bash scenarios.sh fix "$n"; } > "evidence/scenario-$n.txt" 2>&1
done
ls -l evidence
