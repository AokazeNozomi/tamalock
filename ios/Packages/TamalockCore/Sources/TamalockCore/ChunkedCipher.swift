import CryptoKit
import Darwin
import Foundation

/// 48-byte big-endian binary header for `.tmi` v2 chunked encrypted blobs.
public struct ChunkedHeader: Equatable, Sendable {
    public static let magic: [UInt8] = Array("TML2".utf8)
    public static let version: UInt8 = 2
    public static let headerSize: Int = 48
    public static let tagSize: Int = 16
    public static let defaultChunkSize: UInt32 = 65_536 // 64 KiB
    public static let minChunkSize: UInt32 = 64
    public static let maxChunkSize: UInt32 = 4 * 1024 * 1024 // 4 MiB
    public static let maxSupportedPlaintextSize: UInt64 = 1 << 40 // 1 TiB

    public let version: UInt8
    public let chunkSize: UInt32
    public let plaintextSize: UInt64
    public let fileId: UUID

    public init(
        version: UInt8 = Self.version,
        chunkSize: UInt32 = Self.defaultChunkSize,
        plaintextSize: UInt64,
        fileId: UUID
    ) {
        self.version = version
        self.chunkSize = chunkSize
        self.plaintextSize = plaintextSize
        self.fileId = fileId
    }

    /// Number of authenticated GCM chunks. Empty files (`plaintextSize == 0`)
    /// still carry 1 authenticated 0-byte final chunk (16-byte GCM tag) so
    /// 0-byte truncation/forgery cannot bypass authentication.
    public var chunkCount: UInt64 {
        if plaintextSize == 0 { return 1 }
        let cs = UInt64(chunkSize)
        return (plaintextSize - 1) / cs + 1
    }

    public var expectedEncryptedFileSize: UInt64 {
        let (tagBytes, tagOverflow) = chunkCount.multipliedReportingOverflow(by: UInt64(Self.tagSize))
        let (withPlain, plainOverflow) = plaintextSize.addingReportingOverflow(tagBytes)
        let (total, totalOverflow) = UInt64(Self.headerSize).addingReportingOverflow(withPlain)
        if tagOverflow || plainOverflow || totalOverflow { return UInt64.max }
        return total
    }

    public func serialize() -> Data {
        var data = Data()
        data.reserveCapacity(Self.headerSize)
        data.append(contentsOf: Self.magic)
        data.append(version)
        data.append(contentsOf: [0, 0, 0])
        var csBE = chunkSize.bigEndian
        withUnsafeBytes(of: &csBE) { data.append(contentsOf: $0) }
        var sizeBE = plaintextSize.bigEndian
        withUnsafeBytes(of: &sizeBE) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: fileId.uuid) { data.append(contentsOf: $0) }
        data.append(contentsOf: [UInt8](repeating: 0, count: 12))
        return data
    }

    public static func deserialize(_ data: Data) throws -> ChunkedHeader {
        guard data.count >= headerSize else {
            throw TamalockError.corruptedContainer("Header truncated.")
        }
        guard [UInt8](data.subdata(in: 0..<4)) == magic else {
            throw TamalockError.corruptedContainer("Invalid TML2 magic bytes.")
        }
        let version = data[4]
        guard version == Self.version else {
            throw TamalockError.corruptedContainer("Unsupported container version \(version).")
        }
        guard data[5] == 0 && data[6] == 0 && data[7] == 0 else {
            throw TamalockError.corruptedContainer("Non-zero reserved header bytes.")
        }
        for i in 36..<headerSize where data[i] != 0 {
            throw TamalockError.corruptedContainer("Non-zero reserved trailing header bytes.")
        }
        let chunkSize = data.subdata(in: 8..<12).withUnsafeBytes {
            UInt32(bigEndian: $0.load(as: UInt32.self))
        }
        guard chunkSize >= minChunkSize && chunkSize <= maxChunkSize else {
            throw TamalockError.corruptedContainer("Out-of-bounds chunk size \(chunkSize).")
        }
        let plaintextSize = data.subdata(in: 12..<20).withUnsafeBytes {
            UInt64(bigEndian: $0.load(as: UInt64.self))
        }
        guard plaintextSize <= maxSupportedPlaintextSize else {
            throw TamalockError.corruptedContainer("Out-of-bounds plaintext size.")
        }
        let uuidSlice = [UInt8](data.subdata(in: 20..<36))
        let uuid = uuidSlice.withUnsafeBytes { UUID(uuid: $0.load(as: uuid_t.self)) }
        return ChunkedHeader(
            version: version,
            chunkSize: chunkSize,
            plaintextSize: plaintextSize,
            fileId: uuid
        )
    }
}

