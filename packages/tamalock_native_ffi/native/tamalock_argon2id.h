#ifndef TAMALOCK_ARGON2ID_H
#define TAMALOCK_ARGON2ID_H

#include <stddef.h>
#include <stdint.h>

#ifdef _WIN32
#define TAMALOCK_EXPORT __declspec(dllexport)
#else
#define TAMALOCK_EXPORT __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Securely zeroes memory in a manner resistant to compiler dead-store
 * elimination.
 */
TAMALOCK_EXPORT void tamalock_secure_zero(void* ptr, size_t len);

/*
 * Computes RFC 9106 Argon2id (version 0x13) raw hash.
 * Returns 0 on success, non-zero error code on invalid parameters or OOM.
 */
TAMALOCK_EXPORT int32_t tamalock_argon2id_hash_raw(
    uint32_t t_cost,
    uint32_t m_cost,
    uint32_t parallelism,
    const uint8_t* pwd,
    size_t pwdlen,
    const uint8_t* salt,
    size_t saltlen,
    uint8_t* hash,
    size_t hashlen);

#ifdef __cplusplus
}
#endif

#endif /* TAMALOCK_ARGON2ID_H */
