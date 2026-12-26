# FFmpeg w Zmorze na Windows

Zmora korzysta z bibliotek [FFmpeg](https://ffmpeg.org) na licencji **GNU LGPL w wersji 3**. Pełny tekst leży obok bibliotek, w `ffmpeg\LICENSE.txt`. LGPL odwołuje się do GPL w wersji 3, której tekst jest w `LICENSE.txt` Zmory.

- **Wersja:** n9.1-60-g6e8d120833, commit `6e8d12083321657c87c12cb0312bc865005d3683`. Zmora nie zmienia tych bibliotek.
- **Kompilacja:** [BtbN/FFmpeg-Builds](https://github.com/BtbN/FFmpeg-Builds), wydanie `autobuild-2026-12-25-12-42`, plik `ffmpeg-n9.1-60-g6e8d120833-win64-lgpl-shared-9.1.zip`. Bez x264, x265 i innych części na GPL.
- **Źródła:** `ffmpeg-6e8d120833-zrodla.tar.gz` obok instalatora w wydaniu Zmory, a także [na GitHubie FFmpeg](https://github.com/FFmpeg/FFmpeg/tree/6e8d12083321657c87c12cb0312bc865005d3683). Skrypty, które składają kompilację i pobierają źródła wbudowanych części, są w folderze `scripts.d` w BtbN/FFmpeg-Builds.
- **Podmiana:** biblioteki to osobne pliki DLL w folderze `ffmpeg` programu. Możesz włożyć tam własną kompilację FFmpeg 9.1 o tych samych nazwach plików.

## Wbudowane części

Kompilacja zawiera też inne wolne biblioteki, każdą na jej własnej licencji. Lista z wersjami, adresami źródeł i pełnymi tekstami licencji jest w pliku `ffmpeg-licencje.txt`, w programie w folderze `ffmpeg`, a w repozytorium w `Windows/Instalator`.

## Konfiguracja

```
--prefix=/ffbuild/prefix --pkg-config-flags=--static --pkg-config=pkg-config --cross-prefix=x86_64-w64-mingw32- --arch=x86_64 --target-os=mingw32 --enable-version3 --disable-debug --enable-shared --disable-static --disable-w32threads --enable-pthreads --enable-iconv --enable-zlib --enable-libxml2 --enable-libzimg --enable-libvmaf --enable-fontconfig --enable-libharfbuzz --enable-libfreetype --enable-libfribidi --enable-lcms2 --enable-vulkan --enable-libdav1d --enable-libvorbis --enable-librav1e --enable-librsvg --disable-libxcb --disable-xlib --disable-libpulse --enable-gmp --enable-lzma --enable-liblcevc-dec --enable-opencl --enable-amf --enable-libaom --disable-avisynth --enable-chromaprint --disable-libdavs2 --disable-libdvdread --disable-libdvdnav --disable-libfdk-aac --enable-ffnvcodec --enable-cuda-llvm --disable-frei0r --enable-libgme --enable-libkvazaar --enable-libaribb24 --enable-libaribcaption --enable-libass --enable-libbluray --enable-libcurl --enable-libjxl --enable-libmp3lame --enable-libopus --enable-libplacebo --enable-librist --enable-libssh --enable-libtheora --enable-libvpx --enable-libwebp --enable-libzmq --enable-lv2 --enable-libvpl --enable-openal --enable-liboapv --enable-libopencore-amrnb --enable-libopencore-amrwb --enable-libopenh264 --enable-libopenjpeg --enable-libopenmpt --disable-librubberband --enable-schannel --enable-sdl2 --enable-libsnappy --enable-libsoxr --enable-libsrt --enable-libsvtav1 --enable-libtwolame --enable-libuavs3d --disable-libdrm --enable-vaapi --enable-vapoursynth --disable-libvidstab --enable-libvvenc --disable-whisper --disable-libx264 --disable-libx265 --disable-libxavs2 --disable-libxvid --disable-libzvbi --extra-cflags=-DLIBTWOLAME_STATIC --extra-cxxflags= --extra-libs=-lgomp --extra-ldflags=-pthread --extra-ldexeflags= --cc=x86_64-w64-mingw32-gcc --cxx=x86_64-w64-mingw32-g++ --ar=x86_64-w64-mingw32-gcc-ar --ranlib=x86_64-w64-mingw32-gcc-ranlib --nm=x86_64-w64-mingw32-gcc-nm --extra-version=20261225
```
