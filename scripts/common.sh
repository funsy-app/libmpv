# Shared by the build scripts: where things go, how sources are fetched, and
# the options that keep every library LGPL (or more permissive).
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/.." && pwd)
# shellcheck source=../versions.env
. "$repo/versions.env"

work=${WORK:-$repo/work}
src=$work/src
prefix=$work/prefix
mkdir -p "$src" "$prefix"
jobs=$(nproc 2>/dev/null || sysctl -n hw.ncpu)

sources_txt=$work/SOURCES.txt
: > "$sources_txt"

# git_get NAME URL REF: a shallow clone of REF, with its submodules.
git_get() {
  local name=$1 url=$2 ref=$3
  echo "$name $ref $url" >> "$sources_txt"
  [ -d "$src/$name" ] && return 0
  git -c advice.detachedHead=false clone -q --depth 1 --branch "$ref" --recursive --shallow-submodules "$url" "$src/$name"
}

# tar_get NAME URL [DIR]: an archive, unpacked into src/NAME.
tar_get() {
  local name=$1 url=$2
  echo "$name $url" >> "$sources_txt"
  [ -d "$src/$name" ] && return 0
  mkdir -p "$src/$name.tmp"
  curl -fsSL --retry 3 "$url" | tar -xa -C "$src/$name.tmp" -f - 2>/dev/null ||
    { curl -fsSL --retry 3 -o "$src/$name.archive" "$url" && tar -xf "$src/$name.archive" -C "$src/$name.tmp"; }
  mv "$src/$name.tmp"/* "$src/$name"
  rm -rf "$src/$name.tmp" "$src/$name.archive"
}

# FFmpeg: decoders, demuxers and hardware decoding only; no programs, no
# encoders mpv doesn't need, and never --enable-gpl, --enable-nonfree or
# --enable-version3: the result is LGPL v2.1 or later.
ffmpeg_args=(
  --disable-programs --disable-doc --disable-debug
  --disable-encoders --enable-encoder=mjpeg,png
  --disable-muxers --enable-muxer=spdif
  --disable-avdevice
  --enable-libdav1d
  --enable-shared --disable-static
)

# mpv: the library only, under the LGPL.
mpv_args=(
  -Dgpl=false -Dlibmpv=true -Dcplayer=false
  -Dlua=disabled -Djavascript=disabled -Dlibbluray=disabled -Ddvdnav=disabled
  -Dcdda=disabled -Dlibarchive=disabled -Dlibcurl=disabled -Drubberband=disabled
  -Dzimg=disabled -Duchardet=disabled -Dvapoursynth=disabled -Dtests=false
  -Dmanpage-build=disabled -Dhtml-build=disabled -Dpdf-build=disabled
)

# Checks that a finished FFmpeg isn't GPL: its configuration says so.
check_lgpl() {
  local config=$1
  if grep -E -- "--enable-(gpl|nonfree)" "$config"; then
    echo "FFmpeg was configured GPL or nonfree" >&2
    exit 1
  fi
}

# Puts the licences and the source list in the output folder.
finish_out() {
  local out=$1
  mkdir -p "$out/LICENSES"
  # Each library's own licence files, named after it.
  local dir name f
  for dir in "$src"/*/; do
    name=$(basename "$dir")
    for f in "$dir"COPYING* "$dir"LICENSE* "$dir"LICENCE* "$dir"docs/FTL.TXT "$dir"docs/LICENSE.TXT; do
      [ -f "$f" ] || continue
      # The GPL texts mpv and FFmpeg carry don't apply to these builds.
      case $(basename "$f") in *LGPL*) ;; *GPL*) continue ;; esac
      cp "$f" "$out/LICENSES/$name-$(basename "$f")"
    done
  done
  cp "$sources_txt" "$out/SOURCES.txt"
  cat >> "$out/SOURCES.txt" <<EOT

Built by https://github.com/funsy-app/libmpv ($(git -C "$repo" rev-parse --short HEAD 2>/dev/null || echo local)).
mpv: -Dgpl=false. FFmpeg: no --enable-gpl, --enable-nonfree or --enable-version3.
EOT
}
