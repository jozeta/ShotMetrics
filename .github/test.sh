#!/bin/bash
# Runs the logic tests. If they hang, it says which ones and what they are waiting for, and stops them long before the job's
# own limit.
# Usage: test.sh [seconds]
set -u
limit=${1:-480}
events=$(mktemp -d)

swift build --package-path ShotMetricsCore --build-tests || exit 1

guard() {
    sleep "$limit"
    touch "$events/stopped"
    printf '\n::error::The tests were stopped after %s seconds.\n' "$limit"
    for process in $(pgrep -f 'swiftpm-testing-helper|swiftpm-xctest-helper'); do
        ps -o pid=,etime=,time= -p "$process"
        # Each group of tests writes to its own file until all of them are done.
        file=$(ps -ww -o command= -p "$process" | sed -nE 's/.*--event-stream-output-path[ =]([^ ]+).*/\1/p')
        [ -f "$file" ] && python3 "$(dirname "$0")/unfinished.py" "$file"
        # What each thread is waiting for.
        sample "$process" 2 -mayDie 2>&1 | sed '/^Total number in stack/,$d' | cut -c1-220
        kill -9 "$process"
    done
}
guard > "$events/report.txt" 2>&1 &
guard=$!

swift test --package-path ShotMetricsCore --skip-build --event-stream-output-path "$events/tests.json" --event-stream-version 0
result=$?

if [ -e "$events/stopped" ]; then
    wait "$guard"
    cat "$events/report.txt"
    exit 1
fi
waiting=$(pgrep -P "$guard")
kill "$guard" $waiting 2> /dev/null
exit "$result"
