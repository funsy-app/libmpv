#!/usr/bin/env bash
# libmpv for macOS (11 and later), LGPL, on a Mac of the architecture built
# for (arm64 or x86_64):
#
#     scripts/build-macos.sh
#
# Homebrew gives the build tools only; every library is built here. Out:
# out/libmpv-macos-<arch>.tar.gz, a folder with libmpv.2.dylib and the
# libraries it brings, each finding the others beside it (@loader_path), all
# signed ad hoc (Apple Silicon loads nothing unsigned).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)

brew install -q ninja nasm pkg-config cmake python3 >/dev/null || true
# meson and jinja2 (libplacebo's build needs it) in one Python, so meson's
# Python finds it.
python3 -m venv "$here/../work/venv" 2>/dev/null || true
. "$here/../work/venv/bin/activate"
pip install -q 'meson>=1.6' jinja2

. "$here/common.sh"
case "$(uname -m)" in arm64) arch=arm64 ;; x86_64) arch=x86_64 ;; esac
export MACOSX_DEPLOYMENT_TARGET=11.0
export PKG_CONFIG_PATH="$prefix/lib/pkgconfig"
export CFLAGS="-O2 -pipe -mmacosx-version-min=11.0" CXXFLAGS="-O2 -pipe -mmacosx-version-min=11.0"
export LDFLAGS="-mmacosx-version-min=11.0 -Wl,-headerpad_max_install_names"
meson_build() { # dir [options]
  local dir=$1; shift
  meson setup "$dir/build" "$dir" --prefix="$prefix" --libdir=lib --buildtype=release --default-library=shared --wrap-mode=nodownload "$@"
  ninja -C "$dir/build" -j"$jobs" install
}

git_get dav1d https://code.videolan.org/videolan/dav1d.git "$DAV1D_VERSION"
[ -f "$prefix/lib/libdav1d.dylib" ] || meson_build "$src/dav1d" -Denable_tools=false -Denable_tests=false

git_get freetype https://gitlab.freedesktop.org/freetype/freetype.git "$FREETYPE_VERSION"
[ -f "$prefix/lib/libfreetype.dylib" ] || meson_build "$src/freetype" -Dharfbuzz=disabled -Dpng=disabled -Dbrotli=disabled -Dbzip2=disabled -Dtests=disabled

tar_get fribidi "https://github.com/fribidi/fribidi/releases/download/v$FRIBIDI_VERSION/fribidi-$FRIBIDI_VERSION.tar.xz"
[ -f "$prefix/lib/libfribidi.dylib" ] || meson_build "$src/fribidi" -Dtests=false -Ddocs=false -Dbin=false

tar_get harfbuzz "https://github.com/harfbuzz/harfbuzz/releases/download/$HARFBUZZ_VERSION/harfbuzz-$HARFBUZZ_VERSION.tar.xz"
[ -f "$prefix/lib/libharfbuzz.dylib" ] || meson_build "$src/harfbuzz" -Dfreetype=enabled -Dglib=disabled -Dgobject=disabled -Dicu=disabled -Dcairo=disabled -Dcoretext=enabled -Dtests=disabled -Ddocs=disabled -Dutilities=disabled

git_get libass https://github.com/libass/libass.git "$LIBASS_VERSION"
[ -f "$prefix/lib/libass.dylib" ] || meson_build "$src/libass" -Dfontconfig=disabled -Dcoretext=enabled -Dtest=disabled -Dcompare=disabled -Dprofile=disabled -Dfuzz=disabled -Dcheckasm=disabled

git_get lcms2 https://github.com/mm2/Little-CMS.git "$LCMS2_VERSION"
[ -f "$prefix/lib/liblcms2.dylib" ] || meson_build "$src/lcms2" -Dtests=disabled -Dutils=false

git_get libplacebo https://code.videolan.org/videolan/libplacebo.git "$LIBPLACEBO_VERSION"
[ -f "$prefix/lib/libplacebo.dylib" ] || meson_build "$src/libplacebo" -Dvulkan=disabled -Dopengl=enabled -Dlcms=enabled -Dshaderc=disabled -Dglslang=disabled -Dd3d11=disabled -Ddemos=false -Dtests=false -Dlibdovi=disabled -Dxxhash=disabled -Dunwind=disabled

git_get ffmpeg https://github.com/FFmpeg/FFmpeg.git "$FFMPEG_VERSION"
if [ ! -f "$prefix/lib/libavcodec.dylib" ]; then
  (cd "$src/ffmpeg" && ./configure --prefix="$prefix" "${ffmpeg_args[@]}" --disable-xlib --enable-videotoolbox --enable-audiotoolbox \
     --extra-ldflags="$LDFLAGS" && make -j"$jobs" && make install)
fi
check_lgpl "$src/ffmpeg/ffbuild/config.mak"

