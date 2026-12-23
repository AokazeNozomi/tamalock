#include "tamalock_argon2.h"

#include <stdlib.h>
#include <string.h>

/* ============================================================================
 * Self-contained RFC 7693 BLAKE2b + RFC 9106 Argon2id (version 0x13)
 * ============================================================================ */

static inline uint64_t rotr64(uint64_t x, unsigned n) {
    return (x >> n) | (x << (64 - n));
}

static inline uint32_t load32_le(const uint8_t *p) {
    return ((uint32_t)p[0]) | ((uint32_t)p[1] << 8) |
           ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static inline void store32_le(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xFF);
    p[1] = (uint8_t)((v >> 8) & 0xFF);
    p[2] = (uint8_t)((v >> 16) & 0xFF);
    p[3] = (uint8_t)((v >> 24) & 0xFF);
}

static inline uint64_t load64_le(const uint8_t *p) {
    return ((uint64_t)load32_le(p)) | ((uint64_t)load32_le(p + 4) << 32);
}

static inline void store64_le(uint8_t *p, uint64_t v) {
    store32_le(p, (uint32_t)(v & 0xFFFFFFFFu));
    store32_le(p + 4, (uint32_t)(v >> 32));
}

void tamalock_secure_zero(void *ptr, size_t len) {
    if (!ptr || len == 0) return;
#if defined(__STDC_LIB_EXT1__) || defined(__APPLE__)
    (void)memset_s(ptr, len, 0, len);
#else
    volatile uint8_t *p = (volatile uint8_t *)ptr;
    while (len--) *p++ = 0;
#endif
}

static inline void secure_zero(void *ptr, size_t len) {
    tamalock_secure_zero(ptr, len);
}

/* ---- BLAKE2b (RFC 7693) ---- */

static const uint64_t BLAKE2B_IV[8] = {
    0x6a09e667f3bcc908ULL, 0xbb67ae8584caa73bULL,
    0x3c6ef372fe94f82bULL, 0xa54ff53a5f1d36f1ULL,
    0x510e527fade682d1ULL, 0x9b05688c2b3e6c1fULL,
    0x1f83d9abfb41bd6bULL, 0x5be0cd19137e2179ULL
};

static const uint8_t BLAKE2B_SIGMA[12][16] = {
    {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15},
    {14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3},
    {11, 8, 12, 0, 5, 2, 15, 13, 10, 14, 3, 6, 7, 1, 9, 4},
    {7, 9, 3, 1, 13, 12, 11, 14, 2, 6, 5, 10, 4, 0, 15, 8},
    {9, 0, 5, 7, 2, 4, 10, 15, 14, 1, 11, 12, 6, 8, 3, 13},
    {2, 12, 6, 10, 0, 11, 8, 3, 4, 13, 7, 5, 15, 14, 1, 9},
    {12, 5, 1, 15, 14, 13, 4, 10, 0, 7, 6, 3, 9, 2, 8, 11},
    {13, 11, 7, 14, 12, 1, 3, 9, 5, 0, 15, 4, 8, 6, 2, 10},
    {6, 15, 14, 9, 11, 3, 0, 8, 12, 2, 13, 7, 1, 4, 10, 5},
    {10, 2, 8, 4, 7, 6, 1, 5, 15, 11, 9, 14, 3, 12, 13, 0},
    {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15},
    {14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3}
};

typedef struct {
    uint64_t h[8];
    uint64_t t[2];
    uint8_t buf[128];
    size_t buflen;
    size_t outlen;
} blake2b_ctx;

#define B2B_G(r, i, a, b, c, d)                      \
    do {                                             \
        a = a + b + m[BLAKE2B_SIGMA[r][2 * i + 0]];  \
        d = rotr64(d ^ a, 32);                       \
        c = c + d;                                   \
        b = rotr64(b ^ c, 24);                       \
        a = a + b + m[BLAKE2B_SIGMA[r][2 * i + 1]];  \
        d = rotr64(d ^ a, 16);                       \
        c = c + d;                                   \
        b = rotr64(b ^ c, 63);                       \
    } while (0)

