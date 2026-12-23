#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/../../.." && pwd)"
dest="$1"
test ! -e "$dest"
mkdir -p "$dest"
for dir in scenes scripts tests addons assets data save_system state_machine; do
  cp -R "$root/$dir" "$dest/"
done
cp "$root/tools/ci/legacy2d/project.godot" "$root/tools/ci/legacy2d/export_presets.cfg" "$dest/"
test -f "$dest/scenes/prototype.tscn"
test ! -e "$dest/voxel3d"
