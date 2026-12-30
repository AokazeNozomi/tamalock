/*
 * Self-contained RFC 9106 Argon2id (v0x13) + RFC 7693 BLAKE2b in portable C11.
 * Zero external dependencies; explicit compiler-resistant zeroization of
 * sensitive state on every exit path.
 *
 * Canonical copy: keep the implementation body below the #include line
 * byte-identical between:
 *   - packages/tamalock_native_ffi/native/tamalock_argon2id.c
 *   - ios/Packages/TamalockCore/Sources/CArgon2/tamalock_argon2.c
 */

#include "tamalock_argon2id.h"

#ifndef __STDC_WANT_LIB_EXT1__
#define __STDC_WANT_LIB_EXT1__ 1
#endif

#include <stdlib.h>
#include <string.h>

#if defined(_WIN32)
#include <windows.h>
#endif

TAMALOCK_EXPORT void tamalock_secure_zero(void* ptr, size_t len) {
  if (!ptr || len == 0) return;
#if defined(__STDC_LIB_EXT1__) || defined(__APPLE__)
  (void)memset_s(ptr, len, 0, len);
#elif defined(_WIN32)
  SecureZeroMemory(ptr, len);
#else
  volatile uint8_t* p = (volatile uint8_t*)ptr;
  while (len--) {
    *p++ = 0;
  }
#endif
}

static inline void secure_zero(void* ptr, size_t len) {
  tamalock_secure_zero(ptr, len);
}

static inline void store32_le(uint8_t* p, uint32_t v) {
  p[0] = (uint8_t)(v & 0xffU);
  p[1] = (uint8_t)((v >> 8) & 0xffU);
  p[2] = (uint8_t)((v >> 16) & 0xffU);
  p[3] = (uint8_t)((v >> 24) & 0xffU);
}

static inline uint64_t load64_le(const uint8_t* p) {
  return ((uint64_t)p[0]) | ((uint64_t)p[1] << 8) | ((uint64_t)p[2] << 16) |
         ((uint64_t)p[3] << 24) | ((uint64_t)p[4] << 32) |
         ((uint64_t)p[5] << 40) | ((uint64_t)p[6] << 48) |
         ((uint64_t)p[7] << 56);
}

static inline void store64_le(uint8_t* p, uint64_t v) {
  p[0] = (uint8_t)(v & 0xffULL);
  p[1] = (uint8_t)((v >> 8) & 0xffULL);
  p[2] = (uint8_t)((v >> 16) & 0xffULL);
  p[3] = (uint8_t)((v >> 24) & 0xffULL);
  p[4] = (uint8_t)((v >> 32) & 0xffULL);
  p[5] = (uint8_t)((v >> 40) & 0xffULL);
  p[6] = (uint8_t)((v >> 48) & 0xffULL);
  p[7] = (uint8_t)((v >> 56) & 0xffULL);
}

static inline uint64_t rotr64(uint64_t w, unsigned c) {
  return (w >> c) | (w << (64 - c));
}

/* =========================== BLAKE2b (RFC 7693) =========================== */

static const uint64_t blake2b_iv[8] = {
    0x6a09e667f3bcc908ULL, 0xbb67ae8584caa73bULL, 0x3c6ef372fe94f82bULL,
    0xa54ff53a5f1d36f1ULL, 0x510e527fade682d1ULL, 0x9b05688c2b3e6c1fULL,
    0x1f83d9abfb41bd6bULL, 0x5be0cd19137e2179ULL,
};

static const uint8_t blake2b_sigma[12][16] = {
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
    {14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3},
};

typedef struct {
  uint64_t h[8];
  uint64_t t[2];
  uint64_t f[2];
  uint8_t buf[128];
  size_t buflen;
  size_t outlen;
} blake2b_state;

#define B2B_G(r, i, a, b, c, d)                        \
  do {                                                 \
    a = a + b + m[blake2b_sigma[r][2 * i + 0]];        \
    d = rotr64(d ^ a, 32);                             \
    c = c + d;                                         \
    b = rotr64(b ^ c, 24);                             \
    a = a + b + m[blake2b_sigma[r][2 * i + 1]];        \
    d = rotr64(d ^ a, 16);                             \
    c = c + d;                                         \
    b = rotr64(b ^ c, 63);                             \
  } while (0)

