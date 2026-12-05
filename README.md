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

the little icons in the drawer's top-left corner switch tabs:

- **timer**: type what's next and when ("25", "1h30", "at 3:15pm"), and hit return. while it
  runs, the task and the time left sit right beside the notch, so you always see when you need to
  go. when it's up it glows until you hit done or snooze.
- **note**: a tiny scratchpad that remembers what you jot down.
- **clipboard**: your last 20 copies (text). click one to copy it again, hover for × to forget
  it. anything a password manager marks as private is never kept.
- **shelf**: new screenshots and downloads pin themselves here, and you can drag any file onto
  the notch (or paste a copied screenshot with ⌘V) to keep it handy. drag things back out into
  any app, on any desktop.
- **mirror**: your camera, flipped like a mirror, so you don't have to open facetime to check
  yourself. the camera only runs while the mirror tab is open.

swipe down with three fingers anywhere for **desktops**: a see-through overlay showing every desktop, its windows
and your chrome tabs, with the pets sitting on the one you're on. click a window or tab to jump
there, hover a tab for × to close it. just start typing to filter windows and tabs; arrows pick,
return jumps, esc clears. if a coding agent is waiting on you, its project's window
gets a little sparkle. swipe down again, press esc or click anywhere to put it away. (it uses swipe down because
three fingers up is mission control. if you've turned on app exposé in trackpad settings, turn it
off.) it's also in the ♪ menu.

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
- [x] timer that stays beside the notch
- [x] mirror
- [x] shelf for screenshots and downloads
- [x] desktops overview
- [x] quick note
- [x] clipboard history
- [x] search in the desktops overview
- [x] airpods and mac battery (the pets get sleepy when the mac is low)
- [ ] have the pet do different things as you hover over it
