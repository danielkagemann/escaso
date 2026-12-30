#!/bin/sh
# Führt die Unit-Tests aus; braucht nur die Command Line Tools.
# Einzelne Tests: ./test.sh --filter countdown
# Mit Abdeckung je Datei: ./test.sh --coverage
cd "$(dirname "$0")"
[ "$1" = --coverage ] || exec swift test "$@"
shift
swift test --quiet --enable-code-coverage "$@" || exit
data=$(dirname "$(swift test --show-codecov-path)")
echo
echo "Getestete Zeilen:"
xcrun llvm-cov report "$data/../EscasoTests.xctest/Contents/MacOS/EscasoTests" -instr-profile="$data/default.profdata" Sources |
    awk 'NF > 9 && $1 != "Filename" { printf "%-20s %7s\n", $1, $10 }'
