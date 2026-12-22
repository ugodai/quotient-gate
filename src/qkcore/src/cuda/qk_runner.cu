#include "qkcore/qk_cuda.h"

#include <cuda_runtime.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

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
);

struct qk_cuda_ctx {
    int device_id;
    size_t max_batch;
    cudaStream_t stream;
    int owns_stream;
    cudaMemPool_t mem_pool;
    int owns_pool;

    size_t cap_req;
    int64_t  *d_req_k_level;
    uint8_t  *d_req_op;
    uint32_t *d_req_flags;
    uint32_t *d_agent_idx;
    uint32_t *d_patient_idx;

    size_t cap_nodes;
    int64_t  *d_node_k_level;
    uint8_t  *d_node_sigma;
    int64_t  *d_node_d_kappa_raw;
    uint32_t *d_node_flags;
    uint64_t *d_node_origin_leaves;
    uint8_t  *d_node_origin_bin;
    uint8_t  *d_node_content_bin;

    uint8_t  *d_out_verdict;
    uint8_t  *d_out_requires_nli;
    uint32_t *d_out_reason_mask;
    uint8_t  *d_out_sigma;
    int64_t  *d_out_d_kappa_raw;
    uint32_t *d_out_flags;
    uint64_t *d_out_origin_leaves;
    uint8_t  *d_out_origin_bin;
    uint8_t  *d_out_content_bin;
    uint8_t  *d_out_rho_k_bin;
};

