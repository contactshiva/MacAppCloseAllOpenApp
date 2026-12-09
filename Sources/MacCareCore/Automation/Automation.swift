import Foundation

/// A named set of apps that Quit All keeps open in addition to the protected apps, e.g. "Coding" = Xcode + Terminal.
public struct QuitProfile: Codable, Identifiable, Hashable, Sendable {
    public var id: String { name }
    public var name: String
    public var keepBundleIDs: [String]

    public init(name: String, keepBundleIDs: [String]) {
        self.name = name
        self.keepBundleIDs = keepBundleIDs
    }
}

/// Actions reachable from `maccare://…` links (the older `macassistant://` links still work) — usable from Shortcuts ("Open URLs"), Raycast, Alfred or a browser bookmark.
public enum AutomationCommand: Equatable, Sendable {
    case quitAll(force: Bool, profile: String?)
    case undoQuit
    case smartScan
    case open(section: String)
    case keepAwake(minutes: Int?)   // nil = until turned off
    case keepAwakeOff
    case maintenance(taskID: String)

    /// Quitting apps from a link could be triggered by a web page, so it asks first unless the user allowed it.
    public var isDestructive: Bool {
        if case .quitAll = self { return true }
        return false
    }

    public static func parse(_ url: URL) -> AutomationCommand? {
        guard let scheme = url.scheme?.lowercased(), scheme == "maccare" || scheme == "macassistant" else { return nil }
        let action = (url.host ?? "").lowercased()
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }

        switch action {
        case "quit-all":
            return .quitAll(force: value("force") == "1" || value("force") == "true", profile: value("profile"))
        case "undo", "reopen":
            return .undoQuit
        case "smart-scan", "scan":
            return .smartScan
        case "open":
            return .open(section: value("section") ?? url.pathComponents.dropFirst().first ?? "dashboard")
        case "keep-awake":
            if items.contains(where: { $0.name == "off" }) { return .keepAwakeOff }
            return .keepAwake(minutes: value("minutes").flatMap(Int.init))
        case "maintenance":
            guard let task = value("task") ?? url.pathComponents.dropFirst().first else { return nil }
            // Admin-only tasks can't be started from a link; they always need the user in the app.
            return .maintenance(taskID: task)
        default:
            return nil
        }
    }
}

/// When to show background notifications. Pure logic so it can be tested without timers.
public enum AlertPolicy {
    /// Low-disk alert at most once a day while free space is under the threshold.
    public static func shouldAlertLowDisk(_ space: VolumeSpace, thresholdPercent: Int, lastAlert: Date?, now: Date = Date()) -> Bool {
        guard space.total > 0 else { return false }
        let freePercent = Double(space.available) / Double(space.total) * 100
        guard freePercent < Double(thresholdPercent) else { return false }
        guard let last = lastAlert else { return true }
        return now.timeIntervalSince(last) >= 24 * 3600
    }

    /// Weekly background Smart Scan (read-only) when the last one is 7+ days old.
    public static func shouldRunWeeklyScan(lastScan: Date?, now: Date = Date(), intervalDays: Int = 7) -> Bool {
        guard let last = lastScan else { return true }
        return now.timeIntervalSince(last) >= Double(intervalDays) * 86_400
    }

    /// Only bother the user when there's a meaningful amount to clean.
    public static func scanWorthNotifying(bytes: Int64) -> Bool { bytes >= 500_000_000 }
}
