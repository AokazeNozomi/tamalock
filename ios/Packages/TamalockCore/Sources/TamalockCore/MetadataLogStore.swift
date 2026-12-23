import CryptoKit
import Foundation

/// Persists, loads, and compacts per-device encrypted `.tmm` CRDT metadata logs
/// under `<box>.tamalock/meta/<device-uuid>.tmm`.
internal struct MetadataLogStore: Sendable {
    let paths: BundlePaths
    let deviceId: String

    func writeInitialLog(boxDir: URL, boxId: String, masterKey: SymmetricKey) throws {
        let initialLog = EncryptedMetadataLog(deviceId: deviceId, ops: [])
        try paths.writeAtomically(
            try initialLog.seal(masterKey: masterKey, boxId: boxId),
            to: try paths.metaLogURL(boxDir: boxDir, deviceId: deviceId)
        )
    }

    static let maxMetadataLogBytes = 16 * 1024 * 1024 // 16 MiB
    static let maxMetadataLogFiles = 64

    func loadAllLogs(
        boxDir: URL,
        boxId: String,
        masterKey: SymmetricKey
    ) throws -> [EncryptedMetadataLog] {
        let metaDir = boxDir.appendingPathComponent("meta", isDirectory: true)
        let fm = FileManager.default
        guard !BundlePaths.isSymbolicLink(metaDir), fm.fileExists(atPath: metaDir.path) else {
            return []
        }
        let files = try fm.contentsOfDirectory(
            at: metaDir,
            includingPropertiesForKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )
        let lbmFiles = files.filter { $0.pathExtension == "tmm" }
        guard lbmFiles.count <= Self.maxMetadataLogFiles else {
            throw TamalockError.corruptedContainer("Too many metadata log files.")
        }
        var logs: [EncryptedMetadataLog] = []
        var firstError: Error?
        for file in lbmFiles {
            let vals = try? file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey])
            if vals?.isSymbolicLink == true || vals?.isRegularFile != true { continue }
            let size = vals?.fileSize ?? 0
            if size <= 0 || size > Self.maxMetadataLogBytes { continue }
            let devId = file.deletingPathExtension().lastPathComponent.lowercased()
            guard (try? BundlePaths.requireSafeId(devId, fieldName: "deviceId")) != nil else { continue }
            do {
                let sealedBytes = try BundlePaths.readBoundedRegularFile(
                    at: file,
                    maxBytes: Self.maxMetadataLogBytes
                )
                guard !sealedBytes.isEmpty else { continue }
                logs.append(
                    try EncryptedMetadataLog.open(
                        sealedBytes: sealedBytes,
                        masterKey: masterKey,
                        boxId: boxId,
                        deviceId: devId
                    )
                )
            } catch {
                // Keep unlocking resilient against a single corrupt/partially-synced peer log,
                // but fail if the local device's own log is corrupt or no logs decrypt at all.
                if devId == deviceId.lowercased() {
                    throw error
                }
                if firstError == nil { firstError = error }
            }
        }
        if logs.isEmpty, let firstError {
            throw firstError
        }
        return logs
    }

    func commitOps(
        _ ops: [VaultMetaOp],
        boxDir: URL,
        boxId: String,
        masterKey: SymmetricKey,
        localOps: inout [VaultMetaOp],
        state: inout MergedVaultState
    ) throws {
        guard !ops.isEmpty else { return }
        var nextOps = localOps
        nextOps.append(contentsOf: ops)
        var log = EncryptedMetadataLog(deviceId: deviceId, ops: nextOps)
        if log.ops.count > EncryptedMetadataLog.compactionThreshold {
            log = log.compacted()
            nextOps = log.ops
        }
        let sealed = try log.seal(masterKey: masterKey, boxId: boxId)
        try paths.writeAtomically(
            sealed,
            to: try paths.metaLogURL(boxDir: boxDir, deviceId: deviceId)
        )
        // Mutate in-memory CRDT state only after durable atomic persistence succeeds.
        localOps = nextOps
        for op in ops {
            state.apply(op)
        }
    }
}
