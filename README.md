# notch nook 🌙

macOS menu-bar app. a drawer drops down from the camera notch on hover and closes when the pointer
leaves or on a swipe up on the trackpad. macs without a notch get a black pill at the top of the
screen. two original characters (a round blue creature and a fuzzy friend) live in the drawer.

## features

### now playing
- current spotify track: album art, title, artist, progress bar, play/pause/skip
- played part of the bar is a thin line with a slow sine wave; flat when paused
- swells in the album's colour along the bottom of the drawer
- characters ride the bar, hop on a press, jump ahead on a skip, sleep when playback stops, and get
  sleepy on low battery when not charging
- mac and airpods battery levels in the top corner
- airpods noise control button: off, transparency, adaptive, noise cancellation

### claude sessions
- lists every claude code session: project folder, state, and the desktop its window is on
- no status words: a working session has a faint pulsing dot and a dimmed name; a finished one
  has the blue creature sitting by its name; one stuck on a permission prompt or question has the
  creature hopping and a pink row. the small time is how long it has waited
- sessions that need you are listed first, longest wait at the top
- click a row to switch to that desktop and raise the window
- a dot on the tab icon while any session needs you
- needs the hook `~/.claude/hooks/notch-signal.sh` on the Notification, Stop, UserPromptSubmit,
  PostToolUse and SessionEnd events in `~/.claude/settings.json`; it writes one file per session
  to `~/.notch-nook/sessions`
- a session appears after its first prompt and is dropped when its claude process exits
- the window is matched by the project folder in its title, read over accessibility; a window on
  another desktop may show no desktop until that desktop has been visited once
- after a permission prompt is approved, the creature keeps hopping until that tool
  finishes (no hook fires on approval)

### charging
- plugging in the charger widens the closed notch for a few seconds: the blue creature hops on the
  left, a bolt and the battery level count up on the right

### lyrics
- synced lyrics for the current spotify song, scrolling with the current line centred
- falls back to plain lyrics when no synced ones exist
- source: [lrclib](https://lrclib.net). sends only title, artist, album and length, and only while
  the tab is open

### 4× video speed
- button beside the battery levels sets the video in chrome's front tab to 4×; pressing again resets
  to 1×
- hovering shows a slider from 0.25× to 4× in quarter steps
- needs chrome's View > Developer > Allow JavaScript from Apple Events
- videos in players embedded from another site (e.g. google drive) also need `ChromeExtension/`

### timer
- task plus a duration or time of day: "25", "1h30", "at 3:15pm"
- task and time left shown on either side of the closed notch
- glows and chimes when done until marked done or snoozed
- survives restarts

### clipboard
- last 20 copied texts, newest first, with times
- click to copy again; remove one or clear all
- skips items marked concealed or transient (password managers)

### shelf
- new screenshots and downloads pinned automatically
- files can be dropped on the notch or pasted with ⌘V (including copied screenshots)
- pinned files drag out into any app, on any desktop
- links to files in place; unpinning or "clear all" never deletes them
- multi-select: hover circle, ⌘-click or box drag; a selection drags out or unpins together

### mirror
- mirrored front camera; the camera runs only while the tab is open

### desktops overview
- three-finger swipe down (or the ♪ menu-bar icon) opens a full-screen overview of every desktop,
  its windows and chrome tabs; swipe down again, escape or a background click closes it
- click a window or tab to jump to it
- hover a window or tab for an ✕ that closes it. chrome windows close over applescript; other
  apps' windows by pressing their close button over accessibility, which can't reach every app's
  windows on other desktops (and not spotify's at all)
- chrome tabs open more than once are marked, and a "duplicate tabs · close" pill in the header
  closes the extras, keeping one of each (the active one if there is one). same page = same url
  ignoring the #fragment
- a window not used for 30 minutes or more shows how long (45m, 3h, 2d). tracked by noting the
  front window every 5 seconds since launch, so after a relaunch the times start from zero
- typing searches windows and tabs; arrows move, return jumps, escape clears
- a sparkle marks the window of a claude session that needs you
- desktops can be renamed (pencil on hover, or right-click); an empty name resets it
- cards can be dragged into a new order
- names and order exist only in the overview and persist between launches. macOS doesn't let apps
  reorder desktops or move windows between them, so mission control keeps its own order
- windows are listed by app name; titles aren't read, so no screen recording permission

## setup

needs macOS 14+, the spotify desktop app and swift (xcode command line tools are enough).

```sh
scripts/build-app.sh --run   # build the app bundle and open it
swift build                  # build only
scripts/test.sh              # run the tests
```

`scripts/test.sh` replaces `swift test`, which can't find the testing plugin with only the command
line tools.

permissions:
- **automation (spotify)**: now playing, asked on first launch
- **accessibility**: airpods modes, bringing a window to the front from the overview
- **camera**: mirror

chrome helper extension (for embedded videos): `chrome://extensions` > developer mode > load
unpacked > `ChromeExtension`. it only listens for notch nook's speed message.

quit from the ♪ menu-bar icon.

## code

- `Sources/NotchNook/`: the app (drawer, tabs, characters, desktops overview)
- `Sources/NotchNookCore/`: pure logic (parsing, gestures, ordering) with tests
- `ChromeExtension/`: helper for the 4× button

## roadmap

- [x] now playing
- [x] characters that ride the progress bar and nap when the music stops
- [x] timer beside the notch
- [x] mirror
- [x] shelf, with multi-select
- [x] desktops overview, with search
- [x] desktop names and order in the overview
- [x] clipboard history
- [x] airpods and mac battery
- [x] charging animation
- [x] 4× video speed, with a slider
- [x] synced lyrics
- [x] waving progress line
- [ ] characters that react when hovered over
