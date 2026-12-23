#ifndef QKCORE_H
#define QKCORE_H

#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

#define QKCORE_SHA256_HEX_LEN 64u
#define QKCORE_SHA256_BIN_LEN 32u
#define QKCORE_ORIGIN_PREVIEW_LIMIT 4u
#define QKCORE_MAX_LABEL_LEN 128u
#define QKCORE_MAX_ID_LEN 128u
#define QKCORE_MAX_SOURCES 64u

typedef enum {
    QK_SIGMA_S = 0,
    QK_SIGMA_K = 1,
    QK_SIGMA_O = 2
} qk_sigma_t;

typedef enum {
    QK_OP_COPY_GEN = 0,
    QK_OP_COLLAPSE_K = 1,
    QK_OP_LIFT_KAPPA_S = 2,
    QK_OP_SUBJECTIVIZE = 3,
    QK_OP_OBJECTIFY = 4,
    QK_OP_COMPOSE_OO = 5,
    QK_OP_REACT_KAPPA = 6,
    QK_OP_UNKNOWN = 255
} qk_op_t;

typedef enum {
    QK_VERDICT_ALLOW = 0,
    QK_VERDICT_WARN = 1,
    QK_VERDICT_BLOCK = 2
} qk_verdict_t;

typedef enum {
    QK_REASON_NONE = 0u,
    QK_REASON_INVALID_K_LEVEL = 1u << 0,
    QK_REASON_TRACE_ID_MISMATCH = 1u << 1,
    QK_REASON_MISSING_NODE_ID = 1u << 2,
    QK_REASON_K_LEVEL_MISMATCH = 1u << 3,
    QK_REASON_INVALID_CONTENT_SHA256 = 1u << 4,
    QK_REASON_MISSING_OR_INVALID_SOURCE_IDS = 1u << 5,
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
    /* bit 21 is reserved */
    QK_REASON_LAX_SHIFT_DETECTED = 1u << 22,
    QK_REASON_UNKNOWN_OP = 1u << 23,
    QK_REASON_ORIGIN_OVERFLOW = 1u << 24,
    QK_REASON_HASH_BACKEND_ERROR = 1u << 25,
    QK_REASON_SUBJECT_CONFLICT = 1u << 26,
    QK_REASON_UNEXPECTED_PATIENT = 1u << 27,
    QK_REASON_DEPTH_THRESHOLD_REACHED = 1u << 28,
    QK_REASON_INVALID_DEPTH_THRESHOLD = 1u << 29,
    QK_REASON_DEPTH_THRESHOLD_ABOVE_K = 1u << 30
} qk_reason_mask_t;

typedef struct {
    char data[QKCORE_MAX_LABEL_LEN];
    size_t len;
} qk_label_t;

typedef struct {
    bool has_oo_comp;
    bool has_sk_copy;
    bool shifted_kappa;
} qk_mid_flags_t;

typedef struct {
    bool valid;
    char digest_hex[QKCORE_SHA256_HEX_LEN + 1u];
    uint64_t leaf_count;
    size_t preview_len;
    qk_label_t preview[QKCORE_ORIGIN_PREVIEW_LIMIT];
} qk_origin_t;

typedef struct {
    qk_origin_t origin_pol;
    qk_mid_flags_t mid_flags;
    qk_label_t last_pol;
    bool has_last_pol;
} qk_normal_form_t;

typedef struct {
    bool has_collapse;
    int64_t d_kappa_raw;
    qk_normal_form_t nf;
} qk_invariant_t;

typedef struct {
    char node_id[QKCORE_MAX_ID_LEN];
    char trace_id[QKCORE_MAX_ID_LEN];
    int64_t k_level;
    qk_sigma_t sigma;
    qk_invariant_t invariant;
    char content_sha256[QKCORE_SHA256_HEX_LEN + 1u];
    size_t source_count;
    qk_label_t source_ids[QKCORE_MAX_SOURCES];
    bool acl_valid;
} qk_provenance_node_t;

typedef struct {
    char trace_id[QKCORE_MAX_ID_LEN];
    int64_t k_level;
    qk_op_t op;
    const qk_provenance_node_t *agent;
    const qk_provenance_node_t *patient;
    bool lift_explicit;
    bool shifted_applied;
    bool has_primary_citation;
    bool lax_shift_conflict;
    bool has_depth_threshold;
    int64_t depth_threshold;
} qk_transition_request_t;

typedef struct {
    qk_verdict_t verdict;
    bool requires_nli_check;
    uint32_t reason_mask;
    bool has_output_node;
    qk_provenance_node_t output_node;
    char computed_rho_k_hash[QKCORE_SHA256_HEX_LEN + 1u];
} qk_gate_decision_t;

typedef int (*qk_sha256_fn)(const uint8_t *data, size_t len, uint8_t out_bin[QKCORE_SHA256_BIN_LEN], void *ctx);

typedef struct {
    qk_sha256_fn sha256;
    void *sha256_ctx;
} qk_core_ctx_t;

bool qk_is_valid_sha256_hex(const char *s);
bool qk_origin_eq(const qk_origin_t *a, const qk_origin_t *b);

int qk_origin_atom(const qk_core_ctx_t *ctx, const char *label, qk_origin_t *out);
int qk_origin_compose(const qk_core_ctx_t *ctx, const qk_origin_t *left, const qk_origin_t *right, qk_origin_t *out);

int qk_compute_rho_k_hash(const qk_core_ctx_t *ctx, const qk_provenance_node_t *node, char out_hex[QKCORE_SHA256_HEX_LEN + 1u]);

void qk_validate_and_apply_transition(
    const qk_core_ctx_t *ctx,
    const qk_transition_request_t *req,
    const char *output_node_id,
    qk_gate_decision_t *out
);

const char *qk_op_name(qk_op_t op);
const char *qk_sigma_name(qk_sigma_t sigma);
const char *qk_verdict_name(qk_verdict_t verdict);

#ifdef __cplusplus
}
#endif

#endif /* QKCORE_H */
