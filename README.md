# notch nook 🌙

a little side project: a drawer that slides out of the mac notch.

so far it just shows what's playing on spotify. hover over the notch and you get the album
art, song, artist, a progress bar, and play/pause/skip. move the mouse away or swipe up to
close it.

on macs without a notch it shows a small black pill at the top of the screen instead.

it's early and probably a bit buggy, so heads up.

## trying it out

you'll need macOS 14 or newer, the spotify app, and swift (the xcode command line tools
should be enough).

```sh
scripts/build-app.sh --run
```

the first time, macOS asks whether notch nook can control spotify. it needs that to work.
if you said no, the drawer has a button that opens the settings page.

to quit, click the ♪ in the menu bar.

## the code

```sh
swift build   # build
swift test    # tests
```

- `Sources/NotchNook/`: the app (the drawer and the spotify part)
- `Sources/NotchNookCore/`: small helper logic, with tests
- `desktop-draft/`: an older rough draft with ideas for later (not built)

## things i'd like to add

- [x] now playing
- [ ] a painted sky that follows the weather ☁️
- [ ] a tiny creature that bobs to the music and naps when it stops
- [ ] mood buttons that start a playlist
- [ ] a focus timer that grows a plant 🌱
- [ ] a daily note
