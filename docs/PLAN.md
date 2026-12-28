# ShotMetrics: build plan

Status: **approved by Johan on 2026-12-27, phase 1 built.** The requirements are in [SPEC.md](SPEC.md). This file
says how and in what order they get built. If the two disagree, SPEC.md wins, except for the points under
"Changes to the spec".

Work stops at the end of every phase until Johan says go. Each phase ends the same way:

1. Build, lint and run all tests.
2. Run `/code-review` and fix what is real.
3. Update README, CLAUDE.md and CHANGELOG, and commit locally.
4. Report what works, what does not, and what to test on a physical iPhone.

Tasks are written test first. A task marked **[device]** can't be proven in the simulator.

## Checked on 2026-12-27

### Tools

| Item | Found |
|---|---|
| Xcode / Swift | 27.3 (27C47) / 6.4.4 |
| iOS SDK | 27.3 |
| Simulator runtime | iOS 27.0 only. **No iOS 18 runtime**, so the minimum version is untested until one is installed |
| Linters | SwiftLint and gitleaks installed |
| Signing | An Apple Development identity is in the keychain |
| Existing project | Scaffold only: no Xcode project, no app code |

### Apple APIs

| Question | Finding | Source |
|---|---|---|
| Can we keep our own audio session mode while recording? | Yes, as documented: with `automaticallyConfiguresApplicationAudioSession = false` the capture session "will not change any of its properties". It also stops choosing the microphone for us, so we must do that | `AVCaptureSession.h`, SDK 27.3 |
| What does `.measurement` do? | "Minimize the effect of system-supplied signal processing" and "disables some dynamics processing". It does **not** promise that automatic gain is off. **[device]** | `AVAudioSessionTypes.h`, SDK 27.3 |
| Movie fragments | Supported for QuickTime movies, off by default, must be set before writing starts | Apple docs, `movieFragmentInterval` |
| One compositor for preview and export | `AVVideoCompositing` works with the player item, export session, image generator and asset reader output | Apple docs, `AVVideoCompositing` |
| `AVMutableVideoComposition` | Deprecated from iOS 26 in favour of `AVVideoComposition.Configuration` (iOS 26+). With iOS 18 as minimum, both sit behind one small factory | Apple docs |
| AAC start padding | Buffers can carry trim attachments. Use `CMSampleBufferGetOutputPresentationTimeStamp`, which includes the trim, never the buffer count | `CMSampleBuffer.h`, SDK 27.3 |
| Export in the background | `BGContinuedProcessingTask` is iOS 26+. GPU use needs an entitlement and is not on all devices; developers report it missing on iPhone. Assume a GPU export can't continue in the background | `BGTaskRequest.h`, Apple forums |
| Family Sharing | Supported for non-consumables. Can't be turned off again once enabled | Apple tech talk (2021), StoreKit docs |
| Privacy file reasons | Disk space `E174.1` and `85F4.1`, UserDefaults `CA92.1`, file timestamps `C617.1` and `3B52.1`. Final list depends on the calls we end up using | Apple docs |

Uncompressed PCM with movie fragments in `.mov`: a file copied before it was finished is readable up to its last
fragment (tested on macOS by `AudioFileReaderTests`). Not verified on an iPhone yet (task 2.2).

### IPSC rules

ipsc.org refuses automated access, so these come from a copy of the *IPSC Handgun Competition Rules, January
2026 Edition* (marked-up version, final 29 Dec 2025) on the Hungarian federation's site, mdlsz.com. **Johan
should compare them once with the PDF on ipsc.org before release.** PCC, Mini Rifle and the rifle limits come from the
*Combined Competition Rules (6 disciplines), January 2026 Edition*, read from a South African club's site.

