#ifndef QK_CUDA_H
#define QK_CUDA_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    size_t count;

    const int64_t  *req_k_level;
    const uint8_t  *req_op;
    const uint32_t *req_flags;
    const uint32_t *agent_idx;
    const uint32_t *patient_idx;

    size_t node_count;
    const int64_t  *node_k_level;
    const uint8_t  *node_sigma;
    const int64_t  *node_d_kappa_raw;
    const uint32_t *node_flags;
    const uint64_t *node_origin_leaves;
    const uint8_t  *node_origin_bin;
    const uint8_t  *node_content_bin;

    uint8_t  *out_verdict;
    uint8_t  *out_requires_nli;
    uint32_t *out_reason_mask;
    uint8_t  *out_sigma;
    int64_t  *out_d_kappa_raw;
    uint32_t *out_flags;
    uint64_t *out_origin_leaves;
    uint8_t  *out_origin_bin;
    uint8_t  *out_content_bin;
    uint8_t  *out_rho_k_bin;
} qk_cuda_batch_t;

typedef struct qk_cuda_ctx qk_cuda_ctx_t;

int  qk_cuda_ctx_create(qk_cuda_ctx_t **out_ctx, int device_id, size_t max_batch);
void qk_cuda_ctx_destroy(qk_cuda_ctx_t *ctx);

int  qk_cuda_validate_batch_async(
    qk_cuda_ctx_t *ctx,
    const qk_cuda_batch_t *batch,
    void *stream_ptr
);

int  qk_cuda_ctx_synchronize(qk_cuda_ctx_t *ctx);

#ifdef __cplusplus
}
#endif

#endif /* QK_CUDA_H */
