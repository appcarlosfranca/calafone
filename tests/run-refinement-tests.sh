#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
javac -d "$out" native/android/Rules.java tests/RefinementTest.java native/android/ProfileSchedule.java tests/ProfileScheduleTest.java
java -cp "$out" br.com.calafone.screening.RefinementTest
java -cp "$out" ProfileScheduleTest
