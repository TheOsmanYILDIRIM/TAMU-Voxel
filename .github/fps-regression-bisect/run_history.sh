#!/usr/bin/env bash
set -euo pipefail
python "$BENCH_DIR/stage_history.py"
cp "$BENCH_DIR/history_benchmark.gd" voxel3d/tests/ci_history_benchmark.gd
if test -f tools/assemble_taskabuk_mesh.py; then python tools/assemble_taskabuk_mesh.py; fi
python tools/bake_o01.py
python tools/bake_defense.py --check
python tools/bake_ambient.py
python tools/bake_kabuk_sirti.py
python tools/bake_iz_avcisi.py
if test -f tools/bake_fisilti_tavsani.py; then python tools/bake_fisilti_tavsani.py; fi
if test -f tools/kirikdis/approved_v6_512.glb; then
  node tools/kirikdis/bake_v6.js tools/kirikdis/approved_v6_512.glb "$RUNNER_TEMP/history-kirikdis.zip"
  cmp "$RUNNER_TEMP/history-kirikdis.zip" voxel3d/data/kirikdis_v6.zip
fi
bash voxel3d/install_voxel.sh
timeout 100 godot --headless --editor --path . --import 2>&1 | tee "${HISTORY_OUTPUT}.import.log"
if grep -E 'SCRIPT ERROR|Parse Error|SHADER ERROR|Failed loading resource' "${HISTORY_OUTPUT}.import.log"; then exit 1; fi
timeout 400 xvfb-run -a -s "-screen 0 540x960x24" godot --path . --resolution 540x960 --windowed --rendering-method gl_compatibility --audio-driver Dummy --disable-vsync -s res://voxel3d/tests/ci_history_benchmark.gd 2>&1 | tee "${HISTORY_OUTPUT}.run.log"
grep -F 'TAMU_HISTORY_OK=1' "${HISTORY_OUTPUT}.run.log"
if grep -E 'SCRIPT ERROR|Parse Error|SHADER ERROR|FAIL:' "${HISTORY_OUTPUT}.run.log"; then exit 1; fi
