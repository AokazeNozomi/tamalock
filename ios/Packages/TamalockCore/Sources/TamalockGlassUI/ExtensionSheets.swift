import FileProvider
import Foundation
import TamalockCore
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

private enum ExtensionHaptics {
    static func success() {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }

    static func error() {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        #endif
    }
}

private func biometrySFSymbol(for kind: BiometryKind?) -> String? {
    guard let kind else { return nil }
    switch kind {
    case .faceID: return "faceid"
    case .touchID: return "touchid"
    case .opticID: return "opticid"
    case .none: return nil
    }
}

/// Shared iOS Files + macOS Finder inline unlock sheet honoring each box's
/// `UnlockPolicy` (`.passwordOnly`, `.biometricOnly`, `.biometricOrPassword`).
public struct InlineFilesUnlockView: View {
    @Environment(\.colorScheme) private var colorScheme

    public let boxId: String
    public let subtitle: String
    public let onUnlocked: (String) -> Void
    public let onCancel: () -> Void

    @State private var header: BoxHeader?
    @State private var password: String = ""
    @State private var isUnlocking = false
    @State private var errorMessage: String?

    private let vault = try? VaultManager()
    private let sessionStore = SharedSessionKeyStore()

    public init(
        boxId: String,
        subtitle: String,
        onUnlocked: @escaping (String) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.boxId = boxId
        self.subtitle = subtitle
        self.onUnlocked = onUnlocked
        self.onCancel = onCancel
    }

    private var biometrySymbol: String? {
        biometrySFSymbol(for: vault?.availableBiometry())
    }

    public var body: some View {
        AdaptiveExtensionSheetFrame(onDismiss: onCancel) {
            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(GlassDesignTokens.nestedTrackFill(colorScheme))
                        .frame(width: 54, height: 54)
                    Image(systemName: "lock.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(GlassDesignTokens.primaryLabel(colorScheme))
                }

                VStack(spacing: 4) {
                    Text(header?.name ?? "Locked Box")
                        .font(.system(size: 21, weight: .bold))
                        .tracking(-0.45)
                        .foregroundStyle(GlassDesignTokens.primaryLabel(colorScheme))
                        .lineLimit(1)

                    Text(subtitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(GlassDesignTokens.secondaryLabel(colorScheme))
                }

                if let header {
                    if header.unlockPolicy != .biometricOnly {
                        RecessedPasswordCapsule(
                            password: $password,
                            placeholder: "Password",
                            hasError: errorMessage != nil,
                            isDisabled: isUnlocking,
                            biometricSymbol: header.unlockPolicy != .passwordOnly ? biometrySymbol : nil,
                            biometricSelected: false,
                            onBiometricTap: { unlock(useBiometric: true) },
                            onSubmit: { unlock(useBiometric: false) }
                        )
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(GlassDesignTokens.destructive)
                            .multilineTextAlignment(.center)
                    }

                    SapphirePrimaryCapsuleButton(
                        title: isUnlocking ? "Unlocking…" : "Unlock",
                        isLoading: isUnlocking,
                        isDisabled: header.unlockPolicy != .biometricOnly && password.isEmpty,
                        action: { unlock(useBiometric: header.unlockPolicy == .biometricOnly) }
                    )
                } else if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 13.5))
                        .foregroundStyle(GlassDesignTokens.destructive)
                        .multilineTextAlignment(.center)
                } else {
                    ProgressView()
                        .padding(.vertical, 12)
                }
            }
        }
        .onAppear(perform: loadHeader)
        .onDisappear {
            password = ""
            vault?.lockAllBoxes()
        }
    }

    private func loadHeader() {
        guard let vault else {
            errorMessage = "Unable to access Tamalock storage."
            return
        }
        do {
            header = try vault.boxHeader(boxId: boxId)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func unlock(useBiometric: Bool) {
        guard let vault, let header, !isUnlocking else { return }
        isUnlocking = true
        errorMessage = nil
        let enteredPassword = password

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let summary = try vault.unlockBox(
                    boxId: boxId,
                    password: useBiometric ? nil : enteredPassword,
                    useBiometric: useBiometric
                )
                if let masterKey = vault.activeMasterKey(boxId: boxId) {
                    try sessionStore.storeMasterKey(masterKey, forBoxId: boxId)
                }
                DispatchQueue.main.async {
                    isUnlocking = false
                    password = ""
                    vault.lockAllBoxes()
                    ExtensionHaptics.success()
                    onUnlocked(summary.name.isEmpty ? header.name : summary.name)
                }
            } catch {
                DispatchQueue.main.async {
                    isUnlocking = false
                    password = ""
                    errorMessage = error.localizedDescription
                    ExtensionHaptics.error()
                }
            }
        }
    }
}