| Division | Major | Minor | Note |
|---|---|---|---|
| Open | 160 | 125 | Major needs a bullet of at least 120 grains |
| Standard | 170 | 125 | |
| Classic | 170 | 125 | |
| Revolver | 170 | 125 | 7 rounds or more in the cylinder: Minor only |
| Production | not available | 125 | |
| Production Optics | not available | 125 | |
| Optics | not available | 125 | Appendix D6 |
| PCC Optics, PCC Iron | not available | 125 | Combined rules, Appendix D10 |
| Mini Rifle Open, Mini Rifle Standard | not available | none | Combined rules, 5.6.1 and Appendix D9 |
| DMR | 320 | 150 | Not an IPSC division. Has the limits of IPSC Rifle (Appendix D7) |

- Power factor ignores all decimals: 124.9999 is not 125 (rule 5.6.3).
- Steel 5, miss -10, no-shoot -10 (9.4, Appendix C). Stage minimum is zero (9.5.5).
- Hit factor uses the time to two decimals (9.2.1.1).
- One bullet can earn a score **and** a no-shoot penalty (9.5.3).
- A 5, C 4 (Major) or 3 (Minor), D 2 (Major) or 1 (Minor) (Appendix B2). Same as SPEC.md.

## Changes to the spec, approved by Johan on 2026-12-27

1. **A small test recorder moves from phase 3 to phase 2.** The Camera app compresses and processes sound; our
   recorder is meant not to. If detection is approved only on Camera app clips, it is approved on different
   audio from what the app will record. Phase 2 gets a bare developer screen that records and shares a file.
2. **Counters for misses and no-shoots without their own shot.** Scoring per shot can't express a target that
   was never fired at (a miss with no shot), or one bullet that scores and also hits a no-shoot. The session gets
   "additional misses" and "additional no-shoots" next to procedurals.
3. **Range videos stay out of git.** They show and record real people. `Fixtures/Range/` commits only the JSON
   files with correct times; media files are ignored.

## Decided by Johan on 2026-12-27

- Open source under GPLv3 since 2026-12-27, with Johan as the only copyright holder. Before that, all rights reserved.
- The app gets its own look instead of Låda Glass.
- One video holds one run. A video with several runs is trimmed or duplicated, one session for each.
- An iOS 18 simulator for testing the minimum version. Xcode 27.3 offered none of the versions tried (18.0,
  18.1, 18.2, 18.3.1, 18.4, 18.5, 18.6), so this is **still open** and must be solved before release.

## Architecture decisions

**Targets.** `ShotMetrics` (app), `ShotMetricsCore` (local package, iOS 18 and macOS 15, no UI imports),
`shotmetrics-report` (command-line tool in the package) and the test targets. Building Core for macOS lets
detection run on the Mac against real clips, without a simulator. The Xcode project uses folder-synchronised
groups, so no project generator is needed.

**Time.** `AudioPosition` holds an `Int64` sample index and a sample rate. The audio track's start offset is
stored per asset, and asset time = track start + index / rate. Displayed times are whole hundredths stored as
integers: a shot time is rounded once from the beep, half up, and splits are subtractions of those integers,
so they always add up.

**Markers.** Every marker has an ID, position, confidence and origin (detected, moved or added by the user).
Deleted detections are remembered. Re-running detection keeps everything the user touched and asks before
replacing it.

**Detection.** Two steps behind a `ShotDetecting` protocol:

1. *Analyse* (slow, cached): decode to mono float, high-pass filter, then short-time energy and spectral change.
2. *Pick* (fast, runs again on every slider change): adaptive threshold, comparison with the loudness of the
   run's own shots, echo suppression, confidence, then refinement to the exact onset.

The live detector shares step 1's signal code but has its own simpler picker, and its result is thrown away
after the full analysis.

**Rendering.** `OverlayScene.make(sourceTime:session:template:)` in Core is a pure function that returns what
to draw. `OverlayRenderer` in the app draws a scene with Core Text and Core Image. One compositor uses it for
preview, export and thumbnails. Speed changes are a `TimeMap` between output and source time, designed in phase
1 even though slow motion comes in phase 8.