/// Reusable per-item AES-256-GCM chunk codec eliminating duplicated nonce, AAD,
/// and GCM seal/open logic across in-memory, streaming, and random-access paths.
private struct ItemCipherContext {
    let fileId: UUID
    let fileKey: SymmetricKey
    let noncePrefix: Data

    init(masterKey: SymmetricKey, fileId: UUID) {
        self.fileId = fileId
        let uuidStr = fileId.uuidString.lowercased()
        self.fileKey = CryptoPrimitives.deriveItemKey(masterKey: masterKey, itemUuid: uuidStr)
        self.noncePrefix = CryptoPrimitives.deriveItemNoncePrefix(masterKey: masterKey, itemUuid: uuidStr)
    }

    private func nonce(for chunkIndex: UInt64) throws -> AES.GCM.Nonce {
        var bytes = Data(capacity: 12)
        bytes.append(noncePrefix)
        var idxBE = chunkIndex.bigEndian
        withUnsafeBytes(of: &idxBE) { bytes.append(contentsOf: $0) }
        return try AES.GCM.Nonce(data: bytes)
    }

    private func aad(for chunkIndex: UInt64, isFinal: Bool) -> Data {
        var data = Data(capacity: 25)
        withUnsafeBytes(of: fileId.uuid) { data.append(contentsOf: $0) }
        var idxBE = chunkIndex.bigEndian
        withUnsafeBytes(of: &idxBE) { data.append(contentsOf: $0) }
        data.append(isFinal ? 1 : 0)
        return data
    }

    func sealChunk(_ chunk: Data, index: UInt64, isFinal: Bool) throws -> (ciphertext: Data, tag: Data) {
        let sealed = try AES.GCM.seal(
            chunk,
            using: fileKey,
            nonce: try nonce(for: index),
            authenticating: aad(for: index, isFinal: isFinal)
        )
        return (sealed.ciphertext, sealed.tag)
    }

    func openChunk(ciphertext: Data, tag: Data, index: UInt64, isFinal: Bool) throws -> Data {
        do {
            let box = try AES.GCM.SealedBox(
                nonce: try nonce(for: index),
                ciphertext: ciphertext,
                tag: tag
            )
            return try AES.GCM.open(box, using: fileKey, authenticating: aad(for: index, isFinal: isFinal))
        } catch {
            throw TamalockError.authenticationFailed
        }
    }
}