static void blake2b_compress(blake2b_ctx *S, const uint8_t block[128], int last) {
    uint64_t m[16];
    uint64_t v[16];
    for (int i = 0; i < 16; i++) m[i] = load64_le(block + i * 8);
    for (int i = 0; i < 8; i++) v[i] = S->h[i];
    for (int i = 0; i < 8; i++) v[i + 8] = BLAKE2B_IV[i];
    v[12] ^= S->t[0];
    v[13] ^= S->t[1];
    if (last) v[14] = ~v[14];

    for (int r = 0; r < 12; r++) {
        B2B_G(r, 0, v[0], v[4], v[8], v[12]);
        B2B_G(r, 1, v[1], v[5], v[9], v[13]);
        B2B_G(r, 2, v[2], v[6], v[10], v[14]);
        B2B_G(r, 3, v[3], v[7], v[11], v[15]);
        B2B_G(r, 4, v[0], v[5], v[10], v[15]);
        B2B_G(r, 5, v[1], v[6], v[11], v[12]);
        B2B_G(r, 6, v[2], v[7], v[8], v[13]);
        B2B_G(r, 7, v[3], v[4], v[9], v[14]);
    }
    for (int i = 0; i < 8; i++) S->h[i] ^= v[i] ^ v[i + 8];
    secure_zero(m, sizeof(m));
    secure_zero(v, sizeof(v));
}

static void blake2b_init(blake2b_ctx *S, size_t outlen) {
    memset(S, 0, sizeof(*S));
    for (int i = 0; i < 8; i++) S->h[i] = BLAKE2B_IV[i];
    S->h[0] ^= 0x01010000ULL ^ (uint64_t)outlen;
    S->outlen = outlen;
}

static void blake2b_update(blake2b_ctx *S, const uint8_t *in, size_t inlen) {
    while (inlen > 0) {
        if (S->buflen == 128) {
            S->t[0] += 128;
            if (S->t[0] < 128) S->t[1]++;
            blake2b_compress(S, S->buf, 0);
            S->buflen = 0;
        }
        size_t take = 128 - S->buflen;
        if (take > inlen) take = inlen;
        memcpy(S->buf + S->buflen, in, take);
        S->buflen += take;
        in += take;
        inlen -= take;
    }
}

static void blake2b_update_u32(blake2b_ctx *S, uint32_t v) {
    uint8_t le[4];
    store32_le(le, v);
    blake2b_update(S, le, 4);
}

static void blake2b_final(blake2b_ctx *S, uint8_t *out) {
    S->t[0] += S->buflen;
    if (S->t[0] < S->buflen) S->t[1]++;
    if (S->buflen < 128) memset(S->buf + S->buflen, 0, 128 - S->buflen);
    blake2b_compress(S, S->buf, 1);
    uint8_t full[64];
    for (int i = 0; i < 8; i++) store64_le(full + i * 8, S->h[i]);
    memcpy(out, full, S->outlen);
    secure_zero(full, sizeof(full));
    secure_zero(S, sizeof(*S));
}

/* RFC 9106 Section 3.3 variable-length hash H' */
static void blake2b_long(uint8_t *out, size_t outlen, const uint8_t *in, size_t inlen) {
    uint8_t outlen_le[4];
    store32_le(outlen_le, (uint32_t)outlen);
    blake2b_ctx ctx;

    if (outlen <= 64) {
        blake2b_init(&ctx, outlen);
        blake2b_update(&ctx, outlen_le, 4);
        blake2b_update(&ctx, in, inlen);
        blake2b_final(&ctx, out);
        return;
    }

    uint8_t v[64];
    blake2b_init(&ctx, 64);
    blake2b_update(&ctx, outlen_le, 4);
    blake2b_update(&ctx, in, inlen);
    blake2b_final(&ctx, v);

    memcpy(out, v, 32);
    out += 32;
    size_t rem = outlen - 32;

    while (rem > 64) {
        blake2b_init(&ctx, 64);
        blake2b_update(&ctx, v, 64);
        blake2b_final(&ctx, v);
        memcpy(out, v, 32);
        out += 32;
        rem -= 32;
    }
    blake2b_init(&ctx, rem);
    blake2b_update(&ctx, v, 64);
    blake2b_final(&ctx, out);
    secure_zero(v, sizeof(v));
}

