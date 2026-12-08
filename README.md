# notch nook 🌙

notch nook is a small macOS menu-bar app that turns the camera notch into a drawer. hovering over
the notch opens the drawer; moving the pointer away or swiping up on the trackpad closes it. on
macs without a notch, a small black pill at the top of the screen takes its place.

the drawer is home to two original characters, a round blue forest creature and its fuzzy friend,
painted in soft pastel blues and purples. it is a personal side project and still early, so some
rough edges are expected.

## features

### now playing

the first tab shows the current spotify track: album art, title, artist, a progress bar and
play/pause/skip controls. while a song plays, the played part of the progress bar is a thin line that
carries a calm, steady wave that drifts along it and settles flat when playback pauses, and soft swells in the album's colour drift
along the bottom of the drawer. the two characters ride the bar with the
song, hop when a control is pressed, leap ahead on a skip and fall asleep when playback stops. they
also become sleepy when the mac's battery is low and not charging.

when the charger is plugged in, the closed notch briefly grows to either side: the blue creature
hops for joy on the left, and on the right a small bolt appears beside the battery level, which
counts up as a soft line fills beneath it. it fades away after a few seconds.

the top corner of this tab shows the battery level of the mac and of any connected airpods. when
airpods with noise control are connected, a button cycles between off, transparency, adaptive and
noise cancellation.

### lyrics

the lyrics tab shows the words of the current spotify song in time with the music. the lyrics scroll
upward as the song moves on, with the line being sung held in the centre with a soft glow and the
surrounding lines smaller, in italics and fading towards the edges. a soft haze of the album's
colour sits behind the current line, and the song's cover, title and artist sit in the top corner.
along the bottom runs a faint copy of the waving progress bar, with the blue creature sitting at its
start, swaying to the music and letting a small note float up each time a new line begins. songs
without synced lyrics show their plain lyrics instead. lyrics come from
[lrclib](https://lrclib.net), a free and open lyrics database; only the song's title, artist, album
and length are sent, and only while the tab is open.

### 4× video speed

a 4× button sits beside the battery levels. it sets the video in chrome's front tab to four times
normal speed, beyond the 2× limit of most players, and a second press returns it to normal.
hovering over the button reveals a slider for any speed from 0.25× to 4×, in quarter steps. it
requires chrome's View > Developer > Allow JavaScript from Apple Events setting. videos inside
players embedded from another site, such as google drive's, also need the small helper extension
in `ChromeExtension/` (see [setup](#setup)).

### timer

the timer accepts a task and a duration or time of day, such as "25", "1h30" or "at 3:15pm".
while it runs, the task and the remaining time are shown on either side of the closed notch.
when time is up, the drawer glows and chimes until the timer is marked done or snoozed. the
timer survives restarts.

### clipboard

a history of the last 20 pieces of text copied anywhere on the mac, newest first, with the time
each was copied. clicking an entry copies it again, and individual entries can be removed or the
whole history cleared. items that password managers mark as concealed or transient are never
recorded.

### shelf

the shelf keeps files close at hand. new screenshots and downloads are pinned automatically, and
files can also be dropped onto the notch or pasted with ⌘V (including screenshots copied to the
clipboard). pinned files can be dragged back out into any app, on any desktop. the shelf links to
files where they already are rather than copying them, so unpinning a file or clearing the whole
shelf with "clear all" leaves the files themselves in place.

several files can be taken out at once. hovering over a file shows a small circle that selects it;
⌘-clicking a file, or dragging a box across the empty space around the files, does the same.
dragging any selected file then carries the whole selection together, and the selected files can
also be unpinned in one go.

### mirror

a mirrored view of the front camera for a quick check before a call. the camera runs only while
this tab is open.

### desktops overview

a three-finger swipe down anywhere opens a translucent, full-screen overview of every desktop, its
windows and the chrome tabs inside each window, with the characters sitting on the current
desktop. clicking a window or tab switches to it, and tabs can be closed from the overview.
typing filters the windows and tabs as each letter is entered; the arrow keys move the selection,
return jumps to it and escape clears the search. when a coding agent is waiting for a reply, the
window for its project is marked with a small sparkle.

desktops can be renamed by hovering over a desktop's name and clicking the pencil, or by
right-clicking its card; return keeps the new name, escape keeps the old one, and an empty name
returns to the usual "Desktop 2". macOS itself has no desktop names, so these appear only in the
overview. cards can also be dragged into a different order. both the names and the order belong to
the overview and are remembered between launches: macOS does not let other apps rearrange its own
desktops without taking over the pointer in mission control, so mission control and three-finger
swipes keep their original order, while jumping to a desktop from the overview still lands on the
right one.

windows can be dragged too. dropping a window onto another window on the same desktop puts it in
that window's place in the front-to-back order, and notch nook raises the windows one by one to
match, visiting that desktop briefly if it is not the current one. dropping a window onto another
desktop's card moves it there: since macOS no longer lets apps move other apps' windows directly,
the overview tucks away and notch nook holds the window by its title bar while pressing ⌃← or ⌃→,
just as one would drag it across by hand, then returns the pointer to where it was. both need the
accessibility permission. windows appear under their app's name, and chrome windows under their
tabs; window titles are not read, so the overview needs no screen recording permission.

the overview uses a downward swipe because the upward three-finger swipe belongs to mission
control. it can also be opened from the ♪ menu-bar icon, and it closes on another swipe down,
escape or a click on the background.

## setup

notch nook requires macOS 14 or later, the spotify desktop app and swift (the xcode command line tools are
sufficient).

```sh
scripts/build-app.sh --run   # build the app bundle and open it
swift build                  # build only
scripts/test.sh              # run the tests
```

`scripts/test.sh` is used instead of plain `swift test`, which cannot locate the testing plugin
when only the command line tools are installed.

on first launch, macOS asks for permission to control spotify, which the now-playing tab depends
on. a few features ask for further permissions when first used:

- **accessibility**: switching airpods modes, and raising and moving windows from the desktops overview
- **camera**: the mirror tab

for the 4× button, chrome needs View > Developer > Allow JavaScript from Apple Events. to reach
videos in embedded players such as google drive's, load the helper extension: open
`chrome://extensions`, turn on developer mode, choose "load unpacked" and select the
`ChromeExtension` folder. the extension only listens for notch nook's speed message and changes
nothing else.

notch nook can be quit from the ♪ menu-bar icon.

## code

- `Sources/NotchNook/`: the app: the drawer and its tabs, the characters, and the desktops overview
- `Sources/NotchNookCore/`: self-contained logic such as parsing and gesture detection, with tests
- `ChromeExtension/`: the optional helper for the 4× button

## roadmap

- [x] now playing
- [x] characters that ride the progress bar and nap when the music stops
- [x] timer beside the notch
- [x] mirror
- [x] shelf for screenshots and downloads
- [x] desktops overview, with search
- [x] clipboard history
- [x] airpods and mac battery
- [x] 4× video speed, with a speed slider
- [x] synced lyrics
- [x] a gently waving progress line
- [ ] characters that react when hovered over
