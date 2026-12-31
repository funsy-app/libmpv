#!/usr/bin/env bash
# libmpv for Linux, LGPL: built in a Debian 12 container (glibc 2.36), so
# it runs on Debian 12, Ubuntu 24.04 and later, Fedora and Arch.
#
#     scripts/build-linux.sh            in a fresh debian:12 (CI's container job)
#     scripts/build-linux.sh --docker   starts that container itself, with docker
#
# Out: out/libmpv-linux-<arch>.tar.gz, a folder with libmpv.so.2 and the
# libraries it brings (RUNPATH $ORIGIN). It links the system's own C library,
# GPU, audio and font libraries (see README.md), which every desktop has.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)

if [ "${1:-}" = --docker ]; then
  repo=$(cd "$here/.." && pwd)
  exec docker run --rm -v "$repo:/repo" -w /repo -e WORK=/repo/work-linux-$(uname -m) \
    -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" debian:12 bash -c 'scripts/build-linux.sh; s=$?; mkdir -p /repo/out; chown -R "$HOST_UID:$HOST_GID" /repo/out /repo/work-linux-*; exit $s'
fi

export DEBIAN_FRONTEND=noninteractive
if command -v apt-get >/dev/null && [ "$(id -u)" = 0 ]; then
  apt-get update -qq
  apt-get install -y -qq --no-install-recommends build-essential git curl ca-certificates xz-utils \
    pkg-config nasm ninja-build cmake patchelf python3 python3-pip file \
    libva-dev libdrm-dev libegl-dev libgl-dev libgles-dev libgbm-dev libfontconfig-dev zlib1g-dev \
    libpulse-dev libasound2-dev hwdata > /dev/null
  pip3 install -q --break-system-packages 'meson>=1.6' jinja2
fi

. "$here/common.sh"
case "$(uname -m)" in x86_64) arch=x86_64 ;; aarch64) arch=arm64 ;; esac
export PKG_CONFIG_PATH="$prefix/lib/pkgconfig"
export CFLAGS="-O2 -pipe -fPIC" CXXFLAGS="-O2 -pipe -fPIC"
export LD_LIBRARY_PATH="$prefix/lib"
meson_build() { # dir [options]
  local dir=$1; shift
  meson setup "$dir/build" "$dir" --prefix="$prefix" --libdir=lib --buildtype=release --default-library=shared --wrap-mode=nodownload "$@"
  ninja -C "$dir/build" -j"$jobs" install
}

git_get dav1d https://code.videolan.org/videolan/dav1d.git "$DAV1D_VERSION"
[ -f "$prefix/lib/libdav1d.so" ] || meson_build "$src/dav1d" -Denable_tools=false -Denable_tests=false

git_get freetype https://gitlab.freedesktop.org/freetype/freetype.git "$FREETYPE_VERSION"
[ -f "$prefix/lib/libfreetype.so" ] || meson_build "$src/freetype" -Dharfbuzz=disabled -Dpng=disabled -Dbrotli=disabled -Dbzip2=disabled -Dtests=disabled

tar_get fribidi "https://github.com/fribidi/fribidi/releases/download/v$FRIBIDI_VERSION/fribidi-$FRIBIDI_VERSION.tar.xz"
[ -f "$prefix/lib/libfribidi.so" ] || meson_build "$src/fribidi" -Dtests=false -Ddocs=false -Dbin=false

tar_get harfbuzz "https://github.com/harfbuzz/harfbuzz/releases/download/$HARFBUZZ_VERSION/harfbuzz-$HARFBUZZ_VERSION.tar.xz"
[ -f "$prefix/lib/libharfbuzz.so" ] || meson_build "$src/harfbuzz" -Dfreetype=enabled -Dglib=disabled -Dgobject=disabled -Dicu=disabled -Dcairo=disabled -Dtests=disabled -Ddocs=disabled -Dutilities=disabled

git_get libass https://github.com/libass/libass.git "$LIBASS_VERSION"
[ -f "$prefix/lib/libass.so" ] || meson_build "$src/libass" -Dfontconfig=enabled -Dtest=disabled -Dcompare=disabled -Dprofile=disabled -Dfuzz=disabled -Dcheckasm=disabled

git_get lcms2 https://github.com/mm2/Little-CMS.git "$LCMS2_VERSION"
[ -f "$prefix/lib/liblcms2.so" ] || meson_build "$src/lcms2" -Dtests=disabled -Dutils=false

