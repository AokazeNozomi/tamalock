package com.aokazenozomi.tamalock

import android.os.OperationCanceledException
import com.aokazenozomi.tamalock.crypto.AndroidSessionKeyHolder
import com.aokazenozomi.tamalock.crypto.BiometricKeyBridge
import com.aokazenozomi.tamalock.crypto.TamalockVaultCrypto
import com.aokazenozomi.tamalock.media.MediaMetadataHelper
import com.aokazenozomi.tamalock.transfer.AndroidClipboardAndShareHelper
import com.aokazenozomi.tamalock.transfer.AndroidFileTransferHelper
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.OutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.file.Files
import java.util.Base64
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

class AndroidBridgeUnitTest {

    @Before
    fun setUp() {
        AndroidSessionKeyHolder.resetForTesting()
        ShareReceiverActivity.registerLiveDelivery(null)
        ShareReceiverActivity.drainPendingSharedFiles()
    }

    @After
    fun tearDown() {
        AndroidSessionKeyHolder.resetForTesting()
        ShareReceiverActivity.registerLiveDelivery(null)
        ShareReceiverActivity.drainPendingSharedFiles()
    }

    // -------------------------------------------------------------------------
    // AndroidSessionKeyHolder tests
    // -------------------------------------------------------------------------

    @Test
    fun sessionKeyHolder_unlockCopyLockAndLockAll() {
        val boxA = "11111111-1111-4111-8111-111111111111"
        val boxB = "22222222-2222-4222-8222-222222222222"
        val keyA = ByteArray(32) { (it + 1).toByte() }
        val keyB = ByteArray(32) { (it + 41).toByte() }

        AndroidSessionKeyHolder.unlock(boxA.uppercase(), "Manga Vault", keyA)
        AndroidSessionKeyHolder.unlock(boxB, "Audio Vault", keyB)

        // Mutating caller buffers must not corrupt stored session keys.
        keyA.fill(0)
        keyB.fill(0)

        assertTrue(AndroidSessionKeyHolder.isUnlocked(boxA))
        assertTrue(AndroidSessionKeyHolder.isUnlocked(boxB.uppercase()))
        assertEquals(listOf(boxA, boxB), AndroidSessionKeyHolder.listUnlockedBoxIds())
        assertEquals("Manga Vault", AndroidSessionKeyHolder.getBoxName(boxA))

        val copyA = AndroidSessionKeyHolder.copyMasterKey(boxA)
        assertNotNull(copyA)
        assertArrayEquals(ByteArray(32) { (it + 1).toByte() }, copyA)

        // Mutating returned defensive copy must not mutate internal key.
        copyA!!.fill(99)
        val copyA2 = AndroidSessionKeyHolder.copyMasterKey(boxA)
        assertArrayEquals(ByteArray(32) { (it + 1).toByte() }, copyA2)

        // Lock single box removes only that box.
        AndroidSessionKeyHolder.lock(boxA.uppercase())
        assertFalse(AndroidSessionKeyHolder.isUnlocked(boxA))
        assertNull(AndroidSessionKeyHolder.copyMasterKey(boxA))
        assertTrue(AndroidSessionKeyHolder.isUnlocked(boxB))
        assertEquals(listOf(boxB), AndroidSessionKeyHolder.listUnlockedBoxIds())

        // Lock all clears remaining boxes.
        AndroidSessionKeyHolder.lockAll()
        assertFalse(AndroidSessionKeyHolder.isUnlocked(boxB))
        assertNull(AndroidSessionKeyHolder.copyMasterKey(boxB))
        assertTrue(AndroidSessionKeyHolder.listUnlockedBoxIds().isEmpty())
    }

    @Test
    fun sessionKeyHolder_zeroizesStoredReferenceOnLock() {
        val boxId = "33333333-3333-4333-8333-333333333333"
        val original = ByteArray(32) { 0x5A.toByte() }
        AndroidSessionKeyHolder.unlock(boxId, "Secrets", original)

        // Inspect internal map reference via reflection to prove in-place zeroization.
        val field = AndroidSessionKeyHolder::class.java.getDeclaredField("masterKeysByBoxId")
        field.isAccessible = true
        @Suppress("UNCHECKED_CAST")
        val internalMap = field.get(AndroidSessionKeyHolder) as Map<String, ByteArray>
        val storedRef = internalMap[boxId]
        assertNotNull(storedRef)
        assertTrue(storedRef!!.all { it == 0x5A.toByte() })

        AndroidSessionKeyHolder.lock(boxId)
        assertTrue("Stored key bytes must be zeroized in-place on lock()", storedRef.all { it == 0.toByte() })
    }

    @Test
    fun sessionKeyHolder_zeroizesAllReferencesOnLockAll() {
        val box1 = "44444444-4444-4444-8444-444444444444"
        val box2 = "55555555-5555-4555-8555-555555555555"
        AndroidSessionKeyHolder.unlock(box1, "One", ByteArray(32) { 0x11 })
        AndroidSessionKeyHolder.unlock(box2, "Two", ByteArray(32) { 0x22 })

        val field = AndroidSessionKeyHolder::class.java.getDeclaredField("masterKeysByBoxId")
        field.isAccessible = true
        @Suppress("UNCHECKED_CAST")
        val internalMap = field.get(AndroidSessionKeyHolder) as Map<String, ByteArray>
        val ref1 = internalMap[box1]!!
        val ref2 = internalMap[box2]!!

        AndroidSessionKeyHolder.lockAll()
        assertTrue(ref1.all { it == 0.toByte() })
        assertTrue(ref2.all { it == 0.toByte() })
        assertTrue(AndroidSessionKeyHolder.listUnlockedBoxIds().isEmpty())
    }

    @Test(expected = IllegalArgumentException::class)
    fun sessionKeyHolder_rejectsWrongKeySize() {
        AndroidSessionKeyHolder.unlock(
            "66666666-6666-4666-8666-666666666666",
            "Bad",
            ByteArray(16),
        )
    }

    @Test
    fun sessionKeyHolder_syncDomainsUpdatesCatalogAndPreservesUnlocked() {
        val box1 = "77777777-7777-4777-8777-777777777777"
        val box2 = "88888888-8888-4888-8888-888888888888"
        AndroidSessionKeyHolder.unlock(box1, "Active Box", ByteArray(32) { 7 })

        AndroidSessionKeyHolder.syncDomains(
            listOf(AndroidSessionKeyHolder.BoxMetadata(box2, "Locked Box")),
        )
        val knownIds = AndroidSessionKeyHolder.listKnownBoxes().map { it.id }
        assertTrue(knownIds.contains(box2))
        assertTrue(knownIds.contains(box1))
    }

    // -------------------------------------------------------------------------
    // MediaMetadataHelper classification, MIME, filename & URI validation tests
    // -------------------------------------------------------------------------

    @Test
    fun mediaMetadataHelper_classifiesKindsAccurately() {
        assertEquals("photo", MediaMetadataHelper.classifyKind("image/jpeg", "IMG_001.JPG"))
        assertEquals("photo", MediaMetadataHelper.classifyKind("application/octet-stream", "sunset.heic"))
        assertEquals("photo", MediaMetadataHelper.classifyKind(null, "scan.webp"))

        assertEquals("video", MediaMetadataHelper.classifyKind("video/mp4", "clip.mp4"))
        assertEquals("video", MediaMetadataHelper.classifyKind("application/octet-stream", "movie.mkv"))

        assertEquals("audio", MediaMetadataHelper.classifyKind("audio/flac", "track01.flac"))
        assertEquals("audio", MediaMetadataHelper.classifyKind(null, "voice.m4a"))
        assertEquals("audio", MediaMetadataHelper.classifyKind(null, "podcast.opus"))

        assertEquals("comic", MediaMetadataHelper.classifyKind("application/pdf", "volume1.pdf"))
        assertEquals("comic", MediaMetadataHelper.classifyKind("application/zip", "chapter01.cbz"))
        assertEquals("comic", MediaMetadataHelper.classifyKind("application/octet-stream", "issue02.cbr"))
        assertEquals("comic", MediaMetadataHelper.classifyKind(null, "archive03.cb7"))

        assertEquals("file", MediaMetadataHelper.classifyKind("text/plain", "notes.txt"))
        assertEquals("file", MediaMetadataHelper.classifyKind("application/zip", "backup.zip"))
        assertEquals("file", MediaMetadataHelper.classifyKind(null, "unknown.xyz"))
    }

    @Test
    fun mediaMetadataHelper_infersMimeTypesWithGenericFallback() {
        assertEquals("image/heic", MediaMetadataHelper.inferMimeType("photo.HEIC", "application/octet-stream"))
        assertEquals("video/x-matroska", MediaMetadataHelper.inferMimeType("episode.mkv", "*/*"))
        assertEquals("audio/flac", MediaMetadataHelper.inferMimeType("lossless.flac", null))
        assertEquals("application/pdf", MediaMetadataHelper.inferMimeType("book.pdf", ""))
        assertEquals("image/png", MediaMetadataHelper.inferMimeType("noext", "image/png"))
        assertEquals("application/octet-stream", MediaMetadataHelper.inferMimeType("mystery.zzz", null))
    }

    @Test
    fun mediaMetadataHelper_sanitizesPathTraversalAndIllegalChars() {
        assertEquals("passwd", MediaMetadataHelper.sanitizeFileName("../../etc/passwd"))
        assertEquals("secret.pdf", MediaMetadataHelper.sanitizeFileName("..\\..\\Windows\\secret.pdf"))
        assertEquals("photo_2026_01_.jpg", MediaMetadataHelper.sanitizeFileName("photo:2026*01?.jpg"))
        assertEquals("clean.txt", MediaMetadataHelper.sanitizeFileName("cl\u0000e\nan.txt"))
        assertEquals("item.bin", MediaMetadataHelper.sanitizeFileName("..."))
        assertEquals("item.bin", MediaMetadataHelper.sanitizeFileName("   "))
        assertEquals("item.bin", MediaMetadataHelper.sanitizeFileName(null))
        assertEquals("normal_file.cbz", MediaMetadataHelper.sanitizeFileName("normal_file.cbz"))
    }

    @Test
    fun mediaMetadataHelper_truncatesLongFilenamesPreservingExtension() {
        val longName = "a".repeat(250) + ".cbz"
        val sanitized = MediaMetadataHelper.sanitizeFileName(longName)
        assertTrue(sanitized.length <= 180)
        assertTrue(sanitized.endsWith(".cbz"))
    }

