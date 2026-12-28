"""Lists the tests that started but never ended, from the event files of a test run."""
import json
import sys

started, ended = set(), set()
for path in sys.argv[1:]:
    with open(path, errors="replace") as events:
        for line in events:
            try:
                payload = json.loads(line).get("payload", {})
            except ValueError:
                continue  # The last line can be cut off.
            if payload.get("kind") == "testStarted":
                started.add(payload.get("testID"))
            elif payload.get("kind") == "testEnded":
                ended.add(payload.get("testID"))
print(f"{len(started)} started, {len(ended)} ended. Not finished:")
for test in sorted(started - ended):
    print(f"  {test}")