/// Shared iOS + macOS Share Extension sheet (`Save to Tamalock`) honoring
/// `UnlockPolicy`, nested folder selection/creation, and bounded-RAM PQ import.
public struct ShareToTamalockView: View {
    @Environment(\.colorScheme) private var colorScheme

    public let attachments: [NSItemProvider]
    public let onDone: () -> Void
    public let onCancel: () -> Void

    @State private var boxes: [BoxSummary] = []
    @State private var selectedBox: BoxSummary?
    @State private var unlockedIds: Set<String> = []
    @State private var locallyUnlockedIds: Set<String> = []
    @State private var folderTree: [GlassFolderTreeNode] = []
    @State private var selectedFolderId: String?
    @State private var isFolderPickerExpanded = false

    @State private var password: String = ""
    @State private var isUnlocking = false
    @State private var isSaving = false
    @State private var saveCompleted = 0
    @State private var saveTotal = 0
    @State private var errorMessage: String?
    @State private var darwinNotifier = VaultDarwinNotifier()

    private let vault = try? VaultManager()
    private let sessionStore = SharedSessionKeyStore()

    public init(
        attachments: [NSItemProvider],
        onDone: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.attachments = attachments
        self.onDone = onDone
        self.onCancel = onCancel
    }

    private var isSelectedBoxUnlocked: Bool {
        guard let box = selectedBox else { return false }
        return unlockedIds.contains(box.id)
    }

    private var selectedFolderLabel: String {
        guard let folderId = selectedFolderId else { return "Box Root" }
        return findFolderName(in: folderTree, id: folderId) ?? "Folder"
    }

    private var biometrySymbol: String? {
        biometrySFSymbol(for: vault?.availableBiometry())
    }

