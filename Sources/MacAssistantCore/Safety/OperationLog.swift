import Foundation

/// Append-only, human-readable log of everything Mac Assistant changes on disk or in the system.
/// Default location: ~/Library/Logs/MacAssistant/operations.log
public final class OperationLog: @unchecked Sendable {
    public static let shared = OperationLog()

    public struct Entry: Equatable, Sendable {
        public let date: Date
        public let action: String
        public let detail: String
    }

    public let fileURL: URL
    private let queue = DispatchQueue(label: "MacAssistant.OperationLog")
    private let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/MacAssistant/operations.log")
    }

    public func record(_ action: String, _ detail: String = "", date: Date = Date()) {
        let clean: (String) -> String = { $0.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ") }
        let line = "\(formatter.string(from: date))\t\(clean(action))\t\(clean(detail))\n"
        queue.sync {
            let fm = FileManager.default
            try? fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !fm.fileExists(atPath: fileURL.path) {
                fm.createFile(atPath: fileURL.path, contents: nil)
            }
            guard let handle = try? FileHandle(forWritingTo: fileURL) else { return }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        }
    }

    /// Most recent entries first.
    public func recentEntries(limit: Int = 200) -> [Entry] {
        queue.sync {
            guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
            let lines = text.split(separator: "\n", omittingEmptySubsequences: true).suffix(limit)
            return lines.reversed().compactMap { line in
                let parts = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
                guard parts.count >= 2, let date = formatter.date(from: parts[0]) else { return nil }
                return Entry(date: date, action: parts[1], detail: parts.count > 2 ? parts[2] : "")
            }
        }
    }
}
