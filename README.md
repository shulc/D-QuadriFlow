# D-QuadriFlow

Static D bindings for a thin C shim around **[QuadriFlow](https://github.com/hjwdzh/QuadriFlow)** —
"A Scalable and Robust Method for Quadrangulation". Turns a triangle mesh into a
quad-dominant (in practice all-quad) mesh via QuadriFlow's orientation/position
field pipeline. One entry point: feed flat vertex/index arrays, get back a quad mesh.

## Layout

```
include/quadriflow_c.h     — C API (extern "C"): qf_remesh / qf_free
csrc/quadriflow_c.cpp      — shim: flat arrays → Eigen V/F → QuadriFlow pipeline → flat quads
CMakeLists.txt             — builds QuadriFlow src + bundled LEMON + shim → libquadriflow_shim.a
source/quadriflow/c.d      — D extern(C) bindings, 1-to-1 with quadriflow_c.h
examples/retopo.d          — smoke test: icosphere (1280 tris) → ~200 quads
tools/cmake_configure.sh   — wraps cmake, resolves the Boost include dir
tools/ensure_boost.sh      — fetches Boost.Graph headers if not already on the system
extern/QuadriFlow          — git submodule, pinned to commit 810b7a0 (tip of main; no release tags)
extern/eigen               — git submodule, pinned to tag 3.4.0
```

## Pinned upstream

- **QuadriFlow** — commit `810b7a0` (QuadriFlow publishes no release tags, so this is a deliberate
  commit pin recorded in the submodule gitlink).
- **Eigen** — tag `3.4.0` (commit `3147391`).

## Dependencies

- **Eigen 3.4.0** — vendored as the `extern/eigen` submodule; no system Eigen needed.
- **Boost.Graph** (header-only) — resolved by `tools/ensure_boost.sh`: uses the system
  `/usr/include/boost` if present; otherwise downloads the headers locally into `build/vendor/`
  (Fedora: `dnf download` + `rpm2cpio`, no sudo; Debian/Ubuntu: apt path; macOS: `brew install boost`).
- **LEMON 1.3.1** — built from QuadriFlow's bundled `3rd/lemon-1.3.1` via `add_subdirectory`.
- **Ceres / CUDA / MiniSAT** — not required (post-solver and aggressive-SAT paths are disabled).

Everything is linked **statically** — the example binary has no QuadriFlow / Boost / Eigen / LEMON
shared-object dependency (only the C++ runtime + libc).

## First build

```sh
git submodule update --init --recursive
dub build                       # builds the shim + vendored upstream into a static lib
dub run -c retopo               # smoke test: triangle icosphere → quad mesh
```

## API

```c
int  qf_remesh(const double* verts, int nv, const unsigned int* tris, int nt,
               int target_faces, int preserve_sharp, int preserve_boundary,
               double** out_verts, int* out_nv,
               unsigned int** out_quads, int* out_nq);   // 0 on success
void qf_free(double* verts, unsigned int* quads);
```

`target_faces` is the desired quad count (resolution). Output faces are quads (4 indices each).
Call `qf_free` on the returned buffers when done.

**Thread-safety:** `qf_remesh` is **not** thread-safe — QuadriFlow uses global Eigen thread pools.
Serialize calls (or guard with a mutex).

## License

The bindings + shim are MIT (see `LICENSE`). QuadriFlow, Eigen, and LEMON retain their own licenses —
see `LICENSE` for the attributions and the upstream `extern/**/LICENSE` files for full text.