**Storage.** SwiftData holds searchable fields. Markers, scores and overlay are one versioned `Codable`
document per session. Video lives in `Application Support/Sessions/<id>/`, caches in `Caches/`. The schema is
versioned from the start.

**Shot table (CSV).** The format follows the phone's region: semicolons and a decimal comma where numbers are written
that way, as in Sweden, otherwise commas and a decimal point. Excel splits a file on the list separator of its own
region, so one fixed format would end up in a single column for some users. The price is that a file sent between
such countries may need Excel's import. The file is UTF-8 with a byte order mark, which Excel needs for å, ä and ö.
Text is always quoted, and a sign that could start a formula gets an apostrophe, also after a delimiter inside the
text. Not yet opened in Excel.

**File protection.** Files being recorded stay writable when the phone locks
(`completeUntilFirstUserAuthentication`); finished files get stricter protection. **[device]**

**Free export count.** Kept in the Keychain and counted only after an export succeeds, so a failed export costs
nothing.

## Phase 1: Foundation

- [x] 1.1 Xcode project, targets, Swift 6 strict concurrency, iOS 18, iPhone only, version read from `VERSION`
- [x] 1.2 Stack entries in `.gitignore`, `.swiftlint.yml`, CI for lint and Core tests, placeholder app icon
- [x] 1.3 `SamplePosition`, track offset and conversions
- [x] 1.4 Rounding, shot times and splits; test that random runs always add up
- [x] 1.5 Marker model: numbering, origin, add, move, delete; shots before the beep
- [x] 1.6 Division data file with rule references; power factor with truncation and m/s conversion
- [x] 1.7 Scoring: Major, Minor, Steel, Extra, penalties, counters, zero floor, incomplete state, hit factor
- [x] 1.8 `TimeMap`: identity, trim, speed ranges, mapping in both directions
- [x] 1.9 SwiftData models, versioned document, storage folders, recovery of leftover files at launch
- [x] 1.10 `Entitlements` type (all access open for now) and the String Catalog with English and Swedish
- [x] 1.11 Empty app shell with an About page showing the version

**Done when:** Core tests pass, and the app starts in the simulator in portrait and landscape.

## Phase 2: Detection

- [x] 2.1 Seeded synthetic audio generator: beeps, shots, echoes, clipping, wind, neighbours, 0.10 s splits
- [ ] 2.2 Test recorder (built, not yet tried on a phone): `measurement` mode, HEVC, PCM, movie fragments. Includes a side-by-side recording
      with and without `measurement` mode **[device]**
- [x] 2.3 Audio decoding with trim and track offset, tested with generated PCM and AAC files
- [x] 2.4 Analysis step and its cache
- [x] 2.5 Beep detection with ranked candidates
- [x] 2.6 Shot picking, echo suppression, confidence and onset refinement
- [x] 2.7 Sensitivity and echo-filter settings on cached analysis
- [x] 2.8 `shotmetrics-report`: precision, recall and timing error for synthetic and range sets
- [x] 2.9 `Fixtures/Range/` with the JSON format and instructions
- [x] 2.10 Import from Photos and Files with validation, variable frame rate, clear errors
- [x] 2.11 Simple results screen: beep, shots, splits, confidence, sliders

**Done when:** the clean synthetic set has every beep and shot, no false shots and onsets within 5 ms; the noisy
set is reported; **and Johan accepts the result on real range recordings.** Synthetic results do not prove
real-world accuracy.

**Measured on 2026-12-27.** Synthetic, 40 recordings each: clean 100 % precision and recall; noisy 100 % precision and
99.8 % recall. Range recordings: three phone clips 67 of 67 shots and no false ones, two of them confirmed by
Johan; five head camera clips 129 of 131 shots and 24 false ones, against times checked by Johan. The
settings were tuned on these same eight clips.

**First fair test:** five more head camera clips, checked by Johan and not used for tuning. The unchanged detector found
100 of 104 shots and counted 15 false ones. Three of the four missed shots were offered as uncertain. That is about
as good as on the clips used for tuning, so the method carries over to new recordings from the same camera. There is
no such test yet for phone clips or another range.

