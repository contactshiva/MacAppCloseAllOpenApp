import Foundation

/// Moves files to the Trash after `PathGuard` approves them, and logs every attempt.
public struct TrashService {
    public let guardrail: PathGuard
    public let log: OperationLog
    public var dryRun: Bool

    public init(guardrail: PathGuard, log: OperationLog = .shared, dryRun: Bool = false) {
        self.guardrail = guardrail
        self.log = log
        self.dryRun = dryRun
    }

    public struct Outcome: Equatable {
        public var trashed: [URL] = []
        public var skipped: [(url: URL, reason: String)] = []
        public var bytesFreed: Int64 = 0

        public static func == (lhs: Outcome, rhs: Outcome) -> Bool {
            lhs.trashed == rhs.trashed && lhs.bytesFreed == rhs.bytesFreed
                && lhs.skipped.map(\.url) == rhs.skipped.map(\.url)
        }
    }

    /// Moves items to the Trash, or deletes them permanently when `permanently` is true.
    public func trash(_ urls: [URL], permanently: Bool = false) -> Outcome {
        var outcome = Outcome()
        let fm = FileManager.default
        for url in urls {
            do {
                let safeURL = try guardrail.validate(url)
                guard fm.fileExists(atPath: safeURL.path) else {
                    outcome.skipped.append((url, "missing"))
                    continue
                }
                let size = DiskUsage.allocatedSize(of: safeURL)
                if dryRun {
                    log.record(permanently ? "dry-run-delete" : "dry-run-trash", safeURL.path)
                } else if permanently {
                    try fm.removeItem(at: safeURL)
                    log.record("delete", "\(safeURL.path) (\(ByteFormat.string(size)))")
                } else {
                    try fm.trashItem(at: safeURL, resultingItemURL: nil)
                    log.record("trash", "\(safeURL.path) (\(ByteFormat.string(size)))")
                }
                outcome.trashed.append(safeURL)
                outcome.bytesFreed += size
            } catch {
                outcome.skipped.append((url, String(describing: error)))
                log.record("skip", "\(url.path): \(error)")
            }
        }
        return outcome
    }
}
