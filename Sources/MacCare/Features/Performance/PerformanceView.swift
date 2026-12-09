import SwiftUI
import AppKit
import MacCareCore

/// Shared live readings used by the Performance screen and the menu bar.
@MainActor
final class LiveStatsModel: ObservableObject {
    static let shared = LiveStatsModel()

    @Published private(set) var snapshot: LiveStats.Snapshot?
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var processes: [ProcessStats.ProcessRow] = []
    @Published private(set) var battery: BatteryInfo?

    private let stats = LiveStats()
    private let processStats = ProcessStats()
    private var timer: Timer?
    private var consumers = 0
    private var wantsProcesses = 0

    /// Reference-counted so the timer only runs while something is visible.
    func start(processes: Bool = false) {
        consumers += 1
        if processes { wantsProcesses += 1 }
        guard timer == nil else { return }
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func stop(processes: Bool = false) {
        consumers = max(0, consumers - 1)
        if processes { wantsProcesses = max(0, wantsProcesses - 1) }
        if consumers == 0 {
            timer?.invalidate()
            timer = nil
        }
    }

    /// One sample at a time: LiveStats/ProcessStats keep the previous reading and aren't thread-safe.
    private var sampling = false

    private func tick() {
        guard !sampling else { return }
        sampling = true
        let stats = self.stats
        let processStats = self.processStats
        let includeProcesses = wantsProcesses > 0
        Task.detached(priority: .utility) {
            let snap = stats.sample()
            let rows = includeProcesses ? processStats.topProcesses() : []
            let battery = BatteryInfo.current()
            await MainActor.run {
                self.snapshot = snap
                self.cpuHistory = Array((self.cpuHistory + [snap.cpuPercent]).suffix(60))
                if includeProcesses { self.processes = rows }
                self.battery = battery
                self.sampling = false
            }
        }
    }
}

struct PerformanceView: View {
    enum Sort: String, CaseIterable, Identifiable { case memory = "Memory", cpu = "CPU"; var id: String { rawValue } }

    @StateObject private var live = LiveStatsModel.shared
    @StateObject private var keepAwake = KeepAwake.shared
    @StateObject private var maintenance = MaintenanceStore.shared
    @State private var sort: Sort = .memory
    @State private var confirmPurge = false

