# libmpv for Funsy

LGPL builds of [libmpv](https://mpv.io) for Funsy's desktop app, which plays
videos through it ([electron-libmpv](https://github.com/REVENGE977/electron-libmpv)).
mpv is built with `-Dgpl=false` and FFmpeg without `--enable-gpl`,
`--enable-nonfree` or `--enable-version3`, so every library in them is under
the LGPL v2.1 or later, or a more permissive licence.

| Archive | Built on | Hardware decoding |
|---|---|---|
| `libmpv-linux-x86_64.tar.gz`, `libmpv-linux-arm64.tar.gz` | Debian 12 (glibc 2.36) | VA-API, NVDEC |
| `libmpv-windows-x86_64.zip` | Ubuntu 24.04, MinGW-w64 | D3D11VA, DXVA2 |
| `libmpv-macos-arm64.tar.gz` | macOS 15 (Apple silicon), for macOS 11 and later | VideoToolbox |

Each archive is one folder: the library, the libraries it brings (found beside
it), `LICENSES/`, `SOURCES.txt` (every source and version that went in, for
the LGPL's source offer) and `SYSTEM_LIBRARIES.txt` (what it takes from the
system: on Linux the C library, libva, libdrm, EGL/GL, GBM, fontconfig,
PulseAudio and ALSA; for NVDEC also NVIDIA's driver, where there is one).

The versions are in `versions.env`.

## Reading a crash

Each archive has another beside it, `<name>-symbols`, with the names of the
functions that the libraries themselves don't carry. Unpacked, it turns the
places a crash report gives into names; take the one from the same release:

    scripts/symbolize.sh libmpv-windows-x86_64-symbols libmpv-2.dll+0x1a2b avcodec-62.dll+0x3c4d

## Building

    scripts/build-linux.sh --docker      # Linux, in a debian:12 container
    scripts/build-windows.sh --docker    # Windows x64, cross-compiled in ubuntu:24.04
    scripts/build-macos.sh               # on a Mac, for its own architecture

The archives land in `out/`. Each build ends by loading the library as an app
does and playing the clips in `test/` (`scripts/smoke.c`); on Windows, CI
does that on a Windows runner.

## Releases

Push a tag `v<mpv version>-<n>` (e.g. `v0.42.0-1`): CI builds every target
and publishes them, with `SHA256SUMS`, as a release. Funsy's
`rel/app/electron/libmpv.version` names the release its packages take.

To only build, without a release: Actions, Build, Run workflow.

## Licence

The build scripts are under the MIT licence (`LICENSE`). The libraries built
keep their own licences, in each archive's `LICENSES/`.
