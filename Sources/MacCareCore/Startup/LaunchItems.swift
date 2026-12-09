import Foundation

public struct LaunchItem: Identifiable, Hashable, Sendable {
    public enum Scope: String, Sendable {
        case userAgent = "Your Launch Agents"
        case systemAgent = "All Users' Launch Agents"
        case systemDaemon = "System Daemons"

        public var isEditable: Bool { self == .userAgent }
    }

    public var id: String { plistURL.path }
    public let label: String
    public let plistURL: URL
    public let scope: Scope
    /// The program it starts, if declared.
    public let program: String?
    public let runAtLoad: Bool
    public let keepAlive: Bool
    /// `Disabled` key in the plist itself.
    public let disabledInPlist: Bool
    /// Program path is set but the file no longer exists (usually left by an uninstalled app).
    public var isOrphaned: Bool {
        guard let program = program, program.hasPrefix("/") else { return false }
        return !FileManager.default.fileExists(atPath: program)
    }
    /// Filled in by `LaunchItems.loadStates` (user agents only).
    public var isLoaded: Bool?
    /// From `launchctl print-disabled` (user agents only).
    public var isDisabledByLaunchd: Bool = false

    public var vendorHint: String {
        let parts = label.split(separator: ".")
        return parts.count >= 2 ? String(parts[1]).capitalized : label
    }
}

public enum LaunchItems {
    public static func folders(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [(URL, LaunchItem.Scope)] {
        [(home.appendingPathComponent("Library/LaunchAgents"), .userAgent),
         (URL(fileURLWithPath: "/Library/LaunchAgents"), .systemAgent),
         (URL(fileURLWithPath: "/Library/LaunchDaemons"), .systemDaemon)]
    }

    public static func scan(folders: [(URL, LaunchItem.Scope)]) -> [LaunchItem] {
        folders.flatMap { dir, scope in
            (ScanHelpers.children(of: dir) ?? []).filter { $0.pathExtension == "plist" }.compactMap { parse($0, scope: scope) }
        }
        .sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }

    public static func parse(_ url: URL, scope: LaunchItem.Scope) -> LaunchItem? {
        guard let dict = NSDictionary(contentsOf: url) else { return nil }
        let label = dict["Label"] as? String ?? url.deletingPathExtension().lastPathComponent
        let program = (dict["Program"] as? String) ?? (dict["ProgramArguments"] as? [String])?.first
        let keepAlive: Bool
        if let flag = dict["KeepAlive"] as? Bool { keepAlive = flag } else { keepAlive = dict["KeepAlive"] is NSDictionary }
        return LaunchItem(label: label, plistURL: url, scope: scope, program: program,
                          runAtLoad: dict["RunAtLoad"] as? Bool ?? false, keepAlive: keepAlive,
                          disabledInPlist: dict["Disabled"] as? Bool ?? false)
    }

    static var guiDomain: String { "gui/\(getuid())" }

    /// Fills `isLoaded` / `isDisabledByLaunchd` for the user's own agents using launchctl.
    public static func loadStates(_ items: [LaunchItem]) async -> [LaunchItem] {
        let disabled = await disabledLabels()
        let loaded = await loadedLabels()
        return items.map { item in
            var copy = item
            if item.scope == .userAgent {
                copy.isLoaded = loaded.contains(item.label)
                copy.isDisabledByLaunchd = disabled.contains(item.label)
            }
            return copy
        }
    }

    static func loadedLabels() async -> Set<String> {
        guard let out = try? await ProcessRunner.run("/bin/launchctl", ["list"], timeout: 10), out.succeeded else { return [] }
        // Columns: PID  Status  Label
        return Set(out.stdout.split(separator: "\n").dropFirst().compactMap { line in
            line.split(separator: "\t").last.map(String.init)
        })
    }

    static func disabledLabels() async -> Set<String> {
        guard let out = try? await ProcessRunner.run("/bin/launchctl", ["print-disabled", guiDomain], timeout: 10), out.succeeded else { return [] }
        return parseDisabled(out.stdout)
    }

    /// Parses lines like `"com.example.agent" => disabled` (older macOS prints `=> true`).
    static func parseDisabled(_ text: String) -> Set<String> {
        var result = Set<String>()
        for line in text.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("\""), let close = trimmed.dropFirst().firstIndex(of: "\"") else { continue }
            let label = String(trimmed[trimmed.index(after: trimmed.startIndex)..<close])
            if trimmed.hasSuffix("disabled") || trimmed.hasSuffix("true") { result.insert(label) }
        }
        return result
    }

    /// Stops a user agent now and keeps it from starting at next login. Fully reversible with `enable`.
    public static func disable(_ item: LaunchItem, log: OperationLog = .shared) async -> Bool {
        guard item.scope.isEditable else { return false }
        _ = try? await ProcessRunner.run("/bin/launchctl", ["bootout", guiDomain, item.plistURL.path], timeout: 15)
        let result = try? await ProcessRunner.run("/bin/launchctl", ["disable", "\(guiDomain)/\(item.label)"], timeout: 15)
        log.record("launch-agent-disable", item.label)
        return result?.succeeded == true
    }

    public static func enable(_ item: LaunchItem, log: OperationLog = .shared) async -> Bool {
        guard item.scope.isEditable else { return false }
        let result = try? await ProcessRunner.run("/bin/launchctl", ["enable", "\(guiDomain)/\(item.label)"], timeout: 15)
        _ = try? await ProcessRunner.run("/bin/launchctl", ["bootstrap", guiDomain, item.plistURL.path], timeout: 15)
        log.record("launch-agent-enable", item.label)
        return result?.succeeded == true
    }

    /// Unloads a user agent and moves its plist to the Trash.
    public static func remove(_ item: LaunchItem, home: URL = FileManager.default.homeDirectoryForCurrentUser, log: OperationLog = .shared) async -> Bool {
        guard item.scope.isEditable else { return false }
        _ = try? await ProcessRunner.run("/bin/launchctl", ["bootout", guiDomain, item.plistURL.path], timeout: 15)
        let service = TrashService(guardrail: PathGuard(allowedRoots: [home.appendingPathComponent("Library/LaunchAgents")]), log: log)
        return !service.trash([item.plistURL]).trashed.isEmpty
    }
}
