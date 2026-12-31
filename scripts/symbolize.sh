#!/usr/bin/env bash
# Names the functions at places in the libraries, as a crash report gives them:
#
#     scripts/symbolize.sh SYMBOLS_DIR libmpv-2.dll+0x1a2b ...
#
# SYMBOLS_DIR: a release's `-symbols` archive, unpacked, from the same release
# as the libraries that crashed. In a stack, a place is where a call returns to,
# so it is named after the function that made that call.
set -euo pipefail
[ $# -ge 2 ] || { sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
dir=$1; shift
for place in "$@"; do
  library=${place%+0x*} offset=0x${place##*+0x}
  names=$dir/$library.txt
  if [ ! -f "$names" ]; then echo "$place  ?"; continue; fi
  base=$(sed -n '1s/^# base //p' "$names")
  at=$(printf '%016x' $((16#$base + offset)))
  # Sorted by place, all of one length: the last one not past it.
  found=$(awk -v at="$at" '/^#/ {next} $1 "" > at "" {exit} {last = $1 " " $3} END {print last}' "$names")
  if [ -z "$found" ]; then echo "$place  ?"; continue; fi
  printf '%s  %s+0x%x\n' "$place" "${found#* }" $((16#$at - 16#${found%% *}))
done