/// Chunked **AES-256-GCM** (`v2`, 64 KiB chunks) random-access stream cipher.
public enum ChunkedCipher {
    public static func encryptData(
        _ plaintext: Data,
        masterKey: SymmetricKey,
        fileId: UUID = UUID(),
        chunkSize: UInt32 = ChunkedHeader.defaultChunkSize
    ) throws -> Data {
        let header = ChunkedHeader(
            chunkSize: chunkSize,
            plaintextSize: UInt64(plaintext.count),
            fileId: fileId
        )
        let ctx = ItemCipherContext(masterKey: masterKey, fileId: fileId)
        var output = Data(capacity: Int(header.expectedEncryptedFileSize))
        output.append(header.serialize())

        let cs = Int(chunkSize)
        let totalChunks = Int(header.chunkCount)
        if plaintext.isEmpty {
            let sealed = try ctx.sealChunk(Data(), index: 0, isFinal: true)
            output.append(sealed.tag)
        } else {
            for index in 0..<totalChunks {
                try autoreleasepool {
                    let start = index * cs
                    let end = min(start + cs, plaintext.count)
                    let sealed = try ctx.sealChunk(
                        plaintext.subdata(in: start..<end),
                        index: UInt64(index),
                        isFinal: index == totalChunks - 1
                    )
                    output.append(sealed.ciphertext)
                    output.append(sealed.tag)
                }
            }
        }
        return output
    }

    public static func decryptData(
        _ encryptedData: Data,
        masterKey: SymmetricKey,
        expectedFileId: UUID? = nil
    ) throws -> Data {
        let header = try ChunkedHeader.deserialize(encryptedData)
        if let expected = expectedFileId, header.fileId != expected {
            throw TamalockError.authenticationFailed
        }
        guard UInt64(encryptedData.count) == header.expectedEncryptedFileSize else {
            throw TamalockError.corruptedContainer("Encrypted payload size mismatch.")
        }

        let ctx = ItemCipherContext(masterKey: masterKey, fileId: header.fileId)
        if header.plaintextSize == 0 {
            let tag = encryptedData.subdata(in: ChunkedHeader.headerSize..<(ChunkedHeader.headerSize + ChunkedHeader.tagSize))
            _ = try ctx.openChunk(ciphertext: Data(), tag: tag, index: 0, isFinal: true)
            return Data()
        }

        var plaintext = Data(capacity: Int(header.plaintextSize))
        let cs = Int(header.chunkSize)
        let totalChunks = Int(header.chunkCount)
        var cursor = ChunkedHeader.headerSize

        for index in 0..<totalChunks {
            try autoreleasepool {
                let plainLen = min(cs, Int(header.plaintextSize) - index * cs)
                let ct = encryptedData.subdata(in: cursor..<(cursor + plainLen))
                let tag = encryptedData.subdata(in: (cursor + plainLen)..<(cursor + plainLen + ChunkedHeader.tagSize))
                cursor += plainLen + ChunkedHeader.tagSize
                var dec = try ctx.openChunk(
                    ciphertext: ct,
                    tag: tag,
                    index: UInt64(index),
                    isFinal: index == totalChunks - 1
                )
                defer { CryptoPrimitives.secureZero(&dec) }
                plaintext.append(dec)
            }
        }
        return plaintext
    }

    @discardableResult
    public static func encryptFile(
        from sourceURL: URL,
        to destURL: URL,
        masterKey: SymmetricKey,
        fileId: UUID = UUID(),
        chunkSize: UInt32 = ChunkedHeader.defaultChunkSize
    ) throws -> ChunkedHeader {
        try encryptFileWithDigest(
            from: sourceURL,
            to: destURL,
            masterKey: masterKey,
            fileId: fileId,
            chunkSize: chunkSize
        ).header
    }

