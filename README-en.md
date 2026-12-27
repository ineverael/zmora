<a href="https://ineverael.github.io/zmora/index-en.html"><img src="Opis/obrazy/g-razem-en.jpg" alt="Zmora: a video editor for Mac, iPhone and Windows"></a>

<p align="center">
<a href="https://ineverael.github.io/zmora/index-en.html"><b>See the program</b></a> &nbsp;•&nbsp;
<a href="https://ineverael.github.io/zmora/instrukcja-en.html"><b>User guide</b></a> &nbsp;•&nbsp;
<a href="#run-it-yourself"><b>Download</b></a> &nbsp;•&nbsp;
<a href="iPhone/README-en.md"><b>iPhone version</b></a> &nbsp;•&nbsp;
<a href="Windows/README-en.md"><b>Windows version</b></a> &nbsp;•&nbsp;
<a href="README.md"><b>Polski</b></a>
</p>

You have a dozen films from your phone and drone, and you want one good one. Drop them into Zmora and arrange them by hand, or write: *“pick the best parts and match the cuts to the music”*. Look at the result before and after, then decide.

Editing works without the internet. Your original films stay untouched.

<br>

## Pick a preset and the film makes itself

FPV, Travel, Cinematic, Memories and 15 more. Zmora finds the best moments in your films and photos, cuts them to the music and adds a look. Then change whatever you like, or click “Other shots” for new moments.

<img src="Opis/obrazy/i-presety-en.jpg" alt="The presets window on a Mac: film preview, cuts to the music and a list of 19 presets">

It works without AI and without the internet, on Mac, iPhone and Windows.

<br>

## Say what to change

The AI assistant measures picture, sound and rhythm, then shows on the timeline what it wants to change. Accept all of it, only a part, or nothing. One ⌘Z undoes everything.

<img src="Opis/obrazy/i-propozycja-os-en.jpg" alt="The assistant's proposal marked in color on the timeline">

> “Make 40 seconds for the phone” &nbsp;•&nbsp; “Even out the colors in the whole film” &nbsp;•&nbsp; “Speed up the dull part of clip 3”

Use your Claude or ChatGPT subscription, or your own API key. The AI sees frames of your film only if you allow it.

<br>

## Set the mood

<img src="Opis/obrazy/g-style-en.jpg" alt="The same clip with no style and in the styles Moody, Cinematic, Sunset, Mist, Black and white">

One click changes the mood, and a dial sets how strongly. When you want more, there are color wheels, curves, masks, LUT tables and profiles for LOG footage from iPhone and DJI.

<br>

## Edit your way

<img src="Opis/obrazy/i-os-en.jpg" alt="Timeline with a title, an overlay, clips and music">

| | |
|---|---|
| **Presets** | 19 ready ones and your own, from films and photos, from 5 seconds to 10 minutes |
| **Photos** | Slow movement in the direction you choose, Live Photos as photos or films |
| **Editing** | Dragging, overlays, split screen, transitions, titles and SRT files |
| **Motion** | Variable speed, smooth slow motion, stabilization, also from the DJI gyroscope, object tracking |
| **Effects** | Snow, rain, flash, glitch, old film, blurred background behind a person |
| **Cleaning up the frame** | Remove a bird, litter or a spot, with a test before the change |
| **Sound** | Cuts on the beat, music that ducks under speech, wind removal |
| **Formats** | Horizontal, phone, 4:5 and square in one project |
| **Export** | Instagram, 1080p, 4K, HDR, even loudness and a check for mistakes |

<br>

## Also for iPhone

<a href="iPhone/README-en.md"><img src="iPhone/Obrazy/baner-en.jpg" alt="Zmora for iPhone: the tool menu at the edge of the screen, under your thumb"></a>

You film with your phone, so edit right there. Pick the best pieces, add a look, a title and music, and the finished reel lands in Photos. The film always keeps the middle of the screen, because the tools wait at its edge, under your thumb.

Since December 27 it also has presets, photos and Live Photos, animated titles, 25 sounds and a round menu under your thumb. The app itself is in Polish. [What's new](iPhone/CHANGES.md)

There is no download yet. You can [build it from code](iPhone/README-en.md#build-from-source), and a TestFlight link will appear when testing opens. **[See what the iPhone version can do](iPhone/README-en.md)**

<br>

## Now on Windows

<a href="Windows/README-en.md"><img src="Windows/Opis/w-okno-en.jpg" alt="The Zmora window on Windows: library, preview, tools and timeline"></a>

The same window layout and the same projects as on the Mac. Version 2.2 speaks English and Polish, has almost every feature of the Mac, and adds presets that build a film from your recordings and photos. **[See what works and what is missing](Windows/README-en.md)**

<br>

## Tried on real footage

- **iPhone:** full 4K files at 60 fps
- **DJI O4 Pro:** full 4K files at 60 fps
- **iPhone 17 Pro Max:** LOG footage
- **A bigger edit:** more than ten films cut up in one project
- **Music and AI:** matching cuts to music, and working with AI assistants
- **Computers:** an Intel iMac and a MacBook with M1

<br>

## Run it yourself

### Mac

**[Download Zmora](https://github.com/ineverael/zmora/releases/latest)** for macOS 13 or newer, on Intel or Apple Silicon.

1. Open the downloaded `.dmg` file and drag Zmora to the Applications folder.
2. The program is not signed by Apple, so the first time right-click it and choose “Open”. On macOS 15 and newer, use “Open Anyway” in System Settings → Privacy & Security.

Zmora starts in Polish or English, following your Mac. You can change that in Settings (⌘,).

<details><summary>Prefer to build from source?</summary>

You need Xcode 15 or newer. The script also runs the tests, and puts the program in the `Wydania` folder.

```bash
git clone https://github.com/ineverael/zmora.git
cd zmora
bash ./Zbuduj.command
```

</details>

### Windows

**[Download Zmora for Windows](https://github.com/ineverael/zmora/releases/tag/windows-2.2)** for 64-bit Windows 11 or Windows 10 (version 2004 or newer).

1. Run the downloaded `Zmora-instalator.exe`.
2. The program is not signed, so if Windows shows a warning, click “More info”, then “Run anyway”.

It speaks English and Polish and has almost every Mac feature. [What works and what is missing](Windows/README-en.md#what-is-still-missing).

<br>

---

[Report a problem](https://github.com/ineverael/zmora/issues) • The other documents are in Polish.

© 2026 Bartłomiej Misiarz • [GNU GPL 3.0](LICENSE) • [Licenses and sources](LICENCJE.md) • The landscapes in the pictures are examples.
