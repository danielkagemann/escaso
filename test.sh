#!/bin/sh
# Führt die Unit-Tests aus; braucht nur die Command Line Tools. Einzelne Tests: ./test.sh --filter countdown
cd "$(dirname "$0")"
exec swift test "$@"
