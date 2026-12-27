import Foundation

/// Non-invasive local OpenCode activity detector.
/// NEVER reads conversation content or consumes AI tokens.
/// Checks:
///  1. Optional companion plugin status file (~/.cache/obsidian-drive-79/status.json)
///  2. Fallback: mtime of ~/.local/share/opencode/opencode.db-wal (stat() only, zero content read!)
final class OpenCodeMonitor {
    private(set) var isBusy: Bool = false
    private var lastCheckTime: TimeInterval = 0
    private let statusFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".cache/obsidian-drive-79/status.json")
    private let walFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".local/share/opencode/opencode.db-wal")

    struct StatusPayload: Decodable {
        let state: String
        let timestamp: Double?
    }

    func poll(now: TimeInterval) -> Bool {
        // Throttle stat() checks to 1 Hz for negligible CPU overhead
        if now - lastCheckTime < 1.0 {
            return isBusy
        }
        lastCheckTime = now

        // 1. Check optional explicit OpenCode plugin status event
        if let data = try? Data(contentsOf: statusFile),
           let payload = try? JSONDecoder().decode(StatusPayload.self, from: data) {
            let age = Date().timeIntervalSince1970 - (payload.timestamp ?? Date().timeIntervalSince1970)
            if age < 120.0 {
                isBusy = (payload.state == "busy" || payload.state == "working" || payload.state == "running")
                return isBusy
            }
        }

        // 2. Fallback: stat()-only mtime check on opencode.db-wal (zero content read!)
        if let attrs = try? FileManager.default.attributesOfItem(atPath: walFile.path),
           let modDate = attrs[.modificationDate] as? Date {
            isBusy = (Date().timeIntervalSince(modDate) < 7.0)
            return isBusy
        }

        isBusy = false
        return false
    }
}