/* ---- Argon2id Core (RFC 9106) ---- */

typedef struct {
    uint64_t v[128];
} argon2_block;

static inline uint64_t fBlaMka(uint64_t x, uint64_t y) {
    uint64_t m = 0xFFFFFFFFULL;
    uint64_t xy = (x & m) * (y & m);
    return x + y + 2 * xy;
}

#define ARGON2_GB(a, b, c, d)          \
    do {                               \
        a = fBlaMka(a, b);             \
        d = rotr64(d ^ a, 32);         \
        c = fBlaMka(c, d);             \
        b = rotr64(b ^ c, 24);         \
        a = fBlaMka(a, b);             \
        d = rotr64(d ^ a, 16);         \
        c = fBlaMka(c, d);             \
        b = rotr64(b ^ c, 63);         \
    } while (0)

#define BLAKE2_ROUND_NOMSG(v0, v1, v2, v3, v4, v5, v6, v7, v8, v9, v10, v11, v12, v13, v14, v15) \
    do {                                                                                           \
        ARGON2_GB(v0, v4, v8, v12);                                                                \
        ARGON2_GB(v1, v5, v9, v13);                                                                \
        ARGON2_GB(v2, v6, v10, v14);                                                               \
        ARGON2_GB(v3, v7, v11, v15);                                                               \
        ARGON2_GB(v0, v5, v10, v15);                                                               \
        ARGON2_GB(v1, v6, v11, v12);                                                               \
        ARGON2_GB(v2, v7, v8, v13);                                                                \
        ARGON2_GB(v3, v4, v9, v14);                                                                \
    } while (0)

static void fill_block(const argon2_block *prev, const argon2_block *ref,
                       argon2_block *next, int with_xor) {
    argon2_block blockR, block_tmp;
    for (int i = 0; i < 128; i++) {
        blockR.v[i] = ref->v[i] ^ prev->v[i];
        block_tmp.v[i] = blockR.v[i];
    }
    if (with_xor) {
        for (int i = 0; i < 128; i++) {
            block_tmp.v[i] ^= next->v[i];
        }
    }

    /* Row-wise P */
    for (int i = 0; i < 8; i++) {
        BLAKE2_ROUND_NOMSG(
            blockR.v[16 * i + 0], blockR.v[16 * i + 1], blockR.v[16 * i + 2], blockR.v[16 * i + 3],
            blockR.v[16 * i + 4], blockR.v[16 * i + 5], blockR.v[16 * i + 6], blockR.v[16 * i + 7],
            blockR.v[16 * i + 8], blockR.v[16 * i + 9], blockR.v[16 * i + 10], blockR.v[16 * i + 11],
            blockR.v[16 * i + 12], blockR.v[16 * i + 13], blockR.v[16 * i + 14], blockR.v[16 * i + 15]
        );
    }

    /* Column-wise P */
    for (int i = 0; i < 8; i++) {
        BLAKE2_ROUND_NOMSG(
            blockR.v[2 * i + 0], blockR.v[2 * i + 1], blockR.v[2 * i + 16], blockR.v[2 * i + 17],
            blockR.v[2 * i + 32], blockR.v[2 * i + 33], blockR.v[2 * i + 48], blockR.v[2 * i + 49],
            blockR.v[2 * i + 64], blockR.v[2 * i + 65], blockR.v[2 * i + 80], blockR.v[2 * i + 81],
            blockR.v[2 * i + 96], blockR.v[2 * i + 97], blockR.v[2 * i + 112], blockR.v[2 * i + 113]
        );
    }

    for (int i = 0; i < 128; i++) {
        next->v[i] = block_tmp.v[i] ^ blockR.v[i];
    }
    secure_zero(&blockR, sizeof(blockR));
    secure_zero(&block_tmp, sizeof(block_tmp));
}

static void next_addresses(argon2_block *addr_block, argon2_block *input_block,
                           const argon2_block *zero_block) {
    input_block->v[6]++;
    fill_block(zero_block, input_block, addr_block, 0);
    fill_block(zero_block, addr_block, addr_block, 0);
}

