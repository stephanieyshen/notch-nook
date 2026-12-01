# notch nook 🌙

a little side project: a drawer that slides out of the mac notch.

so far it just shows what's playing on spotify. hover over the notch and you get the album
art, song, artist, a progress bar, and play/pause/skip. move the mouse away or swipe up to
close it.

a round little blue forest creature and its fuzzy friend live on the progress bar. they ride
along with the song, hop when you press the buttons, leap over when you skip, and doze off when
the music stops. tap them to say hi.

when airpods with noise control are connected, a small airpods button next to the controls lets
you switch between off, transparency, adaptive and noise cancellation.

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
swift build       # build
scripts/test.sh   # tests (plain `swift test` can't find the testing plugin with only the CLT)
```

- `Sources/NotchNook/`: the app (the drawer, the pet, and the spotify part)
- `Sources/NotchNookCore/`: small helper logic, with tests

## things i'd like to add

- [x] now playing
- [x] a tiny creature that bobs to the music and naps when it stops
- [ ] have the pet do different things as you hover over it
