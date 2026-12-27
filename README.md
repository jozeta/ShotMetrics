# ShotMetrics

An iPhone app for IPSC training that puts your split times directly in the video.

Film a run, or import a video. ShotMetrics listens for the start beep and every shot, and draws the times on
top of the picture. If something was heard wrong, you correct it on a waveform and the overlay follows. Then
you share the video with your friends from Photos or Messages.

It's for IPSC shooters who want to see what they did during each split, without matching a shot timer's list to
the footage by hand.

**Version:** 0.1.0 · **Status:** early development. It records and imports videos, and you can correct and score the shots, but it can't draw on the video yet. Recording has not been tried on a real iPhone. Started 2026-12-27.

## What's new

### 0.1.0

- Project created. Older versions are listed in [CHANGELOG.md](CHANGELOG.md).

## Screenshots

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/library.png" alt="Empty library" width="260"><br>The library before the first session</td>
    <td align="center"><img src="docs/screenshots/about.png" alt="About page" width="260"><br>About: the version and how to read the times</td>
    <td align="center"><img src="docs/screenshots/editor.png" alt="Editing the markers of a run" width="260"><br>The editor: move shots on the waveform and score them (test video)</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/recording.png" alt="Recording a run" width="260"><br>While filming: clock, shot count and last split (simulator, which has no camera picture)</td>
    <td align="center"><img src="docs/screenshots/details.png" alt="Score details" width="260"><br>Division, power factor, penalties and official time</td>
  </tr>
</table>

## Planned features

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

The camera is set in the menu at the top of the recording screen. Only what your iPhone can do is listed, and the
lens, resolution and frame rate are remembered:

| Setting | Default | What it does |
|---|---|---|
| Lens | Wide | Ultra wide, wide or telephoto |
| Resolution | 1080p | 4K is sharper, but takes about four times the storage |
| Frames per second | 60 | 120 shows more in slow motion, 30 saves storage |
| Grid | On | Lines that divide the picture in thirds |

The padlock keeps focus and exposure as they are. It starts unlocked each time.

Each recording has its own detection settings, at the bottom of its Times screen:

| Setting | Default | What it does |
|---|---|---|
| Sensitivity | 50 % | Higher finds more shots, but also more sounds that aren't shots |
| Echo filter | 50 % | Higher removes more of the duller sounds that closely follow a shot |

Changing them never undoes what you have corrected yourself.

## How to

**Record a run**

1. Tap **Record a run** and hold the phone level. The line in the middle gets thicker when it is.
2. Tap the red button before the start beep. The clock starts at the beep, and the shots are counted as they are heard.
   These numbers are provisional and are not part of the video.
3. Tap the button again to stop. The recording is saved, and its times are shown.

A recording can be up to 19 minutes and 30 seconds, the longest the app can analyse. If a call comes in, you leave the
app, or the phone gets full or too hot, the recording ends and what was filmed is saved. If the app closes while filming, the recording is back in the library at the next start.

**Send a video from Photos**

1. Open the video in Photos, tap **Share** and choose **ShotMetrics**. If it isn't listed, look under **More**.
2. Open ShotMetrics. The video is imported and its times are shown.

**Get the times of a run**

1. Record a run, or tap **+** and choose a video from Photos or Files. The original is copied and never changed.
2. The start beep, every shot and the splits are listed. Tap one to see that moment in the video.
3. Hold a sound that wasn't a shot and choose **Delete shot** with its number. Under **Uncertain**, add the sounds that were shots.
   Sounds less than 0.13 s after a shot always end up there.
4. If the wrong tone was used as the start, choose **Use another beep**.

**Correct a time**

1. Tap a shot in the list or its flag on the waveform. Pinch the waveform to zoom, and drag it to move through the video.
2. Drag the flag, or use **−10, −1, +1 and +10**, which move it by milliseconds. A dragged flag snaps to the start of the
   nearest sound. Turn that off with **Snap to sounds** in the **⋯** menu.
3. To add a shot, put the place under the white line and tap **Add shot here**.
4. The arrows at the top undo and redo every change until you leave the screen.

Listen closely with the speed menu (0.25× and 0.5×) and the loop button, which repeats the second around the marker.

**Score a run**

1. Tap a shot's number in the list. The score buttons open over the timeline: A, C, D, Steel, M (miss), NS (no-shoot)
   and Extra, a make-up shot worth nothing. The next shot is selected by itself. Tap the same score again to remove it.
   A dashed number has no score yet; a filled one shows its score.
2. Tap **Score** in the list to set division, power factor, penalties and official time.

Points and hit factor are shown when every shot has a score.

**Trim the video**

1. Tap the scissors. The whole video is shown with a handle at each end.
2. Drag the handles. The picture shows where the video will start or end. **Fit to the run** keeps 2 seconds before the
   beep and 2 seconds after the last shot, and **Whole video** removes the trim.
3. Tap **Done**. The original is kept whole, and the times don't change.

For an exact place, put it under the white line and choose **Start the video here** or **End the video here** in the
**⋯** menu.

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
