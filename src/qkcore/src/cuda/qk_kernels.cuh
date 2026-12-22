#pragma once

#include <stdint.h>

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

__device__ __forceinline__ uint64_t qk_min_i64(uint64_t a, int64_t b) {
    uint64_t bu = b < 0 ? 0ull : (uint64_t)b;
    return a < bu ? a : bu;
}

__device__ __forceinline__ int64_t qk_max_i64(int64_t a, int64_t b) {
    return a > b ? a : b;
}

__device__ __forceinline__ void qk_store_u64_be(uint8_t *dst, uint64_t v) {
    #pragma unroll
    for (int i = 0; i < 8; ++i) {
        dst[7 - i] = (uint8_t)(v & 0xFFu);
        v >>= 8;
    }
}
