# CLAUDE.md

Guidance for working in this repository. **Keep this file up to date** as the project takes shape.

## What this is

ShotMetrics is a native iPhone app for IPSC training. It records or imports a video of a run, finds the start
beep and every shot in the sound, and draws an editable overlay with times, splits and score. The main goal:
see the split times directly in the video and share it with friends from Photos or Messages.

- `docs/SPEC.md`: the full requirements, as Johan wrote them.
- `docs/APP_STORE.md`: what is left before the app can be sold.
- `docs/PLAN.md`: phases, tasks, verified facts and architecture decisions. Tick tasks off as they are done.

**Status:** phase 1 (foundation) is done. Phase 2 (detection) is done and accepted by Johan. Phase 3
(recording) is built and waits for checks on an iPhone. Phase 4
(editor) is built and waits for the same. Phase 5 (overlay and export), phase 6 (library and trends), phase 7 (comparison), phase 8 (slow motion and highlights) and phase 9 (release) are built and wait for the same; `docs/APP_STORE.md` lists what
is left. Don't start a phase without Johan's go-ahead, and stop at the end of each
one.

## Core rules (don't break these)

1. **The original video is never modified.** Edits are data, applied only in preview and export.
2. **Audio is the time reference.** Markers are an audio sample index plus sample rate on the asset timeline,
   never a frame number. Include the offset between the audio and video tracks.
3. **One overlay renderer** for preview and export: the same `AVVideoCompositing` compositor. SwiftUI only
   draws handles and guides on top.
4. **The overlay is a pure function** of source time, session data and template.
5. **Round once.** Shot times are rounded from the beep to whole hundredths, stored as integers. Displayed
   splits are differences of those, so they always add up. Keep full precision in storage.
6. **Speed changes go through `TimeMap`** (output time to source time). The overlay clock shows real time.
7. **Manual edits are sacred.** Re-running detection never overwrites them without asking.
8. **Never lose a recording and never fail silently.**

## Technical baseline

- Swift 6 with strict concurrency, SwiftUI, minimum iOS 18, iPhone only, portrait and landscape.
- Apple frameworks only. Ask before adding any third-party dependency.
- Everything runs on the device: no account, server or analytics. Network calls: StoreKit, and `PlaceFinder`, which asks Apple's
  map service for the town a video was filmed in, with a rounded position and a switch in Settings (Johan, 2026-12-27). Ask
  before adding any other.
- The app is in English only, also on Swedish phones; the decimal sign follows the phone's region. The String Catalogs
  keep their Swedish translations, which are left out of the build (`BUILD_ONLY_KNOWN_LOCALIZATIONS`). Keep them in sync.
- APIs newer than iOS 18 sit behind an availability check in one place. Check Apple's documentation or the SDK
  headers instead of answering from memory.

## Layout

```
ShotMetrics.xcodeproj
Config/                 also the share extension's Info.plist and the app group entitlement
Config/Shared.xcconfig  build settings; Config/Local.xcconfig (not committed) holds the signing team
Design/AppIcon.svg      icon source; the 1024 px PNG in Assets.xcassets is made from it
ShotMetricsShare/       share extension: leaves a copy in the app group's inbox, which the app imports
ShotMetrics/            app: App, Library, Comments (voice and drawing), Match (shooters, targets, scores, results), Comparison, Purchase, Recording, Import, Editor, Overlay, Export, Settings, About, Design (colours), Storage (SwiftData),
                        Developer (test recorder, debug builds only)
ShotMetricsCore/        local package, no UI imports; builds for iOS 18 and macOS 15
  Sources/ShotMetricsCore/      Timing, Markers, Detection, Editing, Recording, Scoring, Overlay, Comments, Export, Sessions, Library, Match,
                                Purchase
  Sources/ShotMetricsMedia/     reads sound from files, checks imports, caches the analysis
  Sources/SyntheticAudio/       made-up runs and movies with known times, for tests only
  Sources/shotmetrics-report/   detection report for synthetic and range recordings
  Tests/
ShotMetricsTests/       storage and version tests, run inside the app
ShotMetricsUITests/     start with --in-memory-library to get an empty library, --fake-camera <video> to film,
                        --generated-sessions <count> for a full library
Fixtures/Range/         correct times as JSON; the media files are not committed
Fixtures/Library/       a library in the first database format, to test upgrades
Fixtures/Synthetic/     small made-up movie for the app's tests (`shotmetrics-report --sample`)
docs/
```

## Commands

```sh
swift test --package-path ShotMetricsCore                              # logic tests, on the Mac
xcodebuild build -project ShotMetrics.xcodeproj -scheme ShotMetrics \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro'             # build the app
xcodebuild test -project ShotMetrics.xcodeproj -scheme ShotMetrics \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro'             # app and UI tests
swiftlint lint --quiet
# How accurate detection is. Run it before and after every change to detection.
swift run --package-path ShotMetricsCore -c release shotmetrics-report Fixtures/Range
```

## Conventions

