# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

a ios app that tracks a shooting session for ipsc training session, it records a video and add an overlay with the time diffrences between the shoots. it is called ShotMetrics. i want to be able to record a person shooting a ipsc training session, the app should listen to the shooting and add an overlay with the time diffrences between the shoots. the app should listen to a start beep, then for the shoots, the user can then edit bot the start beep , the shoots, a wavefrom should be visible in the editor window so it is easy to change start and shoot markers. the overlay graphics should update accordingly. it should be possible to save sessions, play saved sessions,

Project type: Other. Created 2026-12-27. **Keep this file up to date** as the project takes shape:
replace the starter sections below with the real commands, architecture and rules once they exist.

## Commands

```sh
(add how to run the project here)
```

Tests:

(add how to test the project here)

## Layout

(describe the folder layout once it exists)

## Working agreements

- This repo follows the app standards in `~/Desktop/code/tools/standards/STANDARDS.md` (rule IDs,
  severities). `claude-check --repo .` checks it; decisions and reasoned waivers go in `.claude-standards`.
- Plan before building: agree on goals, scope and tech choices first, then implement in small,
  tested steps (failing test first).
- Never commit secrets. `.env` files are gitignored; commit only `.env.example` with placeholders.
- Untrusted data (network, files, URLs, storage, user input) is rendered with `textContent` or a
  sanitizer, never `innerHTML`; no `eval`; no third-party requests (self-host libraries in `vendor/`).
- Keep CI (`.github/workflows/ci.yml`) green; record user-visible changes under "Unreleased" in
  `CHANGELOG.md`.
- Version 0.1.0 (in `VERSION`). Show it in the app (an About page, `--version` or a footer, read
  from that file). Bump it on every push that changes the app (patch: fixes, minor: features, major:
  breaking changes), and in the same commit move "Unreleased" under the new version and update the
  README's version and "What's new".
- The README stays detailed: what it is, installation, configuration and settings, how-tos, and
  screenshots in a grid with a caption under each.
- There is no GitHub remote yet. Don't push or create repos unless asked.
