#include "qkcore/qkcore.h"

#include <stdio.h>
#include <string.h>

static const char HEX_LOWER[] = "0123456789abcdef";

static void bytes_to_hex(const uint8_t in[QKCORE_SHA256_BIN_LEN], char out[QKCORE_SHA256_HEX_LEN + 1u]) {
    for (size_t i = 0; i < QKCORE_SHA256_BIN_LEN; ++i) {
        out[i * 2u] = HEX_LOWER[(in[i] >> 4u) & 0x0Fu];
        out[i * 2u + 1u] = HEX_LOWER[in[i] & 0x0Fu];
    }
    out[QKCORE_SHA256_HEX_LEN] = '\0';
}

static int hex_nibble(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return 10 + (c - 'a');
    return -1;
}

static bool hex_to_bytes(const char *hex, uint8_t out[QKCORE_SHA256_BIN_LEN]) {
    if (!qk_is_valid_sha256_hex(hex)) return false;
    for (size_t i = 0; i < QKCORE_SHA256_BIN_LEN; ++i) {
        int hi = hex_nibble(hex[i * 2u]);
        int lo = hex_nibble(hex[i * 2u + 1u]);
        if (hi < 0 || lo < 0) return false;
        out[i] = (uint8_t)((hi << 4) | lo);
    }
    return true;
}

static void write_u64_be(uint8_t dst[8], uint64_t v) {
    for (size_t i = 0; i < 8u; ++i) {
        dst[7u - i] = (uint8_t)(v & 0xFFu);
        v >>= 8u;
    }
}

static bool set_label(qk_label_t *dst, const char *src) {
    if (!src || src[0] == '\0') return false;
    size_t n = strlen(src);
    if (n >= QKCORE_MAX_LABEL_LEN) return false;
    memcpy(dst->data, src, n + 1u);
    dst->len = n;
    return true;
}

static bool copy_id(char dst[QKCORE_MAX_ID_LEN], const char *src) {
    if (!src || src[0] == '\0') return false;
    size_t n = strlen(src);
    if (n >= QKCORE_MAX_ID_LEN) return false;
    memcpy(dst, src, n + 1u);
    return true;
}

static int run_sha256_hex(const qk_core_ctx_t *ctx, const uint8_t *data, size_t len, char out_hex[QKCORE_SHA256_HEX_LEN + 1u]) {
    if (!ctx || !ctx->sha256) return -1;
    uint8_t bin[QKCORE_SHA256_BIN_LEN];
    if (ctx->sha256(data, len, bin, ctx->sha256_ctx) != 0) return -1;
    bytes_to_hex(bin, out_hex);
    return 0;
}

bool qk_is_valid_sha256_hex(const char *s) {
    if (!s) return false;
    size_t len = strlen(s);
    if (len != QKCORE_SHA256_HEX_LEN) return false;
    for (size_t i = 0; i < len; ++i) {
        if (hex_nibble(s[i]) < 0) return false;
    }
    return true;
}

bool qk_origin_eq(const qk_origin_t *a, const qk_origin_t *b) {
    if (!a || !b) return false;
    if (!a->valid || !b->valid) return false;
    return a->leaf_count == b->leaf_count && strcmp(a->digest_hex, b->digest_hex) == 0;
}

int qk_origin_atom(const qk_core_ctx_t *ctx, const char *label, qk_origin_t *out) {
    if (!ctx || !ctx->sha256 || !out || !label || label[0] == '\0') return -1;
    size_t label_len = strlen(label);
    if (label_len >= QKCORE_MAX_LABEL_LEN) return -1;

    static const char prefix[] = "qk-origin-atom-v1";
    size_t prefix_len = sizeof(prefix);
    uint8_t buf[sizeof(prefix) + QKCORE_MAX_LABEL_LEN];
    memcpy(buf, prefix, prefix_len);
    memcpy(buf + prefix_len, label, label_len);

    memset(out, 0, sizeof(*out));
    if (run_sha256_hex(ctx, buf, prefix_len + label_len, out->digest_hex) != 0) return -1;
    out->valid = true;
    out->leaf_count = 1u;
    out->preview_len = 1u;
    memcpy(out->preview[0].data, label, label_len + 1u);
    out->preview[0].len = label_len;
    return 0;
}