    @Test
    fun mediaMetadataHelper_computesBoundedThumbnailDimensions() {
        assertEquals(480 to 270, MediaMetadataHelper.computeBoundedThumbnailSize(1920, 1080, 480))
        assertEquals(360 to 480, MediaMetadataHelper.computeBoundedThumbnailSize(1500, 2000, 480))
        assertEquals(320 to 240, MediaMetadataHelper.computeBoundedThumbnailSize(320, 240, 480))
        assertEquals(0 to 0, MediaMetadataHelper.computeBoundedThumbnailSize(0, 100, 480))
    }

    @Test
    fun mediaMetadataHelper_rejectsUnsafeAndOwnAuthorityUris() {
        val pkg = "com.aokazenozomi.tamalock"

        // Valid external content:// providers
        assertTrue(
            MediaMetadataHelper.isSafeExternalContentUri(
                pkg,
                "content",
                "com.android.providers.downloads.documents",
            ),
        )
        assertTrue(MediaMetadataHelper.isSafeExternalContentUri(pkg, "content", "media"))
        assertTrue(
            MediaMetadataHelper.isSafeExternalContentUri(
                pkg,
                "content",
                "com.aokazenozomi.tamalock_other.provider",
            ),
        )

        // Reject file:// and non-content schemes
        assertFalse(MediaMetadataHelper.isSafeExternalContentUri(pkg, "file", ""))
        assertFalse(MediaMetadataHelper.isSafeExternalContentUri(pkg, "file", null))
        assertFalse(MediaMetadataHelper.isSafeExternalContentUri(pkg, "android.resource", pkg))
        assertFalse(MediaMetadataHelper.isSafeExternalContentUri(pkg, "http", "example.com"))
        assertFalse(MediaMetadataHelper.isSafeExternalContentUri(pkg, null, "media"))

        // Reject missing/blank authority
        assertFalse(MediaMetadataHelper.isSafeExternalContentUri(pkg, "content", null))
        assertFalse(MediaMetadataHelper.isSafeExternalContentUri(pkg, "content", ""))
        assertFalse(MediaMetadataHelper.isSafeExternalContentUri(pkg, "content", "   "))

        // Reject Tamalock's own package & sub-authorities (case-insensitive & userinfo bypass)
        assertFalse(MediaMetadataHelper.isSafeExternalContentUri(pkg, "content", pkg))
        assertFalse(MediaMetadataHelper.isSafeExternalContentUri(pkg, "content", "$pkg.fileprovider"))
        assertFalse(MediaMetadataHelper.isSafeExternalContentUri(pkg, "content", "$pkg.documents"))
        assertFalse(MediaMetadataHelper.isSafeExternalContentUri(pkg, "content", "COM.AOKAZENOZOMI.TAMALOCK.FILEPROVIDER"))
        assertFalse(MediaMetadataHelper.isSafeExternalContentUri(pkg, "content", "attacker@$pkg.fileprovider"))
        assertFalse(MediaMetadataHelper.isSafeExternalContentUri(pkg, "content", "$pkg:8080"))
    }

    // -------------------------------------------------------------------------
    // BiometricKeyBridge & ShareReceiverActivity helpers
    // -------------------------------------------------------------------------

    @Test
    fun biometricKeyBridge_sha256HexIsDeterministicAnd64Chars() {
        val hash1 = BiometricKeyBridge.sha256Hex("tamalock.pq.v2.box-1")
        val hash2 = BiometricKeyBridge.sha256Hex("tamalock.pq.v2.box-1")
        assertEquals(64, hash1.length)
        assertEquals(hash1, hash2)
        assertTrue(hash1.all { it in '0'..'9' || it in 'a'..'f' })
    }

    @Test
    fun biometricKeyBridge_wrappedSeedV2RoundTripAndV1Compat() {
        val baseAlias = "tamalock.pq.seed.abcdef0123456789"
        val alias = "$baseAlias.staging1"
        val iv = ByteArray(12) { (it + 1).toByte() }
        val ct = ByteArray(96 + 16) { (it * 3).toByte() }

        val encodedV2 = BiometricKeyBridge.encodeWrappedSeedV2(alias, iv, ct)
        val parsedV2 = BiometricKeyBridge.decodeWrappedSeed(encodedV2, baseAlias)
        assertEquals(BiometricKeyBridge.FORMAT_VERSION_V2, parsedV2.version)
        assertEquals(alias, parsedV2.alias)
        assertArrayEquals(iv, parsedV2.iv)
        assertArrayEquals(ct, parsedV2.ciphertext)
        assertEquals("$alias:v2", String(BiometricKeyBridge.aadForV2(alias), Charsets.UTF_8))

        // Exact baseAlias match is also valid.
        val encodedBase = BiometricKeyBridge.encodeWrappedSeedV2(baseAlias, iv, ct)
        val parsedBase = BiometricKeyBridge.decodeWrappedSeed(encodedBase, baseAlias)
        assertEquals(baseAlias, parsedBase.alias)

        // Different box's alias or prefix-without-dot spoofing MUST be rejected.
        try {
            BiometricKeyBridge.decodeWrappedSeed(encodedV2, "tamalock.pq.seed.otherbox")
            fail("Expected IllegalStateException when v2 alias belongs to a different box")
        } catch (_: IllegalStateException) {
            // Expected
        }
        val spoofedPrefix = BiometricKeyBridge.encodeWrappedSeedV2("${baseAlias}extra", iv, ct)
        try {
            BiometricKeyBridge.decodeWrappedSeed(spoofedPrefix, baseAlias)
            fail("Expected IllegalStateException when v2 alias shares prefix without '.' separator")
        } catch (_: IllegalStateException) {
            // Expected
        }

        // v1 backward compatibility
        val encodedV1 = ByteArray(2 + iv.size + ct.size)
        encodedV1[0] = BiometricKeyBridge.FORMAT_VERSION_V1
        encodedV1[1] = iv.size.toByte()
        System.arraycopy(iv, 0, encodedV1, 2, iv.size)
        System.arraycopy(ct, 0, encodedV1, 2 + iv.size, ct.size)

        val fallbackAlias = "tamalock.pq.seed.legacy"
        val parsedV1 = BiometricKeyBridge.decodeWrappedSeed(encodedV1, fallbackAlias)
        assertEquals(BiometricKeyBridge.FORMAT_VERSION_V1, parsedV1.version)
        assertEquals(fallbackAlias, parsedV1.alias)
        assertArrayEquals(iv, parsedV1.iv)
        assertArrayEquals(ct, parsedV1.ciphertext)
    }

    @Test
    fun shareReceiverActivity_queuesPendingFilesForColdStartAndDeliversLive() {
        val batch1 = listOf(mapOf("path" to "/tmp/a.jpg", "name" to "a.jpg", "kind" to "photo"))
        ShareReceiverActivity.enqueueOrDeliver(batch1)

        val drained = ShareReceiverActivity.drainPendingSharedFiles()
        assertEquals(1, drained.size)
        assertEquals("a.jpg", drained[0]["name"])
        assertTrue(ShareReceiverActivity.drainPendingSharedFiles().isEmpty())

        val delivered = ArrayList<List<Map<String, Any?>>>()
        ShareReceiverActivity.registerLiveDelivery { delivered.add(it) }
        val batch2 = listOf(mapOf("path" to "/tmp/b.pdf", "name" to "b.pdf", "kind" to "comic"))
        ShareReceiverActivity.enqueueOrDeliver(batch2)
        assertEquals(1, delivered.size)
        assertEquals("b.pdf", delivered[0][0]["name"])
    }

    @Test
    fun shareReceiverActivity_coldStartProtectedUntilTakePendingAndAtomicLiveBind() {
        val stagingRoot = Files.createTempDirectory("lb_share_coldstart_").toFile()
        val batchDir = File(stagingRoot, "batch-cold").apply { mkdirs() }
        val stagedFile = File(batchDir, "shared.jpg").apply { writeText("img") }
        try {
            val coldBatch = listOf(
                mapOf(
                    "path" to stagedFile.absolutePath,
                    "name" to "shared.jpg",
                    "kind" to "photo",
                ),
            )
            ShareReceiverActivity.enqueueOrDeliver(coldBatch)

            // Before Dart invokes takePendingSharedFiles, pendingSharedFiles stays populated
            // and its staging directory is protected from startup cleanupStaleShareDirs().
            val protectedBeforeDrain = ShareReceiverActivity.protectedStagingDirPaths()
            assertTrue(
                "Cold-start staging directory must be protected until takePendingSharedFiles drains it",
                protectedBeforeDrain.contains(batchDir.canonicalPath),
            )

            // Atomically drain pending files and register live delivery for subsequent warm shares.
            val liveBatches = ArrayList<List<Map<String, Any?>>>()
            val drained = ShareReceiverActivity.drainPendingAndRegisterLiveDelivery { files ->
                liveBatches.add(files)
            }
            assertEquals(1, drained.size)
            assertEquals("shared.jpg", drained[0]["name"])
            assertTrue("Cold-start batch must not be double-delivered to live callback", liveBatches.isEmpty())
            assertTrue(ShareReceiverActivity.drainPendingSharedFiles().isEmpty())
            assertFalse(ShareReceiverActivity.protectedStagingDirPaths().contains(batchDir.canonicalPath))

            // Subsequent warm share delivers immediately via the registered live callback.
            val warmBatch = listOf(
                mapOf("path" to "/tmp/warm.pdf", "name" to "warm.pdf", "kind" to "comic"),
            )
            ShareReceiverActivity.enqueueOrDeliver(warmBatch)
            assertEquals(1, liveBatches.size)
            assertEquals("warm.pdf", liveBatches[0][0]["name"])
            assertTrue(ShareReceiverActivity.drainPendingSharedFiles().isEmpty())

            // After detach clears live delivery, new shares queue back into pendingSharedFiles.
            ShareReceiverActivity.registerLiveDelivery(null)
            ShareReceiverActivity.enqueueOrDeliver(coldBatch)
            assertTrue(ShareReceiverActivity.protectedStagingDirPaths().contains(batchDir.canonicalPath))
        } finally {
            AndroidFileTransferHelper.deleteRecursivelyNoFollow(stagingRoot)
        }
    }

    @Test
    fun mediaPlaybackService_clearCachedArtworkBytesZeroizesInPlace() {
        val raw = ByteArray(64) { 0x42.toByte() }
        val replaceMethod = MediaPlaybackService.Companion::class.java
            .getDeclaredMethod("replaceCachedArtworkBytes", ByteArray::class.java)
        replaceMethod.isAccessible = true
        replaceMethod.invoke(MediaPlaybackService.Companion, raw)

        val field = MediaPlaybackService::class.java.getDeclaredField("cachedArtworkBytes")
        field.isAccessible = true
        val storedRef = field.get(null) as? ByteArray
        assertNotNull(storedRef)
        assertTrue(storedRef!!.all { it == 0x42.toByte() })

        MediaPlaybackService.clearCachedArtworkBytes()
        assertTrue("Cached artwork bytes must be zeroized in-place", storedRef.all { it == 0.toByte() })
        assertNull(field.get(null))
    }