git_get mpv https://github.com/mpv-player/mpv.git "$MPV_VERSION"
# mpv 0.42 builds its macOS clipboard whenever Cocoa is on, but the clipboard
# needs the Swift build, and the Swift build needs Vulkan (MoltenVK) as soon as
# Cocoa is on (view.swift uses MetalLayer). Neither is here: the clipboard
# goes with Swift, as the rest of mpv's Swift-only code does.
perl -0pi -e "s|'osdep/mac/app_bridge.m',\\n(\\s+)'player/clipboard/clipboard-mac.m'\\)|'osdep/mac/app_bridge.m')|" "$src/mpv/meson.build"
grep -q "funsy: clipboard-mac" "$src/mpv/meson.build" || perl -0pi -e "s|(features \\+= \\{'swift': swift.allowed\\(\\)\\}\\n)|\$1# funsy: clipboard-mac needs Swift\\nif features['cocoa'] and features['swift']\\n    sources += files('player/clipboard/clipboard-mac.m')\\nendif\\n|" "$src/mpv/meson.build"
perl -0pi -e "s|#if HAVE_COCOA\\n(\\s+)&clipboard_backend_mac,|#if HAVE_COCOA && HAVE_SWIFT\\n\$1&clipboard_backend_mac,|" "$src/mpv/player/clipboard/clipboard.c"
# The same for the Cocoa calls mpv makes into its Swift code (media keys, its
# input and client handles): defined only with Swift, so do-nothing ones without.
grep -q "funsy: no-swift stubs" "$src/mpv/osdep/mac/app_bridge.m" || cat >> "$src/mpv/osdep/mac/app_bridge.m" <<'EOT'

#if !HAVE_SWIFT
// funsy: no-swift stubs
void cocoa_init_media_keys(void) {}
void cocoa_uninit_media_keys(void) {}
void cocoa_set_input_context(struct input_ctx *input_context) {}
void cocoa_set_mpv_handle(struct mpv_handle *ctx) {}
#endif
EOT
# mpv waits for each client to read its events before it opens a file, and
# without Swift nothing reads the "mac" one: it isn't made.
perl -0pi -e "s|#if HAVE_COCOA\\n(\\s+)mpv_handle \\*ctx = mp_new_client\\(mpctx->clients, \"mac\"\\);|#if HAVE_COCOA && HAVE_SWIFT\\n\$1mpv_handle *ctx = mp_new_client(mpctx->clients, \"mac\");|" "$src/mpv/player/main.c"
rm -rf "$src/mpv/build"
meson_build "$src/mpv" "${mpv_args[@]}" -Dgl=enabled -Dcocoa=enabled -Dgl-cocoa=enabled -Dmacos-cocoa-cb=disabled \
  -Dswift-build=disabled -Dmacos-media-player=disabled -Dmacos-touchbar=disabled -Dvideotoolbox-gl=enabled \
  -Dvideotoolbox-pl=disabled -Dvulkan=disabled -Dcoreaudio=enabled -Davfoundation=disabled -Daudiounit=disabled \
  -Dlcms2=enabled -Diconv=enabled -Dzlib=enabled -Djpeg=disabled -Dlibavdevice=disabled \
  -Dx11=disabled -Dx11-clipboard=disabled

name=libmpv-macos-$arch
out=$repo/out/$name
rm -rf "$out" && mkdir -p "$out"
cp -L "$prefix/lib/libmpv.2.dylib" "$out/"
# Every library it links from the prefix, and theirs in turn, renamed to be
# found beside the one that needs it.
pending=("$out/libmpv.2.dylib")
while [ ${#pending[@]} -gt 0 ]; do
  f=${pending[0]}; pending=("${pending[@]:1}")
  install_name_tool -id "@loader_path/$(basename "$f")" "$f"
  for dep in $(otool -L "$f" | awk 'NR>1 {print $1}' | grep -E "^($prefix|@rpath)/"); do
    base=$(basename "$dep")
    if [ ! -e "$out/$base" ]; then
      found=$(ls "$prefix/lib/$base" 2>/dev/null || true)
      [ -n "$found" ] || { echo "can't find $dep" >&2; exit 1; }
      cp -L "$found" "$out/$base"
      chmod u+w "$out/$base"
      pending+=("$out/$base")
    fi
    install_name_tool -change "$dep" "@loader_path/$base" "$f"
  done
done
save_symbols "$out" no_base
for f in "$out"/*.dylib; do
  strip -x "$f"
  codesign --force --sign - "$f"
done
echo "== what it needs from macOS"
for f in "$out"/*.dylib; do otool -L "$f" | awk 'NR>1 {print $1}'; done | grep -v "^@loader_path" | sort -u | tee "$out/SYSTEM_LIBRARIES.txt"
if grep -E "^(/opt/homebrew|/usr/local|$prefix)" "$out/SYSTEM_LIBRARIES.txt"; then
  echo "links a library that isn't macOS' own" >&2
  exit 1
fi
finish_out "$out"

# How each one finds the others, for when it doesn't load.
for f in "$out"/*.dylib; do echo "== $(basename "$f")"; otool -L "$f" | awk 'NR>1 {print $1}' | grep -v "^/System\|^/usr/lib" || true; done
cc -o "$work/smoke" "$repo/scripts/smoke.c"
for clip in "$repo"/test/*.*; do "$work/smoke" "$out/libmpv.2.dylib" "$clip"; done
for folder in "$name" "$name-symbols"; do
  tar -C "$repo/out" -czf "$repo/out/$folder.tar.gz" "$folder"
  ls -l "$repo/out/$folder.tar.gz"
done
