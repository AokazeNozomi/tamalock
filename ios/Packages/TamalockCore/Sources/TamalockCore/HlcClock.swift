import Foundation

/// Deterministic Hybrid Logical Clock (HLC) timestamp for conflict-free
/// multi-device CRDT/LWW metadata log merging.
public struct HlcTimestamp: Codable, Comparable, Equatable, Sendable {
    public let wallMs: Int64
    public let counter: Int
    public let deviceId: String

    public init(wallMs: Int64, counter: Int, deviceId: String) {
        self.wallMs = wallMs
        self.counter = counter
        self.deviceId = deviceId.lowercased()
    }

    public static func < (lhs: HlcTimestamp, rhs: HlcTimestamp) -> Bool {
        if lhs.wallMs != rhs.wallMs { return lhs.wallMs < rhs.wallMs }
        if lhs.counter != rhs.counter { return lhs.counter < rhs.counter }
        return lhs.deviceId < rhs.deviceId
    }
}

public final class HlcClock {
    public let deviceId: String
    private var lastWallMs: Int64 = 0
    private var counter: Int = 0

    public init(deviceId: String) {
        self.deviceId = deviceId.lowercased()
    }

    public func tick() -> HlcTimestamp {
        let now = Int64(Date().timeIntervalSince1970 * 1000.0)
        if now > lastWallMs {
            lastWallMs = now
            counter = 0
        } else {
            counter += 1
        }
        return HlcTimestamp(wallMs: lastWallMs, counter: counter, deviceId: deviceId)
    }

    public func observe(_ remote: HlcTimestamp) {
        let now = Int64(Date().timeIntervalSince1970 * 1000.0)
        if now > lastWallMs && now > remote.wallMs {
            lastWallMs = now
            counter = 0
        } else if lastWallMs == remote.wallMs {
            counter = max(counter, remote.counter) + 1
        } else if remote.wallMs > lastWallMs {
            lastWallMs = remote.wallMs
            counter = remote.counter + 1
        } else {
            counter += 1
        }
    }
}