    // -------------------------------------------------------------------------
    // TamalockDocumentsProvider golden vector crypto & CRDT replay parity tests
    // -------------------------------------------------------------------------

    @Test
    fun documentsProvider_hkdfSha512MatchesGoldenVectors() {
        val vectors = loadGoldenVectors()
        val hkdf = vectors.getJSONObject("hkdfSha512Subkeys")
        val masterKey = hexToBytes(hkdf.getString("masterKeyHex"))
        val itemUuid = hkdf.getString("itemUuid")
        val subUuid = hkdf.getString("subUuid")
        val deviceId = hkdf.getString("deviceId")

        assertEquals(
            hkdf.getString("itemKeyHex"),
            bytesToHex(
                TamalockVaultCrypto.hkdfSha512(
                    masterKey,
                    "tamalock.v2.item:$itemUuid".toByteArray(Charsets.UTF_8),
                    32,
                ),
            ),
        )
        assertEquals(
            hkdf.getString("itemNoncePrefixHex"),
            bytesToHex(
                TamalockVaultCrypto.hkdfSha512(
                    masterKey,
                    "tamalock.v2.item-nonce:$itemUuid".toByteArray(Charsets.UTF_8),
                    4,
                ),
            ),
        )
        assertEquals(
            hkdf.getString("thumbKeyHex"),
            bytesToHex(
                TamalockVaultCrypto.hkdfSha512(
                    masterKey,
                    "tamalock.v2.thumb:$itemUuid".toByteArray(Charsets.UTF_8),
                    32,
                ),
            ),
        )
        assertEquals(
            hkdf.getString("subKeyHex"),
            bytesToHex(
                TamalockVaultCrypto.hkdfSha512(
                    masterKey,
                    "tamalock.v2.sub:$subUuid".toByteArray(Charsets.UTF_8),
                    32,
                ),
            ),
        )
        assertEquals(
            hkdf.getString("metaKeyHex"),
            bytesToHex(
                TamalockVaultCrypto.hkdfSha512(
                    masterKey,
                    "tamalock.v2.meta:$deviceId".toByteArray(Charsets.UTF_8),
                    32,
                ),
            ),
        )
        assertEquals(
            hkdf.getString("headerKeyHex"),
            bytesToHex(
                TamalockVaultCrypto.hkdfSha512(
                    masterKey,
                    "tamalock.v2.header".toByteArray(Charsets.UTF_8),
                    32,
                ),
            ),
        )
    }

    @Test
    fun documentsProvider_tml2ChunkDecryptionMatchesGoldenVectorAndRejectsTampering() {
        val vectors = loadGoldenVectors()
        val chunked = vectors.getJSONObject("chunkedCipherV2")
        val masterKey = hexToBytes(chunked.getString("masterKeyHex"))
        val itemUuid = chunked.getString("itemUuid")
        val expectedPlaintext = Base64.getDecoder().decode(chunked.getString("plaintextB64"))
        val encrypted = Base64.getDecoder().decode(chunked.getString("encryptedB64"))

        // 1. Valid TML2 stream decrypts to exact golden plaintext
        val out = ByteArrayOutputStream()
        TamalockVaultCrypto.decryptTml2Stream(
            input = ByteArrayInputStream(encrypted),
            fileLen = encrypted.size.toLong(),
            expectedItemUuid = itemUuid,
            masterKey = masterKey,
            output = out,
        )
        assertArrayEquals(expectedPlaintext, out.toByteArray())

        // 2. Flipping a single ciphertext byte MUST throw AEADBadTagException
        val tampered = encrypted.copyOf()
        tampered[tampered.size - 1] = (tampered[tampered.size - 1].toInt() xor 0x01).toByte()
        try {
            TamalockVaultCrypto.decryptTml2Stream(
                input = ByteArrayInputStream(tampered),
                fileLen = tampered.size.toLong(),
                expectedItemUuid = itemUuid,
                masterKey = masterKey,
                output = ByteArrayOutputStream(),
            )
            fail("Expected AEADBadTagException on tampered TML2 ciphertext")
        } catch (_: AEADBadTagException) {
            // Expected
        }

        // 3. Non-zero reserved header byte at offset 5..7 MUST fail
        val badReservedLow = encrypted.copyOf()
        badReservedLow[6] = 0x01
        try {
            TamalockVaultCrypto.decryptTml2Stream(
                input = ByteArrayInputStream(badReservedLow),
                fileLen = badReservedLow.size.toLong(),
                expectedItemUuid = itemUuid,
                masterKey = masterKey,
                output = ByteArrayOutputStream(),
            )
            fail("Expected IllegalStateException on non-zero header[6]")
        } catch (_: IllegalStateException) {
            // Expected
        }

        // 4. Non-zero reserved header byte at offset 36..47 MUST fail
        val badReservedHigh = encrypted.copyOf()
        badReservedHigh[40] = 0x7F
        try {
            TamalockVaultCrypto.decryptTml2Stream(
                input = ByteArrayInputStream(badReservedHigh),
                fileLen = badReservedHigh.size.toLong(),
                expectedItemUuid = itemUuid,
                masterKey = masterKey,
                output = ByteArrayOutputStream(),
            )
            fail("Expected IllegalStateException on non-zero header[40]")
        } catch (_: IllegalStateException) {
            // Expected
        }

        // 5. plaintextSize > 1 TiB MUST fail
        val oversized = encrypted.copyOf()
        ByteBuffer.wrap(oversized).order(ByteOrder.BIG_ENDIAN).putLong(12, (1L shl 40) + 1L)
        try {
            TamalockVaultCrypto.decryptTml2Stream(
                input = ByteArrayInputStream(oversized),
                fileLen = oversized.size.toLong(),
                expectedItemUuid = itemUuid,
                masterKey = masterKey,
                output = ByteArrayOutputStream(),
            )
            fail("Expected IllegalStateException on plaintextSize > 1 TiB")
        } catch (_: IllegalStateException) {
            // Expected
        }

        // 6. Locking the box mid-stream MUST cancel TML2 decryption immediately
        val boxId = "99999999-9999-4999-8999-999999999999"
        AndroidSessionKeyHolder.unlock(boxId, "LockTest", masterKey)
        AndroidSessionKeyHolder.lock(boxId)
        try {
            TamalockVaultCrypto.decryptTml2Stream(
                input = ByteArrayInputStream(encrypted),
                fileLen = encrypted.size.toLong(),
                expectedItemUuid = itemUuid,
                masterKey = masterKey,
                output = ByteArrayOutputStream(),
                isCanceled = { !AndroidSessionKeyHolder.isUnlocked(boxId) },
            )
            fail("Expected OperationCanceledException when box is locked")
        } catch (_: OperationCanceledException) {
            // Expected
        }
    }

    @Test
    fun documentsProvider_crdtMetaReplaySupportsGoldenVectorsAndExtensionDeviceIds() {
        val vectors = loadGoldenVectors()
        val crdt = vectors.getJSONObject("crdtMetadataLogs")
        val boxId = crdt.getString("boxId")
        val masterKey = hexToBytes(crdt.getString("masterKeyHex"))
        val deviceA = crdt.getString("deviceA") // "device-iphone-17"
        val deviceB = crdt.getString("deviceB") // "device-ipad-pro"
        val logABytes = Base64.getDecoder().decode(crdt.getString("sealedLogAB64"))
        val logBBytes = Base64.getDecoder().decode(crdt.getString("sealedLogBB64"))
        val expectedFolderName = crdt.getString("expectedFolderName")

        // Verify SAFE_ID_REGEX accepts device IDs and iOS/macOS extension IDs
        assertEquals("device-iphone-17", TamalockVaultCrypto.parseSafeId("device-iphone-17"))
        assertEquals(
            "11223344-5566-4777-8888-99aabbccddee-share",
            TamalockVaultCrypto.parseSafeId("11223344-5566-4777-8888-99aabbccddee-share"),
        )
        assertEquals(
            "11223344-5566-4777-8888-99aabbccddee-fp",
            TamalockVaultCrypto.parseSafeId("11223344-5566-4777-8888-99aabbccddee-fp"),
        )
        assertNull(TamalockVaultCrypto.parseSafeId("../escape"))
        assertNull(TamalockVaultCrypto.parseSafeId("-leading-dash"))
        assertNull(TamalockVaultCrypto.parseSafeId("a".repeat(65)))

        val tmpDir = Files.createTempDirectory("lb_meta_test_").toFile()
        try {
            val fileA = File(tmpDir, "$deviceA.tmm").apply { writeBytes(logABytes) }
            val fileB = File(tmpDir, "$deviceB.tmm").apply { writeBytes(logBBytes) }

            val goldenIndex = TamalockVaultCrypto.replayMetaLogFiles(
                boxId = boxId,
                masterKey = masterKey,
                logFiles = listOf(fileB, fileA),
            )
            assertTrue(
                "Expected golden folder '$expectedFolderName' to be replayed",
                goldenIndex.folders.values.any { it.name == expectedFolderName },
            )

            // Now add iOS Share Extension (<uuid>-share.tmm) + FileProvider (<uuid>-fp.tmm) logs:
            // - share extension adds two items (one regular, one attached subtitle sidecar)
            // - fp extension deletes a third item added earlier (must NOT resurrect!)
            val shareDeviceId = "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee-share"
            val fpDeviceId = "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee-fp"
            val itemKeepId = "10000000-0000-4000-8000-000000000001"
            val itemSidecarId = "10000000-0000-4000-8000-000000000002"
            val itemDeletedId = "10000000-0000-4000-8000-000000000003"

            val shareLogJson = JSONObject().apply {
                put("version", 2)
                put(
                    "ops",
                    JSONArray().apply {
                        put(
                            makeOp(
                                kind = "upsert_item",
                                targetId = itemKeepId,
                                wallMs = 1_700_000_000_000L,
                                deviceId = shareDeviceId,
                                payload = JSONObject().apply {
                                    put("name", "shared_photo.jpg")
                                    put("mimeType", "image/jpeg")
                                    put("sizeBytes", 12345L)
                                },
                            ),
                        )
                        put(
                            makeOp(
                                kind = "upsert_item",
                                targetId = itemSidecarId,
                                wallMs = 1_700_000_000_001L,
                                deviceId = shareDeviceId,
                                payload = JSONObject().apply {
                                    put("name", "track.srt")
                                    put("mimeType", "application/x-subrip")
                                    put("sizeBytes", 512L)
                                    put("attachedToItemId", itemKeepId)
                                },
                            ),
                        )
                        put(
                            makeOp(
                                kind = "upsert_item",
                                targetId = itemDeletedId,
                                wallMs = 1_700_000_000_002L,
                                deviceId = shareDeviceId,
                                payload = JSONObject().apply {
                                    put("name", "to_delete.txt")
                                    put("mimeType", "text/plain")
                                    put("sizeBytes", 10L)
                                },
                            ),
                        )
                    },
                )
            }
            val fpLogJson = JSONObject().apply {
                put("version", 2)
                put(
                    "ops",
                    JSONArray().apply {
                        put(
                            makeOp(
                                kind = "delete_item",
                                targetId = itemDeletedId,
                                wallMs = 1_700_000_000_500L,
                                deviceId = fpDeviceId,
                                payload = JSONObject(),
                            ),
                        )
                    },
                )
            }

            val shareFile = File(tmpDir, "$shareDeviceId.tmm").apply {
                writeBytes(sealMetaLog(boxId, shareDeviceId, masterKey, shareLogJson))
            }
            val fpFile = File(tmpDir, "$fpDeviceId.tmm").apply {
                writeBytes(sealMetaLog(boxId, fpDeviceId, masterKey, fpLogJson))
            }
            // Symlinked .tmm log must be ignored!
            val symlinkDeviceId = "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee-sym"
            val symlinkTarget = File(tmpDir, "outside.dat").apply { writeBytes(shareFile.readBytes()) }
            val symlinkFile = File(tmpDir, "$symlinkDeviceId.tmm")
            Files.createSymbolicLink(symlinkFile.toPath(), symlinkTarget.toPath())

            val merged = TamalockVaultCrypto.replayMetaLogFiles(
                boxId = boxId,
                masterKey = masterKey,
                logFiles = listOf(fileA, fileB, shareFile, fpFile, symlinkFile),
            )
            assertNotNull(merged.items[itemKeepId])
            assertEquals("shared_photo.jpg", merged.items[itemKeepId]!!.name)
            assertNull(merged.items[itemKeepId]!!.attachedToItemId)

            // Sidecar carries attachedToItemId so queryChildDocuments filters it out
            assertNotNull(merged.items[itemSidecarId])
            assertEquals(itemKeepId, merged.items[itemSidecarId]!!.attachedToItemId)

            // Deleted item from <uuid>-fp.tmm must NOT be resurrected
            assertNull(merged.items[itemDeletedId])
        } finally {
            AndroidFileTransferHelper.deleteRecursivelyNoFollow(tmpDir)
        }
    }

