# Changelog

All notable changes to ShotMetrics are listed here, newest first.

## Unreleased

- Added the requirements (`docs/SPEC.md`) and the build plan (`docs/PLAN.md`).
- Added the app itself: an empty library, an About page with the version, English and Swedish, and an app icon.
- Added the logic for shot times, splits, scoring, hit factor, power factor and playback speed, with tests.
- Added safe storage: interrupted deletes are undone and lost recordings return to the library at launch.
- Added detection of the start beep and the shots in the sound, with sliders for sensitivity and echoes.
- Added import of videos from Photos and Files.
- Added recording, with a choice of lens, resolution and frame rate, focus lock, grid and level. While filming you see
  a clock, the number of shots and the last split. Whatever ends the recording, what was filmed is kept.
- Added ShotMetrics to the share menu, so that a video can be sent to it from Photos.
- Added a screen with the times and splits of a run. Tap a shot to see it in the video, delete wrong ones, and
  add uncertain sounds that were shots.
- Added `shotmetrics-report`, which measures how accurate detection is.
- Removed the MIT license: ShotMetrics will be a paid app, all rights reserved.

## 0.1.0 (2026-12-27)

- Project created.
