import Foundation

/// Resolves the effective App Group identifier and Keychain Access Group at
/// runtime so re-signed / sideloaded `.ipa` builds (e.g., AltStore, SideStore,
/// Sideloadly, or personal signing teams) stay synchronized across the host app
/// and its embedded extensions instead of hardcoding a single team's IDs.
public enum AppleContainerIdentity {
    public static let defaultAppGroupIdentifier = "group.com.aokazenozomi.tamalock"
    public static let sharedKeychainAccessGroupSuffix = "com.aokazenozomi.tamalock.shared"
    private static let maxProvisionBytes = 1_048_576

    public static func resolveAppGroupIdentifier(bundle: Bundle = .main) -> String {
        let info = bundle.infoDictionary
        let parentBundle = resolveParentAppBundle(for: bundle)
        let provisionData = readProvisionData(from: bundle) ?? parentBundle.flatMap(readProvisionData(from:))
        return resolveAppGroupIdentifier(
            infoDictionary: info,
            parentInfoDictionary: parentBundle?.infoDictionary,
            provisionData: provisionData
        )
    }

    public static func resolveKeychainAccessGroup(bundle: Bundle = .main) -> String? {
        let info = bundle.infoDictionary
        let parentBundle = resolveParentAppBundle(for: bundle)
        let provisionData = readProvisionData(from: bundle) ?? parentBundle.flatMap(readProvisionData(from:))
        return resolveKeychainAccessGroup(
            infoDictionary: info,
            provisionData: provisionData
        )
    }

    internal static func parseMobileProvisionEntitlements(from data: Data) -> [String: Any]? {
        guard let startRange = data.range(of: Data("<?xml".utf8)) ?? data.range(of: Data("<plist".utf8)),
              let endRange = data.range(
                  of: Data("</plist>".utf8),
                  options: [],
                  in: startRange.lowerBound..<data.endIndex
              ) else {
            return nil
        }
        let plistData = data.subdata(in: startRange.lowerBound..<endRange.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(
            from: plistData,
            options: [],
            format: nil
        ) as? [String: Any] else {
            return nil
        }
        return plist["Entitlements"] as? [String: Any]
    }

    internal static func resolveAppGroupIdentifier(
        infoDictionary: [String: Any]?,
        parentInfoDictionary: [String: Any]?,
        provisionData: Data?
    ) -> String {
        if let altGroup = firstValidAppGroup(in: infoDictionary?["ALTAppGroups"])
            ?? firstValidAppGroup(in: parentInfoDictionary?["ALTAppGroups"]) {
            return altGroup
        }

        if let provisionData,
           let entitlements = parseMobileProvisionEntitlements(from: provisionData),
           let group = firstValidAppGroup(in: entitlements["com.apple.security.application-groups"]) {
            return group
        }

        if let extDict = infoDictionary?["NSExtension"] as? [String: Any],
           let docGroup = validNonEmptyValue(extDict["NSExtensionFileProviderDocumentGroup"]) {
            return docGroup
        }

        return defaultAppGroupIdentifier
    }

    internal static func resolveKeychainAccessGroup(
        infoDictionary: [String: Any]?,
        provisionData: Data?
    ) -> String? {
        if let provisionData,
           let entitlements = parseMobileProvisionEntitlements(from: provisionData),
           let rawGroups = entitlements["keychain-access-groups"] as? [String] {
            let concreteGroups = rawGroups.compactMap { raw -> String? in
                guard let value = validNonEmptyValue(raw), !value.contains("*") else {
                    return nil
                }
                return value
            }
            if let preferred = concreteGroups.first(where: { $0.hasSuffix(".\(sharedKeychainAccessGroupSuffix)") }) {
                return preferred
            }
            if let first = concreteGroups.first {
                return first
            }
        }

        if let prefix = validNonEmptyValue(infoDictionary?["AppIdentifierPrefix"]) {
            return "\(prefix)\(sharedKeychainAccessGroupSuffix)"
        }

        return nil
    }

    private static func resolveParentAppBundle(for bundle: Bundle) -> Bundle? {
        guard bundle.bundleURL.pathExtension.lowercased() == "appex" else {
            return nil
        }
        var candidate = bundle.bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        if candidate.lastPathComponent == "Contents" {
            candidate = candidate.deletingLastPathComponent()
        }
        guard candidate.pathExtension.lowercased() == "app" else {
            return nil
        }
        return Bundle(url: candidate)
    }

    private static func readProvisionData(from bundle: Bundle) -> Data? {
        let candidates = [
            bundle.bundleURL.appendingPathComponent("embedded.mobileprovision"),
            bundle.bundleURL.appendingPathComponent("Contents/embedded.provisionprofile")
        ]
        for provisionURL in candidates {
            if let data = try? BundlePaths.readBoundedRegularFile(at: provisionURL, maxBytes: maxProvisionBytes) {
                return data
            }
        }
        return nil
    }

    private static func firstValidAppGroup(in raw: Any?) -> String? {
        guard let values = raw as? [String] else { return nil }
        let cleaned = values.compactMap(validNonEmptyValue)
        if let prefixed = cleaned.first(where: { $0.hasPrefix("group.") }) {
            return prefixed
        }
        return cleaned.first
    }

    private static func validNonEmptyValue(_ raw: Any?) -> String? {
        guard let str = raw as? String else { return nil }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("$(") else { return nil }
        return trimmed
    }
}
