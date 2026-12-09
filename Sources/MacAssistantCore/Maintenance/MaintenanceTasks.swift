import Foundation

/// A one-click maintenance routine. Each task says honestly when it helps — none of them is a "speed boost".
public struct MaintenanceTask: Identifiable, Sendable {
    public enum Category: String, CaseIterable, Sendable {
        case network = "Network"
        case search = "Search & Files"
        case display = "Fonts & Previews"
        case disk = "Disk"
        case interface = "Interface"
        case memory = "Memory"
    }

    public let id: String
    public let title: String
    public let symbol: String
    public let category: Category
    /// When you'd actually need it.
    public let whenToUse: String
    /// What happens, in plain words.
    public let effect: String
    /// Commands run in order. With `requiresAdmin`, they are joined and run once with the admin password prompt.
    public let commands: [CleanupCommand]
    public let requiresAdmin: Bool
    public let timeout: TimeInterval

    public init(id: String, title: String, symbol: String, category: Category, whenToUse: String, effect: String,
                commands: [CleanupCommand], requiresAdmin: Bool = false, timeout: TimeInterval = 120) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.category = category
        self.whenToUse = whenToUse
        self.effect = effect
        self.commands = commands
        self.requiresAdmin = requiresAdmin
        self.timeout = timeout
    }

    /// The shell line used for admin tasks. Built only from the constant commands below, quoted per argument.
    public var shellLine: String {
        commands.map { ([$0.executable] + $0.arguments).map(Self.shellQuoted).joined(separator: " ") }.joined(separator: "; ")
    }

    static func shellQuoted(_ value: String) -> String {
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._-=:")
        if !value.isEmpty, value.unicodeScalars.allSatisfy(safe.contains) { return value }
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// True if every program this task needs exists on this Mac.
    public var isAvailable: Bool {
        commands.allSatisfy { FileManager.default.isExecutableFile(atPath: $0.executable) }
    }
}

public struct MaintenanceResult: Sendable {
    public let taskID: String
    public let succeeded: Bool
    public let output: String
    public let date: Date
}

public enum MaintenanceTasks {
    static let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

