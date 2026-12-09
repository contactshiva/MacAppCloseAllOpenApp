import Foundation

public struct CleanupResult: Sendable {
    public var bytesFreed: Int64 = 0
    public var itemsRemoved = 0
    public var commandsRun: [(title: String, succeeded: Bool, output: String)] = []
    public var failures: [(path: String, reason: String)] = []

    public var summary: String {
        var parts = ["Freed \(ByteFormat.string(bytesFreed)) from \(itemsRemoved) item\(itemsRemoved == 1 ? "" : "s")"]
        let okCommands = commandsRun.filter(\.succeeded).count
        if !commandsRun.isEmpty { parts.append("\(okCommands) of \(commandsRun.count) tool\(commandsRun.count == 1 ? "" : "s") ran") }
        if !failures.isEmpty { parts.append("\(failures.count) skipped") }
        return parts.joined(separator: " · ")
    }
}

public enum CleanupEngine {
    /// Runs every rule concurrently and returns categories in the rules' order.
    public static func scan(_ rules: [CleanupRule], context: CleanupContext) async -> [CleanupCategory] {
        await withTaskGroup(of: (Int, CleanupCategory).self) { group in
            for (index, rule) in rules.enumerated() {
                group.addTask { (index, await rule.scan(context)) }
            }
            var results: [(Int, CleanupCategory)] = []
            for await result in group { results.append(result) }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    /// Removes the selected items. Every file removal goes through a `PathGuard` built from the item's category roots.
    /// - Parameters:
    ///   - selection: category → items the user checked.
    ///   - preferPermanent: user setting "delete caches permanently"; only honoured for categories that allow it.
    public static func clean(_ selection: [(CleanupCategory, [CleanupItem])],
                             preferPermanent: Bool,
                             dryRun: Bool = false,
                             log: OperationLog = .shared) async -> CleanupResult {
        var result = CleanupResult()
        for (category, chosen) in selection where !chosen.isEmpty {
            // Items of running apps are never removed, whatever the selection says.
            let items = chosen.filter { !$0.inUse }
            for item in chosen where item.inUse {
                result.failures.append((item.url?.path ?? item.title, "in use by a running app"))
            }
            let permanent = category.alwaysPermanent || (preferPermanent && category.allowsPermanentDelete)
            let service = TrashService(guardrail: category.guardrail, log: log, dryRun: dryRun)

            let urls = items.compactMap(\.url)
            if !urls.isEmpty {
                let outcome = await Task.detached(priority: .userInitiated) {
                    service.trash(urls, permanently: permanent)
                }.value
                result.bytesFreed += outcome.bytesFreed
                result.itemsRemoved += outcome.trashed.count
                result.failures += outcome.skipped.map { ($0.url.path, $0.reason) }
            }

            for item in items {
                guard case .command(let command) = item.action else { continue }
                if dryRun {
                    log.record("dry-run-command", command.displayString)
                    result.commandsRun.append((item.title, true, ""))
                    continue
                }
                do {
                    let output = try await ProcessRunner.run(command.executable, command.arguments, timeout: command.timeout)
                    log.record(output.succeeded ? "command" : "command-failed", "\(command.displayString) → exit \(output.exitCode)")
                    let text = (output.stdout + output.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
                    result.commandsRun.append((item.title, output.succeeded, text))
                } catch {
                    log.record("command-failed", "\(command.displayString): \(error)")
                    result.commandsRun.append((item.title, false, String(describing: error)))
                }
            }
        }
        return result
    }
}