static void blake2b_compress(blake2b_state* S, const uint8_t block[128]) {
  uint64_t m[16];
  uint64_t v[16];
  for (size_t i = 0; i < 16; ++i) {
    m[i] = load64_le(block + i * 8);
  }
  for (size_t i = 0; i < 8; ++i) {
    v[i] = S->h[i];
    v[i + 8] = blake2b_iv[i];
  }
  v[12] ^= S->t[0];
  v[13] ^= S->t[1];
  v[14] ^= S->f[0];
  v[15] ^= S->f[1];

  for (size_t r = 0; r < 12; ++r) {
    B2B_G(r, 0, v[0], v[4], v[8], v[12]);
    B2B_G(r, 1, v[1], v[5], v[9], v[13]);
    B2B_G(r, 2, v[2], v[6], v[10], v[14]);
    B2B_G(r, 3, v[3], v[7], v[11], v[15]);
    B2B_G(r, 4, v[0], v[5], v[10], v[15]);
    B2B_G(r, 5, v[1], v[6], v[11], v[12]);
    B2B_G(r, 6, v[2], v[7], v[8], v[13]);
    B2B_G(r, 7, v[3], v[4], v[9], v[14]);
  }
  for (size_t i = 0; i < 8; ++i) {
    S->h[i] ^= v[i] ^ v[i + 8];
  }
  secure_zero(m, sizeof(m));
  secure_zero(v, sizeof(v));
}

static void blake2b_init(blake2b_state* S, size_t outlen) {
  memset(S, 0, sizeof(*S));
  for (size_t i = 0; i < 8; ++i) {
    S->h[i] = blake2b_iv[i];
  }
  S->h[0] ^= 0x01010000ULL ^ (uint64_t)outlen;
  S->outlen = outlen;
}

static void blake2b_inc_counter(blake2b_state* S, uint64_t inc) {
  S->t[0] += inc;
  if (S->t[0] < inc) S->t[1]++;
}

static void blake2b_update(blake2b_state* S, const uint8_t* in, size_t inlen) {
  if (inlen == 0) return;
  size_t left = S->buflen;
  size_t fill = 128 - left;
  if (inlen > fill) {
    S->buflen = 0;
    memcpy(S->buf + left, in, fill);
    blake2b_inc_counter(S, 128);
    blake2b_compress(S, S->buf);
    in += fill;
    inlen -= fill;
    while (inlen > 128) {
      blake2b_inc_counter(S, 128);
      blake2b_compress(S, in);
      in += 128;
      inlen -= 128;
    }
  }
  memcpy(S->buf + S->buflen, in, inlen);
  S->buflen += inlen;
}

static void blake2b_update_u32(blake2b_state* S, uint32_t v) {
  uint8_t b[4];
  store32_le(b, v);
  blake2b_update(S, b, 4);
}

static void blake2b_final(blake2b_state* S, uint8_t* out) {
  uint8_t buffer[64];
  blake2b_inc_counter(S, (uint64_t)S->buflen);
  S->f[0] = (uint64_t)-1;
  memset(S->buf + S->buflen, 0, 128 - S->buflen);
  blake2b_compress(S, S->buf);
  for (size_t i = 0; i < 8; ++i) {
    store64_le(buffer + i * 8, S->h[i]);
  }
  memcpy(out, buffer, S->outlen);
  secure_zero(buffer, sizeof(buffer));
  secure_zero(S, sizeof(*S));
}

static void blake2b_long(uint8_t* out, size_t outlen, const uint8_t* in,
                         size_t inlen) {
  blake2b_state S;
  uint8_t outlen_le[4];
  store32_le(outlen_le, (uint32_t)outlen);
  if (outlen <= 64) {
    blake2b_init(&S, outlen);
    blake2b_update(&S, outlen_le, 4);
    blake2b_update(&S, in, inlen);
    blake2b_final(&S, out);
    return;
  }
  uint8_t out_buf[64];
  uint8_t in_buf[64];
  blake2b_init(&S, 64);
  blake2b_update(&S, outlen_le, 4);
  blake2b_update(&S, in, inlen);
  blake2b_final(&S, out_buf);
  memcpy(out, out_buf, 32);
  out += 32;
  size_t to_produce = outlen - 32;
  while (to_produce > 64) {
    memcpy(in_buf, out_buf, 64);
    blake2b_init(&S, 64);
    blake2b_update(&S, in_buf, 64);
    blake2b_final(&S, out_buf);
    memcpy(out, out_buf, 32);
    out += 32;
    to_produce -= 32;
  }
  memcpy(in_buf, out_buf, 64);
  blake2b_init(&S, to_produce);
  blake2b_update(&S, in_buf, 64);
  blake2b_final(&S, out);
  secure_zero(out_buf, sizeof(out_buf));
  secure_zero(in_buf, sizeof(in_buf));
}

