#import <Metal/Metal.h>
#include "qkcore/qk_metal.h"

#include <mach/vm_page_size.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

struct QkBatchParams {
    uint64_t count;
    uint64_t node_count;
};

struct qk_metal_buf {
    id<MTLBuffer> buffer;
    size_t size;
    BOOL owns_host_ptr;
    void *host_ptr;
};

struct qk_metal_job {
    pthread_mutex_t mu;
    pthread_cond_t cv;
    BOOL done;
    int status;
    int refcount;
};

struct qk_metal_ctx {
    id<MTLDevice> device;
    id<MTLCommandQueue> queue;
    id<MTLComputePipelineState> pipeline;
    id<MTLBuffer> params_pool;
    size_t params_stride;
    size_t params_slot;
    pthread_mutex_t params_mu;
};

static size_t align_up_size(size_t val, size_t align) {
    if (align == 0) return val;
    size_t rem = val % align;
    return rem == 0 ? val : (val + (align - rem));
}

static BOOL is_page_aligned_shared_eligible(const void *ptr, size_t bytes) {
    if (!ptr || bytes == 0) return NO;
    uintptr_t addr = (uintptr_t)ptr;
    size_t page = (size_t)vm_page_size;
    return (addr % page == 0) && (bytes % page == 0);
}

void *qk_metal_host_alloc_aligned(size_t bytes) {
    if (bytes == 0) return NULL;
    size_t page = (size_t)vm_page_size;
    size_t aligned_bytes = align_up_size(bytes, page);
    void *ptr = NULL;
    if (posix_memalign(&ptr, page, aligned_bytes) != 0) {
        return NULL;
    }
    memset(ptr, 0, aligned_bytes);
    return ptr;
}

void qk_metal_host_free_aligned(void *ptr) {
    free(ptr);
}

static qk_metal_job_t *job_create(void) {
    qk_metal_job_t *job = (qk_metal_job_t *)calloc(1, sizeof(*job));
    if (!job) return NULL;
    pthread_mutex_init(&job->mu, NULL);
    pthread_cond_init(&job->cv, NULL);
    job->done = NO;
    job->status = 0;
    job->refcount = 1;
    return job;
}

static void job_retain(qk_metal_job_t *job) {
    if (!job) return;
    pthread_mutex_lock(&job->mu);
    job->refcount += 1;
    pthread_mutex_unlock(&job->mu);
}

void qk_metal_job_release(qk_metal_job_t *job) {
    if (!job) return;
    pthread_mutex_lock(&job->mu);
    job->refcount -= 1;
    BOOL destroy = (job->refcount <= 0);
    pthread_mutex_unlock(&job->mu);
    if (destroy) {
        pthread_mutex_destroy(&job->mu);
        pthread_cond_destroy(&job->cv);
        free(job);
    }
}

int qk_metal_job_wait(qk_metal_job_t *job) {
    if (!job) return -1;
    pthread_mutex_lock(&job->mu);
    while (!job->done) {
        pthread_cond_wait(&job->cv, &job->mu);
    }
    int st = job->status;
    pthread_mutex_unlock(&job->mu);
    return st;
}

int qk_metal_ctx_create(qk_metal_ctx_t **out_ctx, const char *library_path) {
    if (!out_ctx) return -1;
    @autoreleasepool {
        id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
        if (!dev) return -2;

        NSError *err = nil;
        id<MTLLibrary> lib = nil;
        if (library_path && library_path[0] != '\0') {
            NSString *p = [NSString stringWithUTF8String:library_path];
            NSURL *url = [NSURL fileURLWithPath:p];
            lib = [dev newLibraryWithURL:url error:&err];
        } else {
            lib = [dev newDefaultLibrary];
        }
        if (!lib) return -3;

        id<MTLFunction> fn = [lib newFunctionWithName:@"qk_validate_transitions_msl"];
        if (!fn) return -4;

        id<MTLComputePipelineState> pso = [dev newComputePipelineStateWithFunction:fn error:&err];
        if (!pso) return -5;

        id<MTLCommandQueue> q = [dev newCommandQueue];
        if (!q) return -6;

        size_t stride = align_up_size(sizeof(struct QkBatchParams), 256u);
        const size_t slots = 64u;
        id<MTLBuffer> pool = [dev newBufferWithLength:stride * slots options:MTLResourceStorageModeShared];
        if (!pool) return -7;

        qk_metal_ctx_t *ctx = (qk_metal_ctx_t *)calloc(1, sizeof(*ctx));
        if (!ctx) return -8;
        ctx->device = dev;
        ctx->queue = q;
        ctx->pipeline = pso;
        ctx->params_pool = pool;
        ctx->params_stride = stride;
        ctx->params_slot = 0;
        pthread_mutex_init(&ctx->params_mu, NULL);

        *out_ctx = ctx;
        return 0;
    }
}

void qk_metal_ctx_destroy(qk_metal_ctx_t *ctx) {
    if (!ctx) return;
    @autoreleasepool {
        pthread_mutex_destroy(&ctx->params_mu);
        ctx->params_pool = nil;
        ctx->pipeline = nil;
        ctx->queue = nil;
        ctx->device = nil;
        free(ctx);
    }
}

