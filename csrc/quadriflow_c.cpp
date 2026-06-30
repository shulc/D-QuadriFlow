// D-QuadriFlow — C shim implementation.
//
// Bridges flat C arrays (vertices + triangle indices) to Eigen matrices that
// QuadriFlow's Parametrizer expects, runs the full remeshing pipeline, and
// returns flat output arrays (vertices + quad indices).
//
// Pipeline mirrors src/main.cpp in hjwdzh/QuadriFlow (SHA 810b7a0):
//   main.cpp:47   field.Load(...)            -> we populate V and F directly
//   main.cpp:55   field.Initialize(faces)
//   main.cpp:61   boundary constraints        -> applied when preserve_boundary
//   main.cpp:85   Optimizer::optimize_orientations
//   main.cpp:86   field.ComputeOrientationSingularities
//   main.cpp:99   Optimizer::optimize_scale
//   main.cpp:106  Optimizer::optimize_positions
//   main.cpp:108  field.ComputePositionSingularities
//   main.cpp:113  field.ComputeIndexMap
//
// De-normalization from parametrizer-mesh.cpp:604:
//   t = O_compact[i] * normalize_scale + normalize_offset

#include "quadriflow_c.h"

// QuadriFlow headers
#include "parametrizer.hpp"
#include "optimizer.hpp"

#include <cstdlib>
#include <cstring>
#include <stdexcept>

using namespace qflow;
using namespace Eigen;

extern "C" int qf_remesh(
    const double* verts, int nv,
    const unsigned int* tris, int nt,
    int target_faces,
    int preserve_sharp,
    int preserve_boundary,
    double** out_verts, int* out_nv,
    unsigned int** out_quads, int* out_nq)
{
    if (!verts || !tris || !out_verts || !out_nv || !out_quads || !out_nq)
        return 1;
    if (nv < 4 || nt < 2)
        return 1;

    *out_verts = nullptr;
    *out_nv    = 0;
    *out_quads = nullptr;
    *out_nq    = 0;

    try {
        Parametrizer field;

        // ---- Populate V: 3×nv column-major (each column = one vertex) ----
        // parametrizer-mesh.cpp:43  load(filename, V, F) sets V this way
        field.V.resize(3, nv);
        for (int i = 0; i < nv; ++i) {
            field.V(0, i) = verts[3 * i + 0];
            field.V(1, i) = verts[3 * i + 1];
            field.V(2, i) = verts[3 * i + 2];
        }

        // ---- Populate F: 3×nt column-major (each column = one triangle) ----
        // loader.cpp:151  F.resize(3, indices.size()/3); memcpy(F.data(), ...)
        field.F.resize(3, nt);
        for (int i = 0; i < nt; ++i) {
            field.F(0, i) = (int)tris[3 * i + 0];
            field.F(1, i) = (int)tris[3 * i + 1];
            field.F(2, i) = (int)tris[3 * i + 2];
        }

        // ---- Feature flags ----
        field.flag_preserve_sharp    = preserve_sharp;
        field.flag_preserve_boundary = preserve_boundary;
        // Leave flag_adaptive_scale / flag_minimum_cost_flow / flag_aggresive_sat
        // at their default (0) — main.cpp does the same for the default run.

        // ---- Normalize mesh (same as Parametrizer::Load does) ----
        // parametrizer-mesh.cpp:44  NormalizeMesh();
        field.NormalizeMesh();

        // ---- Initialize: compute status, build hierarchy, subdivide if needed ----
        // main.cpp:55
        field.Initialize(target_faces);

        // ---- Optional boundary constraints (main.cpp:59-80) ----
        if (preserve_boundary) {
            Hierarchy& mRes = field.hierarchy;
            mRes.clearConstraints();
            for (uint32_t i = 0; i < (uint32_t)(3 * mRes.mF.cols()); ++i) {
                if (mRes.mE2E[i] == -1) {
                    uint32_t i0 = mRes.mF(i % 3, i / 3);
                    uint32_t i1 = mRes.mF((i + 1) % 3, i / 3);
                    Vector3d p0 = mRes.mV[0].col(i0);
                    Vector3d p1 = mRes.mV[0].col(i1);
                    Vector3d edge = p1 - p0;
                    if (edge.squaredNorm() > 0) {
                        edge.normalize();
                        mRes.mCO[0].col(i0) = p0;
                        mRes.mCO[0].col(i1) = p1;
                        mRes.mCQ[0].col(i0) = mRes.mCQ[0].col(i1) = edge;
                        mRes.mCQw[0][i0] = mRes.mCQw[0][i1] =
                            mRes.mCOw[0][i0] = mRes.mCOw[0][i1] = 1.0;
                    }
                }
            }
            mRes.propagateConstraints();
        }

        // ---- Orientation field (main.cpp:85-88) ----
        Optimizer::optimize_orientations(field.hierarchy);
        field.ComputeOrientationSingularities();

        // ---- Scale field (main.cpp:99-102) ----
        Optimizer::optimize_scale(field.hierarchy, field.rho, field.flag_adaptive_scale);
        field.flag_adaptive_scale = 1;

        // ---- Position field (main.cpp:106-109) ----
        Optimizer::optimize_positions(field.hierarchy, field.flag_adaptive_scale);
        field.ComputePositionSingularities();

        // ---- Integer grid map → quad mesh (main.cpp:113) ----
        field.ComputeIndexMap();

        // ---- Extract output ----
        int nv_out = (int)field.O_compact.size();
        int nq_out = (int)field.F_compact.size();

        if (nv_out <= 0 || nq_out <= 0)
            return 1;

        double*       ov = (double*)malloc(3 * nv_out * sizeof(double));
        unsigned int* oq = (unsigned int*)malloc(4 * nq_out * sizeof(unsigned int));

        if (!ov || !oq) {
            free(ov);
            free(oq);
            return 1;
        }

        // De-normalize vertices back to original scale (parametrizer-mesh.cpp:604):
        //   t = O_compact[i] * normalize_scale + normalize_offset
        double scale = field.normalize_scale;
        Vector3d offset = field.normalize_offset;
        for (int i = 0; i < nv_out; ++i) {
            Vector3d p = field.O_compact[i];
            ov[3 * i + 0] = p[0] * scale + offset[0];
            ov[3 * i + 1] = p[1] * scale + offset[1];
            ov[3 * i + 2] = p[2] * scale + offset[2];
        }

        // Quad face indices are 0-based in F_compact
        for (int i = 0; i < nq_out; ++i) {
            Vector4i f = field.F_compact[i];
            oq[4 * i + 0] = (unsigned int)f[0];
            oq[4 * i + 1] = (unsigned int)f[1];
            oq[4 * i + 2] = (unsigned int)f[2];
            oq[4 * i + 3] = (unsigned int)f[3];
        }

        *out_verts = ov;
        *out_nv    = nv_out;
        *out_quads = oq;
        *out_nq    = nq_out;

        return 0;

    } catch (const std::exception& e) {
        // Return 1; callers check the return value, not the exception.
        (void)e;
        if (*out_verts) { free(*out_verts); *out_verts = nullptr; }
        if (*out_quads) { free(*out_quads); *out_quads = nullptr; }
        *out_nv = *out_nq = 0;
        return 1;
    } catch (...) {
        if (*out_verts) { free(*out_verts); *out_verts = nullptr; }
        if (*out_quads) { free(*out_quads); *out_quads = nullptr; }
        *out_nv = *out_nq = 0;
        return 1;
    }
}

extern "C" void qf_free(double* verts, unsigned int* quads) {
    free(verts);
    free(quads);
}
