import SwiftUI

/// Domain-neutral folder tree node for [NestedFolderTreePicker].
public struct GlassFolderTreeNode: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let itemCount: Int
    public let children: [GlassFolderTreeNode]

    public init(
        id: String,
        name: String,
        itemCount: Int = 0,
        children: [GlassFolderTreeNode] = []
    ) {
        self.id = id
        self.name = name
        self.itemCount = itemCount
        self.children = children
    }
}

/// Collapsible/expandable arbitrary-depth folder tree selector styled as a
/// nested translucent frosted platter inside a `38pt` smoked-crystal sheet,
/// with optional inline `New Folder` creation and silky bottom scroll feather.
public struct NestedFolderTreePicker: View {
    @Environment(\.colorScheme) private var colorScheme

    public static let rootSentinelId = "__tamalock_root__"

    private let rootLabel: String
    private let nodes: [GlassFolderTreeNode]
    @Binding private var selectedFolderId: String?
    private let onCreateFolder: ((String, String?) -> Void)?

    @State private var expandedIds: Set<String> = [NestedFolderTreePicker.rootSentinelId]
    @State private var isAddingFolder = false
    @State private var newFolderName = ""

    public init(
        rootLabel: String = "Box Root",
        nodes: [GlassFolderTreeNode],
        selectedFolderId: Binding<String?>,
        onCreateFolder: ((String, String?) -> Void)? = nil
    ) {
        self.rootLabel = rootLabel
        self.nodes = nodes
        self._selectedFolderId = selectedFolderId
        self.onCreateFolder = onCreateFolder
    }

    public var body: some View {
        let rootNode = GlassFolderTreeNode(
            id: Self.rootSentinelId,
            name: rootLabel,
            children: nodes
        )

        VStack(alignment: .leading, spacing: 6) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    folderRow(rootNode, depth: 0)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 6)
            }
            .frame(maxHeight: 200)
            .mask(
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(
                        colors: [.black, .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 16)
                }
            )

            if let onCreateFolder {
                if isAddingFolder {
                    HStack(spacing: 8) {
                        TextField("Folder name", text: $newFolderName)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14))
                            .foregroundStyle(GlassDesignTokens.primaryLabel(colorScheme))
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .background(
                                Capsule().fill(GlassDesignTokens.recessedInputFill(colorScheme))
                            )
                            .onSubmit { commitNewFolder(onCreateFolder) }

                        Button("Add") { commitNewFolder(onCreateFolder) }
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(GlassDesignTokens.accentLink)
                            .buttonStyle(.plain)
                            .disabled(newFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
                } else {
                    Button {
                        withAnimation(.easeOut(duration: 0.16)) { isAddingFolder = true }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 13.5, weight: .medium))
                            Text("New Folder")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .foregroundStyle(GlassDesignTokens.accentLink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 4)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: GlassDesignTokens.rowCornerRadius, style: .continuous)
                .fill(GlassDesignTokens.nestedTrackFill(colorScheme))
        )
    }

    private func commitNewFolder(_ callback: (String, String?) -> Void) {
        let trimmed = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        callback(trimmed, selectedFolderId)
        newFolderName = ""
        isAddingFolder = false
    }

    private func folderRow(_ node: GlassFolderTreeNode, depth: Int) -> AnyView {
        let isRoot = node.id == Self.rootSentinelId
        let isSelected = isRoot ? (selectedFolderId == nil) : (selectedFolderId == node.id)
        let isExpanded = expandedIds.contains(node.id)
        let hasChildren = !node.children.isEmpty

        return AnyView(
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if hasChildren {
                        Button {
                            withAnimation(.easeOut(duration: 0.16)) {
                                if isExpanded {
                                    expandedIds.remove(node.id)
                                } else {
                                    expandedIds.insert(node.id)
                                }
                            }
                        } label: {
                            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(GlassDesignTokens.secondaryLabel(colorScheme))
                                .frame(width: 20, height: 28)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Spacer().frame(width: 20)
                    }

                    Button {
                        selectedFolderId = isRoot ? nil : node.id
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: isRoot ? "tray.full" : "folder")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(
                                    isSelected
                                        ? GlassDesignTokens.accentLink
                                        : GlassDesignTokens.secondaryLabel(colorScheme)
                                )
                            Text(node.name)
                                .font(.system(size: 14.5, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(GlassDesignTokens.primaryLabel(colorScheme))
                                .lineLimit(1)
                            Spacer()
                            if node.itemCount > 0 {
                                Text("\(node.itemCount)")
                                    .font(.system(size: 12).monospacedDigit())
                                    .foregroundStyle(GlassDesignTokens.tertiaryLabel(colorScheme))
                            }
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundStyle(GlassDesignTokens.accentLink)
                            }
                        }
                        .padding(.vertical, 7)
                        .padding(.trailing, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.leading, CGFloat(min(depth, 5)) * 16 + 4)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(isSelected ? GlassDesignTokens.selectedAccentFill(colorScheme) : Color.clear)
                )

                if hasChildren && isExpanded {
                    ForEach(node.children) { child in
                        folderRow(child, depth: depth + 1)
                    }
                }
            }
        )
    }
}
