# Build ShotMetrics: an iOS app for IPSC training video analysis

You are building **ShotMetrics**, a native iPhone app to be sold on the App Store. It records (or imports) a video of a person shooting an IPSC training run, finds the start beep and every shot in the audio, and draws an editable overlay with times, splits and score. Users can correct every marker on a waveform, design the overlay, compare two runs, and export for social media.

## How to work

1. Read this whole prompt. Check the installed Xcode, Swift and iOS SDK versions. If the folder already contains a project, inspect it before changing anything.
2. Write `CLAUDE.md` with the architecture, conventions, and build and test commands. Write `docs/PLAN.md` with the phases below split into small tasks.
3. Show me the plan and wait for my approval before writing app code.
4. Build one phase at a time. At the end of each phase: build, run the tests, commit, then tell me what works, what does not, and what I must test on a physical iPhone. **Stop and wait for my go-ahead before the next phase.**
5. Never claim something works if you have not run it. The simulator has no real camera and cannot validate gunshot audio, so list those checks for me.
6. Verify Apple API behaviour against current documentation when unsure. Do not guess.

## Technical baseline

- Swift 6 with strict concurrency, SwiftUI, minimum iOS 18, iPhone only. All main screens support portrait and landscape, especially the editor.
- Apple frameworks only: AVFoundation, Accelerate, Core Image, Core Text, Metal, SwiftData, Swift Charts, PhotosUI, StoreKit 2. Ask before adding any third-party dependency.
- Everything runs on the device. No account, server, analytics or tracking.
- Put the logic (detection, timing, scoring, comparison) in a local Swift package, `ShotMetricsCore`, with no UI imports so it can be tested quickly.
- Interface in English and Swedish through a String Catalog. (Changed 2026-12-27: English only for now, with the
  decimal sign of the phone's region. The Swedish translations are kept.)

### Code style

- Favour clarity over cleverness, with small types and functions that have explicit names.
- Add inline comments that explain the intent of each meaningful step.
- Handle errors properly for permissions, recording, storage, import, export and purchases. Never fail silently and never lose a recording.

## Core design rules

These prevent the most likely bugs. Do not break them.

1. **Original video is never modified.** Recordings are saved clean. Overlay, markers, score, trim and speed changes are stored as data and applied only in preview and export.
2. **Audio is the time reference.** Store each marker as an audio sample position plus sample rate on the asset timeline, never as a video frame number. Account for any offset between the audio and video tracks.
3. **One overlay renderer.** Preview and export must use the same rendering code: a custom `AVVideoCompositing` compositor used by both the player and the exporter. Do not build a SwiftUI preview and a separate export renderer. SwiftUI only draws selection handles and guides on top.
4. **The overlay is a pure function** of source time, session data and template. Any edit to a marker, score or style updates it immediately.
5. **Rounding:** calculate shot times from the beep, round to 0.01 s for display, and derive displayed splits from those rounded times so that the splits always add up to the total. Keep full precision in storage.
6. **Speed changes** need an explicit mapping between output time and source time. In slow motion, the overlay clock shows real elapsed time, not playback time.

## Features

### 1. Record and import

- Record with the rear camera: lens selection, 1080p or 4K, 30, 60 or 120 fps where supported, focus and exposure lock, level and grid. Default to 1080p at 60 fps, SDR.
- Write with `AVAssetWriter` to `.mov` using HEVC video and uncompressed PCM audio, so that sharp shot sounds survive. Use movie fragments so that a crash or phone call does not destroy the recording.
- Try to minimise iOS audio processing by configuring the audio session yourself in `measurement` mode. Verify on a device that it takes effect together with `AVCaptureSession`, and fall back safely if it does not.
- While recording, listen for the beep and shots, and show a live clock, shot count and last split on screen. These are provisional and not burned into the file. After stopping, run full analysis on the complete audio.
- Check free storage and microphone and camera permissions before recording. Handle interruptions and overheating.
- Import existing video from Photos and Files, including action camera footage and variable frame rate files. Imported video goes through the same analysis.

### 2. Beep and shot detection

- **Start beep:** find a sustained narrow-band tone (typically 1 to 5 kHz) and mark its onset. If there are several candidates, choose the best and let me pick another.
- **Shots:** find sudden broadband onsets, not just loud peaks, because gunshots overload the microphone. Combine high-pass filtering, short-time energy and spectral change with an adaptive threshold. Refine each result to the exact start of the sound.
- Suppress echoes and double triggers without removing genuinely fast splits. A split of 0.10 s must be detected as two shots.
- Give every detection a confidence value and show uncertain ones differently.
- Provide sensitivity and echo-filter sliders that update quickly from cached analysis. Re-running detection must not overwrite my manual edits without asking.
- If no beep is found, open the editor and ask me to place it.
- Put detection behind a protocol so that a Core ML model can replace it later.

### 3. Waveform editor

- Video on top, waveform timeline below, playhead synced to both. Pinch to zoom from the full clip down to milliseconds. Cache waveform peaks at several zoom levels so that scrolling is smooth.
- Clearly different markers for beep and shots, numbered, with split times between them.
- Drag to move, tap to select, add at playhead, delete, and nudge by 1 ms or 10 ms. Show a magnified view while dragging, with optional snapping to the nearest sound onset.
- Step to previous or next shot, loop around a shot, play at 0.25x and 0.5x, trim the clip, and full undo and redo.
- A shot list showing number, time, split and score. Selecting a row selects the marker, and the reverse.

### 4. Scoring and power factor

- Score **per shot**: select a shot and tap A, C, D, M (miss), NS (no-shoot), Steel, or Extra. Move to the next shot automatically so that a full run is quick to score. Unscored is a valid state.
- **Extra** means a make-up or extra shot that scores zero without a penalty. It is needed because only the required number of hits counts in IPSC, so adding up every shot would otherwise give a wrong score.
- Points: A is 5. C is 4 for Major and 3 for Minor. D is 2 for Major and 1 for Minor. Steel is 5. Miss and no-shoot are -10 each. Add procedurals (-10 each) at session level.
- Hit factor = total points after penalties, minimum zero, divided by time. Time defaults to the last shot, with an optional manual official time.
- Power factor = bullet weight in grains x velocity in ft/s / 1000. Accept m/s and convert. Alternatively, select Major or Minor directly.
- Division presets for handgun hold the Major and Minor thresholds, for example Open 160, Standard 170, and Minor 125. Keep these in one data file and verify every value against the current rules on ipsc.org. Flag anything you cannot verify.
- Show clearly when a score is incomplete.

### 5. Overlay designer

- Elements: running clock, shot number, current split, first shot time, split list, last shot score, running points, A/C/D/M counts, hit factor, power factor with Major/Minor, shooter name, division, stage or drill name, date, free text, and own logo image.
- Move, resize and rotate directly on the video, with snapping, alignment guides and safe areas for social media interfaces.
- Style: font, size, weight, text colour, background colour, opacity, corner radius, padding, outline, shadow, alignment, layer order, and show or hide. Separate colours for A, C, D and M.
- Timing: always visible, from the beep, or briefly after each shot. Simple fade and pop animations.
- Use positions relative to the frame, and allow a separate layout per aspect ratio.
- Ship five good templates: Minimal, Broadcast, Split List, Score Focus and Social Vertical. Users can save, duplicate, rename and reuse their own templates.
- Digits must be monospaced so that the clock does not jitter. Undo and redo apply here too.

### 6. Sessions library

- Save automatically. Each session has a thumbnail, shooter, date, stage or drill, division, power factor, tags, notes and results.
- Search, filter, sort, rename, duplicate and delete with confirmation. Play any saved session with the overlay on or off.
- Show storage used per session.

### 7. Compare two sessions

- Choose any two sessions, from the same or different shooters.
- Layouts: side by side, stacked, picture in picture, and **ghost** (both runs blended in one frame).
- Sync on the beep by default, or on any chosen shot in each run, with fine offset adjustment. When one run ends first, hold its last frame.
- Ghost mode: adjustable opacity, plus manual position, scale and rotation to align the two videos. Tell the user that it works best with a camera on a tripod in the same place.
- Comparison table: time, split and score per shot, the difference per shot, and accumulated lead. Show who leads during playback, using text or symbols as well as colour.
- When shot counts differ, pair by shot number and let me insert a gap to realign the rest. Never present an unpaired shot as a time difference.
- Summary: total time, first shot, average, fastest and slowest split, points and hit factor.
- Save a comparison as its own project with its own overlay, and export it as one video. Audio: run A, run B, both, or none.

### 8. Slow motion and highlights

- Apply slow motion to a selected range or around selected shots. Use 120 fps source frames when available. Choose muted or slowed audio.
- Create a highlight reel from selected shots with adjustable time before and after each. Merge ranges that overlap.
- The same tools work on a comparison, with both runs slowed identically.

### 9. Trends and statistics

- Swift Charts showing first shot time, average split, total time, points and hit factor over time.
- Filter by shooter, stage or drill, division, tag and date. Tap a point to open that session.
- Only plot like with like: ask for a stage or drill before showing trends for total time or hit factor. Exclude incomplete scores from score charts and say how many were excluded.

### 10. Export

- With overlay or without. Aspect ratios 9:16, 4:5, 1:1, 16:9 and original, with fit, fill and manual crop position.
- Presets named for Instagram and TikTok, YouTube, and Messaging. MP4 with H.264 or HEVC and AAC audio, at 720p, 1080p or 4K. Never upscale silently.
- Progress, cancel, estimated size and sensible behaviour if the app goes to the background. Then save to Photos or open the share sheet.
- Export shot data as CSV. Remove location and device metadata from exported video by default.
- No forced watermark.

### 11. Purchase

- Free download with a one-time "ShotMetrics Pro" purchase through StoreKit 2, including restore purchase and Family Sharing.
- Free: record, detect, edit, score, and three overlay exports in total. Pro: unlimited overlay exports, comparison, highlights, trends and custom templates. Exporting the user's own video without overlay is always free.
- Keep all access rules in one `Entitlements` type so that the model is easy to change. Include a StoreKit configuration file for local testing.

## Design

Dark by default for a sports instrument feel, high contrast that is readable in sunlight, and large touch targets for cold or gloved hands. The video and waveform are the focus, so keep controls restrained. Avoid military styling, blood and weapon graphics. Support Dynamic Type outside the video canvas, VoiceOver and Reduce Motion.

## Privacy and App Store

- Clear purpose texts for camera, microphone and photo access. Request add-only Photos access for saving, and use the system picker for import.
- Include a correct `PrivacyInfo.xcprivacy` file. Apply iOS file protection to stored data without breaking active recording.
- Validate imported files, and escape CSV cells that begin with `=`, `+`, `-` or `@` when they come from user text.
- Present the app as a training aid for a sport. Do not add anything that helps buy firearms or ammunition. Keep the icon and screenshots free of people aiming weapons.
- State in the app that the times are for training and not certified match timing. Mention that sound takes about 3 ms per metre to reach the phone, so results can shift slightly when the shooter moves nearer or farther away.
- Show a short safety note at first launch: follow range rules and the range officer, and set up the phone before the firearm is handled.

## Tests

- Build a synthetic audio generator with beeps, shots, echoes, clipping, wind, neighbouring shots and splits down to 0.10 s. Use fixed random seeds.
- Targets on the clean synthetic set: every beep and shot found, no false shots, and onsets within 5 ms. Report precision, recall and timing error for the noisy set.
- Create `Fixtures/Range/` for my real recordings with a JSON file of correct times, and a command that prints the same report. Synthetic results do not prove real-world accuracy, so say so.
- Unit test timing, rounding, scoring for Major and Minor, Extra shots, penalties, hit factor, comparison with different shot counts, and speed mapping.
- Test that a preview frame and an exported frame at the same time show the same overlay, allowing for compression.
- UI test: import a sample, move a marker, see the overlay time change, and export.

## Phases

1. **Foundation:** project, data model, `ShotMetricsCore`, timing and scoring logic with tests.
2. **Detection:** import, analysis, synthetic tests and a simple results screen. **I test with real range recordings here. Do not continue until detection is good enough.**
3. **Recording:** camera, live detection and crash-safe saving.
4. **Editor:** waveform, markers, undo and scoring.
5. **Overlay and export:** shared renderer, designer, templates and export presets.
6. **Library and trends.**
7. **Comparison:** all four layouts, sync, difference table and dual export.
8. **Slow motion and highlights.**
9. **Release:** purchase, onboarding, Swedish, accessibility, performance, privacy file and App Store checklist.

## Not in this version

Do not build these, but avoid design choices that block them: automatic split labels (transition, reload, movement), filtering out shots from neighbouring bays, app-generated start beep and par time, Bluetooth shot timers, Apple Watch remote, PractiScore import, iPad layout, iCloud sync, and comparing more than two runs.

Start with steps 1 to 3 under "How to work".
