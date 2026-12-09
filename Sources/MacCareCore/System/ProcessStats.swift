import Foundation
import Darwin

/// Per-app memory and CPU, counting helper processes that live inside the app bundle
/// (e.g. Chrome's renderers in Google Chrome.app/Contents/Frameworks/...).
public final class ProcessStats {
    public struct Usage: Equatable, Sendable {
        public var memory: UInt64
        /// Percent of one core, like Activity Monitor (can exceed 100 on multi-core).
        public var cpu: Double
        public var processCount: Int
    }

    private struct Sample { let cpuNanos: UInt64; let footprint: UInt64; let path: String }

    /// One process in the Performance screen's "top processes" list.
    public struct ProcessRow: Identifiable, Equatable, Sendable {
        public var id: pid_t { pid }
        public let pid: pid_t
        public let name: String
        public let path: String
        public let memory: UInt64
        public let cpu: Double
    }

    private var previousForTop: [pid_t: UInt64] = [:]
    private var previousTopTime: UInt64 = 0

    /// Your own processes (others can't be read without admin), with CPU measured since the previous call.
    public func topProcesses() -> [ProcessRow] {
        let now = mach_absolute_time()
        let samples = Self.allProcesses(timebase: timebase)
        let elapsed = previousTopTime == 0 ? 0 : Double(now - previousTopTime) * Double(timebase.numer) / Double(timebase.denom)
        var rows: [ProcessRow] = []
        var current: [pid_t: UInt64] = [:]
        for (pid, sample) in samples {
            current[pid] = sample.cpuNanos
            var cpu = 0.0
            if elapsed > 0, let before = previousForTop[pid], sample.cpuNanos >= before {
                cpu = Double(sample.cpuNanos - before) / elapsed * 100
            }
            rows.append(ProcessRow(pid: pid, name: Self.displayName(pid: pid, path: sample.path), path: sample.path,
                                   memory: sample.footprint, cpu: cpu))
        }
        previousForTop = current
        previousTopTime = now
        return rows
    }

    /// The enclosing .app name for app processes and helpers, else the executable name.
    static func displayName(pid: pid_t, path: String) -> String {
        let executable = (path as NSString).lastPathComponent
        if let range = path.range(of: ".app/") {
            let app = (String(path[..<range.lowerBound]) as NSString).lastPathComponent
            return app == executable ? app : "\(executable)"
        }
        return executable
    }

    private var previous: [pid_t: UInt64] = [:]
    private var previousTime: UInt64 = 0
    private let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    public init() {}

    /// Returns usage keyed by bundle path. Call periodically; CPU is measured between two calls (0 on the first).
    public func sample(bundlePaths: [String]) -> [String: Usage] {
        let now = mach_absolute_time()
        let samples = Self.allProcesses(timebase: timebase)
        let elapsed = previousTime == 0 ? 0 : Double(now - previousTime) * Double(timebase.numer) / Double(timebase.denom)

        // Longest prefix first so nested bundles (an app inside another) attribute correctly.
        let prefixes = bundlePaths.map { $0.hasSuffix("/") ? $0 : $0 + "/" }.sorted { $0.count > $1.count }
        var usage: [String: Usage] = [:]
        var current: [pid_t: UInt64] = [:]

        for (pid, sample) in samples {
            current[pid] = sample.cpuNanos
            guard let prefix = prefixes.first(where: { sample.path.hasPrefix($0) }) else { continue }
            let key = String(prefix.dropLast())
            var entry = usage[key] ?? Usage(memory: 0, cpu: 0, processCount: 0)
            entry.memory += sample.footprint
            entry.processCount += 1
            if elapsed > 0, let before = previous[pid], sample.cpuNanos >= before {
                entry.cpu += Double(sample.cpuNanos - before) / elapsed * 100
            }
            usage[key] = entry
        }
        previous = current
        previousTime = now
        return usage
    }

    /// Full executable path of a process, as the kernel reports it.
    public static func executablePath(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    private static func allProcesses(timebase: mach_timebase_info_data_t) -> [pid_t: Sample] {
        let capacity = proc_listallpids(nil, 0) + 64
        guard capacity > 0 else { return [:] }
        var pids = [pid_t](repeating: 0, count: Int(capacity))
        let count = proc_listallpids(&pids, Int32(MemoryLayout<pid_t>.size * pids.count))
        guard count > 0 else { return [:] }

        var result: [pid_t: Sample] = [:]
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        for pid in pids.prefix(Int(count)) where pid > 0 {
            var info = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &info) { ptr -> Int32 in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
                }
            }
            guard ok == 0 else { continue } // other users' processes are not readable; that's fine
            guard proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count)) > 0 else { continue }
            // ri_user_time/ri_system_time are mach absolute time units on Apple silicon.
            let ticks = info.ri_user_time + info.ri_system_time
            let nanos = ticks * UInt64(timebase.numer) / UInt64(timebase.denom)
            result[pid] = Sample(cpuNanos: nanos, footprint: info.ri_phys_footprint, path: String(cString: pathBuffer))
        }
        return result
    }
}
