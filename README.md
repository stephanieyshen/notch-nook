# notch nook 🌙

a little side project: a drawer that slides out of the mac notch.

hover over the notch and a little painted countryside drops down: rolling hills, rice
paddies, a farmhouse, and one enormous old camphor tree, with a sky that follows your real
weather (rain, snow, fog, sunsets, stars and fireflies at night). on top of it:

- **now playing**: album art, song, artist, progress, play/pause/skip for spotify
- **pip**, a tiny seed-spirit who lives under the tree. bobs to the music, naps when it
  stops, and hops if you tap it
- **mood buttons** that start a playlist and repaint the scene (tap again for the real weather)
- **a focus timer**: tap the clay pot to plant a seed. it grows while you work and blooms
  when time's up. today's blooms show as little ✿
- **a daily note**: a gentle line for the day, or click the pencil and write your own
  (return saves, esc cancels)

move the mouse away or swipe up to close it.

on macs without a notch it shows a small black pill at the top of the screen instead.

it's early and probably a bit buggy, so heads up.

## trying it out

you'll need macOS 14 or newer, the spotify app, and swift (the xcode command line tools
should be enough).

```sh
scripts/build-app.sh --run
```

the first time, macOS asks whether notch nook can control spotify. it needs that to work.
if you said no, the drawer has a button that opens the settings page. it also asks for your
location, just to fetch local weather from [open-meteo](https://open-meteo.com) (free, no
account). if you say no it uses the fallback location in the settings file.

the ♪ in the menu bar has **edit moods & settings…** (opens a json file: playlists, mood
colours, fallback location, focus length, how long until pip naps), **reload settings**,
and quit.

## the code

```sh
swift build          # build
scripts/test.sh      # tests (plain `swift test` can't find the testing plugin with only the CLT)
```

- `Sources/NotchNook/`: the app (the drawer, painting, pip, spotify, weather)
- `Sources/NotchNookCore/`: small helper logic, with tests

## things i'd like to add

- [x] now playing
- [x] a painted sky that follows the weather ☁️
- [x] a tiny creature that bobs to the music and naps when it stops
- [x] mood buttons that start a playlist
- [x] a focus timer that grows a plant 🌱
- [x] a daily note
