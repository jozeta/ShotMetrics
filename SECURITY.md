# Security Policy

## Reporting a vulnerability

Please **do not open a public issue** for security problems.

If this project is hosted on GitHub, report it privately through the repository's **Security** tab
→ **Report a vulnerability**. Include what you found, how to reproduce it, and the impact you expect.

This is a personal project maintained in spare time. You can expect an acknowledgement within a
week, and fixes as soon as practical.

## Supported versions

Only the latest version on the `main` branch receives security fixes.

## Threat model

### Assets

The user's videos, which show and record real people, spoken comments, which hold the user's own voice, and the library with their
results. How many of the free exports and timer runs have been used is kept in the phone's Keychain, also after the app is deleted, and is
never sent anywhere. The file of a deleted comment is removed the next time the app starts, so that the deletion can be undone. Everything stays on the
phone, except the position of a video, rounded to about a kilometre, which is sent to Apple's map service to get the name of the
town. The user can turn that off.

### Untrusted input

Imported video files, saved session documents (which can be damaged or come from a newer version), and text the
user types that later ends up in a CSV file.

### Trust boundaries

Files picked by the user → the app's parsers. The app's storage → the editor. User text → exported files.

### Top risks

- A crafted or damaged file crashes the app: values are checked when they are read, and times and counts can't
  overflow. A video that points to another file is refused.
- A recording is lost: deletes go through a trash folder, saves roll back on failure, and leftovers are recovered
  at launch.
- A shared video or file reveals more than intended: location and device data are left out of exports unless the
  user asks for them, and CSV cells are escaped.