**Very fast splits (decided by Johan).** A sound less than 0.13 s after a counted shot is offered as uncertain instead of
counted. The fastest checked split is 0.134 s, and 10 false shots disappeared for one real shot that now needs a tap.
After the review fixes, all 13 clips together: 292 of 303 shots,
29 false. The spec's 0.10 s splits are still heard, but need that tap.

**What tells a shot from other noises.** Loudness says little in the head camera clips, because the camera evens it
out. The echo of the place 60 to 100 ms later does: a shot fills it, a reload doesn't. It is compared with the
typical shot of the same recording, and the limit follows how far apart shots and noises are in that recording.
This took the false shots in the checked clips from 53 to 24.

**Received on 2026-12-27:** 13 clips of 22 to 52 seconds in `~/Desktop/shooting/`, H.264 with AAC sound. They come
without correct times, so those have to be established and confirmed by Johan. Copies used for tests go in
`Fixtures/Range/`, never the originals.

**Still needed from Johan:** the shot timer's times for some of the clips if they exist, and more clips from the range, with the shot timer's times written down. At least one with
fast splits, one with a neighbouring bay active, one indoors or near walls, and some from the test recorder.

## Phase 3: Recording

- [x] 3.1 Permission, storage and heat checks, with a useful message for each refusal
- [x] 3.2 Capture pipeline: lens, resolution, frame rate, only combinations the phone supports
- [x] 3.3 Focus and exposure lock, level and grid
- [x] 3.4 Safe audio session setup with fallback, reusing what 2.2 taught us
- [x] 3.5 Live detection and on-screen clock, count and last split
- [x] 3.6 Interruptions: phone call, lock, background, low storage, overheating; always keep what was filmed
- [x] 3.7 Recovery at launch of a recording that was cut off
- [x] 3.8 Full analysis after stop, and automatic save as a session
- [x] 3.9 Share extension, so that a video can be sent to the app from Photos (asked for on 2026-12-27)

**Built, but not run on an iPhone.** The simulator has no camera, so `PhoneCamera` has only been compiled. The state
handling around it is tested with `FakeCamera`. Sharing was run from Photos in the simulator.

**To check on an iPhone:**

1. Film with each lens, resolution and frame rate. Is the picture the right way up, in portrait and landscape?
2. Are sound and picture in sync, at the start and the end of a recording of a few minutes?
3. Does the clock start at the beep, and does the shot count follow?
4. Take a phone call while filming, and film again after a call with the recording screen still open. Is there sound?
5. Lock the phone while filming, and leave the app while filming. Is the recording in the library?
6. Force-quit the app while filming. Does the recording come back at the next start, and how much is missing?
7. After filming, does the video play through the loudspeaker?
8. Lock focus and exposure, then close and open the recording screen. Is it unlocked?
9. Send one video and several videos from Photos.
10. Turn on the start signal and film a dry run and a run with shots, with and without a par time. Is the beep loud enough, is it
    found as the start, and is the par signal left out? Does the picture or the sound of the recording hiccup when it plays?
11. Try the start signal with the volume low, with headphones, and with a phone call before the beep.

**Live detection** runs the normal detector on the last 3 seconds of sound, five times a second. On the 13 range clips
it ended with 313 shots where the full analysis has 321, never with more in any clip, and took about 1.3% of real time
on the Mac. The full analysis replaces it when the recording is opened.

**The start signal** (asked for on 2026-12-27) is a steady tone at 2.6 kHz for half a second. The par signal is a warble that swells
for 0.3 seconds: a beep stays on its tone and a shot starts suddenly, so the detector takes it for neither. Tests check
that with made-up sound, live and afterwards, with shots before, during and after it, with echo, noise and a distorted
loudspeaker. The loudspeaker is only chosen for the recording when the signal is on, so other recordings are as before.
Measurement mode, which keeps the shots clear, also plays a little quieter.

