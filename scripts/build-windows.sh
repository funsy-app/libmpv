#!/usr/bin/env bash
# libmpv for Windows x64, LGPL, cross-compiled with MinGW-w64 (the way mpv's
# own CI builds it, ci/build-mingw64.sh, without its GPL parts):
#
#     scripts/build-windows.sh            in a fresh ubuntu:24.04 (CI's container job)
#     scripts/build-windows.sh --docker   starts that container itself, with docker
#
# Out: out/libmpv-windows-x86_64.zip, a folder with libmpv-2.dll and the DLLs
# it brings, the MinGW runtime included, and libmpv-windows-x86_64-symbols.zip,
# the names of their functions (scripts/symbolize.sh). Hardware decoding:
# D3D11VA and DXVA2,
# shared with an ANGLE (OpenGL ES on Direct3D 11) context such as Chromium's.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)

if [ "${1:-}" = --docker ]; then
  repo=$(cd "$here/.." && pwd)
  exec docker run --rm -v "$repo:/repo" -w /repo -e WORK=/repo/work-windows \
    -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" ubuntu:24.04 bash -c 'scripts/build-windows.sh; s=$?; mkdir -p /repo/out; chown -R "$HOST_UID:$HOST_GID" /repo/out /repo/work-windows; exit $s'
fi

export DEBIAN_FRONTEND=noninteractive
if command -v apt-get >/dev/null && [ "$(id -u)" = 0 ]; then
  apt-get update -qq
  apt-get install -y -qq --no-install-recommends build-essential git curl ca-certificates xz-utils zip \
    pkg-config nasm ninja-build cmake python3 python3-pip python3-jinja2 file \
    mingw-w64 gcc-mingw-w64-x86-64-posix g++-mingw-w64-x86-64-posix > /dev/null
  pip3 install -q --break-system-packages 'meson>=1.6'
fi

. "$here/common.sh"
target=x86_64-w64-mingw32
export CC=$target-gcc-posix CXX=$target-g++-posix AR=$target-ar NM=$target-nm RANLIB=$target-ranlib
export CFLAGS="-O2 -pipe" CXXFLAGS="-O2 -pipe"
# No libgcc or libstdc++ DLL to carry: linked in.
export LDFLAGS="-static-libgcc -static-libstdc++"
export PKG_CONFIG_SYSROOT_DIR="$prefix" PKG_CONFIG_LIBDIR="$prefix/lib/pkgconfig"
ln -snf . "$prefix/usr"
ln -snf . "$prefix/local"

cat > "$work/cross.txt" <<EOT
[built-in options]
buildtype = 'release'
wrap_mode = 'nodownload'
default_library = 'shared'
c_args = ['-I$prefix/include']
cpp_args = ['-I$prefix/include']
c_link_args = ['-static-libgcc', '-L$prefix/lib']
cpp_link_args = ['-static-libgcc', '-static-libstdc++', '-L$prefix/lib']
[binaries]
c = '$CC'
cpp = '$CXX'
ar = '$AR'
nm = '$NM'
strip = '$target-strip'
pkg-config = 'pkg-config'
windres = '$target-windres'
dlltool = '$target-dlltool'
nasm = 'nasm'
[host_machine]
system = 'windows'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'
EOT
meson_build() { # dir [options]
  local dir=$1; shift
  meson setup "$dir/build" "$dir" --cross-file "$work/cross.txt" --prefix=/ --libdir=lib "$@"
  ninja -C "$dir/build" -j"$jobs"
  DESTDIR="$prefix" ninja -C "$dir/build" install
}
cmake_args=(-Wno-dev -GNinja -DCMAKE_SYSTEM_NAME=Windows -DCMAKE_SYSTEM_PROCESSOR=x86_64
  -DCMAKE_C_COMPILER="$CC" -DCMAKE_CXX_COMPILER="$CXX" -DCMAKE_RC_COMPILER="$target-windres"
  -DCMAKE_FIND_ROOT_PATH="$prefix" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON -DCMAKE_INSTALL_PREFIX=/)

tar_get iconv "https://ftpmirror.gnu.org/gnu/libiconv/libiconv-$ICONV_VERSION.tar.gz"
if [ ! -f "$prefix/lib/libiconv.dll.a" ]; then
  (cd "$src/iconv" && ./configure --host=$target --prefix=/ --disable-static --enable-shared && make -j"$jobs" && make DESTDIR="$prefix" install)
fi

tar_get zlib-ng "https://github.com/zlib-ng/zlib-ng/archive/refs/tags/$ZLIB_NG_VERSION.tar.gz"
if [ ! -f "$prefix/lib/libzlib.dll.a" ]; then
  cmake -S "$src/zlib-ng" -B "$src/zlib-ng/build" "${cmake_args[@]}" -DZLIB_COMPAT=ON -DBUILD_TESTING=OFF
  ninja -C "$src/zlib-ng/build" && DESTDIR="$prefix" ninja -C "$src/zlib-ng/build" install
  ln -snf libzlib.dll.a "$prefix/lib/libz.dll.a"
fi

git_get dav1d https://code.videolan.org/videolan/dav1d.git "$DAV1D_VERSION"
[ -f "$prefix/lib/libdav1d.dll.a" ] || meson_build "$src/dav1d" -Denable_tools=false -Denable_tests=false

git_get lcms2 https://github.com/mm2/Little-CMS.git "$LCMS2_VERSION"
[ -f "$prefix/lib/liblcms2.dll.a" ] || meson_build "$src/lcms2" -Dtests=disabled -Dutils=false

git_get freetype https://gitlab.freedesktop.org/freetype/freetype.git "$FREETYPE_VERSION"
[ -f "$prefix/lib/libfreetype.dll.a" ] || meson_build "$src/freetype" -Dharfbuzz=disabled -Dpng=disabled -Dbrotli=disabled -Dbzip2=disabled -Dtests=disabled