    public static func encryptFileWithDigest(
        from sourceURL: URL,
        to destURL: URL,
        masterKey: SymmetricKey,
        fileId: UUID = UUID(),
        chunkSize: UInt32 = ChunkedHeader.defaultChunkSize
    ) throws -> (header: ChunkedHeader, contentSha256: String) {
        let (reader, fileSize) = try openRegularReadOnlyHandle(at: sourceURL)
        defer { try? reader.close() }
        let header = ChunkedHeader(chunkSize: chunkSize, plaintextSize: fileSize, fileId: fileId)
        let ctx = ItemCipherContext(masterKey: masterKey, fileId: fileId)

        let tempURL = destURL.appendingPathExtension("tmp.\(UUID().uuidString)")
        guard FileManager.default.createFile(
            atPath: tempURL.path,
            contents: nil,
            attributes: protectedFileAttributes()
        ) else {
            throw TamalockError.storageError("Failed to create temporary encrypted file.")
        }
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let writer = try FileHandle(forWritingTo: tempURL)
        defer { try? writer.close() }

        try writer.write(contentsOf: header.serialize())

        let cs = Int(chunkSize)
        let totalChunks = header.chunkCount
        var totalRead: UInt64 = 0
        var hasher = SHA256()

        if fileSize == 0 {
            let sealed = try ctx.sealChunk(Data(), index: 0, isFinal: true)
            try writer.write(contentsOf: sealed.tag)
        } else {
            for chunkIndex in 0..<totalChunks {
                try autoreleasepool {
                    let expectedLen = Int(min(UInt64(cs), fileSize - chunkIndex * UInt64(cs)))
                    var chunk = try readExact(from: reader, count: expectedLen)
                    defer { CryptoPrimitives.secureZero(&chunk) }
                    hasher.update(data: chunk)
                    totalRead += UInt64(chunk.count)
                    let sealed = try ctx.sealChunk(chunk, index: chunkIndex, isFinal: chunkIndex == totalChunks - 1)
                    try writer.write(contentsOf: sealed.ciphertext)
                    try writer.write(contentsOf: sealed.tag)
                }
            }
        }

        guard totalRead == fileSize else {
            throw TamalockError.storageError("Encrypted byte count mismatch.")
        }
        try writer.synchronize()
        try writer.close()

        if FileManager.default.fileExists(atPath: destURL.path) {
            _ = try FileManager.default.replaceItemAt(destURL, withItemAt: tempURL)
        } else {
            try FileManager.default.moveItem(at: tempURL, to: destURL)
        }
        BundlePaths.applyFileProtection(to: destURL)
        return (header: header, contentSha256: hexString(from: hasher.finalize()))
    }