int qk_origin_compose(const qk_core_ctx_t *ctx, const qk_origin_t *left, const qk_origin_t *right, qk_origin_t *out) {
    if (!ctx || !ctx->sha256 || !left || !right || !out) return -1;
    if (!left->valid || !right->valid) return -1;
    if (left->leaf_count > UINT64_MAX - right->leaf_count) return -1;

    uint8_t l_bin[QKCORE_SHA256_BIN_LEN];
    uint8_t r_bin[QKCORE_SHA256_BIN_LEN];
    if (!hex_to_bytes(left->digest_hex, l_bin) || !hex_to_bytes(right->digest_hex, r_bin)) return -1;

    static const char prefix[] = "qk-origin-composite-v1";
    size_t prefix_len = sizeof(prefix);
    uint8_t payload[sizeof(prefix) + 8u + QKCORE_SHA256_BIN_LEN + 8u + QKCORE_SHA256_BIN_LEN];
    size_t off = 0;

    memcpy(payload + off, prefix, prefix_len);
    off += prefix_len;
    write_u64_be(payload + off, left->leaf_count);
    off += 8u;
    memcpy(payload + off, l_bin, QKCORE_SHA256_BIN_LEN);
    off += QKCORE_SHA256_BIN_LEN;
    write_u64_be(payload + off, right->leaf_count);
    off += 8u;
    memcpy(payload + off, r_bin, QKCORE_SHA256_BIN_LEN);
    off += QKCORE_SHA256_BIN_LEN;

    memset(out, 0, sizeof(*out));
    if (run_sha256_hex(ctx, payload, off, out->digest_hex) != 0) return -1;
    out->valid = true;
    out->leaf_count = left->leaf_count + right->leaf_count;

    size_t p_off = 0;
    for (size_t i = 0; i < left->preview_len && p_off < QKCORE_ORIGIN_PREVIEW_LIMIT; ++i) {
        out->preview[p_off++] = left->preview[i];
    }
    for (size_t i = 0; i < right->preview_len && p_off < QKCORE_ORIGIN_PREVIEW_LIMIT; ++i) {
        out->preview[p_off++] = right->preview[i];
    }
    out->preview_len = p_off;
    return 0;
}

static size_t append_str(char *buf, size_t cap, size_t off, const char *s) {
    size_t n = strlen(s);
    if (off + n >= cap) return cap;
    memcpy(buf + off, s, n);
    off += n;
    buf[off] = '\0';
    return off;
}

int qk_compute_rho_k_hash(const qk_core_ctx_t *ctx, const qk_provenance_node_t *node, char out_hex[QKCORE_SHA256_HEX_LEN + 1u]) {
    if (!ctx || !ctx->sha256 || !node || !out_hex) return -1;

    int64_t d_eff = node->invariant.d_kappa_raw < node->k_level ? node->invariant.d_kappa_raw : node->k_level;
    const qk_origin_t *orig = node->invariant.nf.origin_pol.valid ? &node->invariant.nf.origin_pol : NULL;

    char canon[4096];
    size_t off = 0;
    int written = snprintf(
        canon, sizeof(canon),
        "{\"d_kappa_eff\":%lld,\"has_collapse\":%s,\"k_level\":%lld,\"last_pol\":",
        (long long)d_eff,
        node->invariant.has_collapse ? "true" : "false",
        (long long)node->k_level
    );
    if (written < 0 || (size_t)written >= sizeof(canon)) return -1;
    off = (size_t)written;

    if (node->invariant.nf.has_last_pol) {
        off = append_str(canon, sizeof(canon), off, "\"");
        off = append_str(canon, sizeof(canon), off, node->invariant.nf.last_pol.data);
        off = append_str(canon, sizeof(canon), off, "\"");
    } else {
        off = append_str(canon, sizeof(canon), off, "null");
    }

    off = append_str(canon, sizeof(canon), off, ",\"mid_flags\":{\"has_oo_comp\":");
    off = append_str(canon, sizeof(canon), off, node->invariant.nf.mid_flags.has_oo_comp ? "true" : "false");
    off = append_str(canon, sizeof(canon), off, ",\"has_sk_copy\":");
    off = append_str(canon, sizeof(canon), off, node->invariant.nf.mid_flags.has_sk_copy ? "true" : "false");
    off = append_str(canon, sizeof(canon), off, ",\"shifted_kappa\":");
    off = append_str(canon, sizeof(canon), off, node->invariant.nf.mid_flags.shifted_kappa ? "true" : "false");
    off = append_str(canon, sizeof(canon), off, "},\"origin\":");

    if (orig) {
        char tail[512];
        int w2 = snprintf(
            tail, sizeof(tail),
            "{\"digest\":\"%s\",\"leaf_count\":%llu}",
            orig->digest_hex, (unsigned long long)orig->leaf_count
        );
        if (w2 < 0) return -1;
        off = append_str(canon, sizeof(canon), off, tail);
    } else {
        off = append_str(canon, sizeof(canon), off, "null");
    }

    char sigma_buf[64];
    snprintf(sigma_buf, sizeof(sigma_buf), ",\"sigma\":\"%s\"}", qk_sigma_name(node->sigma));
    off = append_str(canon, sizeof(canon), off, sigma_buf);
    if (off >= sizeof(canon) - 1u) return -1;

    return run_sha256_hex(ctx, (const uint8_t *)canon, off, out_hex);
}

