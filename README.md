<p align="center">
  <img src="Resources/logo.png" width="180" alt="BellHop icon">
</p>

<h1 align="center">BellHop</h1>

<p align="center">Per-app, per-sender and per-keyword notification sounds for macOS.</p>

macOS only lets you turn notification sounds on or off per app — every app shares one alert
sound. BellHop is a menu bar app that watches Notification Center banners and plays the sound
*you* chose, based on rules.

## Features

- **Rules** — match by app (name or bundle id), title/sender/channel, keywords (any/all), and
  excluded keywords. `*` / `?` wildcards (e.g. `#prod-*`). The most specific matching rule wins.
- **Actions** — play a sound, speak the notification (pick a voice), run a Shortcuts shortcut
  (notification text is passed as input), or explicitly do nothing.
- **Per-rule volume** 0–200% (above 100% is a gain boost).
- **Sound library** — 12 synthesized BellHop sounds, the built-in macOS sounds, and your own
  imports (MP3/WAV/AIFF/M4A/CAF). Create spoken sounds from typed text.
- **Activity log** with one-click “Create rule” for notifications that didn't match.
- Launch at login, diagnostics (test notification, Notification Center AX tree dump).
- Everything is local; nothing leaves your Mac.

## How it works

BellHop uses the Accessibility API to observe the `com.apple.notificationcenterui` process.
When a banner appears it reads the app (`AXStackingIdentifier` → bundle id), title, subtitle and
body, runs the rules, and plays audio through `AVAudioEngine`. Requires **Accessibility**
permission; no Screen Recording.

Mute the original sound for apps you give rules to (System Settings → Notifications → app →
“Play sound for notifications”), otherwise you hear both.

## Build

Needs only the Xcode Command Line Tools (macOS 13+ target).

```sh
bash scripts/build.sh          # -> build/BellHop.app
bash scripts/build.sh test     # core unit tests
bash scripts/build.sh install  # copy to ~/Applications and launch
bash scripts/build.sh icon     # regenerate app/menu bar icons from scripts/icon/*.swift
build/BellHop.app/Contents/MacOS/BellHop --snapshot /tmp/shots   # render UI to PNGs
```

Optional: `bash scripts/make-dev-cert.sh` creates a self-signed “BellHop Dev” signing identity so
the Accessibility grant survives rebuilds (ad-hoc signatures change every build).

`Package.swift` is provided for Xcode / a working SwiftPM; `scripts/build.sh` calls `swiftc`
directly and doesn't need it.

## Layout

```
Sources/BellHopCore   pure logic: models, rule matcher, banner parser, tone synth (unit tested)
Sources/BellHop       app: AX watcher, audio, sound library, SwiftUI menu + settings
Tests/                tests + a tiny XCTest stand-in runner for CLT-only machines
```

Data: `~/Library/Application Support/BellHop/` (`rules.json`, `Sounds/`, `Builtin/`).

## Known limits / next

- Banner AX structure varies across macOS versions; if detection misses, use
  General → Diagnostics → “Save Notification Center accessibility tree” and adjust
  `NotificationWatcher.isBanner` / `BannerParser`.
- Only visible banners are detected (not ones hidden by Focus or delivered quietly).
- Next: per-rule output device, quiet hours, app icon, AND/OR rule groups.

## License

MIT, see [LICENSE](LICENSE).