    private var topProcesses: [ProcessStats.ProcessRow] {
        let sorted = live.processes.sorted { sort == .memory ? $0.memory > $1.memory : $0.cpu > $1.cpu }
        return Array(sorted.prefix(15))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Performance").font(.largeTitle.bold())
                    Text("What's using your Mac right now.").foregroundColor(.secondary)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 14)], spacing: 14) {
                    cpuCard
                    memoryCard
                    networkCard
                    if let battery = live.battery { batteryCard(battery) }
                    keepAwakeCard
                }

                processesSection
            }
            .padding(24)
        }
        .onAppear { live.start(processes: true) }
        .onDisappear { live.stop(processes: true) }
        .confirmationDialog("Purge inactive memory?", isPresented: $confirmPurge) {
            Button("Purge") { Task { await maintenance.run(id: "purgeMemory") } }
        } message: {
            Text("macOS normally manages memory well by itself, and purging rarely helps. Apps may feel slower for a moment afterwards. Asks for your administrator password.")
        }
    }

    // MARK: Cards

    private var cpuCard: some View {
        StatCard(title: "CPU", symbol: "cpu", tint: (live.snapshot?.cpuPercent ?? 0) > 80 ? .orange : .blue) {
            Text(String(format: "%.0f%%", live.snapshot?.cpuPercent ?? 0)).font(.title2.bold())
            Sparkline(values: live.cpuHistory, maxValue: 100)
                .stroke(Color.blue, lineWidth: 1.5)
                .frame(height: 28)
            Text("\(live.snapshot?.cpuCores ?? 0) cores · \(thermalText)")
                .font(.caption).foregroundColor(.secondary)
        }
    }

    private var thermalText: String {
        switch live.snapshot?.thermal {
        case .nominal?: return "cool"
        case .fair?: return "warm"
        case .serious?: return "hot — slowing down"
        case .critical?: return "very hot — throttled"
        default: return "—"
        }
    }

    private var memoryCard: some View {
        let pressure = live.snapshot?.pressure ?? .unknown
        let tint: Color = pressure == .critical ? .red : (pressure == .warning ? .orange : .green)
        return StatCard(title: "Memory", symbol: "memorychip", tint: tint) {
            if let mem = live.snapshot?.memory {
                Text("\(ByteFormat.string(Int64(mem.used))) used").font(.title2.bold())
                ProgressView(value: mem.usedFraction).tint(tint)
                Text("Pressure \(pressure.rawValue.lowercased()) · swap \(ByteFormat.string(Int64(mem.swapUsed)))")
                    .font(.caption).foregroundColor(.secondary)
                Button("Purge inactive memory…") { confirmPurge = true }
                    .buttonStyle(.link).font(.caption)
                    .disabled(maintenance.running.contains("purgeMemory"))
            }
        }
    }

    private var networkCard: some View {
        StatCard(title: "Network", symbol: "arrow.up.arrow.down", tint: .teal) {
            Label(LiveStats.formatRate(live.snapshot?.downloadBytesPerSecond ?? 0), systemImage: "arrow.down")
                .font(.title3.bold())
            Label(LiveStats.formatRate(live.snapshot?.uploadBytesPerSecond ?? 0), systemImage: "arrow.up")
                .font(.callout)
            Text("Uptime \(SystemInfo.formatUptime(SystemInfo.uptime()))").font(.caption).foregroundColor(.secondary)
        }
    }

    private func batteryCard(_ battery: BatteryInfo) -> some View {
        let tint: Color = battery.condition == "Normal" ? .green : .orange
        return StatCard(title: "Battery", symbol: battery.isCharging ? "battery.100.bolt" : "battery.75", tint: tint) {
            Text("\(battery.chargePercent)%\(battery.isCharging ? " · charging" : battery.onPower ? " · on power" : "")")
                .font(.title2.bold())
            Text("Health \(battery.healthPercent.map { "\($0)%" } ?? "—") · \(battery.condition)")
                .font(.callout)
            Text("\(battery.cycleCount) cycles\(battery.temperatureC.map { String(format: " · %.0f °C", $0) } ?? "")")
                .font(.caption).foregroundColor(.secondary)
        }
    }

    private var keepAwakeCard: some View {
        StatCard(title: "Keep Awake", symbol: keepAwake.isActive ? "cup.and.saucer.fill" : "cup.and.saucer", tint: keepAwake.isActive ? .orange : .secondary) {
            if keepAwake.isActive {
                Text(keepAwake.until.map { "Until \($0.formatted(date: .omitted, time: .shortened))" } ?? "Until turned off")
                    .font(.title3.bold())
                Button("Turn Off") { keepAwake.stop() }
            } else {
                Text("Off").font(.title3.bold())
                KeepAwakeMenu()
            }
            Text("Stops your Mac and display from sleeping.").font(.caption).foregroundColor(.secondary)
        }
    }

    // MARK: Processes

    private var processesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Top processes").font(.headline)
                Spacer()
                Picker("", selection: $sort) {
                    ForEach(Sort.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 160)
                Button("Activity Monitor") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
                }
            }
            VStack(spacing: 0) {
                ForEach(topProcesses) { row in
                    HStack {
                        Image(nsImage: icon(for: row))
                            .resizable().frame(width: 18, height: 18)
                        Text(row.name).lineLimit(1)
                        Spacer()
                        Text(ByteFormat.string(Int64(row.memory)))
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: 90, alignment: .trailing)
                        Text(String(format: "%.1f%%", row.cpu))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(row.cpu > 50 ? .orange : .secondary)
                            .frame(width: 60, alignment: .trailing)
                        quitButton(row)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    Divider()
                }
            }
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
            Text("Shows your own processes; system processes need administrator rights to inspect.")
                .font(.caption).foregroundColor(.secondary)
        }
    }

    private func icon(for row: ProcessStats.ProcessRow) -> NSImage {
        if let range = row.path.range(of: ".app/") {
            return NSWorkspace.shared.icon(forFile: String(row.path[..<range.lowerBound]) + ".app")
        }
        return NSWorkspace.shared.icon(forFile: row.path)
    }

    /// Only regular apps can be quit from here (politely, like ⌘Q). Background processes are left to Activity Monitor.
    @ViewBuilder
    private func quitButton(_ row: ProcessStats.ProcessRow) -> some View {
        if let app = NSRunningApplication(processIdentifier: row.pid), app.activationPolicy == .regular,
           app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            Button("Quit") { app.terminate() }
                .controlSize(.small)
                .frame(width: 50)
        } else {
            Color.clear.frame(width: 50, height: 1)
        }
    }
}

struct KeepAwakeMenu: View {
    @ObservedObject private var keepAwake = KeepAwake.shared

    var body: some View {
        Menu("Keep Awake…") {
            Button("15 minutes") { keepAwake.start(duration: 15 * 60) }
            Button("1 hour") { keepAwake.start(duration: 3600) }
            Button("2 hours") { keepAwake.start(duration: 7200) }
            Button("5 hours") { keepAwake.start(duration: 5 * 3600) }
            Divider()
            Button("Until turned off") { keepAwake.start(duration: nil) }
            Button("Until turned off (display may sleep)") { keepAwake.start(duration: nil, keepDisplayOn: false) }
        }
        .fixedSize()
    }
}

/// Tiny line chart.
struct Sparkline: Shape {
    let values: [Double]
    let maxValue: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1 else { return path }
        let step = rect.width / CGFloat(max(values.count - 1, 1))
        for (index, value) in values.enumerated() {
            let point = CGPoint(x: CGFloat(index) * step,
                                y: rect.maxY - CGFloat(min(value, maxValue) / maxValue) * rect.height)
            index == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        return path
    }
}