static bool validate_sources(const qk_provenance_node_t *node, bool require_non_empty) {
    if (require_non_empty && node->source_count == 0) return false;
    if (node->source_count > QKCORE_MAX_SOURCES) return false;
    for (size_t i = 0; i < node->source_count; ++i) {
        if (node->source_ids[i].len == 0 || node->source_ids[i].data[0] == '\0') return false;
    }
    return true;
}

static qk_mid_flags_t merge_mid_flags(
    qk_mid_flags_t a,
    const qk_mid_flags_t *p,
    qk_op_t op,
    bool shifted_applied
) {
    qk_mid_flags_t pf = p ? *p : (qk_mid_flags_t){0};
    qk_mid_flags_t out = {
        .has_oo_comp = a.has_oo_comp || pf.has_oo_comp || (op == QK_OP_COMPOSE_OO),
        .has_sk_copy = a.has_sk_copy || pf.has_sk_copy || (op == QK_OP_COPY_GEN || op == QK_OP_LIFT_KAPPA_S),
        .shifted_kappa = a.shifted_kappa || pf.shifted_kappa || shifted_applied
    };
    return out;
}

/* A source ID with the "subject:" prefix names a Subject, not a document. */
static bool is_subject(const qk_label_t *id) {
    return strncmp(id->data, "subject:", 8) == 0;
}

static bool has_document_source(const qk_provenance_node_t *node) {
    for (size_t i = 0; i < node->source_count; ++i) {
        if (!is_subject(&node->source_ids[i])) return true;
    }
    return false;
}

static bool subjects_conflict(const qk_provenance_node_t *a, const qk_provenance_node_t *p) {
    const qk_provenance_node_t *nodes[2] = {a, p};
    const char *seen = NULL;
    for (size_t n = 0; n < 2; ++n) {
        if (!nodes[n]) continue;
        for (size_t i = 0; i < nodes[n]->source_count && i < QKCORE_MAX_SOURCES; ++i) {
            const qk_label_t *id = &nodes[n]->source_ids[i];
            if (!is_subject(id)) continue;
            if (seen && strcmp(seen, id->data) != 0) return true;
            seen = id->data;
        }
    }
    return false;
}

static void make_block(qk_gate_decision_t *out, uint32_t mask) {
    memset(out, 0, sizeof(*out));
    out->verdict = QK_VERDICT_BLOCK;
    out->requires_nli_check = true;
    out->reason_mask = mask;
    out->has_output_node = false;
}

