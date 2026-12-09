import Foundation

public struct SecurityCheck: Identifiable, Sendable, Equatable {
    public enum Status: Int, Sendable, Comparable {
        case bad = 0, warning = 1, unknown = 2, good = 3
        public static func < (a: Status, b: Status) -> Bool { a.rawValue < b.rawValue }
    }

    public let id: String
    public let title: String
    public let status: Status
    public let detail: String
    /// What to do about it, when not good.
    public let advice: String
    /// System Settings pane that fixes it.
    public let settingsURL: URL?
}

/// Read-only checks of the Mac's built-in protections. Nothing here changes a setting.
public enum SecurityChecks {
    static func url(_ string: String) -> URL? { URL(string: string) }

    // MARK: Parsers (pure, unit-tested)

    public static func parseFileVault(_ output: String) -> SecurityCheck.Status {
        if output.contains("FileVault is On") { return .good }
        if output.contains("FileVault is Off") { return output.contains("Encryption in progress") ? .warning : .bad }
        if output.contains("in progress") { return .warning }
        return .unknown
    }

    public static func parseFirewall(_ output: String) -> SecurityCheck.Status {
        if output.contains("enabled") || output.contains("State = 1") || output.contains("State = 2") { return .good }
        if output.contains("disabled") || output.contains("State = 0") { return .warning }
        return .unknown
    }

    public static func parseSIP(_ output: String) -> SecurityCheck.Status {
        if output.contains("status: enabled") { return .good }
        if output.contains("status: disabled") || output.contains("Custom Configuration") { return .bad }
        return .unknown
    }

    public static func parseGatekeeper(_ output: String) -> SecurityCheck.Status {
        if output.contains("assessments enabled") { return .good }
        if output.contains("assessments disabled") { return .bad }
        return .unknown
    }

    /// `softwareupdate -l` → titles of pending updates.
    public static func parsePendingUpdates(_ output: String) -> [String] {
        output.split(separator: "\n").compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("Title:") else { return nil }
            let title = trimmed.dropFirst("Title:".count).split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) }
            return title
        }
    }

    // MARK: Checks

    public static func runAll() async -> [SecurityCheck] {
        async let fileVault = fileVaultCheck()
        async let firewall = firewallCheck()
        async let sip = sipCheck()
        async let gatekeeper = gatekeeperCheck()
        let updates = automaticUpdatesCheck()
        let xprotect = xprotectCheck()
        return await [fileVault, firewall, sip, gatekeeper] + [updates, xprotect]
    }

    static func output(_ exe: String, _ args: [String]) async -> String {
        guard let result = try? await ProcessRunner.run(exe, args, timeout: 20) else { return "" }
        return result.stdout + result.stderr
    }

    static func fileVaultCheck() async -> SecurityCheck {
        let status = parseFileVault(await output("/usr/bin/fdesetup", ["status"]))
        return SecurityCheck(
            id: "fileVault", title: "FileVault disk encryption", status: status,
            detail: status == .good ? "Your disk is encrypted." : (status == .warning ? "Encryption is in progress." : "Your disk is not encrypted."),
            advice: "If your Mac is lost or stolen, anyone can read your files without FileVault. Turn it on and keep the recovery key safe.",
            settingsURL: url("x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?FileVault"))
    }

    static func firewallCheck() async -> SecurityCheck {
        let status = parseFirewall(await output("/usr/libexec/ApplicationFirewall/socketfilterfw", ["--getglobalstate"]))
        return SecurityCheck(
            id: "firewall", title: "Firewall", status: status,
            detail: status == .good ? "Incoming connections are filtered." : "The firewall is off.",
            advice: "Turn the firewall on, especially if you use public Wi-Fi.",
            settingsURL: url("x-apple.systempreferences:com.apple.Network-Settings.extension?Firewall"))
    }

    static func sipCheck() async -> SecurityCheck {
        let status = parseSIP(await output("/usr/bin/csrutil", ["status"]))
        return SecurityCheck(
            id: "sip", title: "System Integrity Protection", status: status,
            detail: status == .good ? "System files are protected." : "System files are not fully protected.",
            advice: "SIP can only be turned back on from macOS Recovery: restart holding the power button, open Terminal and run `csrutil enable`.",
            settingsURL: nil)
    }

    static func gatekeeperCheck() async -> SecurityCheck {
        let status = parseGatekeeper(await output("/usr/sbin/spctl", ["--status"]))
        return SecurityCheck(
            id: "gatekeeper", title: "Gatekeeper", status: status,
            detail: status == .good ? "Apps are checked before they open." : "Apps are not checked before they open.",
            advice: "Turn Gatekeeper back on in Terminal with `sudo spctl --global-enable`.",
            settingsURL: url("x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"))
    }

    static func automaticUpdatesCheck(plist: URL = URL(fileURLWithPath: "/Library/Preferences/com.apple.SoftwareUpdate.plist")) -> SecurityCheck {
        let prefs = NSDictionary(contentsOf: plist)
        // Missing keys mean macOS defaults, which are on.
        let security = prefs?["CriticalUpdateInstall"] as? Bool ?? true
        let checks = prefs?["AutomaticCheckEnabled"] as? Bool ?? true
        let installMacOS = prefs?["AutomaticallyInstallMacOSUpdates"] as? Bool ?? false
        let status: SecurityCheck.Status = !checks || !security ? .bad : (installMacOS ? .good : .warning)
        let detail: String
        switch status {
        case .good: detail = "Updates and security responses install automatically."
        case .warning: detail = "Security responses install automatically; macOS updates wait for you."
        default: detail = "Automatic \(!checks ? "update checks are" : "security responses are") off."
        }
        return SecurityCheck(
            id: "autoUpdates", title: "Automatic updates", status: status, detail: detail,
            advice: "Turn on automatic updates so security fixes arrive quickly.",
            settingsURL: url("x-apple.systempreferences:com.apple.Software-Update-Settings.extension"))
    }

    static func xprotectCheck() -> SecurityCheck {
        let paths = ["/Library/Apple/System/Library/CoreServices/XProtect.bundle/Contents/Info.plist",
                     "/System/Library/CoreServices/XProtect.bundle/Contents/Info.plist"]
        let version = paths.lazy.compactMap { NSDictionary(contentsOfFile: $0)?["CFBundleShortVersionString"] as? String }.first
        return SecurityCheck(
            id: "xprotect", title: "XProtect malware definitions", status: version == nil ? .unknown : .good,
            detail: version.map { "Built-in malware protection, definitions version \($0)." } ?? "Couldn't read the XProtect version.",
            advice: "XProtect updates with security responses — keep automatic updates on.",
            settingsURL: nil)
    }

    /// Slow (contacts Apple's servers): returns pending update titles.
    public static func pendingUpdates() async -> [String]? {
        guard let result = try? await ProcessRunner.run("/usr/sbin/softwareupdate", ["--list"], timeout: 120) else { return nil }
        return parsePendingUpdates(result.stdout + result.stderr)
    }
}