static int ensure_async_capacity_on_stream(qk_cuda_ctx_t *ctx, cudaStream_t stream, size_t req_count, size_t node_count) {
    cudaError_t err = cudaSuccess;

    if (req_count > ctx->cap_req) {
        if (ctx->cap_req > 0) {
            cudaFreeAsync(ctx->d_req_k_level, stream);
            cudaFreeAsync(ctx->d_req_op, stream);
            cudaFreeAsync(ctx->d_req_flags, stream);
            cudaFreeAsync(ctx->d_agent_idx, stream);
            cudaFreeAsync(ctx->d_patient_idx, stream);
            cudaFreeAsync(ctx->d_out_verdict, stream);
            cudaFreeAsync(ctx->d_out_requires_nli, stream);
            cudaFreeAsync(ctx->d_out_reason_mask, stream);
            cudaFreeAsync(ctx->d_out_sigma, stream);
            cudaFreeAsync(ctx->d_out_d_kappa_raw, stream);
            cudaFreeAsync(ctx->d_out_flags, stream);
            cudaFreeAsync(ctx->d_out_origin_leaves, stream);
            cudaFreeAsync(ctx->d_out_origin_bin, stream);
            cudaFreeAsync(ctx->d_out_content_bin, stream);
            cudaFreeAsync(ctx->d_out_rho_k_bin, stream);
        }

        size_t n = req_count;
        err = cudaMallocAsync(&ctx->d_req_k_level, n * sizeof(int64_t), stream);
        if (err != cudaSuccess) return -10;
        err = cudaMallocAsync(&ctx->d_req_op, n * sizeof(uint8_t), stream);
        if (err != cudaSuccess) return -10;
        err = cudaMallocAsync(&ctx->d_req_flags, n * sizeof(uint32_t), stream);
        if (err != cudaSuccess) return -10;
        err = cudaMallocAsync(&ctx->d_agent_idx, n * sizeof(uint32_t), stream);
        if (err != cudaSuccess) return -10;
        err = cudaMallocAsync(&ctx->d_patient_idx, n * sizeof(uint32_t), stream);
        if (err != cudaSuccess) return -10;

        err = cudaMallocAsync(&ctx->d_out_verdict, n * sizeof(uint8_t), stream);
        if (err != cudaSuccess) return -11;
        err = cudaMallocAsync(&ctx->d_out_requires_nli, n * sizeof(uint8_t), stream);
        if (err != cudaSuccess) return -11;
        err = cudaMallocAsync(&ctx->d_out_reason_mask, n * sizeof(uint32_t), stream);
        if (err != cudaSuccess) return -11;
        err = cudaMallocAsync(&ctx->d_out_sigma, n * sizeof(uint8_t), stream);
        if (err != cudaSuccess) return -11;
        err = cudaMallocAsync(&ctx->d_out_d_kappa_raw, n * sizeof(int64_t), stream);
        if (err != cudaSuccess) return -11;
        err = cudaMallocAsync(&ctx->d_out_flags, n * sizeof(uint32_t), stream);
        if (err != cudaSuccess) return -11;
        err = cudaMallocAsync(&ctx->d_out_origin_leaves, n * sizeof(uint64_t), stream);
        if (err != cudaSuccess) return -11;
        err = cudaMallocAsync(&ctx->d_out_origin_bin, n * 32u, stream);
        if (err != cudaSuccess) return -11;
        err = cudaMallocAsync(&ctx->d_out_content_bin, n * 32u, stream);
        if (err != cudaSuccess) return -11;
        err = cudaMallocAsync(&ctx->d_out_rho_k_bin, n * 32u, stream);
        if (err != cudaSuccess) return -11;

        ctx->cap_req = n;
    }

    if (node_count > ctx->cap_nodes) {
        if (ctx->cap_nodes > 0) {
            cudaFreeAsync(ctx->d_node_k_level, stream);
            cudaFreeAsync(ctx->d_node_sigma, stream);
            cudaFreeAsync(ctx->d_node_d_kappa_raw, stream);
            cudaFreeAsync(ctx->d_node_flags, stream);
            cudaFreeAsync(ctx->d_node_origin_leaves, stream);
            cudaFreeAsync(ctx->d_node_origin_bin, stream);
            cudaFreeAsync(ctx->d_node_content_bin, stream);
        }

        size_t nc = node_count;
        err = cudaMallocAsync(&ctx->d_node_k_level, nc * sizeof(int64_t), stream);
        if (err != cudaSuccess) return -12;
        err = cudaMallocAsync(&ctx->d_node_sigma, nc * sizeof(uint8_t), stream);
        if (err != cudaSuccess) return -12;
        err = cudaMallocAsync(&ctx->d_node_d_kappa_raw, nc * sizeof(int64_t), stream);
        if (err != cudaSuccess) return -12;
        err = cudaMallocAsync(&ctx->d_node_flags, nc * sizeof(uint32_t), stream);
        if (err != cudaSuccess) return -12;
        err = cudaMallocAsync(&ctx->d_node_origin_leaves, nc * sizeof(uint64_t), stream);
        if (err != cudaSuccess) return -12;
        err = cudaMallocAsync(&ctx->d_node_origin_bin, nc * 32u, stream);
        if (err != cudaSuccess) return -12;
        err = cudaMallocAsync(&ctx->d_node_content_bin, nc * 32u, stream);
        if (err != cudaSuccess) return -12;

        ctx->cap_nodes = nc;
    }

    return 0;
}

