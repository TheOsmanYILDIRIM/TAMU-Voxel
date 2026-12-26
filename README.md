# TAMU-Voxel

TAMU Voxel 3D Wilderness — an independent Godot 4.7 voxel survival game targeting Android with typed GDScript and the GL Compatibility renderer.

**Canonical repository:** [TheOsmanYILDIRIM/TAMU-Voxel](https://github.com/TheOsmanYILDIRIM/TAMU-Voxel) · **Active branch:** `main` · Repository ID: `1461616123`.

Previously named `TAMU-Topdown`; the former `experiment/voxel-3d` branch was fast-forwarded into `main` on 2026-12-21. Historical 2D reports and branches are retained for reference, not active development.

Open `project.godot` in the project-compatible Godot runtime (native Voxel Tools support is required). The application starts in `voxel3d/boot.tscn`, then loads the game scene `voxel3d/main.tscn`. See [the voxel development guide](voxel3d/README.md), [the ecosystem roadmap](voxel3d/MOB_ECOSYSTEM_PLAN.md), [the session handoff](SESSION_HANDOFF.md), and [project instructions](AGENTS.md). The [3D CI workflow](.github/workflows/voxel3d.yml) validates the native runtime and Android packaging.