tar_get fribidi "https://github.com/fribidi/fribidi/releases/download/v$FRIBIDI_VERSION/fribidi-$FRIBIDI_VERSION.tar.xz"
[ -f "$prefix/lib/libfribidi.dll.a" ] || meson_build "$src/fribidi" -Dtests=false -Ddocs=false -Dbin=false

tar_get harfbuzz "https://github.com/harfbuzz/harfbuzz/releases/download/$HARFBUZZ_VERSION/harfbuzz-$HARFBUZZ_VERSION.tar.xz"
[ -f "$prefix/lib/libharfbuzz.dll.a" ] || meson_build "$src/harfbuzz" -Dfreetype=enabled -Dglib=disabled -Dgobject=disabled -Dicu=disabled -Dcairo=disabled -Dtests=disabled -Ddocs=disabled -Dutilities=disabled

git_get libass https://github.com/libass/libass.git "$LIBASS_VERSION"
[ -f "$prefix/lib/libass.dll.a" ] || meson_build "$src/libass" -Dfontconfig=disabled -Ddirectwrite=enabled -Dtest=disabled -Dcompare=disabled -Dprofile=disabled -Dfuzz=disabled -Dcheckasm=disabled

git_get libplacebo https://code.videolan.org/videolan/libplacebo.git "$LIBPLACEBO_VERSION"
[ -f "$prefix/lib/libplacebo.dll.a" ] || meson_build "$src/libplacebo" -Dvulkan=disabled -Dopengl=enabled -Dlcms=enabled -Dshaderc=disabled -Dglslang=disabled -Dd3d11=disabled -Ddemos=false -Dtests=false -Dlibdovi=disabled -Dxxhash=disabled -Dunwind=disabled

git_get ffmpeg https://github.com/FFmpeg/FFmpeg.git "$FFMPEG_VERSION"
if [ ! -f "$prefix/lib/libavcodec.dll.a" ]; then
  (cd "$src/ffmpeg" && ./configure --prefix=/ --target-os=mingw32 --arch=x86_64 --enable-cross-compile --cross-prefix=$target- \
     --cc="$CC" --cxx="$CXX" --pkg-config=pkg-config "${ffmpeg_args[@]}" --enable-d3d11va --enable-dxva2 \
     --extra-ldflags="-static-libgcc" && make -j"$jobs" && make DESTDIR="$prefix" install)
fi
check_lgpl "$src/ffmpeg/ffbuild/config.mak"

# ANGLE's EGL headers, for mpv's hardware decoding into an ANGLE context.
if [ ! -f "$prefix/include/EGL/eglext_angle.h" ]; then
  mkdir -p "$src/angle-include"
  curl -fsSL --retry 3 "https://chromium.googlesource.com/angle/angle/+archive/refs/heads/main/include.tar.gz" | tar -xz -C "$src/angle-include"
  echo "angle-headers https://chromium.googlesource.com/angle/angle/+/refs/heads/main/include" >> "$sources_txt"
  mkdir -p "$prefix/include"
  cp -r "$src/angle-include/EGL" "$src/angle-include/KHR" "$prefix/include/"
fi

git_get mpv https://github.com/mpv-player/mpv.git "$MPV_VERSION"
rm -rf "$src/mpv/build"
meson_build "$src/mpv" "${mpv_args[@]}" -Dgl=enabled -Dgl-win32=enabled -Degl-angle=enabled -Degl-angle-lib=disabled \
  -Ddirect3d=disabled -Dd3d11=disabled -Dd3d-hwaccel=enabled -Dd3d9-hwaccel=enabled -Dvulkan=disabled -Dshaderc=disabled -Dspirv-cross=disabled \
  -Dwasapi=enabled -Dlcms2=enabled -Diconv=enabled -Dzlib=enabled -Djpeg=disabled -Dlibavdevice=disabled -Damf=disabled -Dwin32-smtc=disabled

name=libmpv-windows-x86_64
out=$repo/out/$name
rm -rf "$out" && mkdir -p "$out"
cp "$prefix/bin/libmpv-2.dll" "$out/"
# Every DLL it imports that isn't Windows' own, and theirs in turn.
pending=("$out/libmpv-2.dll")
while [ ${#pending[@]} -gt 0 ]; do
  f=${pending[0]}; pending=("${pending[@]:1}")
  for dll in $($target-objdump -p "$f" | awk '/DLL Name:/ {print $3}'); do
    [ -e "$out/$dll" ] && continue
    for dir in "$prefix/bin" "/usr/$target/lib" /usr/lib/gcc/$target/*-posix; do
      if [ -e "$dir/$dll" ]; then cp "$dir/$dll" "$out/"; pending+=("$out/$dll"); break; fi
    done
  done
done
pe_base() { $target-objdump -p "$1" | awk '/^ImageBase/ {print $2}'; }
save_symbols "$out" pe_base
for f in "$out"/*.dll; do $target-strip --strip-unneeded "$f"; done
echo "== what it needs from Windows"
for f in "$out"/*.dll; do $target-objdump -p "$f" | awk '/DLL Name:/ {print $3}'; done | sort -u | while read -r dll; do
  [ -e "$out/$dll" ] || echo "  $dll"
done | tee "$out/SYSTEM_LIBRARIES.txt"
finish_out "$out"

# The smoke test, for running on Windows (or under wine).
$target-gcc -O2 -o "$out/smoke.exe" "$repo/scripts/smoke.c"
for folder in "$name" "$name-symbols"; do
  (cd "$repo/out" && rm -f "$folder.zip" && zip -qr "$folder.zip" "$folder")
  ls -l "$repo/out/$folder.zip"
done