extern "C" int qk_cuda_ctx_create(qk_cuda_ctx_t **out_ctx, int device_id, size_t max_batch) {
    if (!out_ctx) return -1;

    cudaError_t err = cudaSetDevice(device_id);
    if (err != cudaSuccess) return -2;

    int async_alloc_supported = 0;
    err = cudaDeviceGetAttribute(&async_alloc_supported, cudaDevAttrMemoryPoolsSupported, device_id);
    if (err != cudaSuccess || !async_alloc_supported) return -3;

    qk_cuda_ctx_t *ctx = (qk_cuda_ctx_t *)calloc(1, sizeof(*ctx));
    if (!ctx) return -4;

    ctx->device_id = device_id;
    ctx->max_batch = max_batch;

    err = cudaStreamCreateWithFlags(&ctx->stream, cudaStreamNonBlocking);
    if (err != cudaSuccess) {
        free(ctx);
        return -5;
    }
    ctx->owns_stream = 1;

    cudaMemPoolProps pool_props;
    memset(&pool_props, 0, sizeof(pool_props));
    pool_props.allocType = cudaMemAllocationTypePinned;
    pool_props.location.type = cudaMemLocationTypeDevice;
    pool_props.location.id = device_id;

    err = cudaMemPoolCreate(&ctx->mem_pool, &pool_props);
    if (err == cudaSuccess) {
        ctx->owns_pool = 1;
        uint64_t release_threshold = UINT64_MAX;
        cudaMemPoolSetAttribute(ctx->mem_pool, cudaMemPoolAttrReleaseThreshold, &release_threshold);
        cudaDeviceSetMemPool(device_id, ctx->mem_pool);
    }

    if (max_batch > 0) {
        if (ensure_async_capacity_on_stream(ctx, ctx->stream, max_batch, max_batch * 2u) != 0) {
            qk_cuda_ctx_destroy(ctx);
            return -6;
        }
    }

    *out_ctx = ctx;
    return 0;
}

extern "C" void qk_cuda_ctx_destroy(qk_cuda_ctx_t *ctx) {
    if (!ctx) return;

    cudaSetDevice(ctx->device_id);
    if (ctx->stream) {
        cudaStreamSynchronize(ctx->stream);
        if (ctx->cap_req > 0) {
            cudaFreeAsync(ctx->d_req_k_level, ctx->stream);
            cudaFreeAsync(ctx->d_req_op, ctx->stream);
            cudaFreeAsync(ctx->d_req_flags, ctx->stream);
            cudaFreeAsync(ctx->d_agent_idx, ctx->stream);
            cudaFreeAsync(ctx->d_patient_idx, ctx->stream);
            cudaFreeAsync(ctx->d_out_verdict, ctx->stream);
            cudaFreeAsync(ctx->d_out_requires_nli, ctx->stream);
            cudaFreeAsync(ctx->d_out_reason_mask, ctx->stream);
            cudaFreeAsync(ctx->d_out_sigma, ctx->stream);
            cudaFreeAsync(ctx->d_out_d_kappa_raw, ctx->stream);
            cudaFreeAsync(ctx->d_out_flags, ctx->stream);
            cudaFreeAsync(ctx->d_out_origin_leaves, ctx->stream);
            cudaFreeAsync(ctx->d_out_origin_bin, ctx->stream);
            cudaFreeAsync(ctx->d_out_content_bin, ctx->stream);
            cudaFreeAsync(ctx->d_out_rho_k_bin, ctx->stream);
        }
        if (ctx->cap_nodes > 0) {
            cudaFreeAsync(ctx->d_node_k_level, ctx->stream);
            cudaFreeAsync(ctx->d_node_sigma, ctx->stream);
            cudaFreeAsync(ctx->d_node_d_kappa_raw, ctx->stream);
            cudaFreeAsync(ctx->d_node_flags, ctx->stream);
            cudaFreeAsync(ctx->d_node_origin_leaves, ctx->stream);
            cudaFreeAsync(ctx->d_node_origin_bin, ctx->stream);
            cudaFreeAsync(ctx->d_node_content_bin, ctx->stream);
        }
        cudaStreamSynchronize(ctx->stream);
        if (ctx->owns_stream) {
            cudaStreamDestroy(ctx->stream);
        }
    }

    if (ctx->owns_pool && ctx->mem_pool) {
        cudaMemPoolDestroy(ctx->mem_pool);
    }

    free(ctx);
}

