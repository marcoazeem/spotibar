# SpotiBar

A turntable for your Mac's menu bar. It shows what Spotify is playing as a spinning record, on a Liquid Glass panel that takes its colours from the album cover.

<p align="center"><img src="docs/panel.png" width="820" alt="Three SpotiBar panels, each coloured by a different album cover: warm orange, teal and violet"></p>

- **The cover sets the colours.** The background is the cover itself, blurred. The progress rim round the platter, the volume gauge, the play button and the tonearm's cartridge use the cover's most vivid colour.
- **The tonearm keeps time.** The stylus rides the outermost groove when a song starts and reaches the innermost as it ends. Pause, and the arm lifts back onto its rest.
- **Playback controls.** Previous, play or pause, next, and a volume knob you drag or scroll. Drag round the platter's rim to move through the song.
- **A spinning record in the menu bar**, with the cover as its label.

## Download

1. Download [SpotiBar.zip](https://github.com/marcoazeem/spotibar/releases/latest/download/SpotiBar.zip) and unzip it.
2. Move SpotiBar to your Applications folder and open it.
3. macOS will refuse to open it the first time, because this build isn't notarized by Apple. Close the warning, go to **System Settings → Privacy & Security**, scroll to the message about SpotiBar and click **Open Anyway**.
4. When macOS asks whether SpotiBar may control Spotify, allow it. That is how it reads the current song and sends play, pause and skip.

If you'd rather not approve an unnotarized app, build it yourself with the steps below.

### What you need

- macOS 26 or later. The panel is built with Liquid Glass.
- The Spotify desktop app, installed in `/Applications`.

The download runs on both Apple silicon and Intel Macs. It was developed and tested on macOS 27; it is built to run on macOS 26 too, but hasn't been tried there.

## Build from source

You need Xcode, or its Command Line Tools, with the macOS 26 SDK or later.

```sh
git clone https://github.com/marcoazeem/spotibar.git
cd spotibar
./build.sh
open build/SpotiBar.app
```

`build.sh` compiles `SpotiBar.swift` into `build/SpotiBar.app` for the Mac you are on. `Start SpotiBar.command` does the same from Finder and keeps a Terminal window open while the app runs. `release.sh` makes the universal zip that is published as the download.

## How it works

The whole app is one Swift file, `SpotiBar.swift`, plus `spotify.applescript`.

**Talking to Spotify.** Every 1.5 seconds SpotiBar runs the AppleScript to ask the Spotify app for the track, artist, position, volume and cover address. The buttons run the same script. It needs no Spotify login or API key, and the only thing it fetches from the internet is the cover image.

**Colour.** The cover is shrunk to 32 × 32 pixels and grouped into six colours in OKLab, a colour space where distance matches what the eye sees. The accent is the most colourful group that covers a fair share of the image, so a small bright detail doesn't win over the cover's main colour. A black-and-white cover gets neutral controls. A bright cover gets light glass with dark text; a dark cover gets dark glass with light text.

<p align="center"><img src="docs/states.png" width="820" alt="A panel coloured by a light green cover, a paused panel for a black-and-white cover, and the panel shown when Spotify is closed"></p>

**The tonearm.** The arm has the proportions of a real deck: the headshell is angled so the cartridge stays in line with the groove, and the stylus position is worked out from how far through the song you are.

<p align="center"><img src="docs/tonearm.png" width="820" alt="The tonearm at the start of a song, halfway through, at the end, and parked while paused"></p>

<p align="center">The start of a song, halfway, the end, and paused.</p>

The covers, songs and artists in these pictures are made up for this page.

## If something looks wrong

- **No icon in the menu bar.** Menu bar managers such as Bartender or Ice often put new icons in their hidden section. Look there and move SpotiBar to the visible part.
- **"Can't read Spotify".** Open **System Settings → Privacy & Security → Automation** and allow SpotiBar to control Spotify.

SpotiBar is an independent project. It is not affiliated with or endorsed by Spotify.