static uint32_t index_alpha(uint32_t pass, uint32_t slice, uint32_t index,
                            uint32_t lane_length, uint32_t segment_length,
                            uint32_t pseudo_rand, int same_lane) {
    uint32_t reference_area_size;
    if (pass == 0) {
        if (slice == 0) {
            reference_area_size = index - 1;
        } else if (same_lane) {
            reference_area_size = slice * segment_length + index - 1;
        } else {
            reference_area_size = slice * segment_length + (index == 0 ? -1 : 0);
        }
    } else {
        if (same_lane) {
            reference_area_size = lane_length - segment_length + index - 1;
        } else {
            reference_area_size = lane_length - segment_length + (index == 0 ? -1 : 0);
        }
    }

    uint64_t relative_position = pseudo_rand;
    relative_position = (relative_position * relative_position) >> 32;
    relative_position = reference_area_size - 1 -
                        ((reference_area_size * relative_position) >> 32);

    uint32_t start_position = 0;
    if (pass != 0) {
        start_position = (slice == 3) ? 0 : (slice + 1) * segment_length;
    }

    return (uint32_t)((start_position + relative_position) % lane_length);
}

int tamalock_argon2id_hash_raw(
    uint32_t t_cost,
    uint32_t m_cost,
    uint32_t parallelism,
    const uint8_t *pwd,
    size_t pwdlen,
    const uint8_t *salt,
    size_t saltlen,
    uint8_t *hash,
    size_t hashlen
) {
    if (!pwd || !salt || !hash) {
        return -1;
    }
    /* Strict parameter bounds + overflow-safe 64-bit checks to prevent heap
     * buffer overflows, division by zero, or OOM DoS from untrusted manifests. */
    if (t_cost < 1 || t_cost > 32 ||
        parallelism < 1 || parallelism > 16 ||
        m_cost > 524288u ||
        (uint64_t)m_cost < 8ULL * (uint64_t)parallelism ||
        hashlen < 16 || hashlen > 64 ||
        saltlen < 8 || saltlen > 1024 ||
        pwdlen > (1024u * 1024u)) {
        return -1;
    }

    const uint64_t sync_points64 = 4;
    const uint64_t denom = (uint64_t)parallelism * sync_points64;
    if (denom == 0) return -1;
    uint64_t segment_length64 = (uint64_t)m_cost / denom;
    if (segment_length64 < 2) return -1;
    uint64_t lane_length64 = segment_length64 * sync_points64;
    uint64_t memory_blocks64 = lane_length64 * (uint64_t)parallelism;
    if (memory_blocks64 == 0 || memory_blocks64 > 524288ULL) return -1;

    const uint32_t sync_points = 4;
    uint32_t segment_length = (uint32_t)segment_length64;
    uint32_t lane_length = (uint32_t)lane_length64;
    uint32_t memory_blocks = (uint32_t)memory_blocks64;

    argon2_block *memory = (argon2_block *)calloc((size_t)memory_blocks, sizeof(argon2_block));
    if (!memory) return -2;

    /* Initial hash H_0 (64 bytes) */
    uint8_t h0[64];
    blake2b_ctx ctx;
    blake2b_init(&ctx, 64);
    blake2b_update_u32(&ctx, parallelism);
    blake2b_update_u32(&ctx, (uint32_t)hashlen);
    blake2b_update_u32(&ctx, m_cost);
    blake2b_update_u32(&ctx, t_cost);
    blake2b_update_u32(&ctx, 0x13); /* Argon2 version 1.3 */
    blake2b_update_u32(&ctx, 2);    /* Argon2id type = 2 */
    blake2b_update_u32(&ctx, (uint32_t)pwdlen);
    if (pwdlen > 0) blake2b_update(&ctx, pwd, pwdlen);
    blake2b_update_u32(&ctx, (uint32_t)saltlen);
    if (saltlen > 0) blake2b_update(&ctx, salt, saltlen);
    blake2b_update_u32(&ctx, 0); /* secret len */
    blake2b_update_u32(&ctx, 0); /* ad len */
    blake2b_final(&ctx, h0);

    /* Fill first two blocks of every lane */
    uint8_t blockhash[72];
    uint8_t block_bytes[1024];
    memcpy(blockhash, h0, 64);

    for (uint32_t l = 0; l < parallelism; l++) {
        store32_le(blockhash + 68, l);

        store32_le(blockhash + 64, 0);
        blake2b_long(block_bytes, 1024, blockhash, 72);
        for (int i = 0; i < 128; i++) {
            memory[l * lane_length + 0].v[i] = load64_le(block_bytes + i * 8);
        }

        store32_le(blockhash + 64, 1);
        blake2b_long(block_bytes, 1024, blockhash, 72);
        for (int i = 0; i < 128; i++) {
            memory[l * lane_length + 1].v[i] = load64_le(block_bytes + i * 8);
        }
    }
    secure_zero(h0, sizeof(h0));
    secure_zero(blockhash, sizeof(blockhash));
    secure_zero(block_bytes, sizeof(block_bytes));

    argon2_block zero_block, input_block, addr_block;
    memset(&zero_block, 0, sizeof(zero_block));

    for (uint32_t pass = 0; pass < t_cost; pass++) {
        for (uint32_t slice = 0; slice < sync_points; slice++) {
            for (uint32_t lane = 0; lane < parallelism; lane++) {
                int data_independent = (pass == 0 && slice < sync_points / 2);
                if (data_independent) {
                    memset(&input_block, 0, sizeof(input_block));
                    input_block.v[0] = pass;
                    input_block.v[1] = lane;
                    input_block.v[2] = slice;
                    input_block.v[3] = memory_blocks;
                    input_block.v[4] = t_cost;
                    input_block.v[5] = 2; /* Argon2id */
                }

                uint32_t starting_index = (pass == 0 && slice == 0) ? 2 : 0;
                if (data_independent && pass == 0 && slice == 0) {
                    next_addresses(&addr_block, &input_block, &zero_block);
                }

                uint32_t curr_offset = lane * lane_length + slice * segment_length + starting_index;
                uint32_t prev_offset = (curr_offset % lane_length == 0)
                                           ? (curr_offset + lane_length - 1)
                                           : (curr_offset - 1);

                for (uint32_t i = starting_index; i < segment_length; i++) {
                    if (curr_offset % lane_length == 1) {
                        prev_offset = curr_offset - 1;
                    }

                    uint64_t pseudo_rand;
                    if (data_independent) {
                        if (i % 128 == 0) {
                            next_addresses(&addr_block, &input_block, &zero_block);
                        }
                        pseudo_rand = addr_block.v[i % 128];
                    } else {
                        pseudo_rand = memory[prev_offset].v[0];
                    }

                    uint32_t ref_lane = (uint32_t)((pseudo_rand >> 32) % parallelism);
                    if (pass == 0 && slice == 0) {
                        ref_lane = lane;
                    }

                    uint32_t ref_index = index_alpha(
                        pass, slice, i, lane_length, segment_length,
                        (uint32_t)(pseudo_rand & 0xFFFFFFFFu),
                        ref_lane == lane
                    );

                    const argon2_block *ref_block = &memory[ref_lane * lane_length + ref_index];
                    const argon2_block *prev_block = &memory[prev_offset];
                    argon2_block *curr_block = &memory[curr_offset];

                    fill_block(prev_block, ref_block, curr_block, pass != 0);

                    prev_offset = curr_offset;
                    curr_offset++;
                }
            }
        }
    }

    /* Finalize: XOR last block of every lane */
    argon2_block final_block = memory[lane_length - 1];
    for (uint32_t l = 1; l < parallelism; l++) {
        const argon2_block *last = &memory[l * lane_length + (lane_length - 1)];
        for (int i = 0; i < 128; i++) {
            final_block.v[i] ^= last->v[i];
        }
    }

    uint8_t final_bytes[1024];
    for (int i = 0; i < 128; i++) {
        store64_le(final_bytes + i * 8, final_block.v[i]);
    }
    blake2b_long(hash, hashlen, final_bytes, 1024);

    secure_zero(&zero_block, sizeof(zero_block));
    secure_zero(&input_block, sizeof(input_block));
    secure_zero(&addr_block, sizeof(addr_block));
    secure_zero(final_bytes, sizeof(final_bytes));
    secure_zero(&final_block, sizeof(final_block));
    secure_zero(memory, (size_t)memory_blocks * sizeof(argon2_block));
    free(memory);
    return 0;
}
