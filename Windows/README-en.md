<img src="Opis/w-okno-en.jpg" alt="The Zmora window on Windows: library, preview, tools and timeline">

<p align="center">
<a href="https://github.com/ineverael/zmora/releases/tag/windows-2.2"><b>Download</b></a> &nbsp;•&nbsp;
<a href="../README-en.md"><b>Mac version</b></a> &nbsp;•&nbsp;
<a href="README.md"><b>Polski</b></a>
</p>

# Zmora for Windows

The same window layout and the same `.lumora` projects as on the Mac. Edit by hand, or tell the AI assistant what to do. Editing works without the internet, and your original films stay untouched.

Version 2.2 speaks English and Polish and has almost everything the Mac version has. [What is new](#history) • [What is missing](#what-is-still-missing)

<br>

## Say what to change

The AI assistant measures picture, sound and rhythm, then shows on the timeline what it wants to change. Accept all of it, only a part, or nothing. One Ctrl+Z undoes everything.

<img src="Opis/w-propozycja-en.jpg" alt="The assistant's proposal marked in color on the timeline">

Use your Claude or ChatGPT subscription, or your own API key. The AI sees frames of your film only if you allow it.

<br>

## A finished film in one click

Choose a preset and Zmora finds the best parts of your recordings, cuts them to the music and adds a look. You can then change every clip by hand. Save an edit you like as your own preset with the star.

<img src="Opis/w-presety-en.jpg" alt="The presets window: a list on the left, the film preview, settings on the right and the strip of cuts below">

<br>

## Edit your way

<img src="Opis/w-efekty-en.jpg" alt="The Effects tab with thumbnails on a frame of the film">

| | |
|---|---|
| **Editing** | Dragging, overlays, split screen, transitions, a blade, titles and SRT files |
| **Presets** | 19 ready ones and your own, from films and photos, from 5 seconds to 10 minutes long, with an entry on the strong moment of the music |
| **Photos** | Movement in the direction and strength you choose, Live Photos as a photo or a film |
| **Motion** | Variable speed, smooth slow motion, stabilization from the picture and from the DJI gyroscope, object tracking, motion blur |
| **Color** | Styles, color wheels, curves, masks, LUTs, Apple Log and D-Log |
| **Effects** | 20 effects, including snow, rain, glitch, old film and a blurred background behind a person |
| **Removal** | Draw around an unwanted thing and Zmora fills the place with the real background from other moments, a patch from beside it, or a picture drawn by AI |
| **Sound** | Music on tracks, ducking under speech, wind removal, even loudness, free ambient sounds from the internet, cuts on the beat, a rhythm you tap or record with the microphone |
| **Formats** | Horizontal, phone, 4:5 and square in one project |
| **Smooth preview** | Light copies of films (proxies), 540p and 720p, for slower computers |
| **Tidiness** | Packing a project with its films, moving unneeded files to the Recycle Bin |
| **Language** | English and Polish, switched at once, with a guide inside the program |
| **Export** | 1080p and 4K, 30 or 60 fps, H.264 and HEVC, HDR with an NVIDIA or AMD card, an Instagram preset, only a part, a check for mistakes before saving |

<br>

## Remove what does not belong

Draw around an object and Zmora fills the place with the real background from other moments of the clip. Everything is worked out on your computer.

<img src="Opis/w-usuwanie-en.jpg" alt="Before and after: the balloon is gone, the mountains and the sky stay">

<br>

## Checked before saving

Zmora looks for black frames, cut-off sound and titles hidden under the Instagram buttons, and makes the loudness even.

<img src="Opis/w-eksport-en.jpg" width="540" alt="Export window with presets, loudness and the result of the check">

<br>

## Run it yourself

**[Download Zmora for Windows](https://github.com/ineverael/zmora/releases/tag/windows-2.2)**. You need 64-bit Windows 11, or Windows 10 version 2004 or newer, a graphics card with DirectX 11 and about 500 MB of space.

1. Run the downloaded `Zmora-instalator.exe`.
2. The program is not signed, so Windows may show “Windows protected your PC”. Click “More info”, then “Run anyway”.
3. Click “Zainstaluj” (Install). No administrator password is needed.

<br>

## What is still missing

Compared with version 2.1 for the Mac, these are missing:

- **Picture:** “On the person” framing finds only people, while the Mac also finds another main object
- **Assistant:** recognizing what is in a recording, and dictation inside Zmora. Windows dictation, Win+H, works instead
- **Apple Photos:** importing from and saving to the Photos library

<br>

## What has been tried

- **On real footage:** 4K files from DJI cameras, gyroscope stabilization and object tracking
- **On test films:** the other features, in automatic tests
- **On one computer:** Windows 11 with an NVIDIA RTX 4060

- **HEVC:** works on every computer, but takes much longer without a card that can write it. 10 bits and HDR need an NVIDIA or AMD card
- **Finding people:** at the first use Zmora asks to download a small model, 15 MB

Not tried yet: Windows 10, AMD and Intel graphics, rhythm from a real microphone, a real conversation with the AI assistant in the program.

<br>

## History

- **2.2** (December 27, 2026) Presets: 19 ready ones build a film from recordings and photos, in time with the music, also with several photos on the screen and “Before and after”. Zmora rates the recordings on your computer and picks the best parts. Your own presets under the star, a movable entry in the “Drop” preset, any length from 5 seconds to 10 minutes. iPhone Live Photos as a photo or a film. Photo movement to choose: direction and strength. A chapter on presets in the guide.
- **2.0** (December 26, 2026) Object removal, smooth slow motion, framing on a person, photos on the timeline, copying several clips, automatic drafts. Music ducking, wind removal, even loudness, free ambient sounds. HDR export and a check for mistakes. English and a guide inside the program. FFmpeg under the LGPL license.
- **1.0** (December 25, 2026) The first version for Windows.

<br>

---

[Report a problem](https://github.com/ineverael/zmora/issues) • © 2026 Bartłomiej Misiarz • [GNU GPL 3.0](../LICENSE) • [Libraries and licenses (in Polish)](CZYTAJ.md#biblioteki) • The landscapes and the AI proposal in the pictures are examples.
