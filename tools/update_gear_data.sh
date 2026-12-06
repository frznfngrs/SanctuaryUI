#!/usr/bin/env bash
# Copy the gear data addons built by sanctuary-gear (apps/pipeline/build_gear_data.py) into this
# repo, where the release zip picks them up beside SanctuaryUI (.github/workflows/release.yml).
#   tools/update_gear_data.sh [PATH_TO_sanctuary-gear/dist/addon]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="${1:-$ROOT/../sanctuary-gear/dist/addon}"
[[ -f "$SRC/SanctuaryUI_GearData/Meta.lua" ]] || { echo "no built data in $SRC" >&2; exit 1; }
for d in "$SRC"/SanctuaryUI_GearData*; do
  name="$(basename "$d")"
  mkdir -p "$ROOT/$name"
  # replace the folder's files (a class's Data.lua is rewritten whole)
  find "$ROOT/$name" -mindepth 1 -maxdepth 1 -type f -delete
  cp -r "$d"/. "$ROOT/$name/"
done
grep -m1 "version" "$ROOT/SanctuaryUI_GearData/Meta.lua" || true
echo "gear data copied from $SRC"