/* =========================== Argon2id (RFC 9106) =========================== */

#define ARGON2_QWORDS_IN_BLOCK 128
#define ARGON2_SYNC_POINTS 4
#define ARGON2_TYPE_ID 2
#define ARGON2_VERSION 0x13
#define ARGON2_MAX_M_COST 262144ULL

typedef struct {
  uint64_t v[ARGON2_QWORDS_IN_BLOCK];
} block_t;

static inline uint64_t fBlaMka(uint64_t x, uint64_t y) {
  const uint64_t m = 0xffffffffULL;
  const uint64_t xy = (x & m) * (y & m);
  return x + y + 2 * xy;
}

#define ARGON2_G(a, b, c, d)    \
  do {                          \
    a = fBlaMka(a, b);          \
    d = rotr64(d ^ a, 32);      \
    c = fBlaMka(c, d);          \
    b = rotr64(b ^ c, 24);      \
    a = fBlaMka(a, b);          \
    d = rotr64(d ^ a, 16);      \
    c = fBlaMka(c, d);          \
    b = rotr64(b ^ c, 63);      \
  } while (0)

#define BLAKE2_ROUND_NOMSG(v0, v1, v2, v3, v4, v5, v6, v7, v8, v9, v10, v11, \
                           v12, v13, v14, v15)                               \
  do {                                                                       \
    ARGON2_G(v0, v4, v8, v12);                                               \
    ARGON2_G(v1, v5, v9, v13);                                               \
    ARGON2_G(v2, v6, v10, v14);                                              \
    ARGON2_G(v3, v7, v11, v15);                                              \
    ARGON2_G(v0, v5, v10, v15);                                              \
    ARGON2_G(v1, v6, v11, v12);                                              \
    ARGON2_G(v2, v7, v8, v13);                                               \
    ARGON2_G(v3, v4, v9, v14);                                               \
  } while (0)

static void fill_block(const block_t* prev, const block_t* ref,
                       block_t* next, int with_xor) {
  block_t blockR;
  block_t block_tmp;
  for (size_t i = 0; i < ARGON2_QWORDS_IN_BLOCK; ++i) {
    blockR.v[i] = ref->v[i] ^ prev->v[i];
    block_tmp.v[i] = blockR.v[i];
  }
  if (with_xor) {
    for (size_t i = 0; i < ARGON2_QWORDS_IN_BLOCK; ++i) {
      block_tmp.v[i] ^= next->v[i];
    }
  }
  for (size_t i = 0; i < 8; ++i) {
    size_t b = 16 * i;
    BLAKE2_ROUND_NOMSG(
        blockR.v[b + 0], blockR.v[b + 1], blockR.v[b + 2], blockR.v[b + 3],
        blockR.v[b + 4], blockR.v[b + 5], blockR.v[b + 6], blockR.v[b + 7],
        blockR.v[b + 8], blockR.v[b + 9], blockR.v[b + 10], blockR.v[b + 11],
        blockR.v[b + 12], blockR.v[b + 13], blockR.v[b + 14], blockR.v[b + 15]);
  }
  for (size_t i = 0; i < 8; ++i) {
    size_t c = 2 * i;
    BLAKE2_ROUND_NOMSG(
        blockR.v[c + 0], blockR.v[c + 1], blockR.v[c + 16], blockR.v[c + 17],
        blockR.v[c + 32], blockR.v[c + 33], blockR.v[c + 48], blockR.v[c + 49],
        blockR.v[c + 64], blockR.v[c + 65], blockR.v[c + 80], blockR.v[c + 81],
        blockR.v[c + 96], blockR.v[c + 97], blockR.v[c + 112], blockR.v[c + 113]);
  }
  for (size_t i = 0; i < ARGON2_QWORDS_IN_BLOCK; ++i) {
    next->v[i] = block_tmp.v[i] ^ blockR.v[i];
  }
  secure_zero(&blockR, sizeof(blockR));
  secure_zero(&block_tmp, sizeof(block_tmp));
}

static void next_addresses(block_t* address_block, block_t* input_block,
                           const block_t* zero_block) {
  input_block->v[6]++;
  fill_block(zero_block, input_block, address_block, 0);
  fill_block(zero_block, address_block, address_block, 0);
}