**The share extension can't open the app**, because iOS doesn't let it. It puts a copy in a folder that both can
reach (the app group `group.app.shotmetrics`), and the app imports it the next time it becomes active.

**Done when:** state handling is tested with a fake camera, and Johan has checked on a phone: all modes, a phone
call, force-quitting while recording, and sound and picture in sync.

## Phase 4: Editor

- [x] 4.1 Waveform peaks at several zoom levels, cached
- [x] 4.2 Timeline drawing, pinch zoom, scrolling, playhead synced with the player
- [x] 4.3 Beep and shot markers, uncertain ones shown differently in shape as well as colour
- [x] 4.4 Drag with magnifier and snapping; add, delete, nudge 1 and 10 ms
- [x] 4.5 Previous and next shot, loop, 0.25x and 0.5x, trim
- [x] 4.6 Undo and redo for every edit
- [x] 4.7 Shot list linked to the timeline
- [x] 4.8 Quick scoring with automatic step to the next shot, penalties, official time, power factor
- [x] 4.9 Placing a missing beep, choosing another beep, re-running detection without losing edits
- [x] 4.10 VoiceOver actions for markers, landscape layout

**Done when:** a UI test imports a sample, moves a marker and sees the time change.

**Decisions**

- The playhead stays in the middle of the waveform, which moves under it. A new shot lands under the white line.
- Undo keeps whole versions of the session (up to 200 steps, until the screen is closed), so nothing can be forgotten.
- The beep can be moved but not deleted, because every time depends on it.
- A dragged marker snaps to the start of a sound within 10 points, at most 50 ms. This can be turned off.
- Times from a real timer are laid over the shots, and the markers move to exactly those times. A sound can be 0.05 s from its
  time: less than half of the fastest splits, so two shots are never mixed up. The beep moves only if at least two shots, and
  more than now, fit another place. Nothing changes until the user has seen what will.
- The waveform is kept in four-fold levels, one byte per value, with 16 samples per value at the finest.
- It shows sudden high tones (`SuddenSound`) and not loudness, because action cameras level the sound. Measured on the 13 range
  recordings, 300 of 303 shots reach at least 30 % of the height, half of them all of it, and the time between them has 4 % on average.
  The scale is the same in all of a recording and is set by the marked shots.
- A steady tone such as the start beep hardly shows in that waveform. Other possible beeps are marked while the beep is selected. A beep
  that detection missed altogether has to be found by listening.

**To check on an iPhone:** pinch zoom, dragging markers with a finger, smooth scrolling in a long recording, sound at
0.25x and 0.5x, looping, VoiceOver, and the magnifier with the phone held sideways. The simulator tests cover dragging and the buttons, but not these.

## Phase 5: Overlay and export

- [x] 5.1 Overlay model: elements, style, timing, relative positions, layout per aspect ratio
- [x] 5.2 `OverlayScene` with tests for every element
- [x] 5.3 `OverlayRenderer` with monospaced digits
- [x] 5.4 Compositor in the player, refreshing a paused frame after an edit
- [x] 5.5 Export: aspect ratio, fit, fill, crop, presets, no silent upscaling
- [x] 5.6 Test that a preview frame and an exported frame show the same overlay
- [x] 5.7 Five templates, and saving, duplicating and renaming your own
- [x] 5.8 Designer: move, resize, rotate, snapping, guides, safe areas, undo
- [x] 5.9 Animations, and Reduce Motion in the app's own interface
- [x] 5.10 Progress, cancel, estimated size, going to the background, disk full
- [x] 5.11 Metadata removal, save to Photos, share sheet, CSV with escaped cells

**Done when:** the UI test runs from import to export, and Johan has sent one export through Messages and one to
Instagram and found the text readable. This is the first version that covers the original goal: splits in a
video that can be shared.

**Status:** built, and the UI test runs from import to export. The rest of "done when" needs an iPhone.

**Found out**