    // -------------------------------------------------------------------------
    // AndroidPlatformBridge canonical cleanupDirPath & writable dir checks
    // -------------------------------------------------------------------------

    @Test
    fun platformBridge_validateShareCleanupDirRejectsTraversalAndSymlinks() {
        val sandbox = Files.createTempDirectory("lb_cache_sandbox_").toFile()
        val cacheDir = File(sandbox, "cache").apply { mkdirs() }
        val outsideDir = File(sandbox, "outside").apply { mkdirs() }
        val filesDir = File(sandbox, "files").apply { mkdirs() }
        try {
            val validShareDir = File(cacheDir, "tamalock_share_12345").apply { mkdirs() }
            val validNestedDir = File(File(cacheDir, "tamalock_share"), "batch-1").apply { mkdirs() }
            val validFile = File(validShareDir, "photo.jpg").apply { writeText("ok") }
            val otherCacheDir = File(cacheDir, "other_cache").apply { mkdirs() }

            // Valid paths
            assertNotNull(AndroidClipboardAndShareHelper.validateShareCleanupDir(cacheDir, validShareDir.absolutePath))
            assertNotNull(AndroidClipboardAndShareHelper.validateShareCleanupDir(cacheDir, validNestedDir.absolutePath))
            assertNotNull(AndroidClipboardAndShareHelper.validateShareStagedFile(cacheDir, validFile.absolutePath))

            // Reject cacheDir itself, non-tamalock_share dirs, traversal, and outside dirs
            assertNull(AndroidClipboardAndShareHelper.validateShareCleanupDir(cacheDir, cacheDir.absolutePath))
            assertNull(AndroidClipboardAndShareHelper.validateShareCleanupDir(cacheDir, otherCacheDir.absolutePath))
            assertNull(AndroidClipboardAndShareHelper.validateShareCleanupDir(cacheDir, outsideDir.absolutePath))
            assertNull(AndroidClipboardAndShareHelper.validateShareCleanupDir(cacheDir, "${cacheDir.absolutePath}/tamalock_share_x/../../files"))
            assertNull(AndroidClipboardAndShareHelper.validateShareCleanupDir(cacheDir, filesDir.absolutePath))
            assertNull(AndroidClipboardAndShareHelper.validateShareCleanupDir(cacheDir, ""))

            // Reject symlinks pointing outside cacheDir
            val symlinkDir = File(cacheDir, "tamalock_share_symlink")
            Files.createSymbolicLink(symlinkDir.toPath(), outsideDir.toPath())
            assertNull(AndroidClipboardAndShareHelper.validateShareCleanupDir(cacheDir, symlinkDir.absolutePath))

            val outsideFile = File(outsideDir, "secret.bin").apply { writeText("secret") }
            assertNull(
                AndroidClipboardAndShareHelper.validateShareStagedFile(
                    cacheDir,
                    File(symlinkDir, "secret.bin").absolutePath,
                ),
            )
            val symlinkFile = File(validShareDir, "link.bin")
            Files.createSymbolicLink(symlinkFile.toPath(), outsideFile.toPath())
            assertNull(AndroidClipboardAndShareHelper.validateShareStagedFile(cacheDir, symlinkFile.absolutePath))
        } finally {
            AndroidFileTransferHelper.deleteRecursivelyNoFollow(sandbox)
        }
    }

    @Test
    fun platformBridge_verifyWritableDirectoryChecksRealAccessAndCleansProbe() {
        val tmpDir = Files.createTempDirectory("lb_writable_test_").toFile()
        val symlinkDir = File(tmpDir.parentFile, "lb_writable_sym_${System.nanoTime()}")
        try {
            assertTrue(AndroidFileTransferHelper.verifyWritableDirectory(tmpDir))
            // Ensure no leftover .tamalock_probe_* file remains
            assertTrue(tmpDir.listFiles().orEmpty().isEmpty())

            // Non-existent dir rejected
            assertFalse(AndroidFileTransferHelper.verifyWritableDirectory(File(tmpDir, "missing")))

            // Regular file rejected
            val regularFile = File(tmpDir, "not_a_dir.txt").apply { writeText("hi") }
            assertFalse(AndroidFileTransferHelper.verifyWritableDirectory(regularFile))

            // Symlink dir rejected
            Files.createSymbolicLink(symlinkDir.toPath(), tmpDir.toPath())
            assertFalse(AndroidFileTransferHelper.verifyWritableDirectory(symlinkDir))
        } finally {
            AndroidFileTransferHelper.deleteRecursivelyNoFollow(symlinkDir)
            AndroidFileTransferHelper.deleteRecursivelyNoFollow(tmpDir)
        }
    }

    @Test
    fun platformBridge_resolveValidatedPrimaryTreePathEnforcesAuthorityBoundaryAndSymlinks() {
        val sandbox = Files.createTempDirectory("lb_primary_tree_").toFile()
        val primaryRoot = File(sandbox, "primary").apply { mkdirs() }
        val docsDir = File(primaryRoot, "Documents/Tamalock").apply { mkdirs() }
        val outsideDir = File(sandbox, "outside").apply { mkdirs() }
        try {
            val validAuthority = AndroidFileTransferHelper.EXTERNAL_STORAGE_DOCUMENTS_AUTHORITY

            // Valid primary root and nested folder
            assertEquals(
                primaryRoot.canonicalPath,
                AndroidFileTransferHelper.resolveValidatedPrimaryTreePath(
                    scheme = "content",
                    authority = validAuthority,
                    treeDocumentId = "primary:",
                    primaryRoot = primaryRoot,
                ),
            )
            assertEquals(
                docsDir.canonicalPath,
                AndroidFileTransferHelper.resolveValidatedPrimaryTreePath(
                    scheme = "content",
                    authority = validAuthority,
                    treeDocumentId = "primary:Documents/Tamalock",
                    primaryRoot = primaryRoot,
                ),
            )

            // Reject non-content schemes
            assertNull(
                AndroidFileTransferHelper.resolveValidatedPrimaryTreePath(
                    scheme = "file",
                    authority = validAuthority,
                    treeDocumentId = "primary:Documents/Tamalock",
                    primaryRoot = primaryRoot,
                ),
            )
            assertNull(
                AndroidFileTransferHelper.resolveValidatedPrimaryTreePath(
                    scheme = null,
                    authority = validAuthority,
                    treeDocumentId = "primary:Documents/Tamalock",
                    primaryRoot = primaryRoot,
                ),
            )

            // Reject non-com.android.externalstorage.documents authorities
            assertNull(
                AndroidFileTransferHelper.resolveValidatedPrimaryTreePath(
                    scheme = "content",
                    authority = "com.evil.documents",
                    treeDocumentId = "primary:Documents/Tamalock",
                    primaryRoot = primaryRoot,
                ),
            )
            assertNull(
                AndroidFileTransferHelper.resolveValidatedPrimaryTreePath(
                    scheme = "content",
                    authority = "com.android.providers.downloads.documents",
                    treeDocumentId = "primary:Documents/Tamalock",
                    primaryRoot = primaryRoot,
                ),
            )
            assertNull(
                AndroidFileTransferHelper.resolveValidatedPrimaryTreePath(
                    scheme = "content",
                    authority = "$validAuthority.spoof",
                    treeDocumentId = "primary:Documents/Tamalock",
                    primaryRoot = primaryRoot,
                ),
            )

            // Reject non-primary tree document IDs
            assertNull(
                AndroidFileTransferHelper.resolveValidatedPrimaryTreePath(
                    scheme = "content",
                    authority = validAuthority,
                    treeDocumentId = "home:Tamalock",
                    primaryRoot = primaryRoot,
                ),
            )

            // Reject .. traversal escaping primary root
            assertNull(
                AndroidFileTransferHelper.resolveValidatedPrimaryTreePath(
                    scheme = "content",
                    authority = validAuthority,
                    treeDocumentId = "primary:../outside",
                    primaryRoot = primaryRoot,
                ),
            )
            assertNull(
                AndroidFileTransferHelper.resolveValidatedPrimaryTreePath(
                    scheme = "content",
                    authority = validAuthority,
                    treeDocumentId = "primary:Documents/../../outside",
                    primaryRoot = primaryRoot,
                ),
            )
            assertNull(
                AndroidFileTransferHelper.resolveValidatedPrimaryTreePath(
                    scheme = "content",
                    authority = validAuthority,
                    treeDocumentId = "primary:Documents\\..\\..\\outside",
                    primaryRoot = primaryRoot,
                ),
            )

            // Reject symlink leaf or intermediate segment inside primaryRoot
            val symLeaf = File(primaryRoot, "escape_link")
            Files.createSymbolicLink(symLeaf.toPath(), outsideDir.toPath())
            assertNull(
                AndroidFileTransferHelper.resolveValidatedPrimaryTreePath(
                    scheme = "content",
                    authority = validAuthority,
                    treeDocumentId = "primary:escape_link",
                    primaryRoot = primaryRoot,
                ),
            )
            assertNull(
                AndroidFileTransferHelper.resolveValidatedPrimaryTreePath(
                    scheme = "content",
                    authority = validAuthority,
                    treeDocumentId = "primary:escape_link/nested",
                    primaryRoot = primaryRoot,
                ),
            )
        } finally {
            AndroidFileTransferHelper.deleteRecursivelyNoFollow(sandbox)
        }
    }

