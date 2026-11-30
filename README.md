# Notch Nook

A cozy drawer that drops down from your Mac's camera notch.

**v0.1: now playing.** Hover over the notch and a drawer slides down with the current
Spotify track: album art, title, artist, a progress bar, and previous / play-pause / next.
Move the pointer away or swipe up on the trackpad to close it. The drawer picks up a soft
glow from the album art's colour.

On Macs without a notch, a small black pill at the top centre of the screen stands in for it.

## Run it

Needs macOS 14+, the Swift toolchain (Xcode Command Line Tools are enough) and the Spotify
desktop app.

```sh
scripts/build-app.sh --run
```

The first time the drawer talks to Spotify, macOS asks whether Notch Nook may control
Spotify. Click **OK**. If you clicked "Don't Allow", the drawer shows a button that opens
System Settings → Privacy & Security → Automation.

To quit, use the ♪ icon in the menu bar.

## Develop

```sh
swift build     # compile
swift test      # unit tests (Swift Testing)
```

| Path | What it is |
| --- | --- |
| `Sources/NotchNookCore/` | Pure logic with tests: notch geometry, playback position maths, swipe detection |
| `Sources/NotchNook/NotchController.swift` | The panel over the menu bar, hover open/close, swipe to close |
| `Sources/NotchNook/NotchView.swift` | SwiftUI drawer and now-playing card |
| `Sources/NotchNook/SpotifyPlayer.swift` | Spotify over AppleScript, artwork and accent colour |
| `scripts/build-app.sh` | Builds `build/NotchNook.app` |
| `desktop-draft/` | Earlier, uncompiled draft (painted scene, sprite, moods, weather, notes); not built, kept for reference |

## Roadmap

- [x] Now playing drawer (Spotify)
- [ ] Hand-painted weather scene behind the card
- [ ] Little companion creature that bobs to the music and sleeps when it stops
- [ ] Mood buttons that queue a playlist and change the scene
- [ ] Focus timer that grows a plant
- [ ] Daily note card