    /// Streams a regular, non-symlink file in a single zeroized 64 KiB buffer
    /// (zero `Data` allocations / Swift COW plaintext retention) to compute its
    /// lowercase 64-char hex SHA-256 and total byte count.
    public static func computeFileSHA256(at url: URL) throws -> (sha256: String, sizeBytes: UInt64) {
        let (fd, _) = try openRegularReadOnlyFD(at: url)
        defer { _ = Darwin.close(fd) }

        let chunkSize = Int(ChunkedHeader.defaultChunkSize)
        var buffer = [UInt8](repeating: 0, count: chunkSize)
        defer { CryptoPrimitives.secureZero(&buffer) }

        var hasher = SHA256()
        var totalBytes: UInt64 = 0

        try buffer.withUnsafeMutableBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            while true {
                let n = Darwin.read(fd, base, chunkSize)
                if n > 0 {
                    hasher.update(bufferPointer: UnsafeRawBufferPointer(start: base, count: n))
                    totalBytes += UInt64(n)
                } else if n == 0 {
                    break
                } else {
                    let err = errno
                    if err == EINTR { continue }
                    let message = String(cString: Darwin.strerror(err))
                    throw TamalockError.storageError("Failed reading file at \(url.path): \(message) (\(err)).")
                }
            }
        }
        return (sha256: hexString(from: hasher.finalize()), sizeBytes: totalBytes)
    }

    /// Streams and authenticates an encrypted `.tmi` file in bounded
    /// `autoreleasepool` chunks to compute the plaintext lowercase 64-char hex
    /// SHA-256 without loading the entire file into memory.
    public static func computeEncryptedFileSHA256(
        at url: URL,
        masterKey: SymmetricKey,
        expectedFileId: UUID
    ) throws -> String {
        let (reader, actualSize) = try openRegularReadOnlyHandle(at: url)
        defer { try? reader.close() }
        let header = try readHeader(from: reader, expectedFileId: expectedFileId)
        guard actualSize == header.expectedEncryptedFileSize else {
            throw TamalockError.corruptedContainer("Encrypted file size mismatch.")
        }

        let ctx = ItemCipherContext(masterKey: masterKey, fileId: header.fileId)
        var hasher = SHA256()
        if header.plaintextSize == 0 {
            let tag = try readExact(from: reader, count: ChunkedHeader.tagSize)
            _ = try ctx.openChunk(ciphertext: Data(), tag: tag, index: 0, isFinal: true)
            return hexString(from: hasher.finalize())
        }

        let cs = UInt64(header.chunkSize)
        let totalChunks = header.chunkCount
        for index in 0..<totalChunks {
            try autoreleasepool {
                let plainLen = Int(min(cs, header.plaintextSize - index * cs))
                let block = try readExact(from: reader, count: plainLen + ChunkedHeader.tagSize)
                var decrypted = try ctx.openChunk(
                    ciphertext: block.prefix(plainLen),
                    tag: block.suffix(ChunkedHeader.tagSize),
                    index: index,
                    isFinal: index == totalChunks - 1
                )
                defer { CryptoPrimitives.secureZero(&decrypted) }
                hasher.update(data: decrypted)
            }
        }
        return hexString(from: hasher.finalize())
    }

    private static func hexString(from digest: SHA256Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func readHeader(at url: URL, expectedFileId: UUID? = nil) throws -> ChunkedHeader {
        let (handle, _) = try openRegularReadOnlyHandle(at: url)
        defer { try? handle.close() }
        return try readHeader(from: handle, expectedFileId: expectedFileId)
    }

    public static func decryptFile(
        at url: URL,
        masterKey: SymmetricKey,
        expectedFileId: UUID? = nil
    ) throws -> Data {
        let (reader, actualSize) = try openRegularReadOnlyHandle(at: url)
        defer { try? reader.close() }
        let header = try readHeader(from: reader, expectedFileId: expectedFileId)
        guard actualSize == header.expectedEncryptedFileSize else {
            throw TamalockError.corruptedContainer("Encrypted file size mismatch.")
        }
        let ctx = ItemCipherContext(masterKey: masterKey, fileId: header.fileId)
        if header.plaintextSize == 0 {
            let tag = try readExact(from: reader, count: ChunkedHeader.tagSize)
            _ = try ctx.openChunk(ciphertext: Data(), tag: tag, index: 0, isFinal: true)
            return Data()
        }
        guard header.plaintextSize <= UInt64(Int.max) else {
            throw TamalockError.corruptedContainer("Plaintext size exceeds memory bounds.")
        }
        var out = Data(capacity: Int(header.plaintextSize))
        let cs = UInt64(header.chunkSize)
        let totalChunks = header.chunkCount
        for index in 0..<totalChunks {
            try autoreleasepool {
                let plainLen = Int(min(cs, header.plaintextSize - index * cs))
                let block = try readExact(from: reader, count: plainLen + ChunkedHeader.tagSize)
                var dec = try ctx.openChunk(
                    ciphertext: block.prefix(plainLen),
                    tag: block.suffix(ChunkedHeader.tagSize),
                    index: index,
                    isFinal: index == totalChunks - 1
                )
                defer { CryptoPrimitives.secureZero(&dec) }
                out.append(dec)
            }
        }
        return out
    }

    public static func decryptFileToURL(
        from encryptedURL: URL,
        to destURL: URL,
        masterKey: SymmetricKey,
        expectedFileId: UUID? = nil
    ) throws {
        let (reader, actualSize) = try openRegularReadOnlyHandle(at: encryptedURL)
        defer { try? reader.close() }
        let header = try readHeader(from: reader, expectedFileId: expectedFileId)
        guard actualSize == header.expectedEncryptedFileSize else {
            throw TamalockError.corruptedContainer("Encrypted file size mismatch.")
        }

        let parentDir = destURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: parentDir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )

        let tempURL = parentDir.appendingPathComponent(".\(UUID().uuidString).tmp")
        guard FileManager.default.createFile(
            atPath: tempURL.path,
            contents: nil,
            attributes: protectedFileAttributes()
        ) else {
            throw TamalockError.storageError("Failed to create temporary plaintext file at \(tempURL.path).")
        }
        var succeeded = false
        defer {
            if !succeeded {
                try? FileManager.default.removeItem(at: tempURL)
            }
        }

        do {
            let writer = try FileHandle(forWritingTo: tempURL)
            defer { try? writer.close() }

            let ctx = ItemCipherContext(masterKey: masterKey, fileId: header.fileId)
            if header.plaintextSize == 0 {
                let tag = try readExact(from: reader, count: ChunkedHeader.tagSize)
                _ = try ctx.openChunk(ciphertext: Data(), tag: tag, index: 0, isFinal: true)
            } else {
                let cs = UInt64(header.chunkSize)
                let totalChunks = header.chunkCount
                for index in 0..<totalChunks {
                    try autoreleasepool {
                        let plainLen = Int(min(cs, header.plaintextSize - index * cs))
                        let block = try readExact(from: reader, count: plainLen + ChunkedHeader.tagSize)
                        var decrypted = try ctx.openChunk(
                            ciphertext: block.prefix(plainLen),
                            tag: block.suffix(ChunkedHeader.tagSize),
                            index: index,
                            isFinal: index == totalChunks - 1
                        )
                        defer { CryptoPrimitives.secureZero(&decrypted) }
                        try writer.write(contentsOf: decrypted)
                    }
                }
            }
            try writer.synchronize()
        }

        if FileManager.default.fileExists(atPath: destURL.path) {
            _ = try FileManager.default.replaceItemAt(destURL, withItemAt: tempURL)
        } else {
            try FileManager.default.moveItem(at: tempURL, to: destURL)
        }
        BundlePaths.applyFileProtection(to: destURL)
        succeeded = true
    }

    private static func readExact(from handle: FileHandle, count: Int) throws -> Data {
        if count == 0 { return Data() }
        var buffer = Data()
        buffer.reserveCapacity(count)
        while buffer.count < count {
            guard let chunk = try handle.read(upToCount: count - buffer.count), !chunk.isEmpty else {
                throw TamalockError.corruptedContainer("Unexpected EOF (wanted \(count) bytes, got \(buffer.count)).")
            }
            buffer.append(chunk)
        }
        return buffer
    }

    public static func readRange(
        at url: URL,
        masterKey: SymmetricKey,
        offset: UInt64,
        length: Int,
        expectedFileId: UUID? = nil
    ) throws -> Data {
        guard length >= 0 else {
            throw TamalockError.invalidArgument("Negative read length.")
        }
        let (reader, actualSize) = try openRegularReadOnlyHandle(at: url)
        defer { try? reader.close() }
        let header = try readHeader(from: reader, expectedFileId: expectedFileId)
        guard actualSize == header.expectedEncryptedFileSize else {
            throw TamalockError.corruptedContainer("Encrypted file size mismatch.")
        }
        let ctx = ItemCipherContext(masterKey: masterKey, fileId: header.fileId)
        if header.plaintextSize == 0 {
            let tag = try readExact(from: reader, count: ChunkedHeader.tagSize)
            _ = try ctx.openChunk(ciphertext: Data(), tag: tag, index: 0, isFinal: true)
            return Data()
        }
        if length == 0 || offset >= header.plaintextSize { return Data() }

        let (sumEnd, overflow) = offset.addingReportingOverflow(UInt64(length))
        let clampedEnd = overflow ? header.plaintextSize : min(header.plaintextSize, sumEnd)
        let bytesToReturn = Int(clampedEnd - offset)
        if bytesToReturn == 0 { return Data() }

        let cs = UInt64(header.chunkSize)
        let encryptedStride = cs + UInt64(ChunkedHeader.tagSize)
        let firstChunk = offset / cs
        let lastChunk = (clampedEnd - 1) / cs
        let totalChunks = header.chunkCount

        var result = Data(capacity: bytesToReturn)
        for chunkIndex in firstChunk...lastChunk {
            try autoreleasepool {
                let chunkPlainStart = chunkIndex * cs
                let chunkPlainLen = Int(min(cs, header.plaintextSize - chunkPlainStart))
                try reader.seek(toOffset: UInt64(ChunkedHeader.headerSize) + chunkIndex * encryptedStride)

                let encBlockLen = chunkPlainLen + ChunkedHeader.tagSize
                guard let block = try reader.read(upToCount: encBlockLen),
                      block.count == encBlockLen else {
                    throw TamalockError.corruptedContainer("Truncated chunk \(chunkIndex).")
                }
                var decrypted = try ctx.openChunk(
                    ciphertext: block.prefix(chunkPlainLen),
                    tag: block.suffix(ChunkedHeader.tagSize),
                    index: chunkIndex,
                    isFinal: chunkIndex == totalChunks - 1
                )
                defer { CryptoPrimitives.secureZero(&decrypted) }
                let sliceStart = (chunkIndex == firstChunk) ? Int(offset - chunkPlainStart) : 0
                let sliceEnd = (chunkIndex == lastChunk) ? Int(clampedEnd - chunkPlainStart) : chunkPlainLen
                result.append(decrypted.subdata(in: sliceStart..<sliceEnd))
            }
        }
        return result
    }

    private static func readHeader(
        from handle: FileHandle,
        expectedFileId: UUID?
    ) throws -> ChunkedHeader {
        guard let data = try handle.read(upToCount: ChunkedHeader.headerSize),
              data.count == ChunkedHeader.headerSize else {
            throw TamalockError.corruptedContainer("File shorter than header.")
        }
        let header = try ChunkedHeader.deserialize(data)
        if let expected = expectedFileId, header.fileId != expected {
            throw TamalockError.authenticationFailed
        }
        return header
    }

    private static func openRegularReadOnlyFD(at url: URL) throws -> (fd: Int32, size: UInt64) {
        let fd: Int32 = url.withUnsafeFileSystemRepresentation { cPath in
            guard let cPath else { return -1 }
            return Darwin.open(cPath, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        }
        guard fd >= 0 else {
            let err = errno
            if err == ELOOP {
                throw TamalockError.invalidArgument("Refusing to open symbolic link.")
            }
            let message = String(cString: Darwin.strerror(err))
            throw TamalockError.storageError("Failed to open file at \(url.path): \(message) (\(err)).")
        }

        var st = stat()
        guard Darwin.fstat(fd, &st) == 0,
              (st.st_mode & S_IFMT) == S_IFREG,
              st.st_size >= 0 else {
            _ = Darwin.close(fd)
            throw TamalockError.invalidArgument("Target is not a regular file.")
        }

        let flags = Darwin.fcntl(fd, F_GETFL)
        if flags >= 0, (flags & O_NONBLOCK) != 0 {
            _ = Darwin.fcntl(fd, F_SETFL, flags & ~O_NONBLOCK)
        }
        return (fd: fd, size: UInt64(st.st_size))
    }

    private static func openRegularReadOnlyHandle(at url: URL) throws -> (handle: FileHandle, size: UInt64) {
        let (fd, size) = try openRegularReadOnlyFD(at: url)
        return (handle: FileHandle(fileDescriptor: fd, closeOnDealloc: true), size: size)
    }

    private static func protectedFileAttributes() -> [FileAttributeKey: Any] {
        #if os(iOS)
        return [
            .posixPermissions: 0o600,
            .protectionKey: FileProtectionType.complete
        ]
        #else
        return [.posixPermissions: 0o600]
        #endif
    }
}
