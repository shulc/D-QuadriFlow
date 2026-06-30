// D-QuadriFlow — C shim around hjwdzh/QuadriFlow quad retopology.
//
// All entry points are extern "C" so this header binds cleanly from D
// via extern(C). No STL or C++ types cross the boundary.

#pragma once
#ifdef __cplusplus
extern "C" {
#endif

/**
 * Remesh a closed triangle mesh to a quad-dominant mesh.
 *
 * verts            - flat array of vertex positions [x0,y0,z0, x1,y1,z1, ...]
 * nv               - number of input vertices
 * tris             - flat array of triangle indices [v0,v1,v2, ...] (0-based)
 * nt               - number of input triangles
 * target_faces     - desired number of output quads (<=0 = auto based on density)
 * preserve_sharp   - 1 to preserve sharp features, 0 otherwise
 * preserve_boundary- 1 to preserve boundary edges, 0 otherwise
 * out_verts        - receives pointer to output vertex positions (allocated here)
 * out_nv           - receives number of output vertices
 * out_quads        - receives pointer to output quad indices (4 per face, 0-based)
 * out_nq           - receives number of output quad faces
 *
 * Returns 0 on success, non-zero on failure.
 * Call qf_free() to release out_verts and out_quads when done.
 */
int qf_remesh(
    const double* verts, int nv,
    const unsigned int* tris, int nt,
    int target_faces,
    int preserve_sharp,
    int preserve_boundary,
    double** out_verts, int* out_nv,
    unsigned int** out_quads, int* out_nq
);

/** Free the output arrays allocated by qf_remesh(). */
void qf_free(double* verts, unsigned int* quads);

#ifdef __cplusplus
}
#endif