- Clarity over cleverness: small types and functions with explicit names.
- Inline comments explain the intent of each meaningful step.
- Logic goes in `ShotMetricsCore` with a failing test first. The app target stays thin.
- Never use a floating-point number for a displayed time; use whole hundredths.
- IPSC values live in one data file, each with its rule reference. Don't change one without the rulebook.
- Colour is never the only signal (markers, scores, leader in a comparison).
- 24-hour clock in the interface, logs and docs.
- Design: its own look (not Låda Glass), dark by default, high contrast for sunlight, large touch targets.
- Tone: a sports instrument. No military styling, weapon graphics or people aiming weapons.

## Storage

- `SessionStore` is the only code that changes sessions. It saves explicitly and rolls back on failure.
- Searchable fields are SwiftData properties; everything edited in the editor is in `SessionDocument`, which has
  a version number. Raise it when the format changes and convert older versions.
- The result of a run is saved as fields next to the document, and `SessionStore` keeps them in step. New fields need a standard
  value; test the upgrade with `Fixtures/Library`. Keep only one schema in the code: two crash SwiftData.
- A match is the sessions with the same `matchID`. One that was set up with shooters also has a `MatchRecord` with a `MatchPlan`; its
  results are worked out from the sessions (`MatchResults`), never stored. Hits counted on the targets are in
  `SessionDocument.scoreCard`, which replaces the scores of the shots.
- A `ComparisonRecord` points to two sessions and holds a `ComparisonDocument`. Deleting one of the sessions deletes it.
- A session with `videoIsRemoved` has no files, only its document and result. Check it before anything that needs the video.
- Deleting goes through a trash folder, and every launch repairs half-finished deletes and lost recordings.
- The Xcode project uses synchronised folders: a new file in a target's folder is included automatically.

## Overlay and export

- `OverlayScene` (Core) decides what to draw, `OverlayRenderer` draws it, and `OverlayCompositor` puts it on the frames of
  both the preview and the export. Nothing else draws on the video.
- `OverlayRenderingTests` compares preview frames with exported ones, and checks that no template's elements overlap in any
  shape. Run it after every change to a template.
- `VideoProject` is what the designer, preview and export work with: an `EditorModel` (one run) or a `ComparisonModel` (two).
- What is drawn by hand (`Sketch`) belongs to the recording's picture, and is drawn by `OverlayRenderer` under the overlay. Spoken comments
  (`VoiceClip`) are files next to the video. `VoiceClip.placed` says where they are heard, and `VideoSource.adding` mixes them in after a cut.
- `VideoCut` slows down and leaves out parts as `VideoEffects.timeMap` says. The overlay reads the same `TimeMap`. Never let
  AVFoundation stretch sound: on a busy phone it puts what comes after too late, without an error. `SlowSound` does it instead.
- Exporting and reading sound wait for AVFoundation, so they run on a `WaitingQueue` and not on the threads all tasks share.
- `ExportModel.start()` is the only way to an exported video, so its limits belong there. Other limits are asked for where something is made, never
  where it is opened. `OverlayPainting.hasMark` puts the mark on free videos. `Entitlements` holds the rules, and
  `ProStore` the purchase. Debug builds have everything open; `--free-version`, or the switch at the end of Settings, closes it. Tests buy from `ShotMetrics.storekit`, and
  the app must not ask StoreKit anything before the test shop is set up.
- The simulator's player fails with any video composition, also the system's own. `VideoPicture` shows still pictures from
  the same compositor there. The live preview can only be judged on an iPhone.

## Testing honestly

- The simulator has no real camera and can't validate gunshot audio. List those checks for Johan.
- Passing synthetic tests does not prove real-world accuracy. Say so in every detection report.
- Never say something works without having run it.

## Working agreements

- This repo follows the app standards in `~/Desktop/code/tools/standards/STANDARDS.md` (rule IDs,
  severities). `claude-check --repo .` checks it; decisions and reasoned waivers go in `.claude-standards`.
- The app is sold on the App Store and its source is open under GPLv3 (Johan, 2026-12-27). That works because Johan holds all of
  the copyright: don't accept code from others, and ask before adding anything with a license of its own.
- Never commit secrets. `.env` files are gitignored; commit only `.env.example` with placeholders. The signing
  team goes in `Local.xcconfig`, which is not committed.
- Imported files and user text are untrusted: validate files, and escape CSV cells that start with `=`, `+`,
  `-` or `@`.
- Range recordings show real people. Never commit them.
- Keep CI (`.github/workflows/ci.yml`) green; record user-visible changes under "Unreleased" in
  `CHANGELOG.md`.
- The version number is in `VERSION` and is shown on the app's About page. Bump it on every push that changes
  the app (patch: fixes, minor: features, major: breaking changes), and in the same commit move "Unreleased"
  under the new version and update the README's version and "What's new".
- The README stays detailed: what it is, installation, configuration and settings, how-tos, and screenshots in
  a grid with a caption under each.
- The GitHub repo is public: nothing private in commits, screenshots or fixtures. Don't push unless asked.
