# ShotMetrics

An iPhone app for IPSC training that puts your split times directly in the video.

Film a run, or import a video. ShotMetrics listens for the start beep and every shot, and draws the times on
top of the picture. If something was heard wrong, you correct it on a waveform and the overlay follows. Then
you share the video with your friends from Photos or Messages.

It's for IPSC shooters who want to see what they did during each split, without matching a shot timer's list to
the footage by hand.

**Version:** 1.0.1 · **Status:** [in the App Store](https://apps.apple.com/app/id6853203255) since 2027-01-02. It records and imports videos, and you can correct and score the shots, design the overlay, export the finished video and follow your progress. Everything is tested in the simulator only: recording, the live preview of the overlay and exporting have not been tried on a real iPhone. Started 2026-12-27.

## What's new

### 1.0.1

- New pictures on the page in the App Store. The app itself works as before.

### 1.0.0

- The first version for the App Store.
- The scissors ask if the video should start or end where you are.
- A dramatic **Disqualified (DQ)** plate for the overlay.
- Import several videos at once.
- **Retry** scores a shot that missed when the next one hit, without a mark in the video.
- A large hit factor at the end of the video, that can count up.
- Write on the video in **Comment**, besides drawing and speaking.
- Larger videos when you design the overlay and comment.
- Scroll the waveform and add several shots in a row.

### 0.5.0

- Everything is included: no purchases in the app, no limits and no ShotMetrics mark on videos.
- The privacy policy can be opened from the About page.

### 0.4.1

- Finding shots in several videos at the same time can no longer get stuck.

### 0.4.0

- Compare two runs in one video, and export with slow motion or only the highlights.
- Run a match: shooters, targets, scores and results, with the runs grouped in the library.
- The app is the timer when you film, and the volume buttons or a Bluetooth remote start and stop it.
- Speak and draw over a video, and remove a video while its times stay.
- Say how many shots there were, and the app keeps the sounds that are most like shots.

### 0.3.0

- The library shows results, with search, filters, tags and notes, and you can duplicate and play runs from it.
- Statistics: totals, best, average and worst, charts, and trends over time.
- Settings: the overlay, the fonts and the export settings that new videos start with.
- A waveform where shots are tall and the time between them is nearly flat, and a tap on a shot to play what happened around it.
- The town a video was filmed in, as a part of its name.
- Open source under the GNU General Public License, version 3.

### 0.2.0

- Record a run or import a video, and get the times and splits from its sound.
- Correct the times on a waveform, or use the times of a real shot timer, and score each shot.
- A start signal of the app's own, with a random delay and a par time.
- An overlay with fifteen templates, animations and your own designs.
- Every preview in full screen.
- Export for Messages, Instagram, TikTok and YouTube, and the result as a picture or a table.

Older versions are listed in [CHANGELOG.md](CHANGELOG.md).

## Screenshots

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/library.png" alt="The library with saved runs" width="260"><br>The library: results, tags and storage used (made-up runs)</td>
    <td align="center"><img src="docs/screenshots/about.png" alt="About page" width="260"><br>About: the version, how to read the times and the license</td>
    <td align="center"><img src="docs/screenshots/editor.png" alt="Editing the markers of a run" width="260"><br>The editor: move shots on the waveform and score them (test video)</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/recording.png" alt="Recording a run" width="260"><br>While filming: clock, shot count and last split (simulator, which has no camera picture)</td>
    <td align="center"><img src="docs/screenshots/details.png" alt="Score details" width="260"><br>Division, power factor, penalties and official time</td>
    <td align="center"><img src="docs/screenshots/designer.png" alt="Designing the overlay" width="260"><br>The overlay designer, with the list of what is shown (drawn test video)</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/templates.png" alt="Templates" width="260"><br>Fifteen templates, and your own below them</td>
    <td align="center"><img src="docs/screenshots/export.png" alt="Export settings" width="260"><br>Export: what the video is for, shape, resolution and size</td>
    <td align="center"><img src="docs/screenshots/default-overlay.png" alt="Overlay for new videos" width="260"><br>Settings: which overlay new videos start with</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/statistics.png" alt="Statistics" width="260"><br>Statistics: totals, and best, average and worst (made-up runs)</td>
    <td align="center"><img src="docs/screenshots/statistics-charts.png" alt="Charts in the statistics" width="260"><br>Charts of hits, first shots and drills (made-up runs)</td>
    <td align="center"><img src="docs/screenshots/trends.png" alt="Trend" width="260"><br>One number over time for the same drill (made-up runs)</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/session-details.png" alt="Name and details" width="260"><br>Name, division, tags and notes of a run</td>
    <td align="center"><img src="docs/screenshots/settings.png" alt="Settings" width="260"><br>Settings: standard overlay, fonts and places</td>
    <td align="center"><img src="docs/screenshots/comparison.png" alt="Comparing two runs" width="260"><br>Two runs side by side, with the lead (drawn test video)</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/highlights.png" alt="Highlights" width="260"><br>Export only the shots, in slow motion if you like (drawn test video)</td>
    <td align="center"><img src="docs/screenshots/match-score.png" alt="Scores in a match" width="260"><br>A match: hits counted on the targets after a run</td>
    <td align="center"><img src="docs/screenshots/match-results.png" alt="Results of a match" width="260"><br>The results of a stage, best hit factor first (made-up names)</td>
  </tr>
</table>

## Privacy

Everything runs on the phone, with no account, server or tracking. One thing uses the network, and can be turned off: when a
video says where it was filmed, the position, rounded to about a kilometre, is sent to Apple's map service to get the name of
the town. Spoken comments are only recorded while you choose to speak, and stay on the phone with the video. The [privacy policy](docs/PRIVACY.md) says it
in full. The full requirements are in
[docs/SPEC.md](docs/SPEC.md) and the build order is in [docs/PLAN.md](docs/PLAN.md).

## Installation

Get [ShotMetrics: Split Times](https://apps.apple.com/app/id6853203255) in the App Store, for 1.99 US dollars. To run it from source you need a Mac with Xcode 27 and an iPhone with iOS 18 or later,
or the simulator:

1. Open `ShotMetrics.xcodeproj`.
2. For a real iPhone, create `Config/Local.xcconfig` with the line `DEVELOPMENT_TEAM = <your team ID>`.
3. Choose a device and press Run.

## Configuration

The cogwheel in the library opens **Settings**, for what applies to all of the app:

| Setting | Default | What it does |
|---|---|---|
| Recording | Wide, 1080p, 60 | The lens, resolution and frames per second, the grid, and the start signal. The same choices as in the camera |
| Film with the phone's buttons, under Recording | On | The volume buttons and the camera button start and stop filming, and so do many Bluetooth remotes. Not yet tried on a real iPhone |
| Microphone, under Recording | All around | **Toward the shooter** listens through the back of the phone, and less to the sides, on iPhones that can. The app tells you if yours can't. Not yet tried at a range |
| Sensitivity, under Recording | 50 % | What new videos start with. Videos you already have keep their own |
| Overlay for new videos | Default | The template that a new video starts with: one of the fifteen, or one of your own. Videos whose overlay you haven't changed follow it too |
| Export for new videos | Messaging, original shape, 1080p, H.264 | What the video is for, its shape, resolution and format when you export. Videos and comparisons whose export settings you haven't changed follow it too |
| Times and numbers | Standard | The font that numbers in new overlays start with. Sixteen to choose from |
| Names and text | Standard | The same for names and other words. Overlays you have already changed keep their fonts |
| Before the shot, After the shot | 1 s | What is played when you tap the number of a shot in the timeline and then play. 0 to 15 seconds |
| At the end | Loop | Or **Stop**, after the shot |
| Show the place in the name | On | Adds the town to the name of a run when the video has a position. The position, rounded to about a kilometre, is sent to Apple's map service. Off, nothing is sent |

The camera is set in the menu at the top of the recording screen, or under **Settings → Recording**. Only what your iPhone can do is listed, and the
lens, resolution and frame rate are remembered:

| Setting | Default | What it does |
|---|---|---|
| Lens | Wide | Ultra wide, wide or telephoto |
| Resolution | 1080p | 4K is sharper, but takes about four times the storage |
| Frames per second | 60 | 120 shows more in slow motion, 30 saves storage |
| Grid | On | Lines that divide the picture in thirds |

Above the red button you choose who the timer is. With **App timer** the phone gives the start signal, and with **Own timer** the app
listens for the beep of your shot timer. Tap the line below for the settings, which are remembered:

| Setting | Default | What it does |
|---|---|---|
| The app gives the start signal | On | The phone beeps when you have started filming, and the times are counted from that beep |
| Delay | 2 to 5 seconds | A random time before the beep: none (half a second), 1 to 3, 2 to 5, 4 to 8 seconds, or your own shortest and longest between 0.5 and 15. The same for both gives a fixed delay |
| Par time | Off | A different, swelling sound when the time is up, 1.0 to 60.0 seconds after the beep. Never counted as a shot |
| Stop filming | By hand | Or 5 to 30 seconds after the last shot, for filming on your own |

The signal is only as loud as the phone, so people with hearing protection may not hear it. It is a training aid and doesn't
replace range commands. It needs the phone's own loudspeaker, so disconnect headphones.

The padlock keeps focus and exposure as they are. It starts unlocked each time.

Each recording has its own detection settings, at the bottom of its Times screen:

| Setting | Default | What it does |
|---|---|---|
| I know how many shots there were | Off | Starts with the shots that were found, and leaves out the least likely or adds the most likely of the others until there are that many. Check the list anyway: the number can be right with a wrong sound in it |
| Sensitivity | 50 % | Higher finds more shots, but also more sounds that aren't shots |
| Echo filter | 50 % | Higher removes more of the duller sounds that closely follow a shot |

Changing them never undoes what you have corrected yourself.

The order of the library is chosen with the button at its top left and is remembered. Its filters are not:

| Setting | Default | What it does |
|---|---|---|
| Sort by | Newest first | Also oldest first, name, shortest time and highest hit factor. Runs without the value come last |
| Filter | All | Shooter, stage or drill, division, tag and date |
| Overlay in the player | On | The button at the top right when a run is played from the library |

The overlay is set per video, under **Overlay**:

| Setting | Default | What it does |
|---|---|---|
| Template | As in Settings | Fifteen designs, from **Clock only** to **Everything**, or one of your own |
| Show scoring, for Split and Split list | Off | Writes A, C, D, M (miss), NS (no-shoot), ST (steel) or + (extra) after each split. A retry is left blank. Points, hits by zone, hit factor and last hit are elements of their own |
| Shows, for Split list | Shot number, time and split | Which columns the list has |
| Shows, for Run facts and Summary at the end | From the element | Total, number of shots, best, average and slowest split, and first shot |
| Seconds, for Countdown to the beep | 3 | When the countdown starts, 1 to 10 seconds before the beep |
| Label, per number | On when added | Writes what the number is, such as "First shot: 1.50" |
| Newest shot first | On | The split list has the newest shot on top, and older ones fade. Off, the shots come in order |
| Show safe area | On | A dashed line around what social apps don't cover with their own buttons. Approximate, and never in the video |
| Look, per element | From the template | Font, weight, alignment, colours, opacity, corners, space, outline and shadow |
| Animation, per element | From the template | None, fade, pop, grow, or push from the left, right, top or bottom |
| When, per element | From the template | Always, until or from the beep, briefly after each shot, or after the last shot. **Animate with every shot** repeats the animation |
| Place, per element | From the template | Position, size and rotation. Each shape of video has its own layout |

The export is also set per video, under **Export**:

| Setting | Default | What it does |
|---|---|---|
| Made for | Messaging | Messaging: 1080p, at most 30 frames per second. Instagram and TikTok: 9:16, 1080p. YouTube: 4K in HEVC. Each can be changed below |
| Overlay | On | Off exports the video without anything on it |
| Shape | Original | 9:16, 4:5, 1:1 or 16:9, either filled and cropped where you choose, or with everything shown |
| Resolution | 1080p | 720p, 1080p or 4K. A video is never enlarged; the app tells you when the recording is smaller |
| Format | H.264 | H.264 plays everywhere, HEVC gives smaller files |
| Include date and place | Off | Off, the video and the table (CSV) don't say when, where or with what phone it was filmed. The time of the export is left out as well |

Exports have at most 60 frames per second and standard colours, also when the recording is in HDR.

## How to

**Record a run**

1. Tap **Record a run** and hold the phone level. The line in the middle gets thicker when it is.
2. Choose **App timer** and tap the red button. The phone beeps after a random delay. With **Own timer**, tap it before you start your
   timer. The clock starts at the beep, and the time of the last shot, the splits and the number of shots are shown as they are heard.
   These numbers are provisional and are not part of the video.
   The volume buttons and the camera button do the same as the red button. While they do, set how loud the phone beeps in the
   timer's settings, beside **App timer**, where the volume buttons work as usual.
3. Tap the button again to stop. The recording is saved, and its times are shown.

A recording can be up to 19 minutes and 30 seconds, the longest the app can analyse. If a call comes in, you leave the
app, or the phone gets full or too hot, the recording ends and what was filmed is saved. If the app closes while filming, the recording is back in the library at the next start.

**Run a match**

1. Tap **+** in the library, then **New match**. Write the names of the shooters, and how many paper targets, steel targets and
   no-shoots there are. Division, power, hits on each paper and more stages can be added. Tap **Start**.
2. The app says who is next. Tap **Record**, film the run, and tap the button again to stop.
3. Enter what differs from a perfect run: C, D, misses, steel left standing, no-shoot hits and procedurals. The time comes from the
   sound, and can be replaced with the one on a shot timer. Tap **Save the score**, and the next shooter is up.
4. When everybody has shot, the results are shown: rank, time, points, hit factor, hits and stage points. Share them as text or as
   a table. With more than one division, each can be ranked on its own, as in the rules.

The runs are grouped under the match in the library, where it can be opened again. Tap a shooter in the match to change a score,
shoot again or use a video that was filmed with another phone. The app is for training and club matches, not official scoring.

**Compare two runs**

1. Tap **+** in the library, then **Compare runs**, and choose two. Or tap **⋯** on a session and **Compare with…**. The first is
   A (lime) and the second is B (blue).
2. **Layout** puts them side by side, above each other, one small on top, or one see-through over the other (**Ghost**). Drag, pinch
   and turn a ghost into place. That works best when both are filmed from the same place, with the phone on a tripod. Choose here
   whose sound is heard, too.
3. **Sync** lines them up at the start beep, or at a shot in each. Small steps move B earlier or later.
4. **Shots** pairs the shots and shows who leads. If one of the runs has an extra shot, hold a row to leave an empty place.
   **Result** shows the totals and splits next to each other.
5. Tap the overlay button to change what the video tells about each run, and the share button to export it.

The comparison is saved under **Compare runs**. Nothing in the two sessions changes, but deleting one of them removes the comparison.

**Slow motion and highlights**

1. Open the export screen, of a run or of a comparison. **Show** keeps all of the video, or only the **Highlights**: a time before
   and after each shot that you choose. Shots close to each other are shown together.
2. **Slow motion** slows down around the shots, or a part of the video, to 1/2, 1/4 or 1/8. The sound follows, or is silent there.
3. Tap the numbers under **Shots** to leave shots out.

The clock in the overlay shows real time all the way. Film with 120 pictures a second for the smoothest slow motion.

**Group the stages of a match**

1. In the library, tap **⋯** on a session, then **Add to a match** and **New match**. Name it, and add the other sessions with **+**.
2. Each gets the next stage number, which you can change there or under **⋯**, **Stage**.
3. Tap the name of the match in the library to fold it away or open it. **⋯** next to it changes or ungroups the match. The videos stay.

**Send a video from Photos**

1. Open the video in Photos, tap **Share** and choose **ShotMetrics**. If it isn't listed, look under **More**.
2. Open ShotMetrics. The video is imported and its times are shown.

**Get the times of a run**

1. Record a run, or tap **+** and choose one or several videos from Photos or Files. When you choose several, they are added to
   the library, and the times of each are found when you open it. The original is copied and never changed.
2. The start beep, every shot and the splits are listed. Tap one to see that moment in the video.
3. Hold a sound that wasn't a shot and choose **Delete shot** with its number. Under **Uncertain**, add the sounds that were shots.
   Sounds less than 0.13 s after a shot always end up there.
   If you know how many shots there were, turn on **I know how many shots there were** under **Detection** and set the number.
4. If the wrong tone was used as the start, choose **Use another beep**.

**Correct a time**

1. Tap a shot in the list or its flag on the waveform. Pinch the waveform to zoom, and drag it to move through the video.
   For a larger video and waveform, tap the line with **Shots**, **Scored** and **Total**, or drag it down. Tap it again, or drag it up, to
   get the list back.
2. Drag the flag, or use **−10, −1, +1 and +10**, which move it by milliseconds. A dragged flag snaps to the start of the
   nearest sound. Turn that off with **Snap to sounds** in the **⋯** menu.
3. To add a shot, scroll the waveform until the place is under the white line, and tap **Add shot here**. Scroll on to add the next one.
4. The arrows at the top undo and redo every change until you leave the screen.

Tap the number of a shot above the waveform and then play, to loop from 1 second before the shot to 1 second after it. Move to
another place to play on from there. The times, and whether it loops or stops, are chosen in Settings.

Listen closely with the speed menu (0.25× and 0.5×) and the loop button, which repeats the second around the marker.

**Score a run**

1. Tap a shot's number in the list. The score buttons open over the timeline: A, C, D, Steel, M (miss), NS (no-shoot),
   Extra, a make-up shot worth nothing, and Retry, a shot that missed when a later one hit the same target. A retry is also worth
   nothing, and leaves its place in the overlay blank. The next shot is selected by itself. Tap the same score again to remove it.
   A dashed number has no score yet; a filled one shows its score.
2. Tap **Score** in the list to set division, power factor, penalties and official time. The IPSC divisions for handgun, PCC and
   Mini Rifle are there, and DMR, which is no IPSC division and has the limits of IPSC Rifle: 320 for Major and 150 for Minor.

Points and hit factor are shown when every shot has a score.

**Use the times from your shot timer**

1. Tap **⋯** and **Times from a timer**, and write or paste the times, one per line. Lines such as "Shot 3: 2.41 0.39" work too.
2. **What will change** shows how many times match a shot, and which shots are added or removed. Tap **Apply**.

The app then shows exactly the timer's times. Shots that match keep their score. If the beep was wrong, it moves to where the
times fit. **Undo** brings everything back.

**Trim the video**

1. Put the place under the white line and tap the scissors.
2. Choose **Start the video here** or **End the video here**. **Fit to the run** keeps 2 seconds before the beep and 2 seconds after
   the last shot, and **Show the whole video** removes the trim.
3. **Drag the ends** shows the whole video with a handle at each end instead. The picture shows where the video will start or end.
   Tap **Done** when you are ready.

The original is kept whole, and the times don't change.

**Find and organise your runs**

1. Search at the top of the library for a name, shooter, drill, division, tag, note or place. Every word has to match, in any order.
2. Tap **⋯** on a run and choose **Name and details** to write its name, place, shooter, drill, division, tags and notes. Runs of the
   same drill need the same drill name to be compared.
3. The same menu has **Play**, over the whole screen, with a button that shows or hides the overlay, **Duplicate**, which
   copies the video too, and **Delete**, which asks first and can't be undone.
4. To free space, choose **Remove the video** in the same menu. The times, scores and notes stay, and the run still counts in the
   statistics and can be scored. It can't be undone, and its comparisons and spoken comments go with the video. Runs without times
   don't have this choice.

**See how you are doing**

1. Tap the chart button at the top of the library. The filters at the top decide which runs are counted.
2. Under **Best, average and worst**, tap a value to open the run it is from. Choose a stage or drill to also see total time and
   hit factor, which say nothing across drills.
3. The charts show shots per week (per month when there is more than 12 weeks), hits, first shots and the drills you train most.
   **Good to know** has your highest pace, weeks in a row, and how the latest ten runs differ from those before.
4. Under **Trend**, choose a number to see it over time. Points and hit factor only include runs where every shot has a score;
   the number left out is shown. Tap a point to see which run it is, and tap the run to open it.

**Design the overlay**

1. Tap **Overlay** under the times, then **Templates** to start from a design.
2. Drag an element in the video to move it. It snaps to the middle and to other elements. Pinch to resize and turn it,
   or drag the handles: the right one resizes and the left one turns. Tap an element to change its look, timing and place.
3. **Add** has everything that can be shown, also a countdown, a summary at the end, a tag such as "Run 1", your own text,
   the date, ten icons, and a picture such as your own icon or logo.
4. **Hit factor at the end** under **Add** shows the result, once every shot is scored. Under **Look**, choose the label, points and
   time, hits, two or four decimals, and if it counts up.
5. **Disqualified (DQ)** under **Add** is a red plate that slams in. Write the reason under **Look**, or leave it empty for only DQ, and
   choose if the video behind it darkens. It doesn't change the score of the run.

   Both come 2 seconds after the last shot, or sooner if the video ends before that. Under **Timing**, change the wait, or choose
   **At a time you choose** to show them where you are in the video, and set how long they stay.
6. The element at the top of the list is in front. Drag the lines to the right of its name to change the order.
7. To see it larger, tap the arrows next to **Done**. The editor and **Export** have the same button in the corner of the video.
   Tap the video to show or hide the controls, and turn the phone for a wide video.
8. To use the design again, choose **Templates** and **Save this overlay as a template**.

**Speak and draw over a video**

1. Tap **Comment** under the times. Choose a line, an arrow or a circle and a colour, and draw on the video with a finger.
   To write instead, choose **Text** and tap the video. Tap a text to change it, and drag it to move it.
2. A drawing is shown for 2 seconds from where the video was, and a text for 3. Tap the number beside it in the list to choose 1 to 10 seconds.
3. Tap **Speak over the video** and talk while it plays, and draw at the same time if you like. It ends when you tap **Stop**, or
   with the video. A new comment replaces those that began while you spoke.
4. The video's own sound is turned down behind your voice. In **Export**, turn off **Spoken comments** to leave the voice out, or
   **Overlay** to leave out the drawings, the texts and the times. Comments are not part of a comparison of two runs.

**Export and share**

1. Tap **Export**, choose what the video is for, and tap **Export video**. The size is shown above the button.
2. Tap **Share** for Messages and other apps, or **Save to Photos**.

Keep the app open while it exports. If you leave it, the export starts over when you come back.

**Share the result as a picture**: tap **Share the result as a picture** at the bottom of **Export**. It has every shot, the
summary, and the last moment of the video behind if you like.

**Get the shots as a table**: tap **Share the shots as a table (CSV)** at the bottom of **Export**. Numbers are written as in
your phone's region.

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

## Contributing

Bug reports and ideas are welcome as issues. Code from others isn't accepted for now, because the app is also going to be sold
on the App Store and that needs one copyright holder. Report security problems as described in [SECURITY.md](SECURITY.md).

## License

Copyright © 2026 Johan Zetterström.

The source code is open under the [GNU General Public License, version 3](LICENSE): you may use, study, change and share
it, and what you share has to be under the same license, with its source. It comes without any warranty.

The name ShotMetrics and the app icon are not included in the license. Give your own version another name and icon.
