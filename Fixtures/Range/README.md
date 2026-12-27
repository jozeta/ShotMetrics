# Range recordings

Real recordings used to measure detection. **The media files are never committed**: they show and record real
people. Only this file and the JSON files with the correct times are in git.

## Add a recording

1. Copy (or link) the video into this folder.
2. Create a JSON file with the same name, for example `run1.json` for `run1.mov`:

```json
{
  "file": "run1.mov",
  "beep": 3.24,
  "shots": [5.90, 6.45, 6.77],
  "source": "Shot timer: 6 shots, total 9.53 s",
  "isConfirmed": true
}
```

- `beep` and `shots` are in seconds from the start of the video, not from the beep. Leave out `beep` if there is none.
- `source` says how the times were established.
- `isConfirmed` is `true` only when a person who knows the run has checked the times.

## Measure

```sh
swift run --package-path ShotMetricsCore -c release shotmetrics-report Fixtures/Range
swift run --package-path ShotMetricsCore -c release shotmetrics-report Fixtures/Range --draft       # every video
swift run --package-path ShotMetricsCore -c release shotmetrics-report Fixtures/Range --candidates  # for tuning
```

A detected shot counts as correct within 0.03 s of the reference time.