- The iOS 27 simulator's `AVPlayer` fails (-11800, -12784) with any video composition, also Apple's own
  `videoComposition(withPropertiesOf:)`. The image generator and the export work there. In a player on a Mac the same
  compositor plays at full speed and redraws a paused frame.
- The safe areas come from advertising guides, not from Instagram or TikTok, and the guides disagree (20 to 40 % at the bottom).

**Decisions**

- Split list is the default overlay and Messaging the default export, since the goal is splits in a video sent to friends.
  Messaging is 1080p, as Johan asked (720p at first).
- Scoring is chosen for each element that can have it, off by default except in Score focus and Everything. Elements that are
  nothing but scoring have no switch: adding or hiding them is the choice. Designs from when there was one switch for the
  overlay keep what they showed. A score whose colour can't be read on its box gets the colour of the text.
- The order in the list is the order in depth, with the front at the top. There are no other buttons for it.
- The result as a picture is drawn by the same renderer, in 4:5, and never has the date.
- The look follows the shot timer apps shooters know: white text with a shadow, dark grey see-through boxes where there are
  several lines, and lime for splits and the best one.
- In 9:16 the standard overlay keeps to what Instagram and TikTok leave free. The other templates use the whole picture, apart
  from Social vertical, which is made for those apps.
- The countdown shows whole seconds left. **Fit to the run** keeps 2 seconds before the beep, so there it starts at 2.
- The icons are drawn by the app: Apple's symbols are for interfaces, and a video is not one.
- HDR recordings are exported in standard colours (BT.709), and at most 60 frames per second (30 for Messaging).
- An export starts over if the app is left. Continuing in the background needs iOS 26 and may not get the GPU.
- Undo in the designer covers what was done there. Export settings are saved but not undone.
- Own templates are files outside the database. A session has its own copy, so changing a template changes no old video.
- Logos that are no longer used are not deleted yet.

**To check on an iPhone**

- [ ] The overlay is visible in the editor, designer and export screen, follows playback smoothly, also with 4K and 60 fps
- [ ] A 120 or 240 fps recording plays smoothly in the editor, at 1x and 0.25x: the preview draws every recorded picture
- [ ] A change made while paused is seen at once
- [ ] Voice Control in full screen: "Tap Video" brings the controls back
- [ ] Full screen opens and closes without losing the picture or the place, also while playing and when the phone is turned
- [ ] Move and pinch with fingers, and drag the resize and the rotate handle, also on a small element
- [ ] Export of a 4K recording: how long it takes, heat, and that sound and picture stay together
- [ ] An HDR recording looks right after export
- [ ] Leave the app during an export and come back
- [ ] Save to Photos, both allowed and not allowed
- [ ] Send one export through Messages and one to Instagram: is the text readable, and clear of Instagram's buttons?
- [ ] A logo with a transparent background
- [ ] The shot table opened in Excel or Numbers, with å, ä and ö
- [ ] VoiceOver in the designer
- [ ] All of it on iOS 18, which couldn't be tested here

## Phase 6: Library and trends

- [x] 6.1 Library list with thumbnails, details and storage used
- [x] 6.2 Search, filter, sort, rename, duplicate, delete with confirmation
- [x] 6.3 Playback with overlay on or off
- [x] 6.4 Trend calculations in Core: same drill only, incomplete scores excluded and counted
- [x] 6.5 Charts with filters and tap to open

**Done when:** the library stays smooth with 500 generated sessions.

Measured in the simulator while scrolling, searching and typing: 37 late frames with 500 sessions and 35 with 20, so the size of
the library made no measurable difference. How smooth it is on a phone is still to be seen.

**Decisions**

- The result of each run is saved with it (`RunResult`), so the library doesn't read documents to show, sort or draw them. Raise
  `Session.currentResultVersion` when the way of counting changes; the next launch works them out again.
- Only one database format is described in the code. With two, SwiftData mixed up the classes and crashed. New fields are added
  to an older library by the system, tested with `Fixtures/Library/format-1.store`.
- Points need a stage or drill too, not only total time and hit factor: more targets give more points.

