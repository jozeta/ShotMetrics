# ShotMetrics

An iPhone app for IPSC training that puts your split times directly in the video.

Film a run, or import a video. ShotMetrics listens for the start beep and every shot, and draws the times on
top of the picture. If something was heard wrong, you correct it on a waveform and the overlay follows. Then
you share the video with your friends from Photos or Messages.

It's for IPSC shooters who want to see what they did during each split, without matching a shot timer's list to
the footage by hand.

**Version:** 0.1.0 · **Status:** planning, there is no app to run yet. Started 2026-12-27.

## What's new

### 0.1.0

- Project created. Older versions are listed in [CHANGELOG.md](CHANGELOG.md).

## Planned features

- **Record or import** a run, with the original video always kept untouched
- **Detect** the start beep and the shots, and show uncertain ones differently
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

Not available yet. The app will need an iPhone with iOS 18 or later, and Xcode 27 to build from source.

## Configuration

No settings yet.

## How to

How-tos are added as each feature is built.

## Tests

No tests yet. They arrive with the first phase of the plan.

## Good to know

Times will be meant for training, not certified match timing. Sound takes about 3 ms per metre to reach the
phone, so results can shift slightly when the shooter moves nearer or farther away.

## License

Copyright © 2026 Johan Zetterström. All rights reserved.
