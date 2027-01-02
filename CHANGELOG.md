# Changelog

All notable changes to ShotMetrics are listed here, newest first.

## Unreleased

## 1.0.1 (2027-01-02)

- New pictures on the page in the App Store, from a real range. The app itself works as before.

## 1.0.0 (2026-12-28)

- The first version for the App Store.
- **Add shot here** comes back as soon as you scroll the waveform, so that you can add several shots in a row.
- The scissors ask what to do where you are in the video: start here, end here, fit to the run, or drag the ends as before.
- **Disqualified (DQ)**, under **+ Add** in the overlay: a red plate with the reason under it, which slams in while the video darkens.
  **Slam** is also a new animation for every other element.
- Choose when the hit factor and the disqualification appear, also in the middle of a run, and how long they stay. They come 2 seconds
  after the last shot unless you change it, or sooner in a video that ends before that.
- Import several videos at once from Photos or Files. If one of them can't be used, the others are still imported.
- **Retry**, a new score for a shot that missed when a later one hit the same target, such as steel. It is worth nothing, without a
  penalty, and is left blank in the overlay.
- **Hit factor at the end**, under **+ Add** in the overlay: a large number that comes in after the last shot. Choose the label, points and
  time, hits, decimals, how long to wait, and if it counts up from zero. **Summary at the end** can wait too.
- **Comment** has a text tool: tap the video to write on it, tap a text to change it, and drag it to move it.
- The video is larger when you design the overlay and when you comment. A sideways video leaves more room for the tools instead.

## 0.5.0 (2026-12-28)

- Everything is included. ShotMetrics Pro, its limits, and the ShotMetrics mark on videos are gone, and there is nothing to buy inside
  the app.
- **Settings → About ShotMetrics** links to the privacy policy.

## 0.4.1 (2026-12-28)

- Finding shots in several videos at the same time can no longer get stuck.

## 0.4.0 (2026-12-28)

- Say how many shots there were, under **Detection** in a run. The app keeps the sounds that are most like shots, never changes the
  shots you have corrected, and tells you if it can't find enough.
- Start and stop filming with the volume buttons, the camera button or a Bluetooth remote that acts as one. **Settings → Recording**
  turns it off.
- **Comment** in the editor: speak over a video, and draw lines, arrows and circles on it. Everything is also in the exported video.
  In slow motion, each spoken comment still starts at its moment and is heard at its usual speed.
- Remove the video of a run to free space on the phone, and keep its times, scores, notes and place in the statistics.
- **Settings → Recording**: lens, resolution, frames per second, grid and start signal for all recordings. 1080p at 60 is still the standard.
- To find the shots more easily: aim the microphone toward the shooter, and choose the sensitivity that new videos start with.
- Less empty space around lists and between their sections, so that more fits on the screen.
- **ShotMetrics Pro**, a one-time purchase that a family can share. Only in Pro: trends, highlights, speaking and drawing over a video,
  templates of your own, 4K videos and tables (CSV). Free a few times, and without limits in Pro: three videos with the overlay, three
  in slow motion, three runs with times from a real timer, one comparison, one match and one picture of your own. Free videos with an
  overlay have a small ShotMetrics mark. Everything else is free, and what you have made can always be opened.
- A welcome screen with a safety note at the first launch.
- The library follows Reduce Motion, and VoiceOver says which stage of a match is chosen.
- With very large text, results in the library and totals in the editor are no longer cut off.
- Compare two runs in one video: side by side, above each other, one small on top, or one see-through over the other. They are lined
  up at the start beep or at a shot in each, and the overlay shows who is ahead and by how much. See the shots and the results next
  to each other, choose whose sound is heard, and share the video or a table (CSV).
- Slow motion and highlights when you export: slow down around the shots or a part of the video to 1/2, 1/4 or 1/8, with slowed sound or
  none, and keep only what is around the shots you choose. The clock in the overlay goes on showing real time.
- Run a match: write the names of the shooters and the number of targets, film one shooter after the other, enter the hits after
  each run, and see who won with time, points, hit factor and stage points. The runs are grouped in the library.
- The app is now the timer when you film: it beeps after a random delay and shows the time of the last shot. Choose between the
  app's timer and your own right on the recording screen, set your own shortest and longest delay, and let the filming end by
  itself after the last shot.
- Group sessions into a match with a name, and give each a stage number. A match can be folded away in the library.
- Fold the list of shots away in the editor: tap or drag the line with shots, scored and total. The video and the waveform then fill
  the screen, and the shots stand out more.
- Choose in Settings how new videos are exported: what they are for, their shape, resolution and format.
- Filming that ends by itself no longer ends because of somebody else's shots before your own start signal.
- Choosing a video from the library for a match keeps your own title, drill and measured load.
- Shooters you add to a match again keep Major, and the score that is saved is always the one that was shown.
- Ungrouping a match with shooters says that the shooters, targets and results are removed.
- In comparisons, shots that are trimmed away are left out of highlights and slow motion, your own templates follow the runs when they
  swap places, and names use the font for names.
- The town of a video isn't looked up until the welcome screen has told about it.
- Without **Include date and place**, exported videos no longer carry the time of the export, and the table of shots has no date.
- A match without a name is called Match 1, Match 2 and so on, so that its videos don't tell the date.
- The free videos with an overlay are counted in the Keychain.
- A video that only points to pictures and sound in another file is refused when it is imported, instead of being empty later.

## 0.3.0 (2026-12-27)

- The waveform shows how much the sound jumps, in the high tones, instead of how loud it is. Shots are tall and the time between
  them is nearly flat, also in videos from action cameras, which make everything about equally loud.
- Tap the number of a shot in the timeline and then play, to loop from 1 second before to 1 second after. The times, and
  whether it loops or stops, are chosen in Settings.
- The waveform keeps the same scale in all of a recording.
- Select the start beep to see other possible beeps in the timeline.
- Added the divisions PCC Optics, PCC Iron, Mini Rifle Open, Mini Rifle Standard and DMR.
- Added eleven fonts for the overlay, and **Settings**, where you choose the standard fonts for numbers and for text.
- The page about the app has moved to Settings.
- New app icon: an IPSC target in front of the sound of a run.
- New videos start with the template **Default**, the time with the latest four shots below. Another one, also your own, can be
  chosen in Settings. Videos whose overlay you haven't changed follow it too.
- Runs filmed with a position get the name of the town as a part of their name. Apple's map service is asked for it; this
  can be turned off in Settings.
- ShotMetrics is now open source under the GNU General Public License, version 3.
- The library shows a picture, the result, tags, the date and the storage used for each session.
- Added search, filters and sorting, and names, tags and notes for each session.
- Sessions can be duplicated, played with or without the overlay, and deleted after a question.
- Added **Statistics**: shots, runs and training days, the best, average and worst of each number, charts of shots per week,
  hits, first shots and drills, and facts such as the highest pace and weeks in a row.
- Added trends to the statistics: first shot, average split, total time, points and hit factor over time. Total time, points and hit factor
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
