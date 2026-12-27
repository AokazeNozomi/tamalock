import CryptoKit
import Foundation

/// Minimal Swift `.tamalock` v2 Post-Quantum vault manager mirroring Dart's
/// `TamalockBundleStore` byte-for-byte for iOS/macOS extensions (`<25 MB` RAM).
public final class VaultManager: @unchecked Sendable {
    public static let appGroupIdentifier = "group.com.aokazenozomi.tamalock"
    public static let supportedSubtitleExtensions: Set<String> = [
        "ass", "ssa", "srt", "vtt", "lrc"
    ]

    private final class UnlockedSession {
        let boxId: String
        var boxDir: URL
        let masterKey: SymmetricKey
        var manifest: VaultManifestV2
        var header: DecryptedBoxHeaderV2
        var localOps: [VaultMetaOp]
        let clock: HlcClock
        var state: MergedVaultState

        init(
            boxId: String,
            boxDir: URL,
            masterKey: SymmetricKey,
            manifest: VaultManifestV2,
            header: DecryptedBoxHeaderV2,
            localOps: [VaultMetaOp],
            clock: HlcClock,
            state: MergedVaultState
        ) {
            self.boxId = boxId
            self.boxDir = boxDir
            self.masterKey = masterKey
            self.manifest = manifest
            self.header = header
            self.localOps = localOps
            self.clock = clock
            self.state = state
        }
    }

    private let lock = NSRecursiveLock()
    private let fileManager = FileManager.default
    private let paths: BundlePaths
    private let keySlots: KeySlotManager
    private let metadataStore: MetadataLogStore
    private let biometricStore: BiometricKeyStoring
    private let labelStore: SharedSessionKeyStore?
    private let deviceId: String

    private var sessions: [String: UnlockedSession] = [:]
    private var inMemoryLabels: [String: String] = [:]
    private var globalLockEpoch: UInt64 = 0
    private var boxLockEpochs: [String: UInt64] = [:]

    public init(
        localRoot: URL? = nil,
        icloudRootProvider: (() -> URL?)? = nil,
        biometricStore: BiometricKeyStoring = KeychainBiometricKeyStore(),
        argon2Params: Argon2idParams = Argon2idParams(),
        deviceId: String? = nil,
        labelStore: SharedSessionKeyStore? = nil
    ) throws {
        self.biometricStore = biometricStore
        self.labelStore = labelStore ?? (localRoot == nil ? SharedSessionKeyStore() : nil)
        self.deviceId = try BundlePaths.requireSafeId(
            deviceId ?? Self.persistentDeviceId(),
            fieldName: "deviceId"
        )

        let resolvedLocalRoot: URL
        if let localRoot {
            resolvedLocalRoot = localRoot
        } else if let groupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: Self.appGroupIdentifier
        ) {
            resolvedLocalRoot = groupURL.appendingPathComponent("TamalockVault/Boxes", isDirectory: true)
        } else {
            let appSupport = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            resolvedLocalRoot = appSupport.appendingPathComponent("TamalockVault/Boxes", isDirectory: true)
        }

        let resolvedICloudProvider = icloudRootProvider ?? {
            FileManager.default
                .url(forUbiquityContainerIdentifier: nil)?
                .appendingPathComponent("Documents/TamalockVault/Boxes", isDirectory: true)
        }