void qk_validate_and_apply_transition(
    const qk_core_ctx_t *ctx,
    const qk_transition_request_t *req,
    const char *output_node_id,
    qk_gate_decision_t *out
) {
    if (!ctx || !ctx->sha256 || !req || !req->agent || !out) {
        if (out) make_block(out, QK_REASON_HASH_BACKEND_ERROR);
        return;
    }

    const qk_provenance_node_t *a = req->agent;
    const qk_provenance_node_t *p = req->patient;

    if (req->k_level < 0) { make_block(out, QK_REASON_INVALID_K_LEVEL); return; }
    if (strcmp(a->trace_id, req->trace_id) != 0 || (p && strcmp(p->trace_id, req->trace_id) != 0)) {
        make_block(out, QK_REASON_TRACE_ID_MISMATCH); return;
    }
    if (a->node_id[0] == '\0' || (p && p->node_id[0] == '\0') || !output_node_id || output_node_id[0] == '\0') {
        make_block(out, QK_REASON_MISSING_NODE_ID); return;
    }
    if (a->k_level != req->k_level || (p && p->k_level != req->k_level)) {
        make_block(out, QK_REASON_K_LEVEL_MISMATCH); return;
    }
    if (!qk_is_valid_sha256_hex(a->content_sha256) || (p && !qk_is_valid_sha256_hex(p->content_sha256))) {
        make_block(out, QK_REASON_INVALID_CONTENT_SHA256); return;
    }
    if (!validate_sources(a, true) || !has_document_source(a) || (p && !validate_sources(p, false))) {
        make_block(out, QK_REASON_MISSING_OR_INVALID_SOURCE_IDS); return;
    }
    if (!a->acl_valid || (p && !p->acl_valid)) {
        make_block(out, QK_REASON_ACL_INVALID); return;
    }
    if (a->invariant.d_kappa_raw < 0 || (p && p->invariant.d_kappa_raw < 0)) {
        make_block(out, QK_REASON_INVALID_COLLAPSE_DEPTH); return;
    }

    uint32_t reasons = QK_REASON_NONE;
    qk_verdict_t verdict = QK_VERDICT_ALLOW;
    bool requires_nli = false;

    qk_sigma_t out_sigma = QK_SIGMA_S;
    const char *pol_label = "";
    int64_t d_raw = 0;
    if ((req->op == QK_OP_COLLAPSE_K || req->op == QK_OP_LIFT_KAPPA_S) &&
        a->invariant.d_kappa_raw == INT64_MAX) {
        make_block(out, QK_REASON_INVALID_COLLAPSE_DEPTH); return;
    }
    bool has_collapse = false;

    if (req->has_depth_threshold) {
        if (req->depth_threshold < 0) {
            make_block(out, QK_REASON_INVALID_DEPTH_THRESHOLD); return;
        }
        /* Above k, equivalent states could get different decisions. */
        if (req->depth_threshold > req->k_level) {
            make_block(out, QK_REASON_DEPTH_THRESHOLD_ABOVE_K); return;
        }
    }

    if ((req->op == QK_OP_COLLAPSE_K || req->op == QK_OP_LIFT_KAPPA_S) && p) {
        make_block(out, QK_REASON_UNEXPECTED_PATIENT); return;
    }

    switch (req->op) {
        case QK_OP_COPY_GEN:
            if (!p || !(a->sigma == QK_SIGMA_S && p->sigma == QK_SIGMA_S)) {
                make_block(out, QK_REASON_INVALID_SIGMA_COPY_GEN); return;
            }
            out_sigma = QK_SIGMA_K;
            pol_label = "S->K";
            d_raw = a->invariant.d_kappa_raw > p->invariant.d_kappa_raw ? a->invariant.d_kappa_raw : p->invariant.d_kappa_raw;
            has_collapse = a->invariant.has_collapse || p->invariant.has_collapse;
            requires_nli = (d_raw < req->k_level ? d_raw : req->k_level) >= 1;
            break;

        case QK_OP_COLLAPSE_K:
            if (a->sigma != QK_SIGMA_K) {
                make_block(out, QK_REASON_INVALID_SIGMA_COLLAPSE_K); return;
            }
            out_sigma = QK_SIGMA_O;
            pol_label = "KAPPA";
            d_raw = a->invariant.d_kappa_raw + 1;
            has_collapse = true;
            break;

        case QK_OP_LIFT_KAPPA_S:
            if (a->sigma != QK_SIGMA_S) {
                make_block(out, QK_REASON_INVALID_SIGMA_LIFT_KAPPA_S); return;
            }
            if (!(a->invariant.nf.mid_flags.has_sk_copy || req->lift_explicit)) {
                make_block(out, QK_REASON_ILLEGAL_LIFT_KAPPA_S_NO_COPY_OR_EXPLICIT); return;
            }
            out_sigma = QK_SIGMA_O;
            pol_label = "LIFT_KAPPA_S";
            d_raw = a->invariant.d_kappa_raw + 1;
            has_collapse = true;
            if (!a->invariant.nf.mid_flags.has_sk_copy && req->lift_explicit) {
                verdict = QK_VERDICT_WARN;
                reasons |= QK_REASON_EXPLICIT_LIFT_WITHOUT_SK_COPY;
            }
            break;

        case QK_OP_SUBJECTIVIZE:
            if (!p || !(a->sigma == QK_SIGMA_S && p->sigma == QK_SIGMA_O)) {
                make_block(out, QK_REASON_INVALID_SIGMA_SUBJECTIVIZE); return;
            }
            out_sigma = QK_SIGMA_S;
            pol_label = "S->O";
            d_raw = a->invariant.d_kappa_raw > p->invariant.d_kappa_raw ? a->invariant.d_kappa_raw : p->invariant.d_kappa_raw;
            has_collapse = a->invariant.has_collapse || p->invariant.has_collapse;
            if (p->invariant.has_collapse && !req->has_primary_citation) {
                verdict = QK_VERDICT_WARN;
                reasons |= QK_REASON_COLLAPSED_PATIENT_WITHOUT_PRIMARY_CITATION;
                requires_nli = true;
            }
            break;

        case QK_OP_OBJECTIFY:
            if (!p || !(a->sigma == QK_SIGMA_O && p->sigma == QK_SIGMA_S)) {
                make_block(out, QK_REASON_INVALID_SIGMA_OBJECTIFY); return;
            }
            out_sigma = QK_SIGMA_O;
            pol_label = "O->S";
            d_raw = a->invariant.d_kappa_raw > p->invariant.d_kappa_raw ? a->invariant.d_kappa_raw : p->invariant.d_kappa_raw;
            has_collapse = a->invariant.has_collapse || p->invariant.has_collapse;
            requires_nli = true;
            break;

        case QK_OP_COMPOSE_OO:
            if (!p || !(a->sigma == QK_SIGMA_O && p->sigma == QK_SIGMA_O)) {
                make_block(out, QK_REASON_INVALID_SIGMA_COMPOSE_OO); return;
            }
            out_sigma = QK_SIGMA_O;
            pol_label = "O->O";
            d_raw = a->invariant.d_kappa_raw > p->invariant.d_kappa_raw ? a->invariant.d_kappa_raw : p->invariant.d_kappa_raw;
            has_collapse = a->invariant.has_collapse || p->invariant.has_collapse;
            verdict = QK_VERDICT_WARN;
            reasons |= QK_REASON_OO_COMPOSITION_DRIFT_RISK;
            requires_nli = true;
            break;

        case QK_OP_REACT_KAPPA:
            if (req->k_level == 0) {
                make_block(out, QK_REASON_REACT_KAPPA_FORBIDDEN_AT_K0); return;
            }
            if (!p || !(a->sigma == QK_SIGMA_S && p->sigma == QK_SIGMA_O)) {
                make_block(out, QK_REASON_INVALID_SIGMA_REACT_KAPPA); return;
            }
            if (!p->invariant.has_collapse) {
                make_block(out, QK_REASON_REACT_KAPPA_REQUIRES_COLLAPSED_PATIENT); return;
            }
            out_sigma = QK_SIGMA_S;
            pol_label = "REACT_KAPPA";
            d_raw = a->invariant.d_kappa_raw > p->invariant.d_kappa_raw ? a->invariant.d_kappa_raw : p->invariant.d_kappa_raw;
            has_collapse = true;
            requires_nli = true;
            break;

        default:
            make_block(out, QK_REASON_UNKNOWN_OP); return;
    }

    if (req->lax_shift_conflict) {
        verdict = QK_VERDICT_WARN;
        reasons |= QK_REASON_LAX_SHIFT_DETECTED;
        requires_nli = true;
    }

    if (req->has_depth_threshold &&
        (a->invariant.d_kappa_raw >= req->depth_threshold ||
         (p && p->invariant.d_kappa_raw >= req->depth_threshold))) {
        verdict = QK_VERDICT_WARN;
        reasons |= QK_REASON_DEPTH_THRESHOLD_REACHED;
        requires_nli = true;
    }

    if (subjects_conflict(a, p)) {
        make_block(out, QK_REASON_SUBJECT_CONFLICT); return;
    }

    qk_origin_t a_origin = a->invariant.nf.origin_pol;
    if (!a_origin.valid) {
        if (qk_origin_atom(ctx, pol_label, &a_origin) != 0) {
            make_block(out, QK_REASON_HASH_BACKEND_ERROR); return;
        }
    }

    qk_origin_t origin = a_origin;
    if (p && p->invariant.nf.origin_pol.valid) {
        if (qk_origin_compose(ctx, &a_origin, &p->invariant.nf.origin_pol, &origin) != 0) {
            make_block(out, QK_REASON_ORIGIN_OVERFLOW); return;
        }
    }

    qk_mid_flags_t mid_flags = merge_mid_flags(
        a->invariant.nf.mid_flags,
        p ? &p->invariant.nf.mid_flags : NULL,
        req->op,
        req->shifted_applied || req->lax_shift_conflict
    );

    qk_provenance_node_t out_node;
    memset(&out_node, 0, sizeof(out_node));
    if (!copy_id(out_node.node_id, output_node_id) || !copy_id(out_node.trace_id, req->trace_id)) {
        make_block(out, QK_REASON_MISSING_NODE_ID); return;
    }
    out_node.k_level = req->k_level;
    out_node.sigma = out_sigma;
    out_node.invariant.has_collapse = has_collapse;
    out_node.invariant.d_kappa_raw = d_raw;
    out_node.invariant.nf.origin_pol = origin;
    out_node.invariant.nf.mid_flags = mid_flags;
    out_node.invariant.nf.has_last_pol = set_label(&out_node.invariant.nf.last_pol, pol_label);
    out_node.acl_valid = a->acl_valid && (p ? p->acl_valid : true);

    size_t s_cnt = 0;
    for (size_t i = 0; i < a->source_count && s_cnt < QKCORE_MAX_SOURCES; ++i) {
        bool dup = false;
        for (size_t j = 0; j < s_cnt; ++j) {
            if (strcmp(out_node.source_ids[j].data, a->source_ids[i].data) == 0) { dup = true; break; }
        }
        if (!dup) out_node.source_ids[s_cnt++] = a->source_ids[i];
    }
    if (p) {
        for (size_t i = 0; i < p->source_count && s_cnt < QKCORE_MAX_SOURCES; ++i) {
            bool dup = false;
            for (size_t j = 0; j < s_cnt; ++j) {
                if (strcmp(out_node.source_ids[j].data, p->source_ids[i].data) == 0) { dup = true; break; }
            }
            if (!dup) out_node.source_ids[s_cnt++] = p->source_ids[i];
        }
    }
    out_node.source_count = s_cnt;

    /* Binary operations commit to both contents; unary hashes are unchanged. */
    char c_payload[2u * QKCORE_SHA256_HEX_LEN + 34u];
    int cw = snprintf(c_payload, sizeof(c_payload), "%s:%s%s%s", a->content_sha256, qk_op_name(req->op),
                      p ? ":" : "", p ? p->content_sha256 : "");
    if (cw < 0 || (size_t)cw >= sizeof(c_payload) ||
        run_sha256_hex(ctx, (const uint8_t *)c_payload, (size_t)cw, out_node.content_sha256) != 0) {
        make_block(out, QK_REASON_HASH_BACKEND_ERROR); return;
    }

    char rho_hex[QKCORE_SHA256_HEX_LEN + 1u];
    if (qk_compute_rho_k_hash(ctx, &out_node, rho_hex) != 0) {
        make_block(out, QK_REASON_HASH_BACKEND_ERROR); return;
    }

    out->verdict = verdict;
    out->requires_nli_check = requires_nli;
    out->reason_mask = reasons;
    out->has_output_node = true;
    out->output_node = out_node;
    memcpy(out->computed_rho_k_hash, rho_hex, sizeof(rho_hex));
}

const char *qk_op_name(qk_op_t op) {
    switch (op) {
        case QK_OP_COPY_GEN:     return "COPY_GEN";
        case QK_OP_COLLAPSE_K:   return "COLLAPSE_K";
        case QK_OP_LIFT_KAPPA_S: return "LIFT_KAPPA_S";
        case QK_OP_SUBJECTIVIZE: return "SUBJECTIVIZE";
        case QK_OP_OBJECTIFY:    return "OBJECTIFY";
        case QK_OP_COMPOSE_OO:   return "COMPOSE_OO";
        case QK_OP_REACT_KAPPA:  return "REACT_KAPPA";
        default:                 return "UNKNOWN_OP";
    }
}

const char *qk_sigma_name(qk_sigma_t sigma) {
    switch (sigma) {
        case QK_SIGMA_S: return "S";
        case QK_SIGMA_K: return "K";
        case QK_SIGMA_O: return "O";
        default:         return "?";
    }
}

const char *qk_verdict_name(qk_verdict_t verdict) {
    switch (verdict) {
        case QK_VERDICT_ALLOW: return "allow";
        case QK_VERDICT_WARN:  return "warn";
        case QK_VERDICT_BLOCK: return "block";
        default:               return "unknown";
    }
}
