# ShotMetrics

An iPhone app for IPSC training that puts your split times directly in the video.

Film a run, or import a video. ShotMetrics listens for the start beep and every shot, and draws the times on
top of the picture. If something was heard wrong, you correct it on a waveform and the overlay follows. Then
you share the video with your friends from Photos or Messages.

It's for IPSC shooters who want to see what they did during each split, without matching a shot timer's list to
the footage by hand.

**Version:** 0.1.0 · **Status:** early development. It imports videos and lists the times, but it can't record or draw on the video yet. Started 2026-12-27.

## What's new

### 0.1.0

- Project created. Older versions are listed in [CHANGELOG.md](CHANGELOG.md).

## Screenshots

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/library.png" alt="Empty library" width="260"><br>The library before the first session</td>
    <td align="center"><img src="docs/screenshots/about.png" alt="About page" width="260"><br>About: the version and how to read the times</td>
    <td align="center"><img src="docs/screenshots/results.png" alt="Times and splits of a run" width="260"><br>A run's times, with splits on the right (test video)</td>
  </tr>
</table>

## Planned features

- **Record** a run, or import one (import works today), with the original video always kept untouched
- **Edit** markers on a zoomable waveform, with undo
- **Score** each shot, with hit factor and power factor
- **Design the overlay** from templates or from scratch
- **Export** for Photos, Messages, Instagram, TikTok and YouTube
- **Library** of saved sessions, with trends over time
- **Compare** two runs, side by side or as a ghost
- **Slow motion and highlights**

Everything is planned to run on the phone, with no account, server or tracking. The full requirements are in
[docs/SPEC.md](docs/SPEC.md) and the build order is in [docs/PLAN.md](docs/PLAN.md).

## Installation

Not on the App Store yet. To run it from source you need a Mac with Xcode 27 and an iPhone with iOS 18 or later,
or the simulator:

1. Open `ShotMetrics.xcodeproj`.
2. For a real iPhone, create `Config/Local.xcconfig` with the line `DEVELOPMENT_TEAM = <your team ID>`.
3. Choose a device and press Run.

## Configuration

Each recording has its own detection settings, at the bottom of its Times screen:

| Setting | Default | What it does |
|---|---|---|
| Sensitivity | 50 % | Higher finds more shots, but also more sounds that aren't shots |
| Echo filter | 50 % | Higher removes more of the duller sounds that closely follow a shot |

Changing them never undoes what you have corrected yourself.

## How to

**Get the times of a run**

1. Tap **+** and choose a video from Photos or Files. The original is copied and never changed.
2. The start beep, every shot and the splits are listed. Tap one to see that moment in the video.
3. Swipe left on a sound that wasn't a shot to delete it. Under **Uncertain**, add the sounds that were shots.
   Sounds less than 0.13 s after a shot always end up there.
4. If the wrong tone was used as the start, choose **Use another beep**.

**Measure how accurate detection is** on your own recordings: see [Fixtures/Range/README.md](Fixtures/Range/README.md).

## Tests

```sh
swift test --package-path ShotMetricsCore      # timing, scoring and storage logic, on the Mac
xcodebuild test -project ShotMetrics.xcodeproj -scheme ShotMetrics \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro'      # the app and its interface
swiftlint lint --strict                        # code style
```

## Good to know

Videos from a phone work best. Action cameras even out the volume, which makes shots harder to tell from reloads
and other sharp sounds, so expect to delete some.

Times are meant for training, not certified match timing. Sound takes about 3 ms per metre to reach the
phone, so results can shift slightly when the shooter moves nearer or farther away.

## License

Copyright © 2026 Johan Zetterström. All rights reserved.