        let resolvedPaths = BundlePaths(
            localBoxesRoot: resolvedLocalRoot,
            icloudBoxesRootProvider: resolvedICloudProvider
        )
        self.paths = resolvedPaths
        self.keySlots = KeySlotManager(
            paths: resolvedPaths,
            biometricStore: biometricStore,
            argon2Params: argon2Params
        )
        self.metadataStore = MetadataLogStore(paths: resolvedPaths, deviceId: self.deviceId)
        try paths.ensureDirectoryExists(resolvedLocalRoot, excludeFromBackup: true)
    }

    private static func persistentDeviceId() -> String {
        let key = "com.aokazenozomi.tamalock.deviceId.v2"
        let defaults = UserDefaults(suiteName: appGroupIdentifier) ?? .standard
        let base: String
        if let existing = defaults.string(forKey: key), !existing.isEmpty {
            base = existing
        } else {
            let created = UUID().uuidString.lowercased()
            defaults.set(created, forKey: key)
            base = created
        }
        // Give each app extension process its own single-writer CRDT log suffix
        // so extension writes never collide with the main app's meta/<deviceId>.tmm.
        let bundleURL = Bundle.main.bundleURL
        if bundleURL.pathExtension.lowercased() == "appex" {
            let bundleId = (Bundle.main.bundleIdentifier ?? bundleURL.lastPathComponent).lowercased()
            let suffix: String
            if bundleId.contains("share") {
                suffix = "share"
            } else if bundleId.contains("fileproviderui") {
                suffix = "fpui"
            } else if bundleId.contains("fileprovider") {
                suffix = "fp"
            } else {
                suffix = "ext"
            }
            return "\(base)-\(suffix)"
        }
        return base
    }

    private func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    // MARK: - Environment & Capabilities

    public func availableBiometry() -> BiometryKind { biometricStore.availableBiometry() }
    public func isICloudAvailable() -> Bool { paths.icloudBoxesRootProvider() != nil }

    // MARK: - Box Lifecycle

    public func listBoxes() throws -> [BoxSummary] {
        withLock {
            var summariesById: [String: BoxSummary] = [:]
            for root in paths.allSearchRoots() where fileManager.fileExists(atPath: root.path) {
                let entries = (try? fileManager.contentsOfDirectory(
                    at: root,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                )) ?? []

                for dir in entries where dir.pathExtension == "tamalock" {
                    guard !BundlePaths.isSymbolicLink(dir) else { continue }
                    let dirBoxId = dir.deletingPathExtension().lastPathComponent.lowercased()
                    let mfURL = paths.manifestURL(boxDir: dir)
                    guard !BundlePaths.isSymbolicLink(mfURL),
                          fileManager.fileExists(atPath: mfURL.path),
                          let data = try? BundlePaths.readBoundedRegularFile(
                              at: mfURL,
                              maxBytes: VaultManifestV2.maxManifestBytes
                          ),
                          let manifest = try? VaultManifestV2.decode(data),
                          manifest.boxId.lowercased() == dirBoxId else { continue }
                    let isICloud = paths.icloudBoxesRootProvider().map { dir.path.hasPrefix($0.path) } ?? false
                    summariesById[manifest.boxId] = makeSummary(
                        manifest: manifest,
                        session: sessions[manifest.boxId],
                        fallbackStorageMode: isICloud ? .icloud : .local
                    )
                }
            }
            return summariesById.values.sorted { $0.createdAt > $1.createdAt }
        }
    }

    public func createBox(
        name: String,
        unlockPolicy: UnlockPolicy,
        storageMode: StorageMode = .local,
        password: String? = nil
    ) throws -> BoxSummary {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw TamalockError.invalidArgument("Box name cannot be empty.")
        }
        if storageMode == .icloud && !isICloudAvailable() {
            throw TamalockError.icloudUnavailable
        }

        let needsPassword = unlockPolicy != .biometricOnly
        let needsBiometric = unlockPolicy != .passwordOnly
        if needsPassword && (password ?? "").isEmpty {
            throw TamalockError.missingRequiredFactor("A password is required for this box.")
        }

        let boxId = UUID().uuidString.lowercased()
        let startGlobalEpoch = withLock { globalLockEpoch }
        let masterKey = CryptoPrimitives.generateMasterKey()
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        let header = DecryptedBoxHeaderV2(
            name: trimmedName,
            storageLocation: storageMode.rawValue,
            createdAtMs: nowMs,
            updatedAtMs: nowMs
        )

        var slots: [VaultKeySlotV2] = []
        var createdBioAccount: String?
        var createdBoxDir: URL?

        do {
            if needsPassword, let pw = password {
                slots.append(try keySlots.buildPasswordSlot(boxId: boxId, masterKey: masterKey, password: pw))
            }
            if needsBiometric {
                let (slot, account) = try keySlots.buildBiometricPqSlot(boxId: boxId, masterKey: masterKey)
                createdBioAccount = account
                slots.append(slot)
            }

            let sealedHeader = try VaultManifestV2.sealHeader(header, masterKey: masterKey, boxId: boxId)
            let manifest = VaultManifestV2(boxId: boxId, slots: slots, encryptedHeader: sealedHeader)

            let boxDir = try paths.bundleDirectory(boxId: boxId, storageMode: storageMode)
            if withLock({ globalLockEpoch != startGlobalEpoch }) {
                throw TamalockError.boxLocked(boxId)
            }
            try paths.ensureBundleSubdirectories(boxDir: boxDir, excludeFromBackup: storageMode == .local)
            createdBoxDir = boxDir
            try paths.writeAtomically(try manifest.encode(), to: paths.manifestURL(boxDir: boxDir))
            try metadataStore.writeInitialLog(boxDir: boxDir, boxId: boxId, masterKey: masterKey)

            let session = UnlockedSession(
                boxId: boxId,
                boxDir: boxDir,
                masterKey: masterKey,
                manifest: manifest,
                header: header,
                localOps: [],
                clock: HlcClock(deviceId: deviceId),
                state: MergedVaultState()
            )
            return try withLock {
                guard globalLockEpoch == startGlobalEpoch, (boxLockEpochs[boxId] ?? 0) == 0 else {
                    throw TamalockError.boxLocked(boxId)
                }
                sessions[boxId] = session
                cacheBoxLabelLocked(header.name, forBoxId: boxId)
                return makeSummary(manifest: manifest, session: session, fallbackStorageMode: storageMode)
            }
        } catch {
            if let dir = createdBoxDir { try? fileManager.removeItem(at: dir) }
            if let acct = createdBioAccount { biometricStore.deleteSecret(account: acct) }
            throw error
        }
    }

    public func unlockBox(
        boxId: String,
        password: String? = nil,
        useBiometric: Bool = false
    ) throws -> BoxSummary {
        let canonical = boxId.lowercased()
        let (startGlobal, startBox) = withLock { (globalLockEpoch, boxLockEpochs[canonical] ?? 0) }
        let (boxDir, manifest) = try paths.locateBundle(boxId: canonical)
        let masterKey: SymmetricKey

        if useBiometric {
            masterKey = try keySlots.unwrapBiometricPqSlot(manifest: manifest)
        } else if let pw = password, !pw.isEmpty {
            masterKey = try manifest.unlockWithPassword(pw)
        } else {
            throw TamalockError.missingRequiredFactor("password")
        }

        return try openSession(
            boxDir: boxDir,
            manifest: manifest,
            masterKey: masterKey,
            expectedGlobalEpoch: startGlobal,
            expectedBoxEpoch: startBox
        )
    }

    public func lockBox(boxId: String) {
        let key = boxId.lowercased()
        withLock {
            boxLockEpochs[key, default: 0] &+= 1
            _ = sessions.removeValue(forKey: key)
            _ = metaSignatures.removeValue(forKey: key)
            _ = inMemoryLabels.removeValue(forKey: key)
        }
    }

    public func lockAllBoxes() {
        withLock {
            globalLockEpoch &+= 1
            sessions.removeAll()
            metaSignatures.removeAll()
            inMemoryLabels.removeAll()
        }
    }

    public func isBoxUnlocked(boxId: String) -> Bool {
        withLock { sessions[boxId.lowercased()] != nil }
    }

    public func boxHeader(boxId: String) throws -> BoxHeader {
        let (_, manifest) = try paths.locateBundle(boxId: boxId)
        return withLock {
            let session = sessions[manifest.boxId]
            let storageMode = StorageMode(rawValue: session?.header.storageLocation ?? "local") ?? .local
            return BoxHeader(
                id: manifest.boxId,
                version: manifest.version,
                name: session?.header.name ?? cachedBoxLabelLocked(forBoxId: manifest.boxId) ?? "Locked Box",
                unlockPolicy: keySlots.unlockPolicy(for: manifest),
                storageMode: storageMode,
                createdAt: session?.header.createdAt ?? Date(timeIntervalSince1970: 0),
                updatedAt: session?.header.updatedAt ?? Date(timeIntervalSince1970: 0)
            )
        }
    }

    public func activeMasterKey(boxId: String) -> SymmetricKey? {
        withLock { sessions[boxId.lowercased()]?.masterKey }
    }

    @discardableResult
    public func restoreUnlockedSession(boxId: String, masterKey: SymmetricKey) throws -> BoxSummary {
        let canonical = boxId.lowercased()
        let (startGlobal, startBox) = withLock { (globalLockEpoch, boxLockEpochs[canonical] ?? 0) }
        let (boxDir, manifest) = try paths.locateBundle(boxId: canonical)
        return try openSession(
            boxDir: boxDir,
            manifest: manifest,
            masterKey: masterKey,
            expectedGlobalEpoch: startGlobal,
            expectedBoxEpoch: startBox
        )
    }

    /// Reuses an existing unlocked session when metadata logs on disk are unchanged,
    /// avoiding repeated full `.tmm` log replays on every FileProvider IPC call.
    @discardableResult
    public func ensureUnlockedSession(boxId: String, masterKey: SymmetricKey) throws -> BoxSummary {
        let canonical = boxId.lowercased()
        let (shouldReload, startGlobal, startBox): (Bool, UInt64, UInt64) = withLock {
            let g = globalLockEpoch
            let b = boxLockEpochs[canonical] ?? 0
            guard let existing = sessions[canonical] else { return (true, g, b) }
            if existing.masterKey != masterKey { return (true, g, b) }
            let currentSig = Self.metaDirectorySignature(
                at: existing.boxDir.appendingPathComponent("meta", isDirectory: true)
            )
            return (currentSig != metaSignatures[canonical], g, b)
        }
        if !shouldReload {
            return try withLock {
                let s = try requireSessionLocked(boxId: canonical)
                return BoxSummary(
                    id: s.manifest.boxId,
                    name: s.header.name,
                    unlockPolicy: keySlots.unlockPolicy(for: s.manifest),
                    storageMode: StorageMode(rawValue: s.header.storageLocation) ?? .local,
                    isUnlocked: true,
                    itemCount: s.state.items.count,
                    createdAt: s.header.createdAt,
                    updatedAt: s.header.updatedAt
                )
            }
        }
        let (boxDir, manifest) = try paths.locateBundle(boxId: canonical)
        let summary = try openSession(
            boxDir: boxDir,
            manifest: manifest,
            masterKey: masterKey,
            expectedGlobalEpoch: startGlobal,
            expectedBoxEpoch: startBox
        )
        withLock {
            guard globalLockEpoch == startGlobal,
                  (boxLockEpochs[canonical] ?? 0) == startBox,
                  let s = sessions[canonical] else { return }
            metaSignatures[canonical] = Self.metaDirectorySignature(
                at: s.boxDir.appendingPathComponent("meta", isDirectory: true)
            )
        }
        return summary
    }

    private var metaSignatures: [String: String] = [:]

    private static func metaDirectorySignature(at metaDir: URL) -> String {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: metaDir,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return "" }
        return urls
            .filter { $0.pathExtension.lowercased() == "tmm" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { url in
                let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                let mtime = vals?.contentModificationDate?.timeIntervalSince1970 ?? 0
                let size = vals?.fileSize ?? 0
                return "\(url.lastPathComponent):\(size):\(mtime)"
            }
            .joined(separator: "|")
    }

    /// Instant password rotation without re-encrypting any `.tmi` blobs.
    public func changePassword(
        boxId: String,
        currentPassword: String,
        newPassword: String
    ) throws {
        try withLock {
            let session = try requireSessionLocked(boxId: boxId)
            _ = try session.manifest.unlockWithPassword(currentPassword)
            let newSlot = try keySlots.buildPasswordSlot(
                boxId: session.boxId,
                masterKey: session.masterKey,
                password: newPassword
            )
            var updatedSlots = session.manifest.slots.filter { $0.kind != .password }
            updatedSlots.insert(newSlot, at: 0)
            session.header.updatedAtMs = Int64(Date().timeIntervalSince1970 * 1000.0)
            try persistManifestLocked(session, slots: updatedSlots, resealHeader: true)
        }
    }

    public func setBiometricEnabled(boxId: String, enabled: Bool) throws {
        try withLock {
            let session = try requireSessionLocked(boxId: boxId)
            var updatedSlots = session.manifest.slots
            if enabled {
                if !session.manifest.hasBiometricPqSlot {
                    let (slot, _) = try keySlots.buildBiometricPqSlot(
                        boxId: session.boxId,
                        masterKey: session.masterKey
                    )
                    updatedSlots.append(slot)
                }
            } else {
                guard session.manifest.hasPasswordSlot else {
                    throw TamalockError.invalidArgument(
                        "Cannot disable biometric unlock on a box with no password slot."
                    )
                }
                keySlots.deleteBiometricSeeds(boxId: session.boxId, for: updatedSlots)
                updatedSlots.removeAll { $0.kind == .hybridPqBiometric }
            }
            try persistManifestLocked(session, slots: updatedSlots, resealHeader: false)
        }
    }

    public func renameBox(boxId: String, newName: String) throws -> BoxSummary {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw TamalockError.invalidArgument("Box name cannot be empty.")
        }
        return try withLock {
            let session = try requireSessionLocked(boxId: boxId)
            session.header.name = trimmed
            session.header.updatedAtMs = Int64(Date().timeIntervalSince1970 * 1000.0)
            try persistManifestLocked(session, slots: session.manifest.slots, resealHeader: true)
            cacheBoxLabelLocked(trimmed, forBoxId: session.boxId)
            let mode = StorageMode(rawValue: session.header.storageLocation) ?? .local
            return makeSummary(manifest: session.manifest, session: session, fallbackStorageMode: mode)
        }
    }

    public func setBoxStorageMode(boxId: String, mode: StorageMode) throws -> BoxSummary {
        if mode == .icloud && !isICloudAvailable() {
            throw TamalockError.icloudUnavailable
        }
        return try withLock {
            let session = try requireSessionLocked(boxId: boxId)
            let destDir = try paths.bundleDirectory(boxId: session.boxId, storageMode: mode)
            if session.boxDir.standardizedFileURL != destDir.standardizedFileURL {
                guard !fileManager.fileExists(atPath: destDir.path) else {
                    throw TamalockError.invalidArgument("Destination box directory already exists.")
                }
                try paths.ensureDirectoryExists(
                    destDir.deletingLastPathComponent(),
                    excludeFromBackup: mode == .local
                )
                try BundlePaths.copyBundleWithoutSymlinks(
                    from: session.boxDir,
                    to: destDir,
                    excludeFromBackup: mode == .local
                )
                let oldDir = session.boxDir
                session.boxDir = destDir
                try? fileManager.removeItem(at: oldDir)
            }
            session.header.storageLocation = mode.rawValue
            session.header.updatedAtMs = Int64(Date().timeIntervalSince1970 * 1000.0)
            try persistManifestLocked(session, slots: session.manifest.slots, resealHeader: true)
            return makeSummary(manifest: session.manifest, session: session, fallbackStorageMode: mode)
        }
    }

    public func deleteBox(boxId: String) throws {
        try withLock {
            let (boxDir, manifest) = try paths.locateBundle(boxId: boxId)
            sessions.removeValue(forKey: manifest.boxId)
            removeBoxLabelLocked(forBoxId: manifest.boxId)
            keySlots.deleteBiometricSeeds(boxId: manifest.boxId, for: manifest.slots)
            try fileManager.removeItem(at: boxDir)
        }
    }

    // MARK: - Items, Folders & Subtitles

    public func listItems(boxId: String, parentFolderId: String? = nil) throws -> [VaultItem] {
        try withLock {
            let session = try requireSessionLocked(boxId: boxId)
            return session.state.items
                .filter { $0.parentFolderId == parentFolderId && $0.attachedToItemId == nil }
                .sorted { a, b in
                    if a.kind == .folder && b.kind != .folder { return true }
                    if a.kind != .folder && b.kind == .folder { return false }
                    return a.createdAt > b.createdAt
                }
        }
    }

    /// Returns all active (non-deleted) folders in `boxId` along with direct
    /// non-folder item counts so extensions can build nested folder trees in O(N).
    public func listAllFoldersWithCounts(boxId: String) throws -> [(folder: VaultItem, itemCount: Int)] {
        try withLock {
            let session = try requireSessionLocked(boxId: boxId)
            var counts: [String: Int] = [:]
            var folders: [VaultItem] = []
            for item in session.state.items where item.attachedToItemId == nil {
                if item.kind == .folder {
                    folders.append(item)
                } else if let parent = item.parentFolderId {
                    counts[parent, default: 0] += 1
                }
            }
            return folders
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                .map { ($0, counts[$0.id] ?? 0) }
        }
    }

    public func listSubtitles(boxId: String, videoItemId: String) throws -> [VaultItem] {
        try withLock {
            let session = try requireSessionLocked(boxId: boxId)
            guard let video = session.state.item(byId: videoItemId) else {
                throw TamalockError.itemNotFound(videoItemId)
            }
            let videoBase = (video.name as NSString).deletingPathExtension.lowercased()
            return session.state.items
                .filter { item in
                    guard item.id != videoItemId else { return false }
                    let ext = (item.name as NSString).pathExtension.lowercased()
                    guard Self.supportedSubtitleExtensions.contains(ext) else { return false }
                    if item.attachedToItemId == videoItemId { return true }
                    guard item.attachedToItemId == nil, item.parentFolderId == video.parentFolderId else {
                        return false
                    }
                    let subBase = (item.name as NSString).deletingPathExtension.lowercased()
                    return subBase == videoBase || subBase.hasPrefix("\(videoBase).")
                }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    public func listAllItems(boxId: String) throws -> [VaultItem] {
        try withLock { try requireSessionLocked(boxId: boxId).state.items }
    }

    public func getItem(boxId: String, itemId: String) throws -> VaultItem {
        try withLock {
            let session = try requireSessionLocked(boxId: boxId)
            guard let item = session.state.item(byId: itemId) else {
                throw TamalockError.itemNotFound(itemId)
            }
            return item
        }
    }

    public func createFolder(
        boxId: String,
        name: String,
        parentFolderId: String? = nil
    ) throws -> VaultItem {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw TamalockError.invalidArgument("Folder name cannot be empty.")
        }
        return try withLock {
            let session = try requireSessionLocked(boxId: boxId)
            let folderId = UUID().uuidString.lowercased()
            let ts = session.clock.tick()
            try commitOpsLocked([
                VaultMetaOp(
                    ts: ts,
                    targetId: folderId,
                    body: .upsertFolder(
                        UpsertFolderPayload(
                            name: trimmed,
                            parentFolderId: parentFolderId,
                            createdAtMs: ts.wallMs
                        )
                    )
                )
            ], session: session)
            guard let folder = session.state.item(byId: folderId) else {
                throw TamalockError.itemNotFound(folderId)
            }
            return folder
        }
    }

    public func importFile(
        into boxId: String,
        sourceURL: URL,
        originalName: String,
        kind: VaultItemKind,
        mimeType: String,
        parentFolderId: String? = nil,
        thumbnailData: Data? = nil,
        width: Int? = nil,
        height: Int? = nil,
        durationSeconds: Double? = nil,
        attachedToItemId: String? = nil
    ) throws -> VaultItem {
        try withLock {
            let session = try requireSessionLocked(boxId: boxId)
            let itemId = UUID().uuidString.lowercased()
            let fileUUID = UUID(uuidString: itemId) ?? UUID()
            let blobURL = try paths.itemBlobURL(boxDir: session.boxDir, itemId: itemId)

            let header = try ChunkedCipher.encryptFile(
                from: sourceURL,
                to: blobURL,
                masterKey: session.masterKey,
                fileId: fileUUID
            )
            let verified = try ChunkedCipher.readHeader(at: blobURL)
            guard verified == header else {
                try? fileManager.removeItem(at: blobURL)
                throw TamalockError.corruptedContainer("Post-encryption verification failed.")
            }

            var hasThumb = false
            if let thumb = thumbnailData, !thumb.isEmpty {
                let thumbKey = CryptoPrimitives.deriveThumbKey(masterKey: session.masterKey, itemUuid: itemId)
                let sealedThumb = try CryptoPrimitives.sealBlob(
                    plaintext: thumb,
                    key: thumbKey,
                    aad: Data("tamalock.v2.thumb:\(itemId)".utf8)
                )
                try paths.writeAtomically(sealedThumb, to: try paths.thumbURL(boxDir: session.boxDir, itemId: itemId))
                hasThumb = true
            }

            let ts = session.clock.tick()
            try commitOpsLocked([
                VaultMetaOp(
                    ts: ts,
                    targetId: itemId,
                    body: .upsertItem(
                        UpsertItemPayload(
                            kind: kind.rawValue,
                            name: originalName,
                            mimeType: mimeType,
                            sizeBytes: Int64(header.plaintextSize),
                            createdAtMs: ts.wallMs,
                            parentFolderId: parentFolderId,
                            width: width,
                            height: height,
                            durationSeconds: durationSeconds,
                            hasThumbnail: hasThumb,
                            attachedToItemId: attachedToItemId
                        )
                    )
                )
            ], session: session)
            guard let item = session.state.item(byId: itemId) else {
                throw TamalockError.itemNotFound(itemId)
            }
            return item
        }
    }

    private static func requireItemUUID(_ itemId: String) throws -> UUID {
        guard let uuid = UUID(uuidString: itemId) else {
            throw TamalockError.invalidArgument("Item ID must be a valid UUID.")
        }
        return uuid
    }

    public func readItemData(boxId: String, itemId: String) throws -> Data {
        let expectedUUID = try Self.requireItemUUID(itemId)
        let (url, mk) = try withLock { () -> (URL, SymmetricKey) in
            let s = try requireSessionLocked(boxId: boxId)
            return (try paths.itemBlobURL(boxDir: s.boxDir, itemId: itemId), s.masterKey)
        }
        guard !BundlePaths.isSymbolicLink(url), fileManager.fileExists(atPath: url.path) else {
            throw TamalockError.itemNotFound(itemId)
        }
        return try ChunkedCipher.decryptFile(at: url, masterKey: mk, expectedFileId: expectedUUID)
    }

    public func readItemRange(
        boxId: String,
        itemId: String,
        offset: UInt64,
        length: Int
    ) throws -> Data {
        let expectedUUID = try Self.requireItemUUID(itemId)
        let (url, mk) = try withLock { () -> (URL, SymmetricKey) in
            let s = try requireSessionLocked(boxId: boxId)
            return (try paths.itemBlobURL(boxDir: s.boxDir, itemId: itemId), s.masterKey)
        }
        guard !BundlePaths.isSymbolicLink(url), fileManager.fileExists(atPath: url.path) else {
            throw TamalockError.itemNotFound(itemId)
        }
        return try ChunkedCipher.readRange(
            at: url,
            masterKey: mk,
            offset: offset,
            length: length,
            expectedFileId: expectedUUID
        )
    }

    public func readItemHeader(boxId: String, itemId: String) throws -> ChunkedHeader {
        let expectedUUID = try Self.requireItemUUID(itemId)
        let url = try withLock {
            let s = try requireSessionLocked(boxId: boxId)
            return try paths.itemBlobURL(boxDir: s.boxDir, itemId: itemId)
        }
        guard !BundlePaths.isSymbolicLink(url), fileManager.fileExists(atPath: url.path) else {
            throw TamalockError.itemNotFound(itemId)
        }
        return try ChunkedCipher.readHeader(at: url, expectedFileId: expectedUUID)
    }

    public func readThumbnailData(boxId: String, itemId: String) throws -> Data? {
        let safeId = try BundlePaths.requireSafeId(itemId, fieldName: "itemId")
        let (url, mk) = try withLock { () -> (URL, SymmetricKey) in
            let s = try requireSessionLocked(boxId: boxId)
            return (try paths.thumbURL(boxDir: s.boxDir, itemId: safeId), s.masterKey)
        }
        guard !BundlePaths.isSymbolicLink(url), fileManager.fileExists(atPath: url.path) else { return nil }
        let sealed = try BundlePaths.readBoundedRegularFile(at: url, maxBytes: 8 * 1024 * 1024)
        guard !sealed.isEmpty else {
            throw TamalockError.corruptedContainer("Thumbnail is empty.")
        }
        let key = CryptoPrimitives.deriveThumbKey(masterKey: mk, itemUuid: safeId)
        return try CryptoPrimitives.openBlob(
            sealedBlob: sealed,
            key: key,
            aad: Data("tamalock.v2.thumb:\(safeId)".utf8)
        )
    }

    public func exportItemToTempFile(boxId: String, itemId: String, in directory: URL) throws -> URL {
        let expectedUUID = try Self.requireItemUUID(itemId)
        let (blob, mk, item) = try withLock { () -> (URL, SymmetricKey, VaultItem) in
            let s = try requireSessionLocked(boxId: boxId)
            guard let it = s.state.item(byId: itemId) else { throw TamalockError.itemNotFound(itemId) }
            return (try paths.itemBlobURL(boxDir: s.boxDir, itemId: itemId), s.masterKey, it)
        }
        try paths.ensureDirectoryExists(directory, excludeFromBackup: true)
        let dest = try BundlePaths.safeChildURL(
            in: directory,
            filename: item.name,
            fallback: "item_\(itemId.prefix(8))"
        )
        if fileManager.fileExists(atPath: dest.path) { try fileManager.removeItem(at: dest) }
        try ChunkedCipher.decryptFileToURL(
            from: blob,
            to: dest,
            masterKey: mk,
            expectedFileId: expectedUUID
        )
        return dest
    }

    /// Decrypts an item to a non-identifying opaque temp filename (zero plaintext
    /// filename leakage on disk) for internal decoders such as UnrarKit.
    public func exportItemToOpaqueTempFile(
        boxId: String,
        itemId: String,
        in directory: URL,
        fileExtension: String
    ) throws -> URL {
        let expectedUUID = try Self.requireItemUUID(itemId)
        let (blob, mk) = try withLock { () -> (URL, SymmetricKey) in
            let s = try requireSessionLocked(boxId: boxId)
            guard s.state.item(byId: itemId) != nil else { throw TamalockError.itemNotFound(itemId) }
            return (try paths.itemBlobURL(boxDir: s.boxDir, itemId: itemId), s.masterKey)
        }
        try paths.ensureDirectoryExists(directory, excludeFromBackup: true)
        let ext = BundlePaths.sanitizeExportFilename(fileExtension, fallback: "bin")
        let dest = try BundlePaths.safeChildURL(
            in: directory,
            filename: "blob_\(UUID().uuidString.lowercased()).\(ext)"
        )
        try ChunkedCipher.decryptFileToURL(
            from: blob,
            to: dest,
            masterKey: mk,
            expectedFileId: expectedUUID
        )
        return dest
    }

    public func renameItem(boxId: String, itemId: String, newName: String) throws -> VaultItem {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw TamalockError.invalidArgument("Name cannot be empty.")
        }
        return try withLock {
            let session = try requireSessionLocked(boxId: boxId)
            guard let existing = session.state.item(byId: itemId) else {
                throw TamalockError.itemNotFound(itemId)
            }
            let createdMs = Int64(existing.createdAt.timeIntervalSince1970 * 1000.0)
            let body: VaultMetaOpPayload = existing.kind == .folder
                ? .upsertFolder(
                    UpsertFolderPayload(
                        name: trimmed,
                        parentFolderId: existing.parentFolderId,
                        createdAtMs: createdMs
                    )
                )
                : .upsertItem(
                    UpsertItemPayload(
                        kind: existing.kind.rawValue,
                        name: trimmed,
                        mimeType: existing.mimeType,
                        sizeBytes: existing.sizeBytes,
                        createdAtMs: createdMs,
                        parentFolderId: existing.parentFolderId,
                        width: existing.width,
                        height: existing.height,
                        durationSeconds: existing.durationSeconds,
                        hasThumbnail: existing.hasThumbnail,
                        attachedToItemId: existing.attachedToItemId
                    )
                )
            try commitOpsLocked([
                VaultMetaOp(ts: session.clock.tick(), targetId: itemId, body: body)
            ], session: session)
            guard let updated = session.state.item(byId: itemId) else {
                throw TamalockError.itemNotFound(itemId)
            }
            return updated
        }
    }

    public func updateComicProgress(
        boxId: String,
        itemId: String,
        progress: ComicReadingProgress
    ) throws -> VaultItem {
        try withLock {
            let session = try requireSessionLocked(boxId: boxId)
            guard session.state.item(byId: itemId) != nil else {
                throw TamalockError.itemNotFound(itemId)
            }
            try commitOpsLocked([
                VaultMetaOp(
                    ts: session.clock.tick(),
                    targetId: itemId,
                    body: .upsertReadingProgress(
                        ReadingProgressPayload(
                            pageIndex: progress.pageIndex,
                            totalPages: progress.totalPages,
                            readingDirection: progress.readingDirection,
                            layoutMode: progress.layoutMode,
                            offsetFirstPage: progress.offsetFirstPage
                        )
                    )
                )
            ], session: session)
            guard let updated = session.state.item(byId: itemId) else {
                throw TamalockError.itemNotFound(itemId)
            }
            return updated
        }
    }

    /// Recursively tombstones [itemId] and any descendants/sidecars in a single
    /// batched encrypted metadata log write (O(N) instead of O(N^2)).
    public func deleteItem(boxId: String, itemId: String) throws {
        try withLock {
            let session = try requireSessionLocked(boxId: boxId)
            let snapshot = session.state.items
            var toDelete = Set<String>([itemId])
            var added = true
            while added {
                added = false
                for item in snapshot {
                    if let parent = item.parentFolderId, toDelete.contains(parent), toDelete.insert(item.id).inserted {
                        added = true
                    }
                    if let att = item.attachedToItemId, toDelete.contains(att), toDelete.insert(item.id).inserted {
                        added = true
                    }
                }
            }

            let ops: [VaultMetaOp] = toDelete.map { id in
                let isFolder = session.state.item(byId: id)?.kind == .folder
                return VaultMetaOp(
                    ts: session.clock.tick(),
                    targetId: id,
                    body: isFolder ? .deleteFolder : .deleteItem
                )
            }
            try commitOpsLocked(ops, session: session)

            for id in toDelete {
                if let blob = try? paths.itemBlobURL(boxDir: session.boxDir, itemId: id) {
                    try? fileManager.removeItem(at: blob)
                }
                if let thumb = try? paths.thumbURL(boxDir: session.boxDir, itemId: id) {
                    try? fileManager.removeItem(at: thumb)
                }
                if let trickplay = try? paths.trickplayURL(boxDir: session.boxDir, itemId: id) {
                    try? fileManager.removeItem(at: trickplay)
                }
            }
        }
    }

    // MARK: - Portable Encrypted .tamalock Bundle Export / Import

    public func exportEncryptedArchive(boxId: String, to destinationURL: URL) throws -> URL {
        let (boxDir, _) = try paths.locateBundle(boxId: boxId)
        if fileManager.fileExists(atPath: destinationURL.path) {
            try fileManager.removeItem(at: destinationURL)
        }
        try BundlePaths.copyBundleWithoutSymlinks(
            from: boxDir,
            to: destinationURL,
            excludeFromBackup: false
        )
        return destinationURL
    }

    public func importEncryptedArchive(from archiveURL: URL) throws -> BoxSummary {
        guard !BundlePaths.isSymbolicLink(archiveURL) else {
            throw TamalockError.corruptedContainer("Refusing to import symlinked bundle.")
        }
        let mfURL = paths.manifestURL(boxDir: archiveURL)
        guard !BundlePaths.isSymbolicLink(mfURL), fileManager.fileExists(atPath: mfURL.path) else {
            throw TamalockError.corruptedContainer("Missing manifest.tml in .tamalock bundle.")
        }
        let manifestData = try BundlePaths.readBoundedRegularFile(
            at: mfURL,
            maxBytes: VaultManifestV2.maxManifestBytes
        )
        let manifest = try VaultManifestV2.decode(manifestData)
        let dest = try paths.bundleDirectory(boxId: manifest.boxId, storageMode: .local)
        if fileManager.fileExists(atPath: dest.path)
            || (try? paths.locateBundle(boxId: manifest.boxId)) != nil
        {
            throw TamalockError.invalidArgument("A box with ID \(manifest.boxId) already exists.")
        }
        try paths.ensureDirectoryExists(dest.deletingLastPathComponent(), excludeFromBackup: true)
        try BundlePaths.copyBundleWithoutSymlinks(
            from: archiveURL,
            to: dest,
            excludeFromBackup: true
        )
        return makeSummary(manifest: manifest, session: nil, fallbackStorageMode: .local)
    }

    // MARK: - Session Coordination Helpers

    private func persistManifestLocked(
        _ session: UnlockedSession,
        slots: [VaultKeySlotV2],
        resealHeader: Bool
    ) throws {
        try keySlots.persistManifest(
            boxDir: session.boxDir,
            manifest: &session.manifest,
            header: session.header,
            masterKey: session.masterKey,
            slots: slots,
            resealHeader: resealHeader
        )
    }

    private func openSession(
        boxDir: URL,
        manifest: VaultManifestV2,
        masterKey: SymmetricKey,
        expectedGlobalEpoch: UInt64? = nil,
        expectedBoxEpoch: UInt64? = nil
    ) throws -> BoxSummary {
        let header = try manifest.decryptHeader(masterKey: masterKey)
        let clock = HlcClock(deviceId: deviceId)
        let logs = try metadataStore.loadAllLogs(
            boxDir: boxDir,
            boxId: manifest.boxId,
            masterKey: masterKey
        )
        var localOps: [VaultMetaOp] = []
        for log in logs {
            if log.deviceId == deviceId { localOps.append(contentsOf: log.ops) }
            for op in log.ops { clock.observe(op.ts) }
        }
        let canonicalId = manifest.boxId.lowercased()
        let session = UnlockedSession(
            boxId: canonicalId,
            boxDir: boxDir,
            masterKey: masterKey,
            manifest: manifest,
            header: header,
            localOps: localOps,
            clock: clock,
            state: MergedVaultState.merge(logs: logs)
        )
        return try withLock {
            if let expectedGlobal = expectedGlobalEpoch, globalLockEpoch != expectedGlobal {
                throw TamalockError.boxLocked(canonicalId)
            }
            if let expectedBox = expectedBoxEpoch, (boxLockEpochs[canonicalId] ?? 0) != expectedBox {
                throw TamalockError.boxLocked(canonicalId)
            }
            sessions[canonicalId] = session
            cacheBoxLabelLocked(header.name, forBoxId: canonicalId)
            let mode = StorageMode(rawValue: header.storageLocation) ?? .local
            return makeSummary(manifest: manifest, session: session, fallbackStorageMode: mode)
        }
    }

    private func commitOpsLocked(_ ops: [VaultMetaOp], session: UnlockedSession) throws {
        try metadataStore.commitOps(
            ops,
            boxDir: session.boxDir,
            boxId: session.boxId,
            masterKey: session.masterKey,
            localOps: &session.localOps,
            state: &session.state
        )
    }

    private func requireSessionLocked(boxId: String) throws -> UnlockedSession {
        let id = try BundlePaths.requireSafeId(boxId, fieldName: "boxId")
        guard let session = sessions[id] else { throw TamalockError.boxLocked(id) }
        return session
    }

    private func makeSummary(
        manifest: VaultManifestV2,
        session: UnlockedSession?,
        fallbackStorageMode: StorageMode
    ) -> BoxSummary {
        let itemCount = session.map { s in
            s.state.items.filter { $0.attachedToItemId == nil }.count
        }
        let storageMode = session
            .flatMap { StorageMode(rawValue: $0.header.storageLocation) }
            ?? fallbackStorageMode
        return BoxSummary(
            id: manifest.boxId,
            name: session?.header.name ?? cachedBoxLabelLocked(forBoxId: manifest.boxId) ?? "Locked Box",
            unlockPolicy: keySlots.unlockPolicy(for: manifest),
            storageMode: storageMode,
            isUnlocked: session != nil,
            itemCount: itemCount,
            createdAt: session?.header.createdAt ?? Date(timeIntervalSince1970: 0),
            updatedAt: session?.header.updatedAt ?? Date(timeIntervalSince1970: 0)
        )
    }

    private func cacheBoxLabelLocked(_ name: String, forBoxId boxId: String) {
        let key = boxId.lowercased()
        inMemoryLabels[key] = name
        labelStore?.storeBoxLabel(name, forBoxId: key)
    }

    private func cachedBoxLabelLocked(forBoxId boxId: String) -> String? {
        let key = boxId.lowercased()
        if let mem = inMemoryLabels[key] { return mem }
        if let persisted = labelStore?.loadBoxLabel(forBoxId: key) {
            inMemoryLabels[key] = persisted
            return persisted
        }
        return nil
    }

    private func removeBoxLabelLocked(forBoxId boxId: String) {
        let key = boxId.lowercased()
        inMemoryLabels.removeValue(forKey: key)
        labelStore?.removeBoxLabel(forBoxId: key)
    }
}