extern "C" int qk_cuda_validate_batch_async(
    qk_cuda_ctx_t *ctx,
    const qk_cuda_batch_t *batch,
    void *stream_ptr
) {
    if (!ctx || !batch || batch->count == 0) return -1;
    if (ctx->max_batch > 0 && batch->count > ctx->max_batch) return -2;

    cudaStream_t stream = stream_ptr ? (cudaStream_t)stream_ptr : ctx->stream;
    cudaSetDevice(ctx->device_id);

    int cap_rc = ensure_async_capacity_on_stream(ctx, stream, batch->count, batch->node_count);
    if (cap_rc != 0) return cap_rc;

    size_t n = batch->count;
    size_t nc = batch->node_count;
    cudaError_t err = cudaSuccess;

    if (batch->req_k_level) {
        err = cudaMemcpyAsync(ctx->d_req_k_level, batch->req_k_level, n * sizeof(int64_t), cudaMemcpyHostToDevice, stream);
        if (err != cudaSuccess) return -20;
    }
    if (batch->req_op) {
        err = cudaMemcpyAsync(ctx->d_req_op, batch->req_op, n * sizeof(uint8_t), cudaMemcpyHostToDevice, stream);
        if (err != cudaSuccess) return -20;
    }
    if (batch->req_flags) {
        err = cudaMemcpyAsync(ctx->d_req_flags, batch->req_flags, n * sizeof(uint32_t), cudaMemcpyHostToDevice, stream);
        if (err != cudaSuccess) return -20;
    }
    if (batch->agent_idx) {
        err = cudaMemcpyAsync(ctx->d_agent_idx, batch->agent_idx, n * sizeof(uint32_t), cudaMemcpyHostToDevice, stream);
        if (err != cudaSuccess) return -20;
    }
    if (batch->patient_idx) {
        err = cudaMemcpyAsync(ctx->d_patient_idx, batch->patient_idx, n * sizeof(uint32_t), cudaMemcpyHostToDevice, stream);
        if (err != cudaSuccess) return -20;
    }

    if (nc > 0) {
        if (batch->node_k_level) {
            err = cudaMemcpyAsync(ctx->d_node_k_level, batch->node_k_level, nc * sizeof(int64_t), cudaMemcpyHostToDevice, stream);
            if (err != cudaSuccess) return -21;
        }
        if (batch->node_sigma) {
            err = cudaMemcpyAsync(ctx->d_node_sigma, batch->node_sigma, nc * sizeof(uint8_t), cudaMemcpyHostToDevice, stream);
            if (err != cudaSuccess) return -21;
        }
        if (batch->node_d_kappa_raw) {
            err = cudaMemcpyAsync(ctx->d_node_d_kappa_raw, batch->node_d_kappa_raw, nc * sizeof(int64_t), cudaMemcpyHostToDevice, stream);
            if (err != cudaSuccess) return -21;
        }
        if (batch->node_flags) {
            err = cudaMemcpyAsync(ctx->d_node_flags, batch->node_flags, nc * sizeof(uint32_t), cudaMemcpyHostToDevice, stream);
            if (err != cudaSuccess) return -21;
        }
        if (batch->node_origin_leaves) {
            err = cudaMemcpyAsync(ctx->d_node_origin_leaves, batch->node_origin_leaves, nc * sizeof(uint64_t), cudaMemcpyHostToDevice, stream);
            if (err != cudaSuccess) return -21;
        }
        if (batch->node_origin_bin) {
            err = cudaMemcpyAsync(ctx->d_node_origin_bin, batch->node_origin_bin, nc * 32u, cudaMemcpyHostToDevice, stream);
            if (err != cudaSuccess) return -21;
        }
        if (batch->node_content_bin) {
            err = cudaMemcpyAsync(ctx->d_node_content_bin, batch->node_content_bin, nc * 32u, cudaMemcpyHostToDevice, stream);
            if (err != cudaSuccess) return -21;
        }
    }

    const int block_size = 256;
    int grid_size = (int)((n + (size_t)block_size - 1u) / (size_t)block_size);

    qk_validate_transitions_kernel<<<grid_size, block_size, 0, stream>>>(
        n,
        ctx->d_req_k_level,
        ctx->d_req_op,
        ctx->d_req_flags,
        ctx->d_agent_idx,
        ctx->d_patient_idx,
        nc,
        ctx->d_node_k_level,
        ctx->d_node_sigma,
        ctx->d_node_d_kappa_raw,
        ctx->d_node_flags,
        ctx->d_node_origin_leaves,
        ctx->d_node_origin_bin,
        ctx->d_node_content_bin,
        ctx->d_out_verdict,
        ctx->d_out_requires_nli,
        ctx->d_out_reason_mask,
        ctx->d_out_sigma,
        ctx->d_out_d_kappa_raw,
        ctx->d_out_flags,
        ctx->d_out_origin_leaves,
        ctx->d_out_origin_bin,
        ctx->d_out_content_bin,
        ctx->d_out_rho_k_bin
    );

    err = cudaGetLastError();
    if (err != cudaSuccess) return -22;

    if (batch->out_verdict) {
        err = cudaMemcpyAsync(batch->out_verdict, ctx->d_out_verdict, n * sizeof(uint8_t), cudaMemcpyDeviceToHost, stream);
        if (err != cudaSuccess) return -23;
    }
    if (batch->out_requires_nli) {
        err = cudaMemcpyAsync(batch->out_requires_nli, ctx->d_out_requires_nli, n * sizeof(uint8_t), cudaMemcpyDeviceToHost, stream);
        if (err != cudaSuccess) return -23;
    }
    if (batch->out_reason_mask) {
        err = cudaMemcpyAsync(batch->out_reason_mask, ctx->d_out_reason_mask, n * sizeof(uint32_t), cudaMemcpyDeviceToHost, stream);
        if (err != cudaSuccess) return -23;
    }
    if (batch->out_sigma) {
        err = cudaMemcpyAsync(batch->out_sigma, ctx->d_out_sigma, n * sizeof(uint8_t), cudaMemcpyDeviceToHost, stream);
        if (err != cudaSuccess) return -23;
    }
    if (batch->out_d_kappa_raw) {
        err = cudaMemcpyAsync(batch->out_d_kappa_raw, ctx->d_out_d_kappa_raw, n * sizeof(int64_t), cudaMemcpyDeviceToHost, stream);
        if (err != cudaSuccess) return -23;
    }
    if (batch->out_flags) {
        err = cudaMemcpyAsync(batch->out_flags, ctx->d_out_flags, n * sizeof(uint32_t), cudaMemcpyDeviceToHost, stream);
        if (err != cudaSuccess) return -23;
    }
    if (batch->out_origin_leaves) {
        err = cudaMemcpyAsync(batch->out_origin_leaves, ctx->d_out_origin_leaves, n * sizeof(uint64_t), cudaMemcpyDeviceToHost, stream);
        if (err != cudaSuccess) return -23;
    }
    if (batch->out_origin_bin) {
        err = cudaMemcpyAsync(batch->out_origin_bin, ctx->d_out_origin_bin, n * 32u, cudaMemcpyDeviceToHost, stream);
        if (err != cudaSuccess) return -23;
    }
    if (batch->out_content_bin) {
        err = cudaMemcpyAsync(batch->out_content_bin, ctx->d_out_content_bin, n * 32u, cudaMemcpyDeviceToHost, stream);
        if (err != cudaSuccess) return -23;
    }
    if (batch->out_rho_k_bin) {
        err = cudaMemcpyAsync(batch->out_rho_k_bin, ctx->d_out_rho_k_bin, n * 32u, cudaMemcpyDeviceToHost, stream);
        if (err != cudaSuccess) return -23;
    }

    return 0;
}

extern "C" int qk_cuda_ctx_synchronize(qk_cuda_ctx_t *ctx) {
    if (!ctx) return -1;
    cudaSetDevice(ctx->device_id);
    cudaError_t err = cudaStreamSynchronize(ctx->stream);
    return (err == cudaSuccess) ? 0 : -1;
}