    // -------------------------------------------------------------------------
    // Test Helpers
    // -------------------------------------------------------------------------

    private fun loadGoldenVectors(): JSONObject {
        val candidates = listOf(
            File("../../test/vectors/pq_vault_vectors.json"),
            File("../test/vectors/pq_vault_vectors.json"),
            File("test/vectors/pq_vault_vectors.json"),
        )
        val file = candidates.firstOrNull { it.isFile }
            ?: throw IllegalStateException(
                "Could not locate test/vectors/pq_vault_vectors.json from cwd=${File(".").absolutePath}",
            )
        return JSONObject(file.readText(Charsets.UTF_8))
    }

    private fun makeOp(
        kind: String,
        targetId: String,
        wallMs: Long,
        deviceId: String,
        payload: JSONObject,
    ): JSONObject = JSONObject().apply {
        put("kind", kind)
        put("targetId", targetId)
        put(
            "ts",
            JSONObject().apply {
                put("wallMs", wallMs)
                put("counter", 0)
                put("deviceId", deviceId)
            },
        )
        put("payload", payload)
    }

    private fun sealMetaLog(
        boxId: String,
        deviceId: String,
        masterKey: ByteArray,
        json: JSONObject,
    ): ByteArray {
        val metaKey = TamalockVaultCrypto.hkdfSha512(
            ikm = masterKey,
            info = "tamalock.v2.meta:$deviceId".toByteArray(Charsets.UTF_8),
            outputLength = 32,
        )
        val aad = "tamalock.v2.meta:$boxId:$deviceId".toByteArray(Charsets.UTF_8)
        val nonce = ByteArray(12) { (it + 7).toByte() }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(metaKey, "AES"), GCMParameterSpec(128, nonce))
        cipher.updateAAD(aad)
        val ct = cipher.doFinal(json.toString().toByteArray(Charsets.UTF_8))
        return ByteArray(nonce.size + ct.size).apply {
            System.arraycopy(nonce, 0, this, 0, nonce.size)
            System.arraycopy(ct, 0, this, nonce.size, ct.size)
        }
    }

    private fun hexToBytes(hex: String): ByteArray {
        val len = hex.length / 2
        return ByteArray(len) { i ->
            hex.substring(i * 2, i * 2 + 2).toInt(16).toByte()
        }
    }

    private fun bytesToHex(bytes: ByteArray): String =
        bytes.joinToString("") { "%02x".format(it) }

    // -------------------------------------------------------------------------
    // TamalockDragTokenRegistry & dragprovider security tests
    // -------------------------------------------------------------------------

    @Test
    fun dragTokenRegistry_registersSanitizesAndValidatesTokens() {
        TamalockDragTokenRegistry.resetForTesting()
        try {
            val boxId = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
            val itemId = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
            val key = ByteArray(32) { 0x42.toByte() }
            val spec = TamalockDragTokenRegistry.DragItemSpec(
                itemId = itemId,
                displayName = "../../secret\\report:1?.pdf",
                mimeType = "application/pdf\r\nX-Injected: 1",
                sizeBytes = -5L,
            )

            // Locked box must fail closed.
            assertTrue(TamalockDragTokenRegistry.registerSession("d-locked", boxId, listOf(spec), nowMs = 1000L).isEmpty())

            AndroidSessionKeyHolder.unlock(boxId, "Drag Box", key)
            // Invalid itemId must be dropped.
            assertTrue(
                TamalockDragTokenRegistry.registerSession(
                    "d-bad-item",
                    boxId,
                    listOf(spec.copy(itemId = "../evil")),
                    nowMs = 1000L,
                ).isEmpty(),
            )

            val entries = TamalockDragTokenRegistry.registerSession("drag-1", boxId, listOf(spec), nowMs = 1000L)
            assertEquals(1, entries.size)
            val entry = entries.first()
            assertTrue(Regex("^[0-9a-f]{64}$").matches(entry.token))
            assertFalse(entry.displayName.contains('/'))
            assertFalse(entry.displayName.contains('\\'))
            assertFalse(entry.displayName.contains(':'))
            assertEquals("application/octet-stream", entry.mimeType)
            assertEquals(0L, entry.sizeBytes)

            // Duplicate dragId fails closed.
            assertTrue(TamalockDragTokenRegistry.registerSession("drag-1", boxId, listOf(spec), nowMs = 1000L).isEmpty())

            // Valid before TTL, evicted at/after TTL.
            assertNotNull(TamalockDragTokenRegistry.resolveValidToken(entry.token, nowMs = 1000L + TamalockDragTokenRegistry.TOKEN_TTL_MS - 1))
            assertNull(TamalockDragTokenRegistry.resolveValidToken(entry.token, nowMs = 1000L + TamalockDragTokenRegistry.TOKEN_TTL_MS))
            assertFalse(TamalockDragTokenRegistry.isTokenActive(entry.token, nowMs = 1000L))
        } finally {
            TamalockDragTokenRegistry.resetForTesting()
        }
    }

    @Test
    fun dragTokenRegistry_enforcesSessionAndTotalCapsAndRevokesCleanly() {
        TamalockDragTokenRegistry.resetForTesting()
        try {
            val boxA = "11111111-1111-4111-8111-111111111111"
            val boxB = "22222222-2222-4222-8222-222222222222"
            val itemId = "33333333-3333-4333-8333-333333333333"
            AndroidSessionKeyHolder.unlock(boxA, "A", ByteArray(32) { 1 })
            AndroidSessionKeyHolder.unlock(boxB, "B", ByteArray(32) { 2 })
            val spec = TamalockDragTokenRegistry.DragItemSpec(itemId, "photo.jpg", "image/jpeg", 123L)

            // Exceeding per-session cap fails closed.
            assertTrue(
                TamalockDragTokenRegistry.registerSession(
                    "oversize",
                    boxA,
                    List(TamalockDragTokenRegistry.MAX_TOKENS_PER_SESSION + 1) { spec },
                    nowMs = 100L,
                ).isEmpty(),
            )

            // Fill MAX_ACTIVE_SESSIONS.
            for (i in 0 until TamalockDragTokenRegistry.MAX_ACTIVE_SESSIONS) {
                val created = TamalockDragTokenRegistry.registerSession(
                    "sess-$i",
                    if (i % 2 == 0) boxA else boxB,
                    listOf(spec),
                    nowMs = 100L,
                )
                assertEquals(1, created.size)
            }
            assertTrue(TamalockDragTokenRegistry.registerSession("sess-overflow", boxA, listOf(spec), nowMs = 100L).isEmpty())

            // revokeForBox clears only boxA.
            val revokedA = TamalockDragTokenRegistry.revokeForBox(boxA)
            assertEquals(TamalockDragTokenRegistry.MAX_ACTIVE_SESSIONS / 2, revokedA.size)

            // revokeAll clears remaining sessions.
            val revokedAll = TamalockDragTokenRegistry.revokeAll()
            assertEquals(TamalockDragTokenRegistry.MAX_ACTIVE_SESSIONS / 2, revokedAll.size)

            // Total token cap across sessions fails closed.
            for (s in 0 until 4) {
                val created = TamalockDragTokenRegistry.registerSession(
                    "bulk-$s",
                    boxA,
                    List(TamalockDragTokenRegistry.MAX_TOKENS_PER_SESSION) { spec },
                    nowMs = 200L,
                )
                assertEquals(TamalockDragTokenRegistry.MAX_TOKENS_PER_SESSION, created.size)
            }
            assertTrue(TamalockDragTokenRegistry.registerSession("bulk-over", boxA, listOf(spec), nowMs = 200L).isEmpty())

            // revokeSession clears a single session.
            TamalockDragTokenRegistry.revokeSession("bulk-0")
            val refilled = TamalockDragTokenRegistry.registerSession("refill", boxA, listOf(spec), nowMs = 200L)
            assertEquals(1, refilled.size)
            // Locking box invalidates token resolution immediately.
            AndroidSessionKeyHolder.lock(boxA)
            assertNull(TamalockDragTokenRegistry.resolveValidToken(refilled.first().token, nowMs = 200L))
        } finally {
            TamalockDragTokenRegistry.resetForTesting()
        }
    }

    @Test
    fun dragTokenRegistry_enforcesOpenBudgetAndRevocation() {
        TamalockDragTokenRegistry.resetForTesting()
        try {
            val boxId = "55555555-5555-4555-8555-555555555555"
            val itemId = "66666666-6666-4666-8666-666666666666"
            AndroidSessionKeyHolder.unlock(boxId, "Budget", ByteArray(32) { 7 })
            val spec = TamalockDragTokenRegistry.DragItemSpec(itemId, "doc.pdf", "application/pdf", 64L)
            val entry = TamalockDragTokenRegistry.registerSession("drag-budget", boxId, listOf(spec), nowMs = 500L).single()

            for (i in 0 until TamalockDragTokenRegistry.MAX_OPENS_PER_TOKEN) {
                assertNotNull(TamalockDragTokenRegistry.consumeOpenBudget(entry.token, nowMs = 500L))
            }
            assertNull(TamalockDragTokenRegistry.consumeOpenBudget(entry.token, nowMs = 500L))

            TamalockDragTokenRegistry.revokeSession("drag-budget")
            assertNull(TamalockDragTokenRegistry.consumeOpenBudget(entry.token, nowMs = 500L))

            val lockedEntry = TamalockDragTokenRegistry.registerSession("drag-lock", boxId, listOf(spec), nowMs = 600L).single()
            AndroidSessionKeyHolder.lock(boxId)
            assertNull(TamalockDragTokenRegistry.consumeOpenBudget(lockedEntry.token, nowMs = 600L))
        } finally {
            TamalockDragTokenRegistry.resetForTesting()
        }
    }

    @Test
    fun dragTokenRegistry_activeDragPipeCancelsCooperativelyOnRevokeAndLock() {
        TamalockDragTokenRegistry.resetForTesting()
        try {
            val boxA = "55555555-5555-4555-8555-555555555551"
            val boxB = "55555555-5555-4555-8555-555555555552"
            val itemId = "66666666-6666-4666-8666-666666666661"
            AndroidSessionKeyHolder.unlock(boxA, "BoxA", ByteArray(32) { 1 })
            AndroidSessionKeyHolder.unlock(boxB, "BoxB", ByteArray(32) { 2 })
            val spec = TamalockDragTokenRegistry.DragItemSpec(itemId, "doc.pdf", "application/pdf", 64L)

            val entrySess = TamalockDragTokenRegistry.registerSession("sess-cancel", boxA, listOf(spec), nowMs = 100L).single()
            val pipeSess = TamalockDragTokenRegistry.ActiveDragPipe(entrySess.token, entrySess.dragId, boxA)
            assertTrue(TamalockDragTokenRegistry.registerActivePipe(pipeSess))
            assertFalse(pipeSess.canceled.get())
            TamalockDragTokenRegistry.revokeSession("sess-cancel")
            assertTrue(pipeSess.canceled.get())
            assertFalse(TamalockDragTokenRegistry.registerActivePipe(pipeSess))

            val entryBox = TamalockDragTokenRegistry.registerSession("box-cancel", boxA, listOf(spec), nowMs = 100L).single()
            val pipeBox = TamalockDragTokenRegistry.ActiveDragPipe(entryBox.token, entryBox.dragId, boxA)
            val entryOther = TamalockDragTokenRegistry.registerSession("other-keep", boxB, listOf(spec), nowMs = 100L).single()
            val pipeOther = TamalockDragTokenRegistry.ActiveDragPipe(entryOther.token, entryOther.dragId, boxB)
            assertTrue(TamalockDragTokenRegistry.registerActivePipe(pipeBox))
            assertTrue(TamalockDragTokenRegistry.registerActivePipe(pipeOther))
            TamalockDragTokenRegistry.revokeForBox(boxA)
            assertTrue(pipeBox.canceled.get())
            assertFalse(pipeOther.canceled.get())

            TamalockDragTokenRegistry.revokeAll()
            assertTrue(pipeOther.canceled.get())

            val lockedEntry = TamalockDragTokenRegistry.registerSession("locked-pipe", boxB, listOf(spec), nowMs = 100L).single()
            val lockedPipe = TamalockDragTokenRegistry.ActiveDragPipe(lockedEntry.token, lockedEntry.dragId, boxB)
            AndroidSessionKeyHolder.lock(boxB)
            assertFalse(TamalockDragTokenRegistry.registerActivePipe(lockedPipe))
        } finally {
            TamalockDragTokenRegistry.resetForTesting()
        }
    }

    @Test
    fun mediaMetadataHelper_rejectsOwnDragProviderUri() {
        val pkg = "com.aokazenozomi.tamalock"
        val token = "a".repeat(64)
        assertFalse(
            MediaMetadataHelper.isSafeExternalContentUri(
                packageName = pkg,
                scheme = "content",
                authority = "$pkg.dragprovider",
            ),
        )
        assertTrue(
            MediaMetadataHelper.isSafeExternalContentUri(
                packageName = pkg,
                scheme = "content",
                authority = "com.android.providers.downloads.documents",
            ),
        )
        assertFalse(
            MediaMetadataHelper.isSafeExternalContentUri(
                packageName = pkg,
                scheme = "file",
                authority = "com.android.externalstorage.documents",
            ),
        )
    }

    @Test
    fun decryptTml2Stream_abortsOnTokenRevocation() {
        val itemUuid = "44444444-4444-4444-8444-444444444444"
        val masterKey = ByteArray(32) { (it + 9).toByte() }
        val plain = ByteArray(1024) { (it and 0xFF).toByte() }
        val encrypted = encryptTml2ForTest(itemUuid, masterKey, plain, chunkSize = 64)
        val out = ByteArrayOutputStream()
        var checks = 0
        try {
            TamalockVaultCrypto.decryptTml2Stream(
                input = ByteArrayInputStream(encrypted),
                fileLen = encrypted.size.toLong(),
                expectedItemUuid = itemUuid,
                masterKey = masterKey,
                output = out,
                isCanceled = {
                    checks++
                    checks > 3
                },
            )
            fail("Expected OperationCanceledException on revoked drag token.")
        } catch (_: OperationCanceledException) {
            assertTrue(out.size() < plain.size)
        }
    }

    private fun encryptTml2ForTest(
        itemUuid: String,
        masterKey: ByteArray,
        plaintext: ByteArray,
        chunkSize: Int,
    ): ByteArray {
        val uuidBytes = hexToBytes(itemUuid.replace("-", ""))
        val fileKey = TamalockVaultCrypto.hkdfSha512(
            ikm = masterKey,
            info = "tamalock.v2.item:$itemUuid".toByteArray(Charsets.UTF_8),
            outputLength = 32,
        )
        val noncePrefix = TamalockVaultCrypto.hkdfSha512(
            ikm = masterKey,
            info = "tamalock.v2.item-nonce:$itemUuid".toByteArray(Charsets.UTF_8),
            outputLength = 4,
        )
        val header = ByteArray(48)
        header[0] = 0x54; header[1] = 0x4D; header[2] = 0x4C; header[3] = 0x32; header[4] = 2
        val bb = ByteBuffer.wrap(header).order(ByteOrder.BIG_ENDIAN)
        bb.putInt(8, chunkSize)
        bb.putLong(12, plaintext.size.toLong())
        System.arraycopy(uuidBytes, 0, header, 20, 16)

        val chunkCount = if (plaintext.isEmpty()) 1L else ((plaintext.size - 1L) / chunkSize) + 1L
        val out = ByteArrayOutputStream()
        out.write(header)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        val keySpec = SecretKeySpec(fileKey, "AES")
        for (idx in 0L until chunkCount) {
            val start = (idx * chunkSize).toInt()
            val len = minOf(chunkSize, plaintext.size - start)
            val nonce = ByteArray(12)
            System.arraycopy(noncePrefix, 0, nonce, 0, 4)
            ByteBuffer.wrap(nonce).order(ByteOrder.BIG_ENDIAN).putLong(4, idx)
            val aad = ByteArray(25)
            System.arraycopy(uuidBytes, 0, aad, 0, 16)
            ByteBuffer.wrap(aad).order(ByteOrder.BIG_ENDIAN).putLong(16, idx)
            aad[24] = if (idx == chunkCount - 1L) 1 else 0
            cipher.init(Cipher.ENCRYPT_MODE, keySpec, GCMParameterSpec(128, nonce))
            cipher.updateAAD(aad)
            out.write(cipher.doFinal(plaintext, start, len))
        }
        return out.toByteArray()
    }

    // -------------------------------------------------------------------------
    // validateAuthorizedBundleSource security regression tests
    // -------------------------------------------------------------------------

    @Test
    fun platformBridge_validateAuthorizedBundleSourceEnforcesRootsDirectChildAndNoSymlinks() {
        val sandbox = Files.createTempDirectory("lb_auth_bundle_").toFile()
        val rootA = File(sandbox, "rootA").apply { mkdirs() }
        val outsideRoot = File(sandbox, "outside").apply { mkdirs() }
        try {
            // 1. Accepts direct *.tamalock child directory with regular manifest.tml
            val validBundle = File(rootA, "vault1.tamalock").apply { mkdirs() }
            File(validBundle, "manifest.tml").writeText("manifest")
            assertEquals(
                validBundle.canonicalFile,
                AndroidFileTransferHelper.validateAuthorizedBundleSource(
                    listOf(rootA),
                    validBundle.absolutePath,
                ),
            )

            // 2. Rejects directory outside authorized roots
            val outsideBundle = File(outsideRoot, "evil.tamalock").apply { mkdirs() }
            File(outsideBundle, "manifest.tml").writeText("manifest")
            assertNull(
                AndroidFileTransferHelper.validateAuthorizedBundleSource(
                    listOf(rootA),
                    outsideBundle.absolutePath,
                ),
            )

            // 3. Rejects nested subdirectory (root/nested/foo.tamalock)
            val nestedBundle = File(rootA, "nested/foo.tamalock").apply { mkdirs() }
            File(nestedBundle, "manifest.tml").writeText("manifest")
            assertNull(
                AndroidFileTransferHelper.validateAuthorizedBundleSource(
                    listOf(rootA),
                    nestedBundle.absolutePath,
                ),
            )

            // 4. Rejects symlinked bundle dir
            val symlinkBundle = File(rootA, "symdir.tamalock")
            Files.createSymbolicLink(symlinkBundle.toPath(), outsideBundle.toPath())
            assertNull(
                AndroidFileTransferHelper.validateAuthorizedBundleSource(
                    listOf(rootA),
                    symlinkBundle.absolutePath,
                ),
            )

            // 5. Rejects symlinked manifest.tml
            val symManifestBundle = File(rootA, "symmanifest.tamalock").apply { mkdirs() }
            val realManifest = File(outsideRoot, "real_manifest.tml").apply { writeText("m") }
            val symManifest = File(symManifestBundle, "manifest.tml")
            Files.createSymbolicLink(symManifest.toPath(), realManifest.toPath())
            assertNull(
                AndroidFileTransferHelper.validateAuthorizedBundleSource(
                    listOf(rootA),
                    symManifestBundle.absolutePath,
                ),
            )

            // 6. Rejects missing manifest.tml
            val noManifestBundle = File(rootA, "empty.tamalock").apply { mkdirs() }
            assertNull(
                AndroidFileTransferHelper.validateAuthorizedBundleSource(
                    listOf(rootA),
                    noManifestBundle.absolutePath,
                ),
            )

            // 7. Rejects non-.tamalock directory (even with manifest.tml)
            val wrongExtBundle = File(rootA, "notavault.dir").apply { mkdirs() }
            File(wrongExtBundle, "manifest.tml").writeText("manifest")
            assertNull(
                AndroidFileTransferHelper.validateAuthorizedBundleSource(
                    listOf(rootA),
                    wrongExtBundle.absolutePath,
                ),
            )

            // 8. Rejects blank/null path and symlinked root
            assertNull(AndroidFileTransferHelper.validateAuthorizedBundleSource(listOf(rootA), null))
            assertNull(AndroidFileTransferHelper.validateAuthorizedBundleSource(listOf(rootA), "   "))
            val symlinkRoot = File(sandbox, "symRoot")
            Files.createSymbolicLink(symlinkRoot.toPath(), rootA.toPath())
            assertNull(
                AndroidFileTransferHelper.validateAuthorizedBundleSource(
                    listOf(symlinkRoot),
                    validBundle.absolutePath,
                ),
            )
        } finally {
            AndroidFileTransferHelper.deleteRecursivelyNoFollow(sandbox)
        }
    }

    // -------------------------------------------------------------------------
    // Slice 1.6 regression tests
    // -------------------------------------------------------------------------

    @Test
    fun mediaMetadataHelper_opaqueStagingFileNameSanitizesExtensionAndDropsPlaintext() {
        val uuidExtRegex = Regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\\.[a-z0-9]{1,16}$")

        assertEquals("jpg", MediaMetadataHelper.sanitizeExtension("my_secret_vacation.JPG"))
        assertEquals("m2ts", MediaMetadataHelper.sanitizeExtension("clip.m2ts"))
        assertEquals("", MediaMetadataHelper.sanitizeExtension(".secret"))
        assertEquals("", MediaMetadataHelper.sanitizeExtension("noext"))
        assertEquals("", MediaMetadataHelper.sanitizeExtension("bad.jpg;rm"))
        assertEquals("", MediaMetadataHelper.sanitizeExtension("bad.jp g"))
        assertEquals("", MediaMetadataHelper.sanitizeExtension("bad.日本語"))
        assertEquals("", MediaMetadataHelper.sanitizeExtension("bad.foo_bar"))
        assertEquals("", MediaMetadataHelper.sanitizeExtension("bad." + "a".repeat(17)))

        val opaquePhoto = MediaMetadataHelper.opaqueStagingFileName("my_secret_vacation.JPG")
        assertTrue(uuidExtRegex.matches(opaquePhoto))
        assertTrue(opaquePhoto.endsWith(".jpg"))
        assertFalse(opaquePhoto.contains("secret"))

        val opaqueFallback = MediaMetadataHelper.opaqueStagingFileName("classified.jpg;evil")
        assertTrue(uuidExtRegex.matches(opaqueFallback))
        assertTrue(opaqueFallback.endsWith(".bin"))
        assertFalse(opaqueFallback.contains("classified"))

        val stagingDir = Files.createTempDirectory("lb_opaque_text_").toFile()
        try {
            val record = MediaMetadataHelper.stageText(
                text = "private note",
                stagingDir = stagingDir,
                suggestedName = "super_secret_note.txt",
            )
            val stagedFile = File(record.path)
            assertTrue(stagedFile.isFile)
            assertTrue(uuidExtRegex.matches(stagedFile.name))
            assertTrue(stagedFile.name.endsWith(".txt"))
            assertFalse(stagedFile.name.contains("super_secret"))
            assertEquals("super_secret_note.txt", record.name)
            assertEquals("private note", stagedFile.readText(Charsets.UTF_8))
        } finally {
            AndroidFileTransferHelper.deleteRecursivelyNoFollow(stagingDir)
        }
    }

    @Test
    fun platformBridge_cleanupGlobalStagingIfAllLockedPreservesOtherUnlockedBoxes() {
        val sandbox = Files.createTempDirectory("lb_lock_scope_").toFile()
        val cacheDir = File(sandbox, "cache").apply { mkdirs() }
        val noBackupDir = File(sandbox, "no_backup").apply { mkdirs() }
        try {
            val shareDir = File(cacheDir, "tamalock_share/batch-b").apply { mkdirs() }
            val shareFile = File(shareDir, "opaque.jpg").apply { writeText("b") }
            val bundleDir = File(cacheDir, "tamalock_bundle_1").apply { mkdirs() }
            val stagingBatch = File(noBackupDir, "import_staging/batch-b").apply { mkdirs() }
            val stagingFile = File(stagingBatch, "item.bin").apply { writeText("i") }

            val boxA = "11111111-1111-4111-8111-111111111111"
            val boxB = "22222222-2222-4222-8222-222222222222"
            AndroidSessionKeyHolder.unlock(boxA, "Box A", ByteArray(32) { 1 })
            AndroidSessionKeyHolder.unlock(boxB, "Box B", ByteArray(32) { 2 })

            // Locking only Box A leaves Box B unlocked -> global staging MUST survive.
            AndroidSessionKeyHolder.lock(boxA)
            assertFalse(AndroidClipboardAndShareHelper.cleanupGlobalStagingIfAllLocked(cacheDir, noBackupDir))
            assertTrue(shareFile.isFile)
            assertTrue(bundleDir.isDirectory)
            assertTrue(stagingFile.isFile)

            // Locking the last box clears global staging.
            AndroidSessionKeyHolder.lock(boxB)
            assertTrue(AndroidClipboardAndShareHelper.cleanupGlobalStagingIfAllLocked(cacheDir, noBackupDir))
            assertFalse(shareFile.exists())
            assertFalse(bundleDir.exists())
            assertFalse(stagingFile.exists())
        } finally {
            AndroidFileTransferHelper.deleteRecursivelyNoFollow(sandbox)
        }
    }

    @Test
    fun platformBridge_stageDecryptedShareFilesUsesOpaqueNamesAndZeroizesOnSuccessAndFailure() {
        val sandbox = Files.createTempDirectory("lb_share_zeroize_").toFile()
        val uuidPdfRegex = Regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\\.pdf$")
        try {
            // 1. Success path: opaque filename on disk, displayName preserved via callback, bytes zeroized
            val shareDir1 = File(sandbox, "tamalock_share/run1")
            val secret1 = "top-secret-pdf".toByteArray(Charsets.UTF_8)
            val secret2 = "another-secret".toByteArray(Charsets.UTF_8)
            val recordedDisplayNames = ArrayList<String>()
            val prepared = AndroidClipboardAndShareHelper.stageDecryptedShareFiles(
                shareDir = shareDir1,
                files = listOf(
                    HostDecryptedFile(name = "tax_return_2026.pdf", bytes = secret1),
                    HostDecryptedFile(name = "medical_record.pdf", bytes = secret2),
                ),
            ) { file, displayName ->
                recordedDisplayNames.add(displayName)
                file
            }
            assertNotNull(prepared)
            assertEquals("application/pdf", prepared!!.mimeType)
            assertEquals(listOf("tax_return_2026.pdf", "medical_record.pdf"), recordedDisplayNames)
            for (stagedFile in prepared.handles) {
                assertTrue(uuidPdfRegex.matches(stagedFile.name))
                assertFalse(stagedFile.name.contains("tax_return"))
                assertFalse(stagedFile.name.contains("medical_record"))
            }
            assertTrue(secret1.all { it == 0.toByte() })
            assertTrue(secret2.all { it == 0.toByte() })

            // 2. Failure mid-batch: ALL buffers (processed, failing, unprocessed) zeroized and shareDir removed
            val shareDir2 = File(sandbox, "tamalock_share/run2")
            val buf0 = byteArrayOf(1, 2, 3, 4)
            val buf1 = byteArrayOf(5, 6, 7, 8)
            val buf2 = byteArrayOf(9, 10, 11, 12)
            var calls = 0
            val failed = AndroidClipboardAndShareHelper.stageDecryptedShareFiles(
                shareDir = shareDir2,
                files = listOf(
                    HostDecryptedFile(name = "a.bin", bytes = buf0),
                    HostDecryptedFile(name = "b.bin", bytes = buf1),
                    HostDecryptedFile(name = "c.bin", bytes = buf2),
                ),
            ) { file, _ ->
                calls++
                if (calls == 2) throw IllegalStateException("uri failure")
                file
            }
            assertNull(failed)
            assertFalse(shareDir2.exists())
            assertTrue(buf0.all { it == 0.toByte() })
            assertTrue(buf1.all { it == 0.toByte() })
            assertTrue(buf2.all { it == 0.toByte() })

            // 3. Invalid shareDir (regular file): buffers still zeroized and existing file untouched
            val blockingFile = File(sandbox, "not_a_dir").apply { writeText("keep") }
            val buf3 = byteArrayOf(42, 43, 44)
            val blocked = AndroidClipboardAndShareHelper.stageDecryptedShareFiles(
                shareDir = blockingFile,
                files = listOf(HostDecryptedFile(name = "d.bin", bytes = buf3)),
            ) { file, _ -> file }
            assertNull(blocked)
            assertTrue(buf3.all { it == 0.toByte() })
            assertEquals("keep", blockingFile.readText(Charsets.UTF_8))
        } finally {
            AndroidFileTransferHelper.deleteRecursivelyNoFollow(sandbox)
        }
    }

    private class FakeSafDirectory : AndroidFileTransferHelper.SafDirectory {
        val docs = LinkedHashMap<String, FakeSafDocument>()
        val events = ArrayList<String>()
        var failCreate = false
        var failStreamWrite = false
        var failBackupRename = false
        var throwBackupRename = false
        var failSwapRename = false
        var throwSwapRename = false
        var failBackupDelete = false

        inner class FakeSafDocument(
            var name: String,
            var bytes: ByteArray,
            override val isDirectory: Boolean = false,
        ) : AndroidFileTransferHelper.SafDocument {
            override fun openOutputStream(): OutputStream = object : ByteArrayOutputStream() {
                override fun flush() {
                    if (failStreamWrite) throw IOException("disk full")
                    super.flush()
                }

                override fun close() {
                    bytes = toByteArray()
                    super.close()
                }
            }

            override fun renameTo(displayName: String): Boolean {
                val isBackupAttempt = displayName.startsWith(".tamalock_bak_")
                val isSwapAttempt = name.startsWith(".tamalock_tmp_")
                events.add("rename:$name->$displayName")
                if (isBackupAttempt && throwBackupRename) throw IOException("backup rename error")
                if (isBackupAttempt && failBackupRename) return false
                if (isSwapAttempt && throwSwapRename) throw IOException("swap rename error")
                if (isSwapAttempt && failSwapRename) return false
                if (docs.containsKey(displayName)) return false
                docs.remove(name)
                name = displayName
                docs[displayName] = this
                return true
            }

            override fun delete(): Boolean {
                events.add("delete:$name")
                if (name.startsWith(".tamalock_bak_") && failBackupDelete) {
                    throw IOException("backup delete error")
                }
                return docs.remove(name) != null
            }
        }

        override fun findFile(displayName: String): AndroidFileTransferHelper.SafDocument? = docs[displayName]

        override fun createFile(mimeType: String, displayName: String): AndroidFileTransferHelper.SafDocument? {
            events.add("create:$displayName")
            if (failCreate) return null
            val doc = FakeSafDocument(displayName, ByteArray(0))
            docs[displayName] = doc
            return doc
        }
    }

    @Test
    fun platformBridge_writeSafFileNonDestructivelyProtectsExistingTargetAcrossAllFailures() {
        // 1. Fresh write success
        val fresh = FakeSafDirectory()
        AndroidFileTransferHelper.writeSafFileNonDestructively(fresh, "manifest.tml") {
            it.write("new-v1".toByteArray(Charsets.UTF_8))
        }
        assertEquals(setOf("manifest.tml"), fresh.docs.keys)
        assertEquals("new-v1", String(fresh.docs["manifest.tml"]!!.bytes, Charsets.UTF_8))

        // 2. Overwrite success: backup renamed only after temp written; backup deleted only after swap
        val overwriteOk = FakeSafDirectory()
        overwriteOk.docs["manifest.tml"] = overwriteOk.FakeSafDocument("manifest.tml", "old".toByteArray())
        AndroidFileTransferHelper.writeSafFileNonDestructively(overwriteOk, "manifest.tml") {
            it.write("new-v2".toByteArray(Charsets.UTF_8))
        }
        assertEquals(setOf("manifest.tml"), overwriteOk.docs.keys)
        assertEquals("new-v2", String(overwriteOk.docs["manifest.tml"]!!.bytes, Charsets.UTF_8))
        val createIdx = overwriteOk.events.indexOfFirst { it.startsWith("create:.tamalock_tmp_") }
        val backupIdx = overwriteOk.events.indexOfFirst { it.contains("->.tamalock_bak_") }
        val swapIdx = overwriteOk.events.indexOfFirst { it.startsWith("rename:.tamalock_tmp_") && it.endsWith("->manifest.tml") }
        val deleteBakIdx = overwriteOk.events.indexOfFirst { it.startsWith("delete:.tamalock_bak_") }
        assertTrue(createIdx in 0 until backupIdx)
        assertTrue(backupIdx < swapIdx)
        assertTrue(swapIdx < deleteBakIdx)

        // 3. Overwrite write failure: original untouched, never renamed/deleted, temp cleaned up
        val writeFail = FakeSafDirectory().apply { failStreamWrite = true }
        writeFail.docs["manifest.tml"] = writeFail.FakeSafDocument("manifest.tml", "original".toByteArray())
        try {
            AndroidFileTransferHelper.writeSafFileNonDestructively(writeFail, "manifest.tml") {
                it.write("partial".toByteArray(Charsets.UTF_8))
            }
            fail("Expected IOException")
        } catch (_: IOException) {
            // Expected
        }
        assertEquals(setOf("manifest.tml"), writeFail.docs.keys)
        assertEquals("original", String(writeFail.docs["manifest.tml"]!!.bytes, Charsets.UTF_8))
        assertFalse(writeFail.events.any { it.contains("manifest.tml->") })

        // 4. Backup rename returns false -> original untouched, temp deleted
        val backupFail = FakeSafDirectory().apply { failBackupRename = true }
        backupFail.docs["manifest.tml"] = backupFail.FakeSafDocument("manifest.tml", "keep".toByteArray())
        try {
            AndroidFileTransferHelper.writeSafFileNonDestructively(backupFail, "manifest.tml") {
                it.write("next".toByteArray(Charsets.UTF_8))
            }
            fail("Expected IllegalStateException")
        } catch (_: IllegalStateException) {
            // Expected
        }
        assertEquals(setOf("manifest.tml"), backupFail.docs.keys)
        assertEquals("keep", String(backupFail.docs["manifest.tml"]!!.bytes, Charsets.UTF_8))

        // 5. Swap rename fails (false and exception) -> backup rolled back to original name, temp deleted
        for (throwErr in listOf(false, true)) {
            val swapFail = FakeSafDirectory().apply {
                failSwapRename = !throwErr
                throwSwapRename = throwErr
            }
            swapFail.docs["manifest.tml"] = swapFail.FakeSafDocument("manifest.tml", "safe".toByteArray())
            try {
                AndroidFileTransferHelper.writeSafFileNonDestructively(swapFail, "manifest.tml") {
                    it.write("replacement".toByteArray(Charsets.UTF_8))
                }
                fail("Expected swap failure")
            } catch (_: Exception) {
                // Expected
            }
            assertEquals(setOf("manifest.tml"), swapFail.docs.keys)
            assertEquals("safe", String(swapFail.docs["manifest.tml"]!!.bytes, Charsets.UTF_8))
        }

        // 6. Backup delete throws after successful swap -> swap still succeeds with new content
        val delFail = FakeSafDirectory().apply { failBackupDelete = true }
        delFail.docs["manifest.tml"] = delFail.FakeSafDocument("manifest.tml", "old".toByteArray())
        AndroidFileTransferHelper.writeSafFileNonDestructively(delFail, "manifest.tml") {
            it.write("fresh".toByteArray(Charsets.UTF_8))
        }
        assertEquals("fresh", String(delFail.docs["manifest.tml"]!!.bytes, Charsets.UTF_8))

        // 7. Existing directory target rejected untouched
        val dirTarget = FakeSafDirectory()
        dirTarget.docs["manifest.tml"] = dirTarget.FakeSafDocument("manifest.tml", ByteArray(0), isDirectory = true)
        try {
            AndroidFileTransferHelper.writeSafFileNonDestructively(dirTarget, "manifest.tml") {
                it.write("data".toByteArray(Charsets.UTF_8))
            }
            fail("Expected IllegalStateException for directory target")
        } catch (_: IllegalStateException) {
            // Expected
        }
        assertTrue(dirTarget.docs["manifest.tml"]!!.isDirectory)
        assertTrue(dirTarget.events.isEmpty())
    }

    // -------------------------------------------------------------------------
    // TamalockDocumentsProvider.isChildDocumentForIndex tests
    // -------------------------------------------------------------------------

    @Test
    fun documentsProvider_isChildDocumentHandlesHierarchyCyclesAndLockedState() {
        val boxA = "11111111-1111-4111-8111-111111111111"
        val boxB = "22222222-2222-4222-8222-222222222222"
        val rootFolder = "aaaa1111-1111-4111-8111-111111111111"
        val childFolder = "bbbb2222-2222-4222-8222-222222222222"
        val siblingFolder = "cccc3333-3333-4333-8333-333333333333"
        val cycA = "dddd4444-4444-4444-8444-444444444444"
        val cycB = "eeee5555-5555-4555-8555-555555555555"
        val directItem = "99991111-1111-4111-8111-111111111111"
        val nestedItem = "99992222-2222-4222-8222-222222222222"

        val index = TamalockVaultCrypto.DecryptedBoxIndex(
            folders = mapOf(
                rootFolder to TamalockVaultCrypto.FolderEntry(rootFolder, "Root", null, 1L),
                childFolder to TamalockVaultCrypto.FolderEntry(childFolder, "Child", rootFolder, 2L),
                siblingFolder to TamalockVaultCrypto.FolderEntry(siblingFolder, "Sibling", null, 3L),
                cycA to TamalockVaultCrypto.FolderEntry(cycA, "CycA", cycB, 4L),
                cycB to TamalockVaultCrypto.FolderEntry(cycB, "CycB", cycA, 5L),
            ),
            items = mapOf(
                directItem to TamalockVaultCrypto.ItemEntry(directItem, "a.png", "image/png", 10L, rootFolder, false, 1L),
                nestedItem to TamalockVaultCrypto.ItemEntry(nestedItem, "b.png", "image/png", 20L, childFolder, false, 2L),
            ),
        )
        val unlockedLoader: (String) -> TamalockVaultCrypto.DecryptedBoxIndex? = { id ->
            if (id == boxA) index else null
        }

        // Self-equality on valid IDs vs invalid/null/blank
        assertTrue(TamalockDocumentsProvider.isChildDocumentForIndex("box:$boxA", "box:$boxA", unlockedLoader))
        assertTrue(TamalockDocumentsProvider.isChildDocumentForIndex("folder:$boxA:$rootFolder", "folder:$boxA:$rootFolder", unlockedLoader))
        assertFalse(TamalockDocumentsProvider.isChildDocumentForIndex("box:../bad", "box:../bad", unlockedLoader))
        assertFalse(TamalockDocumentsProvider.isChildDocumentForIndex(null, "box:$boxA", unlockedLoader))
        assertFalse(TamalockDocumentsProvider.isChildDocumentForIndex("box:$boxA", "", unlockedLoader))

        // Box parent checks
        assertTrue(TamalockDocumentsProvider.isChildDocumentForIndex("box:$boxA", "folder:$boxA:$rootFolder", unlockedLoader))
        assertTrue(TamalockDocumentsProvider.isChildDocumentForIndex("box:$boxA", "item:$boxA:$nestedItem", unlockedLoader))
        assertFalse(TamalockDocumentsProvider.isChildDocumentForIndex("box:$boxA", "item:$boxB:$nestedItem", unlockedLoader))
        assertFalse(TamalockDocumentsProvider.isChildDocumentForIndex("box:$boxA", "item:$boxA:../escape", unlockedLoader))

        // Folder parent hierarchy checks
        assertTrue(TamalockDocumentsProvider.isChildDocumentForIndex("folder:$boxA:$rootFolder", "item:$boxA:$directItem", unlockedLoader))
        assertTrue(TamalockDocumentsProvider.isChildDocumentForIndex("folder:$boxA:$rootFolder", "folder:$boxA:$childFolder", unlockedLoader))
        assertTrue(TamalockDocumentsProvider.isChildDocumentForIndex("folder:$boxA:$rootFolder", "item:$boxA:$nestedItem", unlockedLoader))
        assertFalse(TamalockDocumentsProvider.isChildDocumentForIndex("folder:$boxA:$rootFolder", "folder:$boxA:$siblingFolder", unlockedLoader))
        assertFalse(TamalockDocumentsProvider.isChildDocumentForIndex("folder:$boxA:$childFolder", "item:$boxA:$directItem", unlockedLoader))

        // Cycle safety
        assertFalse(TamalockDocumentsProvider.isChildDocumentForIndex("folder:$boxA:$rootFolder", "folder:$boxA:$cycA", unlockedLoader))
        assertTrue(TamalockDocumentsProvider.isChildDocumentForIndex("folder:$boxA:$cycB", "folder:$boxA:$cycA", unlockedLoader))

        // Locked box leaks zero hierarchy
        val lockedLoader: (String) -> TamalockVaultCrypto.DecryptedBoxIndex? = { null }
        assertFalse(TamalockDocumentsProvider.isChildDocumentForIndex("folder:$boxA:$rootFolder", "item:$boxA:$directItem", lockedLoader))
    }
}
