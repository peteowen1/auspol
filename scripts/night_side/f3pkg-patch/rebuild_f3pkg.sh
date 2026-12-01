#!/usr/bin/env bash
# Rebuild the final-three capture copy of the package (C:/night28/f3pkg) from a CURRENT checkout, so the side run is
# the live model plus the read-only capture hook. See README.md in this folder for the whole procedure (prove, swap).
#
#   bash scripts/night_side/f3pkg-patch/rebuild_f3pkg.sh [SRC=C:/dev/auspol] [DEST=C:/night28/f3pkg-new]
#
# Copies R/, NAMESPACE, DESCRIPTION, .Rbuildignore, inst/ and src/*.cpp|*.h from SRC as one set (never mix versions),
# applies every *.patch here (each target file is LF-normalised first; R and C++ do not care), and records SRC's commit
# in DEST/F3PKG-SOURCE.txt. Stops at the first patch that does not apply: re-do that hunk by hand, keep it read-only,
# and regenerate the .patch (README.md). It does not compile, run or swap anything.
set -euo pipefail
SRC="${1:-C:/dev/auspol}"; DEST="${2:-C:/night28/f3pkg-new}"
HERE="$(cd "$(dirname "$0")" && pwd)"
[ -e "$DEST" ] && { echo "F3P1! $DEST already exists; move it away first"; exit 1; }
[ -f "$SRC/DESCRIPTION" ] && [ -d "$SRC/R" ] && [ -d "$SRC/src" ] || { echo "F3P1! $SRC is not the package root"; exit 1; }
mkdir -p "$DEST/src"
cp -r "$SRC/R" "$SRC/NAMESPACE" "$SRC/DESCRIPTION" "$SRC/.Rbuildignore" "$DEST/"
[ -d "$SRC/inst" ] && cp -r "$SRC/inst" "$DEST/"
cp "$SRC"/src/*.cpp "$DEST/src/"; ls "$SRC"/src/*.h >/dev/null 2>&1 && cp "$SRC"/src/*.h "$DEST/src/"
n=0
for p in "$HERE"/*.patch; do
  t=$(head -1 "$p" | sed -E 's/^--- ([^[:space:]]+).*/\1/' | tr -d '\r')
  [ -f "$DEST/$t" ] || { echo "F3P2! $(basename "$p") targets $t, which is not in $DEST"; exit 1; }
  sed -i 's/\r$//' "$DEST/$t"
  if ! sed 's/\r$//' "$p" | (cd "$DEST" && patch -p0 --dry-run -s) >/dev/null; then
    echo "F3P3! $(basename "$p") does not apply to $SRC's $t: re-do it by hand (README.md)"; exit 1; fi
  sed 's/\r$//' "$p" | (cd "$DEST" && patch -p0 -s); n=$((n + 1)); echo "F3P0 applied $(basename "$p") to $t"
done
[ "$n" -ge 4 ] || { echo "F3P4! only $n patches applied, expected 4"; exit 1; }
echo "$(git -C "$SRC" rev-parse HEAD 2>/dev/null || echo unknown) $(date '+%Y-%m-%d %H:%M:%S') from $SRC" > "$DEST/F3PKG-SOURCE.txt"
echo "F3P0 built $DEST from $(cat "$DEST/F3PKG-SOURCE.txt"); next: compile, prove read-only, swap (README.md)"
