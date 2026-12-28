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

## The price

- [x] 1.99 US dollars for the app, with everything included and nothing to buy inside it (Johan, 2026-12-28)
- [ ] **[Johan]** Accept the agreement for paid apps in App Store Connect, with bank and tax details.
- [ ] **[Johan]** Set the price in App Store Connect.
- [ ] **[Johan]** Apply for Apple's Small Business Program, where Apple keeps 15 %. The agreement for paid apps has to be accepted first.
- [ ] **[Johan]** Say whether you are a trader under EU law. Apple asks everybody. A trader's address or PO box, phone number and email
      address are shown on the app's page in the EU.

## The page in the App Store

The texts are in [APP_STORE_PAGE.md](APP_STORE_PAGE.md).

- [x] Name, subtitle, description, keywords and notes for the reviewer, as a training aid for a sport
- [x] Privacy policy: [PRIVACY.md](PRIVACY.md)
- [ ] **[Johan]** A support address. Apple wants it to lead to real contact details, such as an email address.
- [ ] **[Johan]** Screenshots without people aiming weapons, and without anybody who hasn't agreed to be shown. At least one of
      1206 × 2622 or 1179 × 2556 pixels, and at most ten.
- [ ] **[Johan]** App privacy: *Data Not Collected*. A rounded position is sent to Apple's own map service only to get the name of a
      town, and can be turned off.
- [ ] **[Johan]** Age rating: answer truthfully about weapons.
- [x] Export compliance: the build says that it has no encryption of its own

## The app

- [x] Camera, microphone and Photos are explained when they are asked for
- [x] `PrivacyInfo.xcprivacy` in the app and in the share extension
- [x] Safety note, and that the times aren't for matches, at the first launch
- [x] The privacy policy can be opened from the About page, as Apple requires
- [x] Its own icon
- [ ] **[Johan]** Compare the values of the divisions with ipsc.org. *DMR* isn't an official IPSC division.
- [ ] **[Johan]** The license: GPLv3 for the source, while the App Store has terms of its own. It works as long as nobody else owns a
      part of the code.

## Sending it

- [x] Create the app in App Store Connect, as *ShotMetrics: Split Times* (Johan, 2026-12-28)
- [ ] Upload a build. The build number (`CURRENT_PROJECT_VERSION`) has to go up for every upload of the same version.
- [ ] **[Johan]** Try the build from TestFlight.
- [ ] **[Johan]** Choose the build, fill in the page and send it for review.
