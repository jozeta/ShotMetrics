#!/usr/bin/env python3
"""Runs the logic tests. If they hang, it says which ones and what they are waiting for, and stops them long before the
job's own limit.

Usage: test.py [seconds]
"""
import json
import os
import re
import signal
import subprocess
import sys
import tempfile

PACKAGE = ["--package-path", "ShotMetricsCore"]


def output(*command):
    return subprocess.run(command, capture_output=True, text=True, errors="replace").stdout


def started_by(parent):
    """Every process that this one started, directly or not."""
    children = {}
    for line in output("ps", "-axo", "pid=,ppid=").splitlines():
        process, its_parent = map(int, line.split())
        children.setdefault(its_parent, []).append(process)
    found, left = [], [parent]
    while left:
        new = children.get(left.pop(), [])
        found += new
        left += new
    return found


def unfinished(path):
    """The tests that started but never ended."""
    started, ended = set(), set()
    with open(path, errors="replace") as events:
        for line in events:
            try:
                payload = json.loads(line)["payload"]
            except (ValueError, KeyError):
                continue  # The last line can be cut off.
            if payload.get("kind") == "testStarted":
                started.add(payload.get("testID"))
            elif payload.get("kind") == "testEnded":
                ended.add(payload.get("testID"))
    return sorted(started - ended)


def report(process):
    print("\n==", output("ps", "-o", "pid=,etime=,time=,comm=", "-p", str(process)).strip())
    # Each group of tests writes to its own file until all of them are done.
    command = output("ps", "-ww", "-o", "command=", "-p", str(process))
    path = re.search(r"--event-stream-output-path[ =](\S+)", command)
    if path and os.path.exists(path[1]):
        print("Not finished:", *unfinished(path[1]), sep="\n  ")
    # What each thread is waiting for.
    stacks = output("sample", str(process), "2", "-mayDie").split("Total number in stack")[0]
    print("\n".join(line[:220] for line in stacks.splitlines()))


def stop(tests):
    for process in [*started_by(tests.pid), tests.pid]:
        try:
            os.kill(process, signal.SIGKILL)
        except ProcessLookupError:
            pass  # It ended by itself.


def main():
    limit = float(sys.argv[1]) if len(sys.argv) > 1 else 480
    subprocess.run(["swift", "build", *PACKAGE, "--build-tests"], check=True)
    with tempfile.TemporaryDirectory() as folder:
        events = ["--event-stream-output-path", f"{folder}/tests.json", "--event-stream-version", "0"]
        tests = subprocess.Popen(["swift", "test", *PACKAGE, "--skip-build", *events])
        try:
            return tests.wait(timeout=limit)
        except subprocess.TimeoutExpired:
            print(f"\n::error::The tests were stopped after {limit:.0f} seconds.")
            for process in started_by(tests.pid):
                report(process)
            return 1
        finally:
            # Also when this script is interrupted.
            if tests.poll() is None:
                stop(tests)


if __name__ == "__main__":
    sys.exit(main())
