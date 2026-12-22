#include <metal_stdlib>
using namespace metal;

enum {
    QK_SIGMA_S = 0,
    QK_SIGMA_K = 1,
    QK_SIGMA_O = 2
};

enum {
    QK_OP_COPY_GEN = 0,
    QK_OP_COLLAPSE_K = 1,
    QK_OP_LIFT_KAPPA_S = 2,
    QK_OP_SUBJECTIVIZE = 3,
    QK_OP_OBJECTIFY = 4,
    QK_OP_COMPOSE_OO = 5,
    QK_OP_REACT_KAPPA = 6
};

enum {
    QK_VERDICT_ALLOW = 0,
    QK_VERDICT_WARN  = 1,
    QK_VERDICT_BLOCK = 2
};

enum {
    QK_REQ_LIFT_EXPLICIT        = 1u << 0,
    QK_REQ_SHIFTED_APPLIED      = 1u << 1,
    QK_REQ_HAS_PRIMARY_CITATION = 1u << 2,
    QK_REQ_LAX_SHIFT_CONFLICT   = 1u << 3,
};

enum {
    QK_NODE_HAS_COLLAPSE   = 1u << 0,
    QK_NODE_ACL_VALID      = 1u << 1,
    QK_NODE_HAS_OO_COMP    = 1u << 2,
    QK_NODE_HAS_SK_COPY    = 1u << 3,
    QK_NODE_SHIFTED_KAPPA  = 1u << 4,
    QK_NODE_ORIGIN_VALID   = 1u << 5,
};

enum {
    QK_REASON_INVALID_K_LEVEL = 1u << 0,
    QK_REASON_MISSING_NODE_ID = 1u << 2,
    QK_REASON_K_LEVEL_MISMATCH = 1u << 3,
    QK_REASON_ACL_INVALID = 1u << 6,
    QK_REASON_INVALID_COLLAPSE_DEPTH = 1u << 7,
    QK_REASON_INVALID_SIGMA_COPY_GEN = 1u << 8,
    QK_REASON_INVALID_SIGMA_COLLAPSE_K = 1u << 9,
    QK_REASON_INVALID_SIGMA_LIFT_KAPPA_S = 1u << 10,
    QK_REASON_ILLEGAL_LIFT_KAPPA_S_NO_COPY_OR_EXPLICIT = 1u << 11,
    QK_REASON_EXPLICIT_LIFT_WITHOUT_SK_COPY = 1u << 12,
    QK_REASON_INVALID_SIGMA_SUBJECTIVIZE = 1u << 13,
    QK_REASON_COLLAPSED_PATIENT_WITHOUT_PRIMARY_CITATION = 1u << 14,
    QK_REASON_INVALID_SIGMA_OBJECTIFY = 1u << 15,
    QK_REASON_INVALID_SIGMA_COMPOSE_OO = 1u << 16,
    QK_REASON_OO_COMPOSITION_DRIFT_RISK = 1u << 17,
    QK_REASON_REACT_KAPPA_FORBIDDEN_AT_K0 = 1u << 18,
    QK_REASON_INVALID_SIGMA_REACT_KAPPA = 1u << 19,
    QK_REASON_REACT_KAPPA_REQUIRES_COLLAPSED_PATIENT = 1u << 20,
    QK_REASON_LAX_SHIFT_DETECTED = 1u << 22,
    QK_REASON_UNKNOWN_OP = 1u << 23
};

struct QkBatchParams {
    uint64_t count;
    uint64_t node_count;
};

static inline void qk_msl_mix32(thread const uchar *in_bin, thread uchar *out_bin) {
    uint32_t acc = 0x9e3779b9u;
    for (uint i = 0; i < 32; ++i) {
        acc ^= (uint32_t(in_bin[i]) + 0x7f4a7c15u + (acc << 6) + (acc >> 2));
        out_bin[i] = uchar((acc >> ((i & 3) * 8)) & 0xFFu);
    }
}

