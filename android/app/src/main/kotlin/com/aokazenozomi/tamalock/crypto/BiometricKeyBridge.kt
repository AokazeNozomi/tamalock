package com.aokazenozomi.tamalock.crypto

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.security.keystore.StrongBoxUnavailableException
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import java.io.File
import java.security.InvalidAlgorithmParameterException
import java.security.KeyStore
import java.security.MessageDigest
import java.security.ProviderException
import java.security.SecureRandom
import java.security.UnrecoverableKeyException
import java.util.Arrays
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Hardware-backed 96-byte Post-Quantum seed wrapping using Android Keystore
 * (`StrongBox` preferred with automatic TEE fallback) gated by
 * [BiometricPrompt.CryptoObject].
 *
 * Wrapped ciphertext files live exclusively in `noBackupFilesDir/pq_seeds/`
 * with `allowBackup="false"`, and hardware keys are invalidated automatically
 * on new biometric enrollment (`setInvalidatedByBiometricEnrollment(true)`).
 *
 * Format v2 binds the unique Keystore alias + format version as AES-GCM AAD
 * and stages replacement keys under a fresh alias so an existing working key
 * is never deleted unless biometric authentication and atomic disk commit both
 * succeed.
 */
object BiometricKeyBridge {
    private const val KEYSTORE_PROVIDER = "AndroidKeyStore"
    private const val ALIAS_PREFIX = "tamalock.pq.seed."
    private const val SEED_LENGTH = 96
    internal const val FORMAT_VERSION_V1: Byte = 1
    internal const val FORMAT_VERSION_V2: Byte = 2
    private const val GCM_TAG_BITS = 128
    private const val TRANSFORMATION = "AES/GCM/NoPadding"

