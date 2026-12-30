<img src="Obrazy/baner-en.jpg" alt="Zmora for iPhone: the tool menu at the edge of the screen, under your thumb">

<p align="center"><a href="../README-en.md"><b>Zmora for Mac</b></a> &nbsp;•&nbsp; <a href="#build-from-source"><b>Build from source</b></a> &nbsp;•&nbsp; <a href="CHANGES.md"><b>Changes</b></a> &nbsp;•&nbsp; <a href="README.md"><b>Polski</b></a></p>

**Film it, edit it and share it, without sitting down at a computer.** Pick the best pieces, arrange them to music, add a look and a title, and the finished reel lands in Photos. You do it all with one thumb, with the film in the middle of the screen.

No time for cutting? Write: *“make a short reel out of this”*. The AI assistant prepares a proposal, you look at it before and after, and then you decide.

Editing works without the internet. Your original videos stay untouched.

> **For now only through TestFlight.** The link will appear here when testing opens.

<br>

## Everything under your thumb

The film takes the middle of the screen, and the tools sit at its edge. Hold your thumb to see the names, slide to the one you want and let go. You change values on a scale, with one finger. The menu can also move to the left side.

Prefer a wheel? It opens under your thumb and leads on in one move. You can also control it from the corner of the screen, like a trackpad, so your finger does not cover the film. Hold the button to see the film before and after your changes.

<br>

## Say what to change

The AI assistant lies over your edit, so you always see the film. It shows what it wants to change, and you accept or reject it. One undo brings everything back.

<img src="Obrazy/ai.jpg" alt="The AI assistant over the timeline and its proposal with buttons to reject or apply it">

> “Match the colors of all clips” &nbsp;•&nbsp; “Make a short reel out of this” &nbsp;•&nbsp; “Speed up the beginning”

You need your own Claude or OpenAI API key. The rest of the app works without it.

<br>

## A reel from a preset

Choose videos and photos, music and a preset, such as FPV, Zjazd (downhill), Drop or Wspomnienia (memories). Zmora arranges the film to the beat, and you change the shots, the pace and the look, or save a preset of your own. It works without AI and without the internet.

<br>

## Give the film a mood

You see a look, an effect or a font on the film at once, before you choose it. Type a title right on the picture and move it with a finger.

<img src="Obrazy/klimat.jpg" alt="Choosing a look, trying snow and choosing the font of a title">

<br>

## From clips to a finished film

Pick the best pieces in the library, arrange them to music on the timeline and save the finished film to Photos.

<img src="Obrazy/droga.jpg" alt="The clip library, an edit with music and export in 4K">

| | |
|---|---|
| **Editing** | Videos, photos and Live Photos, overlays, split screen, transitions |
| **Titles** | From speech and dictation, entrance animations, a choice of fonts and colors, typing on the picture, SRT files |
| **Motion** | Speed, blur, stabilization, object tracking |
| **Color** | Ready looks, exposure, contrast, color and profiles for LOG footage |
| **Effects** | Snow, rain, fog, lightning, glitch, X-ray and more, as bars on the timeline |
| **Cleaning up the frame** | Remove an object you mark |
| **Music** | From a file, from a video or recorded from another app, your own song library with the tempo in the name, cuts on the beat, music that ducks under speech |
| **Sounds** | 25 recordings in the app: whooshes, hits, bike and drone, and your own, cut from recordings |
| **Export** | Instagram, 1080p and 4K with a choice of quality, even loudness |

<br>

## Tested

- **Phone:** iPhone 17 Pro Max
- **System:** iOS 18 or newer
- **Language:** Polish and English, with a manual inside the app

<br>

## Build from source

You need a Mac with a current Xcode and an Apple account. A free one is enough, but then the app runs for 7 days and has to be installed again.

1. Get the code: `git clone https://github.com/ineverael/zmora.git`
2. Open `iPhone/Zmora.xcodeproj` in Xcode.
3. In “Signing & Capabilities”, choose your account and keep “App Groups” on. In the “Build Settings” of the project, change `ZMORA_ID` to an identifier of your own.
4. Connect your iPhone, choose it at the top and press ⌘R.

---

[Report a problem](https://github.com/ineverael/zmora/issues) • © 2026 Bartłomiej Misiarz • [GNU GPL 3.0](../LICENSE) • [Licenses and sources](../LICENCJE.md) (in Polish) • The landscapes in the pictures are examples.
