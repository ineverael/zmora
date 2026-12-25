<img src="Obrazy/baner-en.jpg" alt="Zmora for iPhone: clip tools and a list of looks at the edge of the screen">

<p align="center"><a href="../README-en.md"><b>Zmora for Mac</b></a> &nbsp;•&nbsp; <a href="#build-from-source"><b>Build from source</b></a> &nbsp;•&nbsp; <a href="README.md"><b>Polski</b></a></p>

Zmora for iPhone is a separate app with the same editing engine as on the Mac. The film takes the middle of the screen, and all the tools sit at the edge, under your thumb.

**For now only through TestFlight.** The link will appear here when testing opens. The app is not in the App Store yet.

<img src="Obrazy/ekrany-en.jpg" alt="Four screens: the tool menu, choosing a look, trying an effect and the AI assistant">

## What it does

| | |
|---|---|
| **Editing** | Clip library, cutting, overlays, transitions, split screen with 2 or 3 clips |
| **Color** | Ready looks, exposure, contrast, color and profiles for LOG footage |
| **Effects** | Snow, rain, fog, glitch and more. You see them on the film before you add them |
| **Motion** | Speed, blur, stabilization, object tracking |
| **Titles** | Type right on the film and move the title with a finger. SRT files work too |
| **Sound** | Music from a file or from a video, cuts on the beat |
| **Cleaning up the frame** | Remove an object you mark |
| **AI** | Write what to change, then accept the proposal or not. You need your own Claude or OpenAI API key |
| **Export** | Up to 4K, with a choice of quality, straight to Photos |

Editing works without the internet, and your original videos stay untouched. The manual is inside the app.

## Tested

Tested on an iPhone 17 Pro Max, everything works. It needs iOS 18 or newer. The app is in Polish.

## Build from source

You need a Mac with a current Xcode and an Apple account. A free one is enough, but then the app runs for 7 days and has to be installed again.

1. Get the code: `git clone https://github.com/ineverael/zmora.git`
2. Open `iPhone/Zmora.xcodeproj` in Xcode.
3. In “Signing & Capabilities”, choose your account and change the “Bundle Identifier” to your own.
4. Connect your iPhone, choose it at the top and press ⌘R.

---

[Report a problem](https://github.com/ineverael/zmora/issues) • © 2026 Bartłomiej Misiarz • [GNU GPL 3.0](../LICENSE) • [Licenses and sources](../LICENCJE.md) (in Polish) • The landscapes in the pictures are examples.