    public var body: some View {
        AdaptiveExtensionSheetFrame(onDismiss: onCancel) {
            VStack(spacing: 14) {
                VStack(spacing: 4) {
                    Text("Save to Tamalock")
                        .font(.system(size: 20, weight: .bold))
                        .tracking(-0.4)
                        .foregroundStyle(GlassDesignTokens.primaryLabel(colorScheme))

                    Text("\(attachments.count) \(attachments.count == 1 ? "Item" : "Items") · Post-Quantum")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(GlassDesignTokens.secondaryLabel(colorScheme))
                }

                if boxes.isEmpty {
                    Text("Create a box in Tamalock first.")
                        .font(.system(size: 14.5))
                        .foregroundStyle(GlassDesignTokens.secondaryLabel(colorScheme))
                        .padding(.vertical, 12)
                } else {
                    boxListBlock

                    if let box = selectedBox {
                        if isSelectedBoxUnlocked {
                            unlockedDestinationBlock(box: box)
                        } else {
                            lockedUnlockBlock(box: box)
                        }
                    }
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(GlassDesignTokens.destructive)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .onAppear {
            StreamingShareImporter.purgeStagingDirectory()
            loadBoxes()
            darwinNotifier.startObserving {
                Task { @MainActor in
                    reconcileExternalLockState()
                }
            }
        }
        .onDisappear {
            darwinNotifier.stopObserving()
            password = ""
            vault?.lockAllBoxes()
            StreamingShareImporter.purgeStagingDirectory()
        }
    }

    private var boxListBlock: some View {
        ScrollView {
            VStack(spacing: 6) {
                ForEach(boxes, id: \.id) { box in
                    let selected = selectedBox?.id == box.id
                    let unlocked = unlockedIds.contains(box.id)
                    Button {
                        withAnimation(.easeOut(duration: 0.18)) {
                            selectedBox = box
                            selectedFolderId = nil
                            isFolderPickerExpanded = false
                            password = ""
                            errorMessage = nil
                        }
                        if unlocked { loadFolderTree(for: box.id) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: unlocked ? "lock.open" : "lock")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(
                                    unlocked
                                        ? GlassDesignTokens.primaryLabel(colorScheme)
                                        : GlassDesignTokens.secondaryLabel(colorScheme)
                                )
                                .frame(width: 22)

                            Text(box.name)
                                .font(.system(size: 15.5, weight: selected ? .semibold : .regular))
                                .foregroundStyle(GlassDesignTokens.primaryLabel(colorScheme))
                                .lineLimit(1)

                            Spacer()

                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(GlassDesignTokens.accentLink)
                            }
                        }
                        .padding(.horizontal, 16)
                        .frame(height: 46)
                        .background(
                            Capsule().fill(
                                selected
                                    ? GlassDesignTokens.nestedSelectedFill(colorScheme)
                                    : GlassDesignTokens.nestedTrackFill(colorScheme)
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isSaving || isUnlocking)
                }
            }
        }
        .frame(maxHeight: 164)
    }

    @ViewBuilder
    private func lockedUnlockBlock(box: BoxSummary) -> some View {
        VStack(spacing: 12) {
            if box.unlockPolicy != .biometricOnly {
                RecessedPasswordCapsule(
                    password: $password,
                    placeholder: "Password",
                    hasError: errorMessage != nil,
                    isDisabled: isUnlocking,
                    biometricSymbol: box.unlockPolicy != .passwordOnly ? biometrySymbol : nil,
                    biometricSelected: false,
                    onBiometricTap: { unlockSelectedBox(box: box, useBiometric: true) },
                    onSubmit: { unlockSelectedBox(box: box, useBiometric: false) }
                )
            }

            SapphirePrimaryCapsuleButton(
                title: isUnlocking ? "Unlocking…" : "Unlock",
                isLoading: isUnlocking,
                isDisabled: box.unlockPolicy != .biometricOnly && password.isEmpty,
                action: {
                    unlockSelectedBox(
                        box: box,
                        useBiometric: box.unlockPolicy == .biometricOnly
                    )
                }
            )
        }
    }

    @ViewBuilder
    private func unlockedDestinationBlock(box: BoxSummary) -> some View {
        VStack(spacing: 10) {
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    isFolderPickerExpanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "folder")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(GlassDesignTokens.secondaryLabel(colorScheme))

                    Text("Folder")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(GlassDesignTokens.secondaryLabel(colorScheme))

                    Spacer()

                    Text(selectedFolderLabel)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(GlassDesignTokens.primaryLabel(colorScheme))
                        .lineLimit(1)

                    Image(systemName: isFolderPickerExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(GlassDesignTokens.secondaryLabel(colorScheme))
                }
                .padding(.horizontal, 16)
                .frame(height: 46)
                .background(
                    Capsule().fill(GlassDesignTokens.nestedTrackFill(colorScheme))
                )
            }
            .buttonStyle(.plain)
            .disabled(isSaving)

            if isFolderPickerExpanded {
                NestedFolderTreePicker(
                    rootLabel: "Box Root",
                    nodes: folderTree,
                    selectedFolderId: $selectedFolderId,
                    onCreateFolder: { name, parentId in
                        createFolder(in: box.id, name: name, parentId: parentId)
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }

            let progressFraction: Double? = isSaving && saveTotal > 0
                ? Double(max(saveCompleted, 1)) / Double(saveTotal)
                : nil
            let ctaLabel = isSaving
                ? "Encrypting \(min(saveCompleted + 1, max(saveTotal, 1))) of \(max(saveTotal, 1))…"
                : "Save \(attachments.count) \(attachments.count == 1 ? "Item" : "Items")"

            SapphirePrimaryCapsuleButton(
                title: ctaLabel,
                isLoading: isSaving,
                isDisabled: attachments.isEmpty,
                progress: progressFraction,
                action: { saveAttachments(into: box) }
            )
        }
    }

    private func loadBoxes() {
        guard let vault else {
            errorMessage = "Unable to access Tamalock storage."
            return
        }
        do {
            let loaded = try vault.listBoxes()
            var unlocked = Set<String>()
            for box in loaded {
                if let key = sessionStore.loadMasterKey(forBoxId: box.id),
                   (try? vault.ensureUnlockedSession(boxId: box.id, masterKey: key)) != nil {
                    unlocked.insert(box.id)
                }
            }
            boxes = loaded
            unlockedIds = unlocked
            selectedBox = loaded.first { unlocked.contains($0.id) } ?? loaded.first
            if let first = selectedBox, unlocked.contains(first.id) {
                loadFolderTree(for: first.id)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadFolderTree(for boxId: String) {
        guard let vault,
              let rows = try? vault.listAllFoldersWithCounts(boxId: boxId) else {
            folderTree = []
            return
        }
        var childrenByParent: [String?: [(VaultItem, Int)]] = [:]
        for row in rows {
            childrenByParent[row.folder.parentFolderId, default: []].append((row.folder, row.itemCount))
        }
        func buildNodes(parentId: String?) -> [GlassFolderTreeNode] {
            (childrenByParent[parentId] ?? []).map { item, directCount in
                GlassFolderTreeNode(
                    id: item.id,
                    name: item.name,
                    itemCount: directCount,
                    children: buildNodes(parentId: item.id)
                )
            }
        }
        folderTree = buildNodes(parentId: nil)
    }

    private func findFolderName(in nodes: [GlassFolderTreeNode], id: String) -> String? {
        for node in nodes {
            if node.id == id { return node.name }
            if let found = findFolderName(in: node.children, id: id) { return found }
        }
        return nil
    }

    @MainActor
    private func reconcileExternalLockState() {
        let externallyUnlocked = unlockedIds.subtracting(locallyUnlockedIds)
        guard !externallyUnlocked.isEmpty else { return }
        var revoked = Set<String>()
        for boxId in externallyUnlocked {
            if sessionStore.loadMasterKey(forBoxId: boxId) == nil {
                vault?.lockBox(boxId: boxId)
                revoked.insert(boxId)
            }
        }
        guard !revoked.isEmpty else { return }
        unlockedIds.subtract(revoked)
        if let selected = selectedBox, revoked.contains(selected.id) {
            folderTree = []
            selectedFolderId = nil
            isFolderPickerExpanded = false
            errorMessage = "This box was locked. Unlock it to continue."
        }
    }

    private func verifyStillAuthorized(boxId: String) -> Bool {
        if locallyUnlockedIds.contains(boxId) {
            return vault?.isBoxUnlocked(boxId: boxId) == true
        }
        guard sessionStore.loadMasterKey(forBoxId: boxId) != nil else {
            vault?.lockBox(boxId: boxId)
            unlockedIds.remove(boxId)
            folderTree = []
            selectedFolderId = nil
            isFolderPickerExpanded = false
            errorMessage = "This box was locked. Unlock it to continue."
            return false
        }
        return true
    }

    private func createFolder(in boxId: String, name: String, parentId: String?) {
        guard let vault, verifyStillAuthorized(boxId: boxId) else { return }
        do {
            let created = try vault.createFolder(boxId: boxId, name: name, parentFolderId: parentId)
            selectedFolderId = created.id
            loadFolderTree(for: boxId)
            VaultDarwinNotifier.postVaultStateChanged()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func unlockSelectedBox(box: BoxSummary, useBiometric: Bool) {
        guard let vault, !isUnlocking else { return }
        isUnlocking = true
        errorMessage = nil
        let enteredPassword = password

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                // Keep Share Extension unlock strictly scoped to local RAM;
                // never persist a 12-hour global SharedSessionKeyStore session
                // from a one-shot Share Sheet import.
                _ = try vault.unlockBox(
                    boxId: box.id,
                    password: useBiometric ? nil : enteredPassword,
                    useBiometric: useBiometric
                )
                DispatchQueue.main.async {
                    isUnlocking = false
                    password = ""
                    withAnimation(.easeOut(duration: 0.22)) {
                        unlockedIds.insert(box.id)
                        locallyUnlockedIds.insert(box.id)
                    }
                    loadFolderTree(for: box.id)
                    ExtensionHaptics.success()
                }
            } catch {
                DispatchQueue.main.async {
                    isUnlocking = false
                    password = ""
                    errorMessage = error.localizedDescription
                    ExtensionHaptics.error()
                }
            }
        }
    }

    private func saveAttachments(into box: BoxSummary) {
        guard let vault, !isSaving, verifyStillAuthorized(boxId: box.id) else { return }
        isSaving = true
        saveCompleted = 0
        saveTotal = attachments.count
        errorMessage = nil
        let folderId = selectedFolderId
        let targetBoxId = box.id
        let isLocallyUnlocked = locallyUnlockedIds.contains(targetBoxId)
        let store = sessionStore
        let checkAuthorized: @Sendable () -> Bool = {
            if isLocallyUnlocked {
                return vault.isBoxUnlocked(boxId: targetBoxId)
            }
            guard store.loadMasterKey(forBoxId: targetBoxId) != nil else {
                vault.lockBox(boxId: targetBoxId)
                return false
            }
            return vault.isBoxUnlocked(boxId: targetBoxId)
        }

        Task {
            do {
                let count = try await StreamingShareImporter.importProviders(
                    attachments,
                    into: targetBoxId,
                    parentFolderId: folderId,
                    vault: vault,
                    isAuthorized: checkAuthorized
                ) { progress in
                    DispatchQueue.main.async {
                        saveCompleted = progress.completed
                        saveTotal = progress.total
                    }
                }

                let domain = NSFileProviderDomain(
                    identifier: NSFileProviderDomainIdentifier(box.id),
                    displayName: box.name
                )
                NSFileProviderManager(for: domain)?.signalEnumerator(for: .workingSet) { _ in }
                NSFileProviderManager(for: domain)?.signalEnumerator(for: .rootContainer) { _ in }
                VaultDarwinNotifier.postVaultStateChanged()

                await MainActor.run {
                    isSaving = false
                    password = ""
                    vault.lockAllBoxes()
                    if count == 0 {
                        errorMessage = "No supported files could be imported."
                    } else {
                        ExtensionHaptics.success()
                        onDone()
                    }
                }
            } catch {
                await MainActor.run {
                    isSaving = false
                    if case TamalockError.boxLocked = error {
                        unlockedIds.remove(targetBoxId)
                        locallyUnlockedIds.remove(targetBoxId)
                        if selectedBox?.id == targetBoxId {
                            folderTree = []
                            selectedFolderId = nil
                            isFolderPickerExpanded = false
                        }
                        errorMessage = "This box was locked. Unlock it to continue."
                    } else {
                        errorMessage = error.localizedDescription
                    }
                    ExtensionHaptics.error()
                }
            }
        }
    }
}