int qk_metal_buf_alloc(qk_metal_ctx_t *ctx, size_t bytes, qk_metal_buf_t **out_buf) {
    if (!ctx || !out_buf || bytes == 0) return -1;
    @autoreleasepool {
        id<MTLBuffer> b = [ctx->device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
        if (!b) return -2;

        qk_metal_buf_t *wrap = (qk_metal_buf_t *)calloc(1, sizeof(*wrap));
        if (!wrap) return -3;
        wrap->buffer = b;
        wrap->size = bytes;
        wrap->owns_host_ptr = NO;
        wrap->host_ptr = NULL;
        *out_buf = wrap;
        return 0;
    }
}

int qk_metal_buf_wrap_shared(
    qk_metal_ctx_t *ctx,
    void *ptr,
    size_t bytes,
    int allow_copy_fallback,
    qk_metal_buf_t **out_buf
) {
    if (!ctx || !ptr || !out_buf || bytes == 0) return -1;
    @autoreleasepool {
        id<MTLBuffer> b = nil;
        if (is_page_aligned_shared_eligible(ptr, bytes)) {
            b = [ctx->device newBufferWithBytesNoCopy:ptr
                                               length:bytes
                                              options:MTLResourceStorageModeShared
                                          deallocator:^(void *pointer, NSUInteger length) {
                                              (void)pointer;
                                              (void)length;
                                          }];
        } else if (allow_copy_fallback) {
            b = [ctx->device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
            if (b) memcpy(b.contents, ptr, bytes);
        } else {
            return -2;
        }

        if (!b) return -3;
        qk_metal_buf_t *wrap = (qk_metal_buf_t *)calloc(1, sizeof(*wrap));
        if (!wrap) return -4;
        wrap->buffer = b;
        wrap->size = bytes;
        wrap->owns_host_ptr = NO;
        wrap->host_ptr = NULL;
        *out_buf = wrap;
        return 0;
    }
}

void qk_metal_buf_destroy(qk_metal_buf_t *buf) {
    if (!buf) return;
    @autoreleasepool {
        buf->buffer = nil;
        if (buf->owns_host_ptr && buf->host_ptr) {
            qk_metal_host_free_aligned(buf->host_ptr);
        }
        free(buf);
    }
}

void *qk_metal_buf_contents(qk_metal_buf_t *buf) {
    if (!buf || !buf->buffer) return NULL;
    return buf->buffer.contents;
}

size_t qk_metal_buf_size(const qk_metal_buf_t *buf) {
    return buf ? buf->size : 0u;
}

static BOOL check_buf_min(const qk_metal_buf_t *buf, size_t required) {
    return buf && buf->buffer && buf->size >= required;
}

static BOOL validate_batch_buffers(const qk_metal_batch_t *b) {
    if (!b || b->count == 0) return NO;
    size_t n = b->count;
    size_t nc = b->node_count;

    if (!check_buf_min(b->req_k_level, n * sizeof(int64_t))) return NO;
    if (!check_buf_min(b->req_op, n * sizeof(uint8_t))) return NO;
    if (!check_buf_min(b->req_flags, n * sizeof(uint32_t))) return NO;
    if (!check_buf_min(b->agent_idx, n * sizeof(uint32_t))) return NO;
    if (!check_buf_min(b->patient_idx, n * sizeof(uint32_t))) return NO;

    if (nc > 0) {
        if (!check_buf_min(b->node_k_level, nc * sizeof(int64_t))) return NO;
        if (!check_buf_min(b->node_sigma, nc * sizeof(uint8_t))) return NO;
        if (!check_buf_min(b->node_d_kappa_raw, nc * sizeof(int64_t))) return NO;
        if (!check_buf_min(b->node_flags, nc * sizeof(uint32_t))) return NO;
        if (!check_buf_min(b->node_origin_leaves, nc * sizeof(uint64_t))) return NO;
        if (!check_buf_min(b->node_origin_bin, nc * 32u)) return NO;
        if (!check_buf_min(b->node_content_bin, nc * 32u)) return NO;
    }

    if (!check_buf_min(b->out_verdict, n * sizeof(uint8_t))) return NO;
    if (!check_buf_min(b->out_requires_nli, n * sizeof(uint8_t))) return NO;
    if (!check_buf_min(b->out_reason_mask, n * sizeof(uint32_t))) return NO;
    if (!check_buf_min(b->out_sigma, n * sizeof(uint8_t))) return NO;
    if (!check_buf_min(b->out_d_kappa_raw, n * sizeof(int64_t))) return NO;
    if (!check_buf_min(b->out_flags, n * sizeof(uint32_t))) return NO;
    if (!check_buf_min(b->out_origin_leaves, n * sizeof(uint64_t))) return NO;
    if (!check_buf_min(b->out_origin_bin, n * 32u)) return NO;
    if (!check_buf_min(b->out_content_bin, n * 32u)) return NO;
    if (!check_buf_min(b->out_rho_k_bin, n * 32u)) return NO;
    return YES;
}

int qk_metal_validate_batch_async(
    qk_metal_ctx_t *ctx,
    const qk_metal_batch_t *batch,
    qk_metal_complete_fn callback,
    void *user_data,
    qk_metal_job_t **out_job
) {
    if (!ctx || !validate_batch_buffers(batch)) return -1;

    @autoreleasepool {
        pthread_mutex_lock(&ctx->params_mu);
        size_t slot = ctx->params_slot;
        ctx->params_slot = (ctx->params_slot + 1u) % 64u;
        pthread_mutex_unlock(&ctx->params_mu);

        NSUInteger params_offset = (NSUInteger)(slot * ctx->params_stride);
        struct QkBatchParams *p_dst = (struct QkBatchParams *)((uint8_t *)ctx->params_pool.contents + params_offset);
        p_dst->count = (uint64_t)batch->count;
        p_dst->node_count = (uint64_t)batch->node_count;

        id<MTLCommandBuffer> cmd = [ctx->queue commandBuffer];
        if (!cmd) return -2;

        id<MTLComputeCommandEncoder> enc = [cmd computeCommandEncoder];
        if (!enc) return -3;

        [enc setComputePipelineState:ctx->pipeline];

        [enc setBuffer:ctx->params_pool offset:params_offset atIndex:0];
        [enc setBuffer:batch->req_k_level->buffer offset:0 atIndex:1];
        [enc setBuffer:batch->req_op->buffer offset:0 atIndex:2];
        [enc setBuffer:batch->req_flags->buffer offset:0 atIndex:3];
        [enc setBuffer:batch->agent_idx->buffer offset:0 atIndex:4];
        [enc setBuffer:batch->patient_idx->buffer offset:0 atIndex:5];

        if (batch->node_count > 0) {
            [enc setBuffer:batch->node_k_level->buffer offset:0 atIndex:6];
            [enc setBuffer:batch->node_sigma->buffer offset:0 atIndex:7];
            [enc setBuffer:batch->node_d_kappa_raw->buffer offset:0 atIndex:8];
            [enc setBuffer:batch->node_flags->buffer offset:0 atIndex:9];
            [enc setBuffer:batch->node_origin_leaves->buffer offset:0 atIndex:10];
            [enc setBuffer:batch->node_origin_bin->buffer offset:0 atIndex:11];
            [enc setBuffer:batch->node_content_bin->buffer offset:0 atIndex:12];
        } else {
            for (NSUInteger idx = 6; idx <= 12; ++idx) {
                [enc setBuffer:ctx->params_pool offset:params_offset atIndex:idx];
            }
        }

        [enc setBuffer:batch->out_verdict->buffer offset:0 atIndex:13];
        [enc setBuffer:batch->out_requires_nli->buffer offset:0 atIndex:14];
        [enc setBuffer:batch->out_reason_mask->buffer offset:0 atIndex:15];
        [enc setBuffer:batch->out_sigma->buffer offset:0 atIndex:16];
        [enc setBuffer:batch->out_d_kappa_raw->buffer offset:0 atIndex:17];
        [enc setBuffer:batch->out_flags->buffer offset:0 atIndex:18];
        [enc setBuffer:batch->out_origin_leaves->buffer offset:0 atIndex:19];
        [enc setBuffer:batch->out_origin_bin->buffer offset:0 atIndex:20];
        [enc setBuffer:batch->out_content_bin->buffer offset:0 atIndex:21];
        [enc setBuffer:batch->out_rho_k_bin->buffer offset:0 atIndex:22];

        NSUInteger tg_w = MIN(ctx->pipeline.maxTotalThreadsPerThreadgroup, 256ul);
        MTLSize tg = MTLSizeMake(tg_w, 1, 1);
        MTLSize grid = MTLSizeMake((NSUInteger)batch->count, 1, 1);
        [enc dispatchThreads:grid threadsPerThreadgroup:tg];
        [enc endEncoding];

        qk_metal_job_t *job = out_job ? job_create() : NULL;
        if (out_job && !job) return -4;

        qk_metal_job_t *cb_job = job;
        if (cb_job) job_retain(cb_job);

        [cmd addCompletedHandler:^(id<MTLCommandBuffer> completed_cmd) {
            int st = 0;
            if (completed_cmd.status == MTLCommandBufferStatusError || completed_cmd.error != nil) {
                st = -10;
            }
            if (cb_job) {
                pthread_mutex_lock(&cb_job->mu);
                cb_job->status = st;
                cb_job->done = YES;
                pthread_cond_broadcast(&cb_job->cv);
                pthread_mutex_unlock(&cb_job->mu);
                qk_metal_job_release(cb_job);
            }
            if (callback) {
                callback(st, user_data);
            }
        }];

        [cmd commit];

        if (out_job) {
            *out_job = job;
        }
        return 0;
    }
}

int qk_metal_validate_batch_sync(qk_metal_ctx_t *ctx, const qk_metal_batch_t *batch) {
    qk_metal_job_t *job = NULL;
    int rc = qk_metal_validate_batch_async(ctx, batch, NULL, NULL, &job);
    if (rc != 0) return rc;
    int st = qk_metal_job_wait(job);
    qk_metal_job_release(job);
    return st;
}
