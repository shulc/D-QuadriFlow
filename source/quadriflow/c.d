/**
 * D bindings for the quadriflow_c.h C shim.
 *
 * Typical usage:
 * ---
 * import quadriflow.c;
 *
 * double* ov; int onv;
 * uint*   oq; int onq;
 * int rc = qf_remesh(
 *     verts.ptr, cast(int)nv,
 *     tris.ptr,  cast(int)nt,
 *     targetFaces,
 *     0,   // preserve_sharp
 *     0,   // preserve_boundary
 *     &ov, &onv,
 *     &oq, &onq);
 * if (rc == 0) { ...use ov/oq... qf_free(ov, oq); }
 * ---
 */
module quadriflow.c;

extern (C) @nogc nothrow:

/**
 * Remesh a closed triangle mesh to a quad-dominant mesh.
 *
 * Params:
 *   verts             = flat array of input vertex positions (x,y,z per vertex)
 *   nv                = number of input vertices
 *   tris              = flat array of triangle indices (3 per face, 0-based)
 *   nt                = number of input triangles
 *   targetFaces       = desired number of output quads (<=0 = auto)
 *   preserveSharp     = 1 to preserve sharp feature edges, 0 otherwise
 *   preserveBoundary  = 1 to preserve mesh boundary, 0 otherwise
 *   outVerts          = receives pointer to output vertex positions (caller must free)
 *   outNv             = receives number of output vertices
 *   outQuads          = receives pointer to output quad indices (4 per face, caller must free)
 *   outNq             = receives number of output quad faces
 *
 * Returns: 0 on success, non-zero on failure.
 *
 * Note: Call qf_free(outVerts, outQuads) when done with the output.
 */
int qf_remesh(
    const(double)* verts, int nv,
    const(uint)*   tris,  int nt,
    int targetFaces,
    int preserveSharp,
    int preserveBoundary,
    double** outVerts, int* outNv,
    uint**   outQuads, int* outNq
);

/**
 * Free output arrays allocated by qf_remesh().
 * Passing null pointers is safe.
 */
void qf_free(double* verts, uint* quads);
