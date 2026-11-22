# Notchy

A macOS menu-bar app that turns the notch into a live, interactive island: now playing, HUDs for volume and brightness, timers, calendar, battery, a file shelf, clipboard history and more.

## cmux notifications

Notchy can show cmux agent permission requests and finished turns in the notch.

Turn it on in **Settings → Extensions → cmux → Show cmux notifications**. This adds one hook to `~/.config/cmux/cmux.json` (a timestamped backup is saved next to it); turning it off removes only that hook. The hook is a small script, `~/Library/Application Support/Notchy/cmux-notification-hook.js`, run by the system `osascript`. It passes cmux's notification JSON through unchanged and forwards a copy to Notchy.

## Build

Requires macOS 14.6+, Xcode 26 and the Metal toolchain (`xcodebuild -downloadComponent MetalToolchain`).

```bash
xcodebuild -project DynamicIsland.xcodeproj -scheme DynamicIsland -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= \
  build

ditto build/Build/Products/Release/Notchy.app /Applications/Notchy.app
```

The app is signed ad hoc for local use. It has no auto-updater; rebuild to update.

## App icon

The icon is drawn in code by `scripts/draw-icon.swift`:

```bash
swiftc -O -o /tmp/draw-icon scripts/draw-icon.swift && /tmp/draw-icon icon_1024.png
```