git_get libplacebo https://code.videolan.org/videolan/libplacebo.git "$LIBPLACEBO_VERSION"
[ -f "$prefix/lib/libplacebo.so" ] || meson_build "$src/libplacebo" -Dvulkan=disabled -Dopengl=enabled -Dlcms=enabled -Dshaderc=disabled -Dglslang=disabled -Dd3d11=disabled -Ddemos=false -Dtests=false -Dlibdovi=disabled -Dxxhash=disabled -Dunwind=disabled

# For mpv's DRM support, which VA-API's needs.
git_get libdisplay-info https://gitlab.freedesktop.org/emersion/libdisplay-info.git "$LIBDISPLAY_INFO_VERSION"
[ -f "$prefix/lib/libdisplay-info.so" ] || meson_build "$src/libdisplay-info"

# Only headers, under the MIT licence: NVIDIA's decoder is looked for in the driver when a video plays.
git_get nv-codec-headers https://github.com/FFmpeg/nv-codec-headers.git "$NV_CODEC_HEADERS_VERSION"
[ -f "$prefix/lib/pkgconfig/ffnvcodec.pc" ] || make -C "$src/nv-codec-headers" PREFIX="$prefix" install

git_get ffmpeg https://github.com/FFmpeg/FFmpeg.git "$FFMPEG_VERSION"
if [ ! -f "$prefix/lib/libavcodec.so" ]; then
  (cd "$src/ffmpeg" && ./configure --prefix="$prefix" "${ffmpeg_args[@]}" --enable-vaapi --enable-ffnvcodec --enable-cuda --enable-nvdec --enable-pic && make -j"$jobs" && make install)
fi
check_lgpl "$src/ffmpeg/ffbuild/config.mak"

git_get mpv https://github.com/mpv-player/mpv.git "$MPV_VERSION"
rm -rf "$src/mpv/build"
meson_build "$src/mpv" "${mpv_args[@]}" -Dgl=enabled -Degl=enabled -Dvaapi=enabled -Dvaapi-drm=enabled -Ddrm=enabled -Dgbm=enabled \
  -Dx11=disabled -Dwayland=disabled -Dvulkan=disabled -Dvdpau=disabled -Dpulse=enabled -Dalsa=enabled \
  -Dpipewire=disabled -Djack=disabled -Dsdl2-audio=disabled -Dopenal=disabled -Dcuda-hwaccel=enabled -Dcuda-interop=enabled \
  -Dlcms2=enabled -Diconv=enabled -Dzlib=enabled -Djpeg=disabled -Dlibavdevice=disabled

# The library and the ones it brings from here, each finding the others beside it.
name=libmpv-linux-$arch
out=$repo/out/$name
rm -rf "$out" && mkdir -p "$out"
cp -L "$prefix/lib/libmpv.so.2" "$out/"
for lib in $(ldd "$out/libmpv.so.2" | awk '/=> \// {print $3}' | grep "^$prefix/"); do cp -L "$lib" "$out/"; done
save_symbols "$out" no_base
for f in "$out"/*.so*; do
  strip --strip-unneeded "$f"
  patchelf --set-rpath '$ORIGIN' "$f"
done
echo "== what it needs from the system"
(cd "$out" && for f in *.so*; do LD_LIBRARY_PATH=$out ldd "$f"; done) | awk '/=>/ {print $1}' | sort -u | while read -r lib; do
  [ -e "$out/$lib" ] || echo "  $lib"
done | tee "$out/SYSTEM_LIBRARIES.txt"
finish_out "$out"
# Its licence is only at the top of its files.
sed -n '1,/\*\//p' "$src/nv-codec-headers/include/ffnvcodec/dynlink_loader.h" > "$out/LICENSES/nv-codec-headers"

# It loads and plays: a generated clip, decoded and drawn nowhere.
cc -o "$work/smoke" "$repo/scripts/smoke.c" -ldl
for clip in "$repo"/test/*.*; do LD_LIBRARY_PATH= "$work/smoke" "$out/libmpv.so.2" "$clip"; done

for folder in "$name" "$name-symbols"; do
  tar -C "$repo/out" -czf "$repo/out/$folder.tar.gz" "$folder"
  ls -l "$repo/out/$folder.tar.gz"
done
