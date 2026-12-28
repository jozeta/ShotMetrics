# App Store checklist

What has to be true before ShotMetrics is sent to Apple. **[Johan]** needs an account, a decision or a real phone.

## Try on an iPhone first

- [ ] **[Johan]** Film the same run with the microphone **All around** and **Toward the shooter**, with others shooting beside you, and compare
      what the app finds. If the second is no better, take it away.
- [ ] **[Johan]** Film a run with the app as the timer, and one with a real shot timer. Compare the times.
- [ ] **[Johan]** Play the preview with the overlay, compare two 4K recordings, and export slow motion filmed at 120 pictures a second.
- [ ] **[Johan]** Film with the volume buttons, the camera button and a Bluetooth remote. See that the volume can be changed in the start signal's settings.
- [ ] **[Johan]** Speak over a video, also with headphones and during a phone call, and listen to how loud the voice is against the shots.
- [ ] **[Johan]** Import a video with a position, and see that it gets the name of the town.
- [ ] **[Johan]** Film for ten minutes: heat, battery and storage.
- [ ] Try the app on iOS 18, the oldest version it supports. Only iOS 27 has been tested.

## The purchase

- [ ] **[Johan]** Accept the agreement for paid apps in App Store Connect, with bank and tax details.
- [ ] **[Johan]** Create the product: type *Non-Consumable*, ID `app.shotmetrics.pro`, name *ShotMetrics Pro*, Family Sharing on.
- [x] Price: 2.99 US dollars, paid once (Johan, 2026-12-28)
- [ ] **[Johan]** Set that price in App Store Connect. The one in `ShotMetrics.storekit` is only for tests.
- [ ] **[Johan]** Apply for Apple's Small Business Program, where Apple keeps 15 %.
- [x] What is in Pro, and the limits without it (Johan, 2026-12-28). The rules are in `Entitlements`, and the README lists them
- [ ] **[Johan]** Buy and restore with a sandbox account, on a build from TestFlight. Builds from Xcode have everything open.

## The page in the App Store

- [ ] **[Johan]** Name, subtitle, description, keywords, support address and a privacy policy address. Apple requires the last two.
- [ ] Describe it as a training aid for a sport. Nothing about buying firearms or ammunition.
- [ ] **[Johan]** Screenshots without people aiming weapons, and without anybody who hasn't agreed to be shown.
- [ ] App privacy: *Data Not Collected*. A rounded position is sent to Apple's own map service only to get the name of a town, and
      can be turned off.
- [ ] Age rating: answer truthfully about weapons.
- [ ] Export compliance: no encryption of its own.
- [ ] Notes for the reviewer: a sample video with a beep and shots, as they can't make one.

## The app

- [x] Camera, microphone and Photos are explained when they are asked for
- [x] `PrivacyInfo.xcprivacy` in the app and in the share extension
- [x] Safety note, and that the times aren't for matches, at the first launch
- [x] Restore a purchase, and what stays free, on the page that sells Pro
- [x] Its own icon
- [ ] **[Johan]** Compare the values of the divisions with ipsc.org. *DMR* isn't an official IPSC division.
- [ ] **[Johan]** The license: GPLv3 for the source, while the App Store has terms of its own. It works as long as nobody else owns a
      part of the code.