**To check on an iPhone**

- [ ] The library scrolls smoothly with real recordings
- [ ] Playing from the library, with the overlay on and off
- [ ] Duplicating a long 4K recording is quick and takes almost no space
- [ ] VoiceOver in the chart and the library

## Matches (asked for by Johan, 2026-12-27)

- [x] Sessions grouped into a named match with stage numbers, which can be folded away in the library
- [x] The app as the timer when filming: own shortest and longest delay, and an automatic stop
- [x] A match with shooters and targets: film, score on the targets, next shooter, results for each stage and in all, by division
- [ ] A match with several shooters outdoors on an iPhone [device]

## Phase 7: Comparison

- [x] 7.1 Pairing in Core: by number, gaps, difference and lead, unpaired shots never given a difference
- [x] 7.2 Comparison project, sync on beep or any shot, fine offset, held last frame
- [x] 7.3 Compositor with two sources: side by side, stacked, picture in picture
- [x] 7.4 Ghost layout with opacity and manual alignment
- [x] 7.5 Table, summary and leader shown with symbols as well as colour
- [x] 7.6 Audio choice, overlay and export
- [ ] 7.7 **[device]** Live preview and export of two 4K recordings at once

**Done when:** pairing tests cover different shot counts, and all four layouts export.

## Phase 8: Slow motion and highlights

- [x] 8.1 Slow ranges and slow motion around shots, using 120 fps frames when available
- [x] 8.2 Muted or slowed audio
- [x] 8.3 Highlight reel with merged ranges
- [x] 8.4 The same tools on a comparison
- [ ] 8.5 **[device]** How slow motion looks and sounds from a 120 fps recording

**Done when:** tests show the overlay clock following real time through every speed change.

## Phase 9: Release

- [x] 9.1 StoreKit purchase, restore, Family Sharing, free export count, local StoreKit file
- [x] 9.2 First launch: safety note, permissions, timing disclaimer, sound delay
- [x] 9.3 The app stays in English only. The Swedish texts are kept up to date but left out of the build
- [x] 9.4 Accessibility review: Dynamic Type, VoiceOver, contrast, Reduce Motion
- [ ] 9.5 Performance, memory and battery on a phone **[device]**
- [x] 9.6 Privacy file and purpose texts. Files keep the protection iOS gives them (locked until the phone is unlocked after a
  restart): a stricter one could lose a recording when the phone locks
- [x] 9.6b Security review of imported files and saved data. Not built: remembering a shared video that ended the app, so that
  it isn't tried at every launch. No such video is known
- [x] 9.7 Final icon and screenshots without people aiming weapons
- [ ] 9.8 App Store checklist: see [APP_STORE.md](APP_STORE.md)

**Done when:** the checklist is complete. Uploading to App Store Connect is Johan's step.

## After phase 9

Chosen by Johan from the feature research on 2026-12-28.

- [x] Speak and draw over a video. Kept as data in the document, with the sound next to the video. Not in comparisons
- [x] Remove a video and keep its times
- [x] Say how many shots there were
- [x] Film with the volume and camera buttons
- [x] Limits for the free version, chosen by Johan: `Entitlements`, `FreeAllowance` and `ProFeature`
- [ ] **[device]** The buttons, and a Bluetooth remote
- [ ] **[device]** Recording a voice, with headphones too, and drawing on a playing video

## Biggest risks

| Risk | What we do about it |
|---|---|
| Real gunshots overload the microphone or iOS still processes the sound | Test recorder early in phase 2, on the range |
| Echoes and fast splits look alike | Test down to 0.10 s, show uncertain shots, keep manual editing fast |
| Neighbouring bays | Loudness compared with the run's own shots helps; full filtering is outside this version |
| Preview and export drift apart | One renderer, and a test that compares frames |
| Two 4K videos at once are too heavy | Measure early in phase 7, lower the preview resolution if needed |
| Problems only on iOS 18 | Test with an iOS 18 simulator, and preferably a real phone, before release |