    private val secureRandom = SecureRandom()
    private val keystoreExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "tamalock-keystore").apply { isDaemon = true }
    }

    internal data class ParsedWrappedSeed(
        val version: Byte,
        val alias: String,
        val iv: ByteArray,
        val ciphertext: ByteArray,
    )

    fun detectBiometryKind(context: Context): String {
        val manager = BiometricManager.from(context)
        val status = manager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)
        if (status != BiometricManager.BIOMETRIC_SUCCESS) {
            return "none"
        }
        val pm = context.packageManager
        val hasFingerprint = pm.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)
        val hasFace = pm.hasSystemFeature(PackageManager.FEATURE_FACE)
        return when {
            hasFingerprint && hasFace -> "biometric"
            hasFingerprint -> "fingerprint"
            hasFace -> "face_unlock"
            else -> "biometric"
        }
    }

    fun createSeed96(
        activity: FragmentActivity,
        account: String,
        onSuccess: (ByteArray) -> Unit,
        onError: (code: String, message: String) -> Unit,
    ) {
        val normalizedAccount = account.trim().lowercase()
        if (normalizedAccount.isEmpty()) {
            onError("invalid_argument", "Account identifier must not be empty.")
            return
        }

        val appContext = activity.applicationContext
        val baseAlias = aliasFor(normalizedAccount)
        val stagingAlias = "$baseAlias.${UUID.randomUUID().toString().replace("-", "").take(12)}"
        val seedFile = seedFileFor(appContext, normalizedAccount)

        keystoreExecutor.execute {
            val previousAlias = readStoredAliasIfPresent(seedFile, baseAlias)
            val cipher: Cipher = try {
                generateAndInitEncryptCipher(appContext, stagingAlias)
            } catch (e: Exception) {
                deleteKeyStoreEntry(stagingAlias)
                onError("biometric_auth_failed", e.message ?: "Failed to initialize hardware keystore.")
                return@execute
            }

            activity.runOnUiThread {
                if (activity.isFinishing || activity.isDestroyed) {
                    keystoreExecutor.execute { deleteKeyStoreEntry(stagingAlias) }
                    onError("biometric_auth_failed", "Activity is no longer active.")
                    return@runOnUiThread
                }

                val completed = AtomicBoolean(false)
                val executor = ContextCompat.getMainExecutor(activity)
                val promptInfo = BiometricPrompt.PromptInfo.Builder()
                    .setTitle("Enable Biometric Unlock")
                    .setSubtitle("Authenticate to bind this box to device hardware security.")
                    .setNegativeButtonText("Cancel")
                    .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
                    .build()

                val prompt = BiometricPrompt(
                    activity,
                    executor,
                    object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                            if (!completed.compareAndSet(false, true)) return
                            val authedCipher = result.cryptoObject?.cipher
                            if (authedCipher == null) {
                                keystoreExecutor.execute { deleteKeyStoreEntry(stagingAlias) }
                                onError("biometric_auth_failed", "Missing authenticated cipher object.")
                                return
                            }
                            keystoreExecutor.execute {
                                val seed = ByteArray(SEED_LENGTH)
                                try {
                                    secureRandom.nextBytes(seed)
                                    authedCipher.updateAAD(aadForV2(stagingAlias))
                                    val iv = authedCipher.iv
                                    val ciphertext = authedCipher.doFinal(seed)
                                    writeWrappedSeedAtomically(
                                        seedFile,
                                        encodeWrappedSeedV2(stagingAlias, iv, ciphertext),
                                    )
                                    if (previousAlias != null && previousAlias != stagingAlias) {
                                        deleteKeyStoreEntry(previousAlias)
                                    }
                                    onSuccess(seed)
                                } catch (e: Exception) {
                                    Arrays.fill(seed, 0.toByte())
                                    deleteKeyStoreEntry(stagingAlias)
                                    onError("biometric_auth_failed", e.message ?: "Failed to wrap PQ seed.")
                                }
                            }
                        }

                        override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                            if (!completed.compareAndSet(false, true)) return
                            keystoreExecutor.execute { deleteKeyStoreEntry(stagingAlias) }
                            onError("biometric_auth_failed", errString.toString())
                        }
                    },
                )

                try {
                    prompt.authenticate(promptInfo, BiometricPrompt.CryptoObject(cipher))
                } catch (e: Exception) {
                    if (completed.compareAndSet(false, true)) {
                        keystoreExecutor.execute { deleteKeyStoreEntry(stagingAlias) }
                        onError("biometric_auth_failed", e.message ?: "Unable to present biometric prompt.")
                    }
                }
            }
        }
    }

    fun fetchSeed96(
        activity: FragmentActivity,
        account: String,
        reason: String,
        onSuccess: (ByteArray) -> Unit,
        onError: (code: String, message: String) -> Unit,
    ) {
        val normalizedAccount = account.trim().lowercase()
        if (normalizedAccount.isEmpty()) {
            onError("biometric_key_missing", "Account identifier must not be empty.")
            return
        }

        val appContext = activity.applicationContext
        val baseAlias = aliasFor(normalizedAccount)
        val seedFile = seedFileFor(appContext, normalizedAccount)

        keystoreExecutor.execute {
            if (!seedFile.exists()) {
                onError("biometric_key_missing", "Biometric PQ seed not found on this device.")
                return@execute
            }

            val parsed = try {
                decodeWrappedSeed(seedFile.readBytes(), baseAlias)
            } catch (e: Exception) {
                onError("biometric_key_missing", e.message ?: "Corrupted wrapped PQ seed.")
                return@execute
            }

            val cipher: Cipher = try {
                val secretKey = loadWrappingKey(parsed.alias)
                    ?: run {
                        onError("biometric_key_missing", "Hardware keystore key not found.")
                        return@execute
                    }
                Cipher.getInstance(TRANSFORMATION).apply {
                    init(Cipher.DECRYPT_MODE, secretKey, GCMParameterSpec(GCM_TAG_BITS, parsed.iv))
                }
            } catch (_: KeyPermanentlyInvalidatedException) {
                deleteSeed96(appContext, normalizedAccount)
                onError(
                    "biometric_key_missing",
                    "Biometric enrollment changed. Unlock with password and re-enable biometrics.",
                )
                return@execute
            } catch (_: UnrecoverableKeyException) {
                deleteSeed96(appContext, normalizedAccount)
                onError(
                    "biometric_key_missing",
                    "Hardware biometric key is no longer recoverable. Unlock with password and re-enable biometrics.",
                )
                return@execute
            } catch (e: Exception) {
                onError("biometric_auth_failed", e.message ?: "Failed to prepare biometric decryption.")
                return@execute
            }

            activity.runOnUiThread {
                if (activity.isFinishing || activity.isDestroyed) {
                    onError("biometric_auth_failed", "Activity is no longer active.")
                    return@runOnUiThread
                }

                val completed = AtomicBoolean(false)
                val executor = ContextCompat.getMainExecutor(activity)
                val promptInfo = BiometricPrompt.PromptInfo.Builder()
                    .setTitle("Unlock Box")
                    .setSubtitle(reason.ifBlank { "Authenticate to unlock your encrypted box." })
                    .setNegativeButtonText("Cancel")
                    .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
                    .build()

                val prompt = BiometricPrompt(
                    activity,
                    executor,
                    object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                            if (!completed.compareAndSet(false, true)) return
                            val authedCipher = result.cryptoObject?.cipher
                            if (authedCipher == null) {
                                onError("biometric_auth_failed", "Missing authenticated cipher object.")
                                return
                            }
                            keystoreExecutor.execute {
                                try {
                                    if (parsed.version >= FORMAT_VERSION_V2) {
                                        authedCipher.updateAAD(aadForV2(parsed.alias))
                                    }
                                    val seed = authedCipher.doFinal(parsed.ciphertext)
                                    if (seed.size != SEED_LENGTH) {
                                        Arrays.fill(seed, 0.toByte())
                                        onError("biometric_key_missing", "Unwrapped PQ seed has unexpected length.")
                                        return@execute
                                    }
                                    onSuccess(seed)
                                } catch (e: Exception) {
                                    onError("biometric_auth_failed", e.message ?: "Failed to unwrap PQ seed.")
                                }
                            }
                        }

                        override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                            if (!completed.compareAndSet(false, true)) return
                            onError("biometric_auth_failed", errString.toString())
                        }
                    },
                )

                try {
                    prompt.authenticate(promptInfo, BiometricPrompt.CryptoObject(cipher))
                } catch (e: Exception) {
                    if (completed.compareAndSet(false, true)) {
                        onError("biometric_auth_failed", e.message ?: "Unable to present biometric prompt.")
                    }
                }
            }
        }
    }

    fun deleteSeed96Async(
        context: Context,
        account: String,
        onComplete: () -> Unit,
    ) {
        val appContext = context.applicationContext
        keystoreExecutor.execute {
            try {
                deleteSeed96(appContext, account)
            } finally {
                onComplete()
            }
        }
    }

    fun deleteSeed96(context: Context, account: String) {
        val normalizedAccount = account.trim().lowercase()
        if (normalizedAccount.isEmpty()) return
        val baseAlias = aliasFor(normalizedAccount)
        val seedFile = seedFileFor(context, normalizedAccount)
        val storedAlias = readStoredAliasIfPresent(seedFile, baseAlias)
        if (storedAlias != null && storedAlias != baseAlias) {
            deleteKeyStoreEntry(storedAlias)
        }
        deleteKeyStoreEntry(baseAlias)
        secureDeleteFile(seedFile)
    }

    private fun generateAndInitEncryptCipher(context: Context, alias: String): Cipher {
        val hasStrongBox = context.packageManager.hasSystemFeature(
            PackageManager.FEATURE_STRONGBOX_KEYSTORE,
        )
        if (hasStrongBox) {
            try {
                val strongBoxKey = generateWrappingKeyInternal(alias, strongBox = true)
                return Cipher.getInstance(TRANSFORMATION).apply {
                    init(Cipher.ENCRYPT_MODE, strongBoxKey)
                }
            } catch (e: Exception) {
                if (e is StrongBoxUnavailableException ||
                    e is ProviderException ||
                    e is InvalidAlgorithmParameterException
                ) {
                    deleteKeyStoreEntry(alias)
                    // Fall through to TEE fallback.
                } else {
                    throw e
                }
            }
        }
        val teeKey = generateWrappingKeyInternal(alias, strongBox = false)
        return Cipher.getInstance(TRANSFORMATION).apply {
            init(Cipher.ENCRYPT_MODE, teeKey)
        }
    }

    private fun generateWrappingKeyInternal(alias: String, strongBox: Boolean): SecretKey {
        val keyGenerator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE_PROVIDER)
        val builder = KeyGenParameterSpec.Builder(
            alias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setRandomizedEncryptionRequired(true)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            builder.setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)
        } else {
            @Suppress("DEPRECATION")
            builder.setUserAuthenticationValidityDurationSeconds(-1)
        }

        if (strongBox) {
            builder.setIsStrongBoxBacked(true)
        }

        keyGenerator.init(builder.build())
        return keyGenerator.generateKey()
    }

    private fun loadWrappingKey(alias: String): SecretKey? {
        val ks = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
        if (!ks.containsAlias(alias)) return null
        return ks.getKey(alias, null) as? SecretKey
    }

    private fun deleteKeyStoreEntry(alias: String) {
        try {
            val ks = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
            if (ks.containsAlias(alias)) {
                ks.deleteEntry(alias)
            }
        } catch (_: Exception) {
            // Best-effort cleanup.
        }
    }

    private fun seedFileFor(context: Context, normalizedAccount: String): File {
        val dir = File(context.noBackupFilesDir, "pq_seeds")
        if (!dir.exists()) dir.mkdirs()
        return File(dir, "${sha256Hex(normalizedAccount)}.bin")
    }

    private fun aliasFor(normalizedAccount: String): String =
        ALIAS_PREFIX + sha256Hex(normalizedAccount)

    internal fun aadForV2(alias: String): ByteArray =
        "$alias:v2".toByteArray(Charsets.UTF_8)

    internal fun encodeWrappedSeedV2(
        alias: String,
        iv: ByteArray,
        ciphertext: ByteArray,
    ): ByteArray {
        val aliasBytes = alias.toByteArray(Charsets.UTF_8)
        require(aliasBytes.size in 1..255) { "Unexpected alias length: ${aliasBytes.size}" }
        require(iv.size in 12..64) { "Unexpected GCM IV length: ${iv.size}" }
        val payload = ByteArray(3 + aliasBytes.size + iv.size + ciphertext.size)
        var offset = 0
        payload[offset++] = FORMAT_VERSION_V2
        payload[offset++] = aliasBytes.size.toByte()
        System.arraycopy(aliasBytes, 0, payload, offset, aliasBytes.size)
        offset += aliasBytes.size
        payload[offset++] = iv.size.toByte()
        System.arraycopy(iv, 0, payload, offset, iv.size)
        offset += iv.size
        System.arraycopy(ciphertext, 0, payload, offset, ciphertext.size)
        return payload
    }

    internal fun decodeWrappedSeed(data: ByteArray, fallbackAlias: String): ParsedWrappedSeed {
        if (data.size < 2 + 12 + 16) {
            throw IllegalStateException("Wrapped PQ seed file is truncated.")
        }
        return when (val version = data[0]) {
            FORMAT_VERSION_V1 -> {
                val ivLen = data[1].toInt() and 0xFF
                if (ivLen < 12 || data.size < 2 + ivLen + 16) {
                    throw IllegalStateException("Invalid IV length in wrapped PQ seed.")
                }
                val iv = data.copyOfRange(2, 2 + ivLen)
                val ciphertext = data.copyOfRange(2 + ivLen, data.size)
                ParsedWrappedSeed(
                    version = version,
                    alias = fallbackAlias,
                    iv = iv,
                    ciphertext = ciphertext,
                )
            }
            FORMAT_VERSION_V2 -> {
                val aliasLen = data[1].toInt() and 0xFF
                if (aliasLen == 0 || data.size < 3 + aliasLen + 12 + 16) {
                    throw IllegalStateException("Invalid alias length in wrapped PQ seed.")
                }
                val alias = String(data, 2, aliasLen, Charsets.UTF_8)
                if (alias != fallbackAlias && !alias.startsWith("$fallbackAlias.")) {
                    throw IllegalStateException("Invalid keystore alias in wrapped PQ seed.")
                }
                val ivLenIdx = 2 + aliasLen
                val ivLen = data[ivLenIdx].toInt() and 0xFF
                val ivStart = ivLenIdx + 1
                if (ivLen < 12 || data.size < ivStart + ivLen + 16) {
                    throw IllegalStateException("Invalid IV length in wrapped PQ seed.")
                }
                val iv = data.copyOfRange(ivStart, ivStart + ivLen)
                val ciphertext = data.copyOfRange(ivStart + ivLen, data.size)
                ParsedWrappedSeed(
                    version = version,
                    alias = alias,
                    iv = iv,
                    ciphertext = ciphertext,
                )
            }
            else -> throw IllegalStateException("Unsupported wrapped PQ seed format version.")
        }
    }

    private fun readStoredAliasIfPresent(seedFile: File, fallbackAlias: String): String? {
        if (!seedFile.exists() || !seedFile.isFile) return null
        return try {
            decodeWrappedSeed(seedFile.readBytes(), fallbackAlias).alias
        } catch (_: Exception) {
            fallbackAlias
        }
    }

    private fun writeWrappedSeedAtomically(target: File, payload: ByteArray) {
        target.parentFile?.mkdirs()
        val tmp = File(target.parentFile, "${target.name}.tmp.${UUID.randomUUID()}")
        try {
            tmp.writeBytes(payload)
            if (!tmp.renameTo(target)) {
                target.writeBytes(payload)
                tmp.delete()
            }
        } finally {
            if (tmp.exists()) tmp.delete()
        }
    }

    private fun secureDeleteFile(file: File) {
        try {
            if (file.exists() && file.isFile) {
                val len = file.length().toInt().coerceAtMost(4096)
                if (len > 0) {
                    file.writeBytes(ByteArray(len))
                }
                file.delete()
            }
        } catch (_: Exception) {
            // Best-effort cleanup.
        }
    }

    internal fun sha256Hex(input: String): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(input.toByteArray(Charsets.UTF_8))
        return digest.joinToString("") { "%02x".format(it) }
    }
}
