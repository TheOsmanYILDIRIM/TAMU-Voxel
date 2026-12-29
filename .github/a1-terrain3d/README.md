# A1 / Issue #1 — isolated Terrain3D experiment (not production)
Pinned upstream v1.1.0-stable (MIT), release SHA256 51b78bc758f5759cbc8eaaab14e5cf4e8661717e265fdd760f5abf945f15b243, minimum GDExtension 4.5. Official Godot 4.5–4.8+ and OpenGLES Compatibility supported; Android experimental, upstream declares debug/release ARM64 libraries, recommends max_regions 64–256 (128 broadest reported coverage). Blazium ABI and physical GPU not proven.

**Critical:** upstream src/terrain_3d.cpp set_vertex_spacing clamps to 0.25–100m. Native 0.20m cannot be used directly. 128 pixels × 0.25m = 32m, 4 regions = 64m sector. The existing 20cm generator is copied with only its Voxel Tools interface removed, including the original 40cm erosion interpolation and 20cm material/water evaluation. Candidate samples that source; no production grid change. Height samples are nearest original columns, not continuous original surfaces; report quantifies error. Surface-only, no cave/overhang, liquids, gameplay/save/nav, production shader or streaming parity claim. Neutral diagnostic texture and original material palette are NOT final visual approval.

Sources:
- https://github.com/TokisanGames/Terrain3D/releases/tag/v1.1.0-stable
- https://github.com/TokisanGames/Terrain3D/blob/v1.1.0-stable/src/terrain_3d.cpp
- https://github.com/TokisanGames/Terrain3D/blob/v1.1.0-stable/project/addons/terrain_3d/terrain.gdextension
- https://terrain3d.readthedocs.io/en/1.1/docs/platforms.html
- https://terrain3d.readthedocs.io/en/1.1/api/class_terrain3ddata.html

Experiment: fixed game camera, 540×960, native clipmap target at focus (not offset orthographic camera), compare pre/post edits, two zooms, seam ray tests, draw/primitive/frame time and memory monitors. Raw map size is a calculation, not GPU resident measurement. Full collision mode is diagnostic; dynamic radius/streaming require follow-up. All llvmpipe timings are desktop software-renderer only. No production changes, no merge.