kernel void qk_validate_transitions_msl(
    constant QkBatchParams           &params             [[buffer(0)]],
    device const long                *req_k_level        [[buffer(1)]],
    device const uchar               *req_op             [[buffer(2)]],
    device const uint                *req_flags          [[buffer(3)]],
    device const uint                *agent_idx          [[buffer(4)]],
    device const uint                *patient_idx        [[buffer(5)]],
    device const long                *node_k_level       [[buffer(6)]],
    device const uchar               *node_sigma         [[buffer(7)]],
    device const long                *node_d_kappa_raw   [[buffer(8)]],
    device const uint                *node_flags         [[buffer(9)]],
    device const ulong               *node_origin_leaves [[buffer(10)]],
    device const uchar               *node_origin_bin    [[buffer(11)]],
    device const uchar               *node_content_bin   [[buffer(12)]],
    device uchar                     *out_verdict        [[buffer(13)]],
    device uchar                     *out_requires_nli   [[buffer(14)]],
    device uint                      *out_reason_mask    [[buffer(15)]],
    device uchar                     *out_sigma          [[buffer(16)]],
    device long                      *out_d_kappa_raw    [[buffer(17)]],
    device uint                      *out_flags          [[buffer(18)]],
    device ulong                     *out_origin_leaves  [[buffer(19)]],
    device uchar                     *out_origin_bin     [[buffer(20)]],
    device uchar                     *out_content_bin    [[buffer(21)]],
    device uchar                     *out_rho_k_bin      [[buffer(22)]],
    uint tid                                            [[thread_position_in_grid]]
) {
    if (tid >= params.count) return;

    long k_lvl = req_k_level[tid];
    uchar op = req_op[tid];
    uint rflags = req_flags[tid];
    uint ai = agent_idx[tid];
    uint pi = patient_idx[tid];
    bool has_p = (pi != 0xFFFFFFFFu);

    if (k_lvl < 0 || ai >= params.node_count || (has_p && pi >= params.node_count)) {
        out_verdict[tid] = QK_VERDICT_BLOCK;
        out_requires_nli[tid] = 1;
        out_reason_mask[tid] = (k_lvl < 0) ? QK_REASON_INVALID_K_LEVEL : QK_REASON_MISSING_NODE_ID;
        return;
    }

    long a_k = node_k_level[ai];
    uchar a_sig = node_sigma[ai];
    long a_d = node_d_kappa_raw[ai];
    uint a_fl = node_flags[ai];

    if (a_k != k_lvl || (has_p && node_k_level[pi] != k_lvl)) {
        out_verdict[tid] = QK_VERDICT_BLOCK; out_requires_nli[tid] = 1;
        out_reason_mask[tid] = QK_REASON_K_LEVEL_MISMATCH; return;
    }
    if (!(a_fl & QK_NODE_ACL_VALID) || (has_p && !(node_flags[pi] & QK_NODE_ACL_VALID))) {
        out_verdict[tid] = QK_VERDICT_BLOCK; out_requires_nli[tid] = 1;
        out_reason_mask[tid] = QK_REASON_ACL_INVALID; return;
    }
    if (a_d < 0 || (has_p && node_d_kappa_raw[pi] < 0)) {
        out_verdict[tid] = QK_VERDICT_BLOCK; out_requires_nli[tid] = 1;
        out_reason_mask[tid] = QK_REASON_INVALID_COLLAPSE_DEPTH; return;
    }

    uint reasons = 0u;
    uchar verdict = QK_VERDICT_ALLOW;
    uchar req_nli = 0u;
    uchar o_sig = QK_SIGMA_S;
    long d_raw = 0;
    bool has_col = false;

    long p_d = has_p ? node_d_kappa_raw[pi] : 0;
    uint p_fl = has_p ? node_flags[pi] : 0u;
    uchar p_sig = has_p ? node_sigma[pi] : 0u;

    switch (op) {
        case QK_OP_COPY_GEN:
            if (!has_p || !(a_sig == QK_SIGMA_S && p_sig == QK_SIGMA_S)) {
                out_verdict[tid] = QK_VERDICT_BLOCK; out_requires_nli[tid] = 1;
                out_reason_mask[tid] = QK_REASON_INVALID_SIGMA_COPY_GEN; return;
            }
            o_sig = QK_SIGMA_K; d_raw = max(a_d, p_d);
            has_col = ((a_fl | p_fl) & QK_NODE_HAS_COLLAPSE) != 0;
            req_nli = (min((ulong)max(d_raw, 0L), (ulong)k_lvl) >= 1ul) ? 1 : 0;
            break;
        case QK_OP_COLLAPSE_K:
            if (a_sig != QK_SIGMA_K) {
                out_verdict[tid] = QK_VERDICT_BLOCK; out_requires_nli[tid] = 1;
                out_reason_mask[tid] = QK_REASON_INVALID_SIGMA_COLLAPSE_K; return;
            }
            o_sig = QK_SIGMA_O; d_raw = a_d + 1; has_col = true;
            break;
        case QK_OP_LIFT_KAPPA_S:
            if (a_sig != QK_SIGMA_S) {
                out_verdict[tid] = QK_VERDICT_BLOCK; out_requires_nli[tid] = 1;
                out_reason_mask[tid] = QK_REASON_INVALID_SIGMA_LIFT_KAPPA_S; return;
            }
            if (!((a_fl & QK_NODE_HAS_SK_COPY) || (rflags & QK_REQ_LIFT_EXPLICIT))) {
                out_verdict[tid] = QK_VERDICT_BLOCK; out_requires_nli[tid] = 1;
                out_reason_mask[tid] = QK_REASON_ILLEGAL_LIFT_KAPPA_S_NO_COPY_OR_EXPLICIT; return;
            }
            o_sig = QK_SIGMA_O; d_raw = a_d + 1; has_col = true;
            if (!(a_fl & QK_NODE_HAS_SK_COPY) && (rflags & QK_REQ_LIFT_EXPLICIT)) {
                verdict = QK_VERDICT_WARN;
                reasons |= QK_REASON_EXPLICIT_LIFT_WITHOUT_SK_COPY;
            }
            break;
        case QK_OP_SUBJECTIVIZE:
            if (!has_p || !(a_sig == QK_SIGMA_S && p_sig == QK_SIGMA_O)) {
                out_verdict[tid] = QK_VERDICT_BLOCK; out_requires_nli[tid] = 1;
                out_reason_mask[tid] = QK_REASON_INVALID_SIGMA_SUBJECTIVIZE; return;
            }
            o_sig = QK_SIGMA_S; d_raw = max(a_d, p_d);
            has_col = ((a_fl | p_fl) & QK_NODE_HAS_COLLAPSE) != 0;
            if ((p_fl & QK_NODE_HAS_COLLAPSE) && !(rflags & QK_REQ_HAS_PRIMARY_CITATION)) {
                verdict = QK_VERDICT_WARN;
                reasons |= QK_REASON_COLLAPSED_PATIENT_WITHOUT_PRIMARY_CITATION;
                req_nli = 1;
            }
            break;
        case QK_OP_OBJECTIFY:
            if (!has_p || !(a_sig == QK_SIGMA_O && p_sig == QK_SIGMA_S)) {
                out_verdict[tid] = QK_VERDICT_BLOCK; out_requires_nli[tid] = 1;
                out_reason_mask[tid] = QK_REASON_INVALID_SIGMA_OBJECTIFY; return;
            }
            o_sig = QK_SIGMA_O; d_raw = max(a_d, p_d);
            has_col = ((a_fl | p_fl) & QK_NODE_HAS_COLLAPSE) != 0;
            req_nli = 1;
            break;
        case QK_OP_COMPOSE_OO:
            if (!has_p || !(a_sig == QK_SIGMA_O && p_sig == QK_SIGMA_O)) {
                out_verdict[tid] = QK_VERDICT_BLOCK; out_requires_nli[tid] = 1;
                out_reason_mask[tid] = QK_REASON_INVALID_SIGMA_COMPOSE_OO; return;
            }
            o_sig = QK_SIGMA_O; d_raw = max(a_d, p_d);
            has_col = ((a_fl | p_fl) & QK_NODE_HAS_COLLAPSE) != 0;
            verdict = QK_VERDICT_WARN;
            reasons |= QK_REASON_OO_COMPOSITION_DRIFT_RISK;
            req_nli = 1;
            break;
        case QK_OP_REACT_KAPPA:
            if (k_lvl == 0) {
                out_verdict[tid] = QK_VERDICT_BLOCK; out_requires_nli[tid] = 1;
                out_reason_mask[tid] = QK_REASON_REACT_KAPPA_FORBIDDEN_AT_K0; return;
            }
            if (!has_p || !(a_sig == QK_SIGMA_S && p_sig == QK_SIGMA_O)) {
                out_verdict[tid] = QK_VERDICT_BLOCK; out_requires_nli[tid] = 1;
                out_reason_mask[tid] = QK_REASON_INVALID_SIGMA_REACT_KAPPA; return;
            }
            if (!(p_fl & QK_NODE_HAS_COLLAPSE)) {
                out_verdict[tid] = QK_VERDICT_BLOCK; out_requires_nli[tid] = 1;
                out_reason_mask[tid] = QK_REASON_REACT_KAPPA_REQUIRES_COLLAPSED_PATIENT; return;
            }
            o_sig = QK_SIGMA_S; d_raw = max(a_d, p_d); has_col = true; req_nli = 1;
            break;
        default:
            out_verdict[tid] = QK_VERDICT_BLOCK; out_requires_nli[tid] = 1;
            out_reason_mask[tid] = QK_REASON_UNKNOWN_OP; return;
    }

    if (rflags & QK_REQ_LAX_SHIFT_CONFLICT) {
        verdict = QK_VERDICT_WARN;
        reasons |= QK_REASON_LAX_SHIFT_DETECTED;
        req_nli = 1;
    }

    ulong o_leaves = node_origin_leaves[ai];
    uchar o_bin[32], c_in[32], c_out[32], rho_out[32];
    for (uint i = 0; i < 32; ++i) {
        o_bin[i] = node_origin_bin[ai * 32u + i];
        c_in[i]  = node_content_bin[ai * 32u + i];
    }
    if (has_p && (p_fl & QK_NODE_ORIGIN_VALID)) {
        uchar p_bin[32];
        for (uint i = 0; i < 32; ++i) p_bin[i] = node_origin_bin[pi * 32u + i];
        for (uint i = 0; i < 32; ++i) o_bin[i] ^= (p_bin[i] + uchar(i));
        qk_msl_mix32(o_bin, o_bin);
        o_leaves += node_origin_leaves[pi];
    }

    uint o_flags = QK_NODE_ACL_VALID | QK_NODE_ORIGIN_VALID;
    if (has_col) o_flags |= QK_NODE_HAS_COLLAPSE;
    if (((a_fl | p_fl) & QK_NODE_HAS_OO_COMP) || op == QK_OP_COMPOSE_OO) o_flags |= QK_NODE_HAS_OO_COMP;
    if (((a_fl | p_fl) & QK_NODE_HAS_SK_COPY) || op == QK_OP_COPY_GEN || op == QK_OP_LIFT_KAPPA_S) o_flags |= QK_NODE_HAS_SK_COPY;
    if (((a_fl | p_fl) & QK_NODE_SHIFTED_KAPPA) || (rflags & (QK_REQ_SHIFTED_APPLIED | QK_REQ_LAX_SHIFT_CONFLICT))) o_flags |= QK_NODE_SHIFTED_KAPPA;

    c_in[0] ^= op;
    qk_msl_mix32(c_in, c_out);

    uchar rho_in[32];
    for (uint i = 0; i < 32; ++i) rho_in[i] = o_bin[i] ^ uchar(o_sig) ^ uchar(o_flags & 0xFFu);
    qk_msl_mix32(rho_in, rho_out);

    out_verdict[tid] = verdict;
    out_requires_nli[tid] = req_nli;
    out_reason_mask[tid] = reasons;
    out_sigma[tid] = o_sig;
    out_d_kappa_raw[tid] = d_raw;
    out_flags[tid] = o_flags;
    out_origin_leaves[tid] = o_leaves;
    for (uint i = 0; i < 32; ++i) {
        out_origin_bin[tid * 32u + i] = o_bin[i];
        out_content_bin[tid * 32u + i] = c_out[i];
        out_rho_k_bin[tid * 32u + i] = rho_out[i];
    }
}
