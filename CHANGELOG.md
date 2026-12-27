# Changelog

All notable changes to ShotMetrics are listed here, newest first.

## Unreleased

- The library shows a picture, the result, tags, the date and the storage used for each session.
- Added search, filters and sorting, and names, tags and notes for each session.
- Sessions can be duplicated, played with or without the overlay, and deleted after a question.
- Added trends: first shot, average split, total time, points and hit factor over time. Total time, points and hit factor
  are only shown for one stage or drill at a time, and runs that aren't fully scored are left out and counted.

## 0.2.0 (2026-12-27)

- Added the requirements (`docs/SPEC.md`) and the build plan (`docs/PLAN.md`).
- Added the app itself: an empty library, an About page with the version, and an app icon. The text is in English, and decimals follow the region.
- Added the logic for shot times, splits, scoring, hit factor, power factor and playback speed, with tests.
- Added safe storage: interrupted deletes are undone and lost recordings return to the library at launch.
- Added detection of the start beep and the shots in the sound, with sliders for sensitivity and echoes.
- Added import of videos from Photos and Files.
- Added recording, with a choice of lens, resolution and frame rate, focus lock, grid and level. While filming you see
  a clock, the number of shots and the last split. Whatever ends the recording, what was filmed is kept.
- Added a start signal of the app's own while filming, with a random delay and a par time.
- Added ShotMetrics to the share menu, so that a video can be sent to it from Photos.
- Added a screen with the times and splits of a run. Tap a shot to see it in the video, delete wrong ones, and
  add uncertain sounds that were shots.
- Added an editor: a waveform you can zoom, markers you can drag or nudge by milliseconds, looping, slow playback, trimming,
  and undo for every change.
- Added **Times from a timer**: write or paste the times of a real shot timer, and they are matched to the shots in the sound.
- Added a trim strip with a handle at each end of the video, and a button that fits the video to the run.
- The list shows two shots per row. Tap a number to score that shot; a filled number has a score.
- Added scoring of each shot, with points, hit factor, power factor, penalties and official time.
- Added the overlay: time, splits, scores and names drawn in the video, with fifteen templates and your own, and a designer
  where you move, resize, turn and style each element. The scoring is chosen for each element.
- The standard overlay has a large clock, a list with the newest shot on top and its time and split, and a box with total time,
  number of shots, best split and first shot. You choose what the list and the box show.
- Added a countdown to the beep, a summary at the end, tags, ten icons, and labels for numbers in the overlay.
- Overlay elements can fade, pop, grow, or be pushed in from any side, and show until the beep or after the last shot.
- Added full screen to the previews in the editor, the overlay designer and the export screen.
- Added a picture of the result to share, with or without the video behind.
- Added export for Messages, Instagram, TikTok and YouTube, with a choice of shape, resolution and format, saving to Photos,
  sharing, and the shots as a table (CSV). Date and place are left out unless you include them.
- Added `shotmetrics-report`, which measures how accurate detection is.
- Removed the MIT license: ShotMetrics will be a paid app, all rights reserved.

## 0.1.0 (2026-12-27)

- Project created.
