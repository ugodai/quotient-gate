#ifndef QK_METAL_H
#define QK_METAL_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct qk_metal_ctx qk_metal_ctx_t;
typedef struct qk_metal_buf qk_metal_buf_t;
typedef struct qk_metal_job qk_metal_job_t;

typedef void (*qk_metal_complete_fn)(int status, void *user_data);

void *qk_metal_host_alloc_aligned(size_t bytes);
void  qk_metal_host_free_aligned(void *ptr);

int  qk_metal_ctx_create(qk_metal_ctx_t **out_ctx, const char *library_path);
void qk_metal_ctx_destroy(qk_metal_ctx_t *ctx);

int         qk_metal_buf_alloc(qk_metal_ctx_t *ctx, size_t bytes, qk_metal_buf_t **out_buf);
int         qk_metal_buf_wrap_shared(
    qk_metal_ctx_t *ctx,
    void *ptr,
    size_t bytes,
    int allow_copy_fallback,
    qk_metal_buf_t **out_buf
);
void        qk_metal_buf_destroy(qk_metal_buf_t *buf);
void       *qk_metal_buf_contents(qk_metal_buf_t *buf);
size_t      qk_metal_buf_size(const qk_metal_buf_t *buf);

typedef struct qk_metal_batch {
    size_t count;
    size_t node_count;

    const qk_metal_buf_t *req_k_level;
    const qk_metal_buf_t *req_op;
    const qk_metal_buf_t *req_flags;
    const qk_metal_buf_t *agent_idx;
    const qk_metal_buf_t *patient_idx;

    const qk_metal_buf_t *node_k_level;
    const qk_metal_buf_t *node_sigma;
    const qk_metal_buf_t *node_d_kappa_raw;
    const qk_metal_buf_t *node_flags;
    const qk_metal_buf_t *node_origin_leaves;
    const qk_metal_buf_t *node_origin_bin;
    const qk_metal_buf_t *node_content_bin;

    qk_metal_buf_t *out_verdict;
    qk_metal_buf_t *out_requires_nli;
    qk_metal_buf_t *out_reason_mask;
    qk_metal_buf_t *out_sigma;
    qk_metal_buf_t *out_d_kappa_raw;
    qk_metal_buf_t *out_flags;
    qk_metal_buf_t *out_origin_leaves;
    qk_metal_buf_t *out_origin_bin;
    qk_metal_buf_t *out_content_bin;
    qk_metal_buf_t *out_rho_k_bin;
} qk_metal_batch_t;

int  qk_metal_validate_batch_async(
    qk_metal_ctx_t *ctx,
    const qk_metal_batch_t *batch,
    qk_metal_complete_fn callback,
    void *user_data,
    qk_metal_job_t **out_job
);

int  qk_metal_job_wait(qk_metal_job_t *job);
void qk_metal_job_release(qk_metal_job_t *job);
int  qk_metal_validate_batch_sync(qk_metal_ctx_t *ctx, const qk_metal_batch_t *batch);

#ifdef __cplusplus
}
#endif

#endif /* QK_METAL_H */