    public static func all(uid: uid_t = getuid()) -> [MaintenanceTask] {
        [
            MaintenanceTask(
                id: "flushDNS", title: "Flush DNS Cache", symbol: "network", category: .network,
                whenToUse: "A website won't load on this Mac but works elsewhere, or after changing DNS / VPN settings.",
                effect: "Clears remembered domain lookups so they are fetched fresh.",
                commands: [CleanupCommand("/usr/bin/dscacheutil", ["-flushcache"]),
                           CleanupCommand("/usr/bin/killall", ["-HUP", "mDNSResponder"])],
                requiresAdmin: true),
            MaintenanceTask(
                id: "reindexSpotlight", title: "Reindex Spotlight", symbol: "magnifyingglass", category: .search,
                whenToUse: "Spotlight misses files you know exist, or search results are wrong.",
                effect: "Erases and rebuilds the search index of your startup disk. Takes a while in the background; search is incomplete until it finishes.",
                commands: [CleanupCommand("/usr/bin/mdutil", ["-E", "/"])],
                requiresAdmin: true),
            MaintenanceTask(
                id: "rebuildLaunchServices", title: "Rebuild \"Open With\" Menu", symbol: "list.bullet.rectangle", category: .search,
                whenToUse: "\"Open With\" shows duplicate or deleted apps, or files open in the wrong app.",
                effect: "Re-registers installed apps with LaunchServices.",
                commands: [CleanupCommand(lsregister, ["-r", "-domain", "local", "-domain", "system", "-domain", "user"])],
                timeout: 300),
            MaintenanceTask(
                id: "fontCache", title: "Clear Font Caches", symbol: "textformat", category: .display,
                whenToUse: "Text shows in the wrong font, garbled characters, or a font won't appear in apps.",
                effect: "Removes your font caches. Restart your Mac afterwards so they're rebuilt.",
                commands: [CleanupCommand("/usr/bin/atsutil", ["databases", "-removeUser"])]),
            MaintenanceTask(
                id: "quickLook", title: "Reset Quick Look", symbol: "eye", category: .display,
                whenToUse: "Space-bar previews or Finder thumbnails are blank, stale or wrong.",
                effect: "Reloads Quick Look plug-ins and clears the thumbnail cache.",
                commands: [CleanupCommand("/usr/bin/qlmanage", ["-r"]), CleanupCommand("/usr/bin/qlmanage", ["-r", "cache"])]),
            MaintenanceTask(
                id: "verifyDisk", title: "Verify Startup Disk", symbol: "internaldrive", category: .disk,
                whenToUse: "Unexpected restarts, apps crashing when saving, or Disk Utility warnings.",
                effect: "Checks the startup disk for errors (read-only). If it reports problems, run First Aid in Disk Utility.",
                commands: [CleanupCommand("/usr/sbin/diskutil", ["verifyVolume", "/"])],
                timeout: 900),
            MaintenanceTask(
                id: "homePermissions", title: "Repair Home Folder Permissions", symbol: "person.badge.key", category: .disk,
                whenToUse: "\"You don't have permission\" errors for files in your own home folder.",
                effect: "Resets permissions of your home folder to the macOS defaults.",
                commands: [CleanupCommand("/usr/sbin/diskutil", ["resetUserPermissions", "/", String(uid)])],
                requiresAdmin: true, timeout: 900),
            MaintenanceTask(
                id: "thinSnapshots", title: "Thin Time Machine Local Snapshots", symbol: "clock.arrow.circlepath", category: .disk,
                whenToUse: "Your disk shows a lot of \"purgeable\" space and an app refuses to install for lack of space.",
                effect: "Asks macOS to release space held by local Time Machine snapshots now instead of later. Backups on your backup disk are untouched.",
                commands: [CleanupCommand("/usr/bin/tmutil", ["thinlocalsnapshots", "/", "999999999999", "4"])],
                requiresAdmin: true, timeout: 600),
            MaintenanceTask(
                id: "restartDock", title: "Restart Dock", symbol: "dock.rectangle", category: .interface,
                whenToUse: "Dock, Launchpad or Mission Control is frozen or showing wrong icons.",
                effect: "Relaunches the Dock. Windows and apps stay open.",
                commands: [CleanupCommand("/usr/bin/killall", ["Dock"])]),
            MaintenanceTask(
                id: "restartFinder", title: "Restart Finder", symbol: "folder", category: .interface,
                whenToUse: "Finder windows are stuck, slow or not updating.",
                effect: "Relaunches Finder. Your files are not affected.",
                commands: [CleanupCommand("/usr/bin/killall", ["Finder"])]),
            MaintenanceTask(
                id: "restartMenuBar", title: "Restart Menu Bar", symbol: "menubar.rectangle", category: .interface,
                whenToUse: "Menu bar icons or Control Center are missing or frozen.",
                effect: "Relaunches the system menu bar items and Control Center.",
                commands: [CleanupCommand("/usr/bin/killall", ["SystemUIServer"]), CleanupCommand("/usr/bin/killall", ["ControlCenter"])]),
            MaintenanceTask(
                id: "purgeMemory", title: "Purge Inactive Memory", symbol: "memorychip", category: .memory,
                whenToUse: "Rarely useful: macOS manages memory well on its own. Only try it when memory pressure stays high after quitting heavy apps.",
                effect: "Flushes disk caches from memory. Apps may feel slower for a moment while caches refill.",
                commands: [CleanupCommand("/usr/sbin/purge", [])],
                requiresAdmin: true)
        ]
    }

    /// Runs a task. Admin tasks show the standard macOS password prompt once.
    public static func run(_ task: MaintenanceTask, log: OperationLog = .shared) async -> MaintenanceResult {
        var output = ""
        var succeeded = true
        if task.requiresAdmin {
            do {
                let result = try await PrivilegedRunner.run(shellCommand: task.shellLine,
                                                            prompt: "Mac Assistant wants to run “\(task.title)”.",
                                                            timeout: task.timeout)
                succeeded = result.succeeded
                output = (result.stdout + result.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
                if result.stderr.contains("User canceled") || result.stderr.contains("-128") {
                    output = "Cancelled."
                }
            } catch {
                succeeded = false
                output = String(describing: error)
            }
        } else {
            for command in task.commands {
                do {
                    let result = try await ProcessRunner.run(command.executable, command.arguments, timeout: task.timeout)
                    let text = (result.stdout + result.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty { output += (output.isEmpty ? "" : "\n") + text }
                    // `killall` returns 1 when the process wasn't running; that's not a failure for a restart.
                    if !result.succeeded && !(command.executable.hasSuffix("killall") && result.exitCode == 1 && !result.timedOut) {
                        succeeded = false
                    }
                } catch {
                    succeeded = false
                    output += String(describing: error)
                }
            }
        }
        log.record(succeeded ? "maintenance" : "maintenance-failed", task.title)
        return MaintenanceResult(taskID: task.id, succeeded: succeeded, output: output, date: Date())
    }
}
