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

## Installation

**Requirements:** macOS 13 Ventura or later, Apple Silicon or Intel.

1. **Download** the latest `BellHop-<version>.dmg` from
   [Releases](https://github.com/arsenal-ai-labs/bellhop/releases/latest).
2. **Install:** open the DMG and drag **BellHop** into **Applications**.
3. **First launch:** open BellHop from Applications. BellHop isn't notarized by Apple yet, so macOS
   blocks it the first time with *“Apple could not verify ‘BellHop’…”*. Click **Done**, then go to
   **System Settings → Privacy & Security**, scroll to the Security section, and click
   **Open Anyway** next to BellHop. You only need to do this once per version.
4. **Grant Accessibility:** click the BellHop icon in the menu bar → **Grant Access…**, and turn on
   BellHop under **System Settings → Privacy & Security → Accessibility**. BellHop uses this only to
   read notification banners on your Mac.
5. **Check it works:** BellHop → Settings… → General → **Send a test notification**. You should hear
   a chime.
6. **Avoid double sounds:** for each app you give a BellHop rule, turn off
   **System Settings → Notifications → <app> → Play sound for notifications**.

Optional: General → **Launch at login**.

<details>
<summary>Checking the download</summary>

Each release lists the DMG's SHA-256. To check your copy:

```sh
shasum -a 256 ~/Downloads/BellHop-*.dmg
```
</details>

### Updating

Quit BellHop (menu bar icon → **Quit**), download the new DMG and replace the app in Applications.
Because builds aren't Developer ID-signed yet, macOS treats each version as a new app: repeat the
**Open Anyway** step, then in **Accessibility** remove the old BellHop entry (**−**) and turn the
new one on.

### Uninstalling

1. Quit BellHop and delete it from Applications.
2. Remove it from **System Settings → Privacy & Security → Accessibility**.
3. Optionally delete its data (rules, custom sounds, logs):
   ```sh
   rm -rf ~/Library/Application\ Support/BellHop ~/Library/Caches/app.bellhop.BellHop
   ```

## How it works

BellHop uses the Accessibility API to observe the `com.apple.notificationcenterui` process.
When a banner appears it reads the app (`AXStackingIdentifier` → bundle id), title, subtitle and
body, runs the rules, and plays audio through `AVAudioEngine`. Requires **Accessibility**
permission; no Screen Recording.

Mute the original sound for apps you give rules to (System Settings → Notifications → app →
“Play sound for notifications”), otherwise you hear both.

## Building from source

Needs only the Xcode Command Line Tools (or Xcode).

```sh
bash scripts/build.sh          # -> build/BellHop.app (this Mac's architecture)
bash scripts/build.sh test     # core unit tests
bash scripts/build.sh install  # copy to ~/Applications and launch
bash scripts/build.sh dmg      # universal, ad-hoc signed -> build/BellHop-<version>.dmg
bash scripts/build.sh icon     # regenerate app/menu bar icons from scripts/icon/*.swift
build/BellHop.app/Contents/MacOS/BellHop --snapshot /tmp/shots   # render UI to PNGs
```

Optional: `bash scripts/make-dev-cert.sh` creates a self-signed “BellHop Dev” signing identity so
the Accessibility grant survives rebuilds (ad-hoc signatures change every build).

### Releasing

Bump `CFBundleShortVersionString` in `Resources/Info.plist`, commit, then push a tag:

```sh
git tag v0.2.0 && git push origin v0.2.0
```

The [Release workflow](.github/workflows/release.yml) runs the tests, builds the universal DMG and
publishes a GitHub Release with install notes and the SHA-256.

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
