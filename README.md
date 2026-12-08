<p align="center"><img src="docs/icon.png" width="128" alt="CueBar icon"></p>

<h1 align="center">CueBar</h1>

<p align="center">A floating macOS teleprompter that sits right under your webcam, follows your pace word by word,<br>and stays invisible when you share your screen.</p>

<p align="center"><a href="https://github.com/Mrkh97/cuebar/releases/latest/download/CueBar.zip"><b>Download for macOS</b></a> · macOS 13 Ventura or later · Apple silicon and Intel · or <a href="#homebrew">Homebrew</a></p>

CueBar floats at the top center of your display—over Google Meet, Zoom, Teams, or full-screen presentations—so you can read naturally while looking straight toward the camera. No permissions, no Electron bloat, and no third-party dependencies: it's a lightweight native AppKit app.

## Install

### Homebrew

```sh
brew install --cask mrkh97/tap/cuebar
open -a CueBar
```

Update with `brew upgrade --cask cuebar`. If you installed CueBar by hand before, add `--force` the first time so Homebrew can replace that copy.

The cask lives in [Mrkh97/homebrew-tap](https://github.com/Mrkh97/homebrew-tap).

### Download

1. Download [**CueBar.zip**](https://github.com/Mrkh97/cuebar/releases/latest/download/CueBar.zip) from the [latest release](https://github.com/Mrkh97/cuebar/releases/latest) and unzip it.
2. Drag **CueBar.app** into your **Applications** folder and open it.

CueBar is signed with a Developer ID and notarized by Apple, so macOS opens it like any other downloaded app.

### Build from source

You need macOS 13 or later and Xcode or the Xcode command line tools (`xcode-select --install`).

```sh
git clone https://github.com/Mrkh97/cuebar.git
cd cuebar
./build.sh --install    # builds CueBar.app, copies it to /Applications and launches it
```

`./build.sh` alone builds `build/CueBar.app`. `./build.sh --release` makes a universal (Apple silicon + Intel) build, signs and notarizes it with Apple, and zips it as `build/CueBar.zip`. Without a Developer ID certificate in your keychain, the app is ad-hoc signed, which is fine for running your own build.

### Uninstall

- **Homebrew:** `brew uninstall --cask cuebar`, or `brew uninstall --cask --zap cuebar` to also forget your saved script and settings.
- **By hand:** quit CueBar and drag `CueBar.app` to the Trash. To also forget its settings: `defaults delete dev.cuebar.app`.

## What it does

- **Always on top, right under the camera:** floats across all Spaces and full-screen apps so your eyes stay aligned with your webcam.
- **Hidden on screen share:** enabled by default using macOS `NSWindow.sharingType = .none`, keeping CueBar invisible during Google Meet, Zoom, and Teams screen sharing (toggleable from the top bar).
- **Live Word Highlighter:** glides a soft blue pill smoothly across each word as you speak, weighted by word length and punctuation pauses, while keeping the active line locked cleanly in the reading band and dimming words you've already read.
- **Smooth playback controls:** play/pause, jump forward/backward, instant reset, speaking-pace speed in **words/sec (`w/s`)** with real-time total & elapsed duration readout, font size controls, and window opacity slider.
- **Inline script editor:** click **Edit** to paste or tweak your script on the fly; wrap key phrases in `**double asterisks**` to highlight them in gold. Saved automatically.

## Keyboard shortcuts

| Action | Shortcut |
|---|---|
| Play / Pause | `Space` (`Esc` pauses) |
| Jump back / forward | `←` / `→` *(or two-finger trackpad scroll)* |
| Speed down / up | `↓` / `↑` |
| Reset to top | `R` |
| Toggle Word Highlighter | `H` |
| Decrease / increase font size | `-` / `+` |
