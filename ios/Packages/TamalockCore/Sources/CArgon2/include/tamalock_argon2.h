#ifndef TAMALOCK_ARGON2_H
#define TAMALOCK_ARGON2_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Securely zeroes memory in a manner resistant to compiler dead-store elimination.
void tamalock_secure_zero(void *ptr, size_t len);

/// Derives a key using RFC 9106 Argon2id (version 0x13).
/// Returns 0 on success, non-zero on invalid parameters or allocation failure.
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
);

#ifdef __cplusplus
}
#endif

#endif /* TAMALOCK_ARGON2_H */
