<img src="Opis/w-okno.jpg" alt="The Zmora window on Windows: library, preview, tools and timeline">

<p align="center">
<a href="https://github.com/ineverael/zmora/releases/tag/windows-1.0"><b>Download</b></a> &nbsp;•&nbsp;
<a href="../README-en.md"><b>Mac version</b></a> &nbsp;•&nbsp;
<a href="README.md"><b>Polski</b></a>
</p>

# Zmora for Windows

The same window layout and the same `.lumora` projects as on the Mac. Edit by hand, or tell the AI assistant what to do. Editing works without the internet, and your original films stay untouched.

This is the first version. **The program is in Polish only for now**, and it does not have everything the Mac version has. [See what is missing](#what-is-still-missing).

<br>

## Say what to change

The AI assistant measures picture, sound and rhythm, then shows on the timeline what it wants to change. Accept all of it, only a part, or nothing. One Ctrl+Z undoes everything.

<img src="Opis/w-propozycja.jpg" alt="The assistant's proposal marked in color on the timeline">

Use your Claude or ChatGPT subscription, or your own API key. The AI sees frames of your film only if you allow it.

<br>

## Edit your way

<img src="Opis/w-efekty.jpg" alt="The Effects tab with thumbnails on a frame of the film">

| | |
|---|---|
| **Editing** | Dragging, overlays, split screen, transitions, a blade, titles and SRT files |
| **Motion** | Variable speed, stabilization from the picture and from the DJI gyroscope, object tracking, motion blur |
| **Color** | Styles, color wheels, curves, masks, LUTs, Apple Log and D-Log |
| **Effects** | 20 effects, including snow, rain, glitch, old film and a blurred background behind a person |
| **Sound** | Music on tracks, cuts on the beat, a rhythm you tap or record with the microphone |
| **Formats** | Horizontal, phone, 4:5 and square in one project |
| **Export** | 1080p and 4K, 30 or 60 fps, H.264 and HEVC |

<br>

## Run it yourself

**[Download Zmora for Windows](https://github.com/ineverael/zmora/releases/tag/windows-1.0)**. You need 64-bit Windows 11, or Windows 10 version 2004 or newer, a graphics card with DirectX 11 and about 500 MB of space.

1. Run the downloaded `Zmora-instalator.exe`.
2. The program is not signed, so Windows may show “Windows protected your PC”. Click “More info”, then “Run anyway”.
3. Click “Zainstaluj” (Install). No administrator password is needed.

<br>

## What is still missing

Compared with version 2.1 for the Mac, there is no:

- **Picture:** object removal, smooth slow motion with added frames, photos on the timeline, “On the person” framing, background rendering of gyroscope clips
- **Sound:** music ducking under speech, wind removal, CC0 sound search, even loudness of the whole film
- **Editing:** selecting, copying and duplicating several clips, automatic drafts. Save your project with Ctrl+S.
- **Export:** HDR, an Instagram preset, a choice of quality, exporting a part, expected file size, a check for mistakes before export
- **Slower computers and tidying up:** light preview copies (proxies), packing a project with its films, removing unneeded files
- **Program:** English language and a built-in guide

A Mac project that uses these still opens. Zmora tells you what it does not show and keeps it in the file.

<br>

## What has been tried

- **On real footage:** 4K files from DJI cameras, gyroscope stabilization and object tracking
- **On test films:** the other features, in automatic tests
- **On one computer:** Windows 11 with an NVIDIA RTX 4060

Not tried yet: Windows 10, AMD and Intel graphics, rhythm from a real microphone, a real conversation with the AI assistant in the program.

<br>

---

[Report a problem](https://github.com/ineverael/zmora/issues) • © 2026 Bartłomiej Misiarz • [GNU GPL 3.0](../LICENSE) • [Libraries and licenses (in Polish)](CZYTAJ.md#biblioteki) • The landscapes and the AI proposal in the pictures are examples.