static uint32_t index_alpha(uint32_t pass, uint32_t slice, uint32_t index,
                            uint32_t segment_length, uint32_t lane_length,
                            uint32_t pseudo_rand, int same_lane) {
  uint32_t reference_area_size;
  if (pass == 0) {
    if (slice == 0) {
      reference_area_size = index - 1;
    } else if (same_lane) {
      reference_area_size = slice * segment_length + index - 1;
    } else {
      reference_area_size = slice * segment_length - ((index == 0) ? 1U : 0U);
    }
  } else {
    if (same_lane) {
      reference_area_size = lane_length - segment_length + index - 1;
    } else {
      reference_area_size =
          lane_length - segment_length - ((index == 0) ? 1U : 0U);
    }
  }

  uint64_t relative_position = pseudo_rand;
  relative_position = (relative_position * relative_position) >> 32;
  relative_position =
      reference_area_size - 1 - ((reference_area_size * relative_position) >> 32);

  uint32_t start_position = 0;
  if (pass != 0) {
    start_position =
        (slice == ARGON2_SYNC_POINTS - 1) ? 0 : (slice + 1) * segment_length;
  }
  return (uint32_t)((start_position + relative_position) % lane_length);
}

static void load_block(block_t* dst, const uint8_t src[1024]) {
  for (size_t i = 0; i < ARGON2_QWORDS_IN_BLOCK; ++i) {
    dst->v[i] = load64_le(src + i * 8);
  }
}

static void store_block(uint8_t dst[1024], const block_t* src) {
  for (size_t i = 0; i < ARGON2_QWORDS_IN_BLOCK; ++i) {
    store64_le(dst + i * 8, src->v[i]);
  }
}

