/**
 * retopo — D-QuadriFlow example: quad-retopologize an icosphere.
 *
 * Builds a geodesic icosphere (~2560 triangles) from a unit sphere
 * by 3 rounds of Loop-style subdivision of the 20-face icosahedron, then
 * calls qf_remesh() asking for ~200 output quads.
 *
 * Prints input/output vertex and face counts and a sample of output quads.
 */
module retopo;

import std.stdio;
import std.math : sqrt, acos, atan2, PI;
import std.format : format;
import core.stdc.stdlib : free;

import quadriflow.c;

// ---- Icosahedron geometry --------------------------------------------------

private enum double PHI = (1.0 + sqrt(5.0)) / 2.0;

private void normalizeVec3(ref double[3] v) {
    double len = sqrt(v[0]*v[0] + v[1]*v[1] + v[2]*v[2]);
    if (len > 1e-12) { v[0] /= len; v[1] /= len; v[2] /= len; }
}

private void midpoint(in double[3] a, in double[3] b, out double[3] m) {
    m[0] = (a[0] + b[0]) * 0.5;
    m[1] = (a[1] + b[1]) * 0.5;
    m[2] = (a[2] + b[2]) * 0.5;
    normalizeVec3(m);  // project onto unit sphere
}

// Build an icosphere by subdividing the base icosahedron `subdivisions` times.
// vertices: flat [x,y,z, ...], triangles: flat [v0,v1,v2, ...]
private void buildIcosphere(int subdivisions,
                             out double[] vertices,
                             out uint[]   triangles)
{
    import std.algorithm : sort;

    // --- Base 12 icosahedron vertices (normalised to unit sphere) ---
    double[][] verts = [
        [-1,  PHI, 0], [ 1,  PHI, 0], [-1, -PHI, 0], [ 1, -PHI, 0],
        [ 0, -1,  PHI], [ 0,  1,  PHI], [ 0, -1, -PHI], [ 0,  1, -PHI],
        [ PHI, 0, -1], [ PHI, 0,  1], [-PHI, 0, -1], [-PHI, 0,  1]
    ];
    foreach (ref v; verts) {
        double[3] tmp = [v[0], v[1], v[2]];
        normalizeVec3(tmp);
        v[0] = tmp[0]; v[1] = tmp[1]; v[2] = tmp[2];
    }

    uint[][] faces = [
        [0,11, 5],[0, 5, 1],[0, 1, 7],[0, 7,10],[0,10,11],
        [1, 5, 9],[5,11, 4],[11,10, 2],[10,7, 6],[7,1, 8],
        [3, 9, 4],[3, 4, 2],[3, 2, 6],[3, 6, 8],[3,8, 9],
        [4, 9, 5],[2, 4,11],[6, 2,10],[8, 6, 7],[9,8, 1]
    ];

    // --- Subdivision ---
    uint[ulong] midCache;  // edge key -> midpoint vertex index

    uint getMid(uint a, uint b) {
        ulong key = a < b ? (cast(ulong)a << 32) | b
                          : (cast(ulong)b << 32) | a;
        if (auto p = key in midCache)
            return *p;
        double[3] m;
        midpoint([verts[a][0], verts[a][1], verts[a][2]],
                 [verts[b][0], verts[b][1], verts[b][2]], m);
        uint idx = cast(uint)verts.length;
        verts ~= [m[0], m[1], m[2]];
        midCache[key] = idx;
        return idx;
    }

    foreach (_; 0 .. subdivisions) {
        uint[][] next;
        foreach (f; faces) {
            uint a = getMid(f[0], f[1]);
            uint b = getMid(f[1], f[2]);
            uint c = getMid(f[2], f[0]);
            next ~= [f[0], a, c];
            next ~= [f[1], b, a];
            next ~= [f[2], c, b];
            next ~= [a,    b, c];
        }
        faces = next;
    }

    // --- Flatten to arrays ---
    vertices.length  = verts.length * 3;
    triangles.length = faces.length * 3;
    foreach (i, v; verts) {
        vertices[3*i]   = v[0];
        vertices[3*i+1] = v[1];
        vertices[3*i+2] = v[2];
    }
    foreach (i, f; faces) {
        triangles[3*i]   = f[0];
        triangles[3*i+1] = f[1];
        triangles[3*i+2] = f[2];
    }
}

// ---- Main ------------------------------------------------------------------

int main() {
    // 3 subdivisions → 12 + 30 + 120 + 480 edge-midpoints = 642 verts, 2560 tris
    // 4 subdivisions → 2562 verts, 10240 tris (slower but tests scaling)
    enum SUBDIV = 3;

    double[] verts;
    uint[]   tris;
    buildIcosphere(SUBDIV, verts, tris);

    int nv = cast(int)(verts.length / 3);
    int nt = cast(int)(tris.length  / 3);
    writefln("Input:  %d vertices, %d triangles", nv, nt);

    // Target roughly 200 quad faces
    enum TARGET_QUADS = 200;

    double* outV; int outNv;
    uint*   outQ; int outNq;

    writeln("Running qf_remesh ...");
    int rc = qf_remesh(
        verts.ptr, nv,
        tris.ptr,  nt,
        TARGET_QUADS,
        0,   // preserve_sharp
        0,   // preserve_boundary
        &outV, &outNv,
        &outQ, &outNq
    );

    if (rc != 0) {
        stderr.writeln("ERROR: qf_remesh returned ", rc);
        return 1;
    }

    writefln("Output: %d vertices, %d quad faces", outNv, outNq);

    // Verify every quad index is in range
    int badIdx = 0;
    foreach (i; 0 .. outNq * 4) {
        if (outQ[i] >= cast(uint)outNv) {
            ++badIdx;
        }
    }
    if (badIdx > 0)
        writefln("WARNING: %d out-of-range quad indices detected!", badIdx);
    else
        writeln("All quad indices in range — OK");

    // Print first few quads as a sanity check
    int show = outNq < 5 ? outNq : 5;
    writeln("First ", show, " quads:");
    foreach (i; 0 .. show) {
        writefln("  f[%d]: %d %d %d %d",
            i, outQ[4*i], outQ[4*i+1], outQ[4*i+2], outQ[4*i+3]);
    }

    // Print first few output vertex positions
    show = outNv < 5 ? outNv : 5;
    writeln("First ", show, " output vertices:");
    foreach (i; 0 .. show) {
        writefln("  v[%d]: (%.4f, %.4f, %.4f)",
            i, outV[3*i], outV[3*i+1], outV[3*i+2]);
    }

    qf_free(outV, outQ);

    writeln("qf_free — OK");
    writeln("retopo: PASS");
    return 0;
}
