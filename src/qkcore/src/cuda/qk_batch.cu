#include "qk_kernels.cuh"
#include "qkcore/qkcore.h"
#include "qkcore/qk_cuda.h"

extern __device__ void qk_dev_sha256(const uint8_t *data, size_t len, uint8_t out[32]);

__global__ void qk_validate_transitions_kernel(
    size_t count,
    const int64_t  * __restrict__ req_k_level,
    const uint8_t  * __restrict__ req_op,
    const uint32_t * __restrict__ req_flags,
    const uint32_t * __restrict__ agent_idx,
    const uint32_t * __restrict__ patient_idx,
    size_t node_count,
    const int64_t  * __restrict__ node_k_level,
    const uint8_t  * __restrict__ node_sigma,
    const int64_t  * __restrict__ node_d_kappa_raw,
    const uint32_t * __restrict__ node_flags,
    const uint64_t * __restrict__ node_origin_leaves,
    const uint8_t  * __restrict__ node_origin_bin,
    const uint8_t  * __restrict__ node_content_bin,
    uint8_t  * __restrict__ out_verdict,
    uint8_t  * __restrict__ out_requires_nli,
    uint32_t * __restrict__ out_reason_mask,
    uint8_t  * __restrict__ out_sigma,
    int64_t  * __restrict__ out_d_kappa_raw,
    uint32_t * __restrict__ out_flags,
    uint64_t * __restrict__ out_origin_leaves,
    uint8_t  * __restrict__ out_origin_bin,
    uint8_t  * __restrict__ out_content_bin,
    uint8_t  * __restrict__ out_rho_k_bin
) {
    size_t tid = (size_t)blockIdx.x * blockDim.x + threadIdx.x;
    if (tid >= count) return;

    int64_t k_lvl = req_k_level[tid];
    uint8_t op = req_op[tid];
    uint32_t rflags = req_flags[tid];
    uint32_t ai = agent_idx[tid];
    uint32_t pi = patient_idx[tid];
    bool has_p = (pi != 0xFFFFFFFFu);

    if (k_lvl < 0 || ai >= node_count || (has_p && pi >= node_count)) {
        out_verdict[tid] = QK_VERDICT_BLOCK;
        out_requires_nli[tid] = 1;
        out_reason_mask[tid] = (k_lvl < 0) ? QK_REASON_INVALID_K_LEVEL : QK_REASON_MISSING_NODE_ID;
        return;
    }

    int64_t a_k = node_k_level[ai];
    uint8_t a_sig = node_sigma[ai];
    int64_t a_d = node_d_kappa_raw[ai];
    uint32_t a_fl = node_flags[ai];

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

    uint32_t reasons = 0u;
    uint8_t verdict = QK_VERDICT_ALLOW;
    uint8_t req_nli = 0u;
    uint8_t o_sig = QK_SIGMA_S;
    int64_t d_raw = 0;
    bool has_col = false;
    uint8_t op_tag = op;

    int64_t p_d = has_p ? node_d_kappa_raw[pi] : 0;
    uint32_t p_fl = has_p ? node_flags[pi] : 0u;
    uint8_t p_sig = has_p ? node_sigma[pi] : 0u;

    switch (op) {
        case QK_OP_COPY_GEN:
            if (!has_p || !(a_sig == QK_SIGMA_S && p_sig == QK_SIGMA_S)) {
                out_verdict[tid] = QK_VERDICT_BLOCK; out_requires_nli[tid] = 1;
                out_reason_mask[tid] = QK_REASON_INVALID_SIGMA_COPY_GEN; return;
            }
            o_sig = QK_SIGMA_K; d_raw = qk_max_i64(a_d, p_d);
            has_col = ((a_fl | p_fl) & QK_NODE_HAS_COLLAPSE) != 0;
            req_nli = (qk_min_i64((uint64_t)d_raw, k_lvl) >= 1ull) ? 1u : 0u;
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
            o_sig = QK_SIGMA_S; d_raw = qk_max_i64(a_d, p_d);
            has_col = ((a_fl | p_fl) & QK_NODE_HAS_COLLAPSE) != 0;
            if ((p_fl & QK_NODE_HAS_COLLAPSE) && !(rflags & QK_REQ_HAS_PRIMARY_CITATION)) {
                verdict = QK_VERDICT_WARN;
                reasons |= QK_REASON_COLLAPSED_PATIENT_WITHOUT_PRIMARY_CITATION;
                req_nli = 1u;
            }
            break;
        case QK_OP_OBJECTIFY:
            if (!has_p || !(a_sig == QK_SIGMA_O && p_sig == QK_SIGMA_S)) {
                out_verdict[tid] = QK_VERDICT_BLOCK; out_requires_nli[tid] = 1;
                out_reason_mask[tid] = QK_REASON_INVALID_SIGMA_OBJECTIFY; return;
            }
            o_sig = QK_SIGMA_O; d_raw = qk_max_i64(a_d, p_d);
            has_col = ((a_fl | p_fl) & QK_NODE_HAS_COLLAPSE) != 0;
            req_nli = 1u;
            break;
        case QK_OP_COMPOSE_OO:
            if (!has_p || !(a_sig == QK_SIGMA_O && p_sig == QK_SIGMA_O)) {
                out_verdict[tid] = QK_VERDICT_BLOCK; out_requires_nli[tid] = 1;
                out_reason_mask[tid] = QK_REASON_INVALID_SIGMA_COMPOSE_OO; return;
            }
            o_sig = QK_SIGMA_O; d_raw = qk_max_i64(a_d, p_d);
            has_col = ((a_fl | p_fl) & QK_NODE_HAS_COLLAPSE) != 0;
            verdict = QK_VERDICT_WARN;
            reasons |= QK_REASON_OO_COMPOSITION_DRIFT_RISK;
            req_nli = 1u;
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
            o_sig = QK_SIGMA_S; d_raw = qk_max_i64(a_d, p_d); has_col = true; req_nli = 1u;
            break;
        default:
            out_verdict[tid] = QK_VERDICT_BLOCK; out_requires_nli[tid] = 1;
            out_reason_mask[tid] = QK_REASON_UNKNOWN_OP; return;
    }

    if (rflags & QK_REQ_LAX_SHIFT_CONFLICT) {
        verdict = QK_VERDICT_WARN;
        reasons |= QK_REASON_LAX_SHIFT_DETECTED;
        req_nli = 1u;
    }

    uint8_t orig_buf[25 + 8 + 32 + 8 + 32];
    uint64_t o_leaves = node_origin_leaves[ai];
    uint8_t o_bin[32];
    #pragma unroll
    for (int i = 0; i < 32; ++i) o_bin[i] = node_origin_bin[ai * 32u + i];

    if (has_p && (p_fl & QK_NODE_ORIGIN_VALID)) {
        const char prefix[] = "qk-origin-composite-v1";
        for (int i = 0; i < 23; ++i) orig_buf[i] = (uint8_t)prefix[i];
        qk_store_u64_be(orig_buf + 23, o_leaves);
        for (int i = 0; i < 32; ++i) orig_buf[31 + i] = o_bin[i];
        uint64_t p_leaves = node_origin_leaves[pi];
        qk_store_u64_be(orig_buf + 63, p_leaves);
        for (int i = 0; i < 32; ++i) orig_buf[71 + i] = node_origin_bin[pi * 32u + i];
        qk_dev_sha256(orig_buf, sizeof(orig_buf), o_bin);
        o_leaves += p_leaves;
    }

    uint32_t o_flags = QK_NODE_ACL_VALID | QK_NODE_ORIGIN_VALID;
    if (has_col) o_flags |= QK_NODE_HAS_COLLAPSE;
    if (((a_fl | p_fl) & QK_NODE_HAS_OO_COMP) || op_tag == QK_OP_COMPOSE_OO) o_flags |= QK_NODE_HAS_OO_COMP;
    if (((a_fl | p_fl) & QK_NODE_HAS_SK_COPY) || op_tag == QK_OP_COPY_GEN || op_tag == QK_OP_LIFT_KAPPA_S) o_flags |= QK_NODE_HAS_SK_COPY;
    if (((a_fl | p_fl) & QK_NODE_SHIFTED_KAPPA) || (rflags & (QK_REQ_SHIFTED_APPLIED | QK_REQ_LAX_SHIFT_CONFLICT))) o_flags |= QK_NODE_SHIFTED_KAPPA;

    uint8_t c_msg[34];
    for (int i = 0; i < 32; ++i) c_msg[i] = node_content_bin[ai * 32u + i];
    c_msg[32] = (uint8_t)':';
    c_msg[33] = op_tag;
    uint8_t c_out[32];
    qk_dev_sha256(c_msg, sizeof(c_msg), c_out);

    uint64_t d_eff = qk_min_i64((uint64_t)d_raw, k_lvl);
    uint8_t rho_msg[8 + 1 + 1 + 4 + 8 + 32];
    qk_store_u64_be(rho_msg + 0, (uint64_t)k_lvl);
    rho_msg[8] = o_sig;
    rho_msg[9] = has_col ? 1u : 0u;
    rho_msg[10] = (uint8_t)((o_flags >> 24) & 0xFFu);
    rho_msg[11] = (uint8_t)((o_flags >> 16) & 0xFFu);
    rho_msg[12] = (uint8_t)((o_flags >> 8) & 0xFFu);
    rho_msg[13] = (uint8_t)(o_flags & 0xFFu);
    qk_store_u64_be(rho_msg + 14, d_eff);
    qk_store_u64_be(rho_msg + 22, o_leaves);
    for (int i = 0; i < 32; ++i) rho_msg[30 + i] = o_bin[i];
    uint8_t rho_out[32];
    qk_dev_sha256(rho_msg, sizeof(rho_msg), rho_out);

    out_verdict[tid] = verdict;
    out_requires_nli[tid] = req_nli;
    out_reason_mask[tid] = reasons;
    out_sigma[tid] = o_sig;
    out_d_kappa_raw[tid] = d_raw;
    out_flags[tid] = o_flags;
    out_origin_leaves[tid] = o_leaves;
    for (int i = 0; i < 32; ++i) {
        out_origin_bin[tid * 32u + i] = o_bin[i];
        out_content_bin[tid * 32u + i] = c_out[i];
        out_rho_k_bin[tid * 32u + i] = rho_out[i];
    }
}