TAMALOCK_EXPORT int32_t tamalock_argon2id_hash_raw(
    uint32_t t_cost,
    uint32_t m_cost,
    uint32_t parallelism,
    const uint8_t* pwd,
    size_t pwdlen,
    const uint8_t* salt,
    size_t saltlen,
    uint8_t* hash,
    size_t hashlen) {
  if (!hash || hashlen < 4 || hashlen > 1024) return -1;
  if (!pwd && pwdlen > 0) return -2;
  if (pwdlen > 1024U * 1024U) return -2;
  if (!salt || saltlen < 8 || saltlen > 1024) return -3;
  if (t_cost < 1 || t_cost > 16 || parallelism < 1 || parallelism > 16) return -4;
  /* Overflow-safe 64-bit checks to prevent heap buffer overflows, division by
   * zero, or OOM DoS from untrusted manifests. */
  if ((uint64_t)m_cost < 8ULL * (uint64_t)parallelism ||
      (uint64_t)m_cost > ARGON2_MAX_M_COST) {
    return -5;
  }

  const uint64_t sync_points64 = ARGON2_SYNC_POINTS;
  const uint64_t denom = (uint64_t)parallelism * sync_points64;
  if (denom == 0) return -4;
  uint64_t segment_length64 = (uint64_t)m_cost / denom;
  if (segment_length64 < 2) return -5;
  uint64_t lane_length64 = segment_length64 * sync_points64;
  uint64_t memory_blocks64 = lane_length64 * (uint64_t)parallelism;
  if (memory_blocks64 == 0 || memory_blocks64 > ARGON2_MAX_M_COST ||
      memory_blocks64 > (uint64_t)(SIZE_MAX / sizeof(block_t))) {
    return -5;
  }

  uint32_t segment_length = (uint32_t)segment_length64;
  uint32_t lane_length = (uint32_t)lane_length64;
  uint32_t memory_blocks = (uint32_t)memory_blocks64;

  block_t* memory = (block_t*)calloc((size_t)memory_blocks, sizeof(block_t));
  if (!memory) return -6;

  /* Initial hash H0 (64 bytes) */
  uint8_t h0_seed[72];
  blake2b_state S;
  blake2b_init(&S, 64);
  blake2b_update_u32(&S, parallelism);
  blake2b_update_u32(&S, (uint32_t)hashlen);
  blake2b_update_u32(&S, m_cost);
  blake2b_update_u32(&S, t_cost);
  blake2b_update_u32(&S, ARGON2_VERSION);
  blake2b_update_u32(&S, ARGON2_TYPE_ID);
  blake2b_update_u32(&S, (uint32_t)pwdlen);
  if (pwdlen > 0) blake2b_update(&S, pwd, pwdlen);
  blake2b_update_u32(&S, (uint32_t)saltlen);
  blake2b_update(&S, salt, saltlen);
  blake2b_update_u32(&S, 0); /* secret len */
  blake2b_update_u32(&S, 0); /* associated data len */
  blake2b_final(&S, h0_seed);

  /* Fill first two blocks of every lane */
  uint8_t block_bytes[1024];
  for (uint32_t l = 0; l < parallelism; ++l) {
    store32_le(h0_seed + 64, 0);
    store32_le(h0_seed + 68, l);
    blake2b_long(block_bytes, 1024, h0_seed, 72);
    load_block(&memory[l * lane_length + 0], block_bytes);

    store32_le(h0_seed + 64, 1);
    store32_le(h0_seed + 68, l);
    blake2b_long(block_bytes, 1024, h0_seed, 72);
    load_block(&memory[l * lane_length + 1], block_bytes);
  }
  secure_zero(h0_seed, sizeof(h0_seed));
  secure_zero(block_bytes, sizeof(block_bytes));

  block_t zero_block;
  memset(&zero_block, 0, sizeof(zero_block));
  block_t input_block;
  memset(&input_block, 0, sizeof(input_block));
  block_t address_block;
  memset(&address_block, 0, sizeof(address_block));

  for (uint32_t pass = 0; pass < t_cost; ++pass) {
    for (uint32_t slice = 0; slice < ARGON2_SYNC_POINTS; ++slice) {
      int data_independent = (pass == 0) && (slice < ARGON2_SYNC_POINTS / 2);
      for (uint32_t lane = 0; lane < parallelism; ++lane) {
        if (data_independent) {
          memset(&input_block, 0, sizeof(input_block));
          input_block.v[0] = pass;
          input_block.v[1] = lane;
          input_block.v[2] = slice;
          input_block.v[3] = memory_blocks;
          input_block.v[4] = t_cost;
          input_block.v[5] = ARGON2_TYPE_ID;
        }
        uint32_t starting_index = (pass == 0 && slice == 0) ? 2 : 0;
        uint32_t curr_offset =
            lane * lane_length + slice * segment_length + starting_index;
        uint32_t prev_offset = (curr_offset % lane_length == 0)
                                   ? (curr_offset + lane_length - 1)
                                   : (curr_offset - 1);

        if (data_independent && starting_index == 2) {
          next_addresses(&address_block, &input_block, &zero_block);
        }

        for (uint32_t i = starting_index; i < segment_length; ++i) {
          uint64_t pseudo_rand;
          if (data_independent) {
            if (i % ARGON2_QWORDS_IN_BLOCK == 0) {
              next_addresses(&address_block, &input_block, &zero_block);
            }
            pseudo_rand = address_block.v[i % ARGON2_QWORDS_IN_BLOCK];
          } else {
            pseudo_rand = memory[prev_offset].v[0];
          }

          uint32_t ref_lane = (uint32_t)((pseudo_rand >> 32) % parallelism);
          if (pass == 0 && slice == 0) {
            ref_lane = lane;
          }
          uint32_t ref_index = index_alpha(
              pass, slice, i, segment_length, lane_length,
              (uint32_t)(pseudo_rand & 0xffffffffULL), ref_lane == lane);

          const block_t* ref_block = &memory[ref_lane * lane_length + ref_index];
          const block_t* prev_block = &memory[prev_offset];
          block_t* curr_block = &memory[curr_offset];

          fill_block(prev_block, ref_block, curr_block, pass != 0);

          prev_offset = curr_offset;
          curr_offset++;
        }
      }
    }
  }

  /* Finalize: XOR last block of every lane */
  block_t final_block = memory[lane_length - 1];
  for (uint32_t l = 1; l < parallelism; ++l) {
    const block_t* last = &memory[l * lane_length + (lane_length - 1)];
    for (size_t i = 0; i < ARGON2_QWORDS_IN_BLOCK; ++i) {
      final_block.v[i] ^= last->v[i];
    }
  }
  store_block(block_bytes, &final_block);
  blake2b_long(hash, hashlen, block_bytes, 1024);

  secure_zero(&final_block, sizeof(final_block));
  secure_zero(&input_block, sizeof(input_block));
  secure_zero(&address_block, sizeof(address_block));
  secure_zero(&zero_block, sizeof(zero_block));
  secure_zero(block_bytes, sizeof(block_bytes));
  secure_zero(memory, (size_t)memory_blocks * sizeof(block_t));
  free(memory);
  return 0;
}
