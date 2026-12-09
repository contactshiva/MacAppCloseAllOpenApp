import Foundation
import Darwin

/// System-wide CPU, network and memory-pressure readings, measured between two calls to `sample()`.
public final class LiveStats {
    public struct Snapshot: Equatable, Sendable {
        /// 0–100, all cores combined.
        public var cpuPercent: Double
        public var cpuCores: Int
        public var downloadBytesPerSecond: Double
        public var uploadBytesPerSecond: Double
        public var memory: MemoryStats?
        public var pressure: MemoryPressure
        public var thermal: ProcessInfo.ThermalState
    }

    public enum MemoryPressure: String, Sendable {
        case normal = "Normal", warning = "Elevated", critical = "Critical", unknown = "Unknown"

        public static func fromSysctl(_ level: Int32) -> MemoryPressure {
            switch level {
            case 1: return .normal
            case 2: return .warning
            case 4: return .critical
            default: return .unknown
            }
        }
    }

    private var previousTicks: [UInt64]?    // user+system+nice, idle per core flattened as pairs
    private var previousNet: (rx: UInt64, tx: UInt64, time: Date)?

    public init() {}

    public func sample() -> Snapshot {
        let (cpu, cores) = cpuUsage()
        let (down, up) = networkRates()
        return Snapshot(cpuPercent: cpu, cpuCores: cores, downloadBytesPerSecond: down, uploadBytesPerSecond: up,
                        memory: SystemInfo.memory(), pressure: Self.memoryPressure(),
                        thermal: ProcessInfo.processInfo.thermalState)
    }

    public static func memoryPressure() -> MemoryPressure {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return .unknown }
        return .fromSysctl(level)
    }

    // MARK: CPU

    private func cpuUsage() -> (Double, Int) {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info = info else { return (0, 0) }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }

        var ticks: [UInt64] = []
        for core in 0..<Int(cpuCount) {
            let base = core * Int(CPU_STATE_MAX)
            let user = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            let system = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            let nice = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            let idle = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            ticks.append(user + system + nice)
            ticks.append(idle)
        }
        defer { previousTicks = ticks }
        guard let previous = previousTicks, previous.count == ticks.count else { return (0, Int(cpuCount)) }
        var busy: UInt64 = 0
        var total: UInt64 = 0
        for i in stride(from: 0, to: ticks.count, by: 2) {
            let b = ticks[i] &- previous[i]
            let idle = ticks[i + 1] &- previous[i + 1]
            busy &+= b
            total &+= b &+ idle
        }
        return (total > 0 ? Double(busy) / Double(total) * 100 : 0, Int(cpuCount))
    }

    // MARK: Network

    /// 64-bit byte counters for all non-loopback interfaces (NET_RT_IFLIST2 → if_msghdr2.ifm_data).
    public static func networkTotals() -> (rx: UInt64, tx: UInt64) {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return (0, 0) }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return (0, 0) }

        var rx: UInt64 = 0
        var tx: UInt64 = 0
        var offset = 0
        buffer.withUnsafeBytes { raw in
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.load(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let msg = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    let isLoopback = (msg.ifm_flags & IFF_LOOPBACK) != 0
                    if !isLoopback {
                        rx &+= msg.ifm_data.ifi_ibytes
                        tx &+= msg.ifm_data.ifi_obytes
                    }
                }
                offset += Int(header.ifm_msglen)
            }
        }
        return (rx, tx)
    }

    private func networkRates() -> (Double, Double) {
        let now = Date()
        let totals = Self.networkTotals()
        defer { previousNet = (totals.rx, totals.tx, now) }
        guard let previous = previousNet else { return (0, 0) }
        let elapsed = now.timeIntervalSince(previous.time)
        guard elapsed > 0, totals.rx >= previous.rx, totals.tx >= previous.tx else { return (0, 0) }
        return (Double(totals.rx - previous.rx) / elapsed, Double(totals.tx - previous.tx) / elapsed)
    }

    public static func formatRate(_ bytesPerSecond: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .file) + "/s"
    }
}
