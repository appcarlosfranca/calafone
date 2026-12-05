#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
javac -d "$out" native/android/Rules.java tests/RulesTest.java
java -cp "$out" br.com.calafone.screening.RulesTest
