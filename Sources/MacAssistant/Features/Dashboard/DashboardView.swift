import SwiftUI
import AppKit
import MacAssistantCore

final class DashboardModel: ObservableObject {
    @Published var disk: VolumeSpace?
    @Published var memory: MemoryStats?
    @Published var uptime: TimeInterval = 0
    @Published var hasFullDiskAccess = false
    @Published var trashSize: Int64?
    @Published var battery: BatteryInfo?

    private var timer: Timer?

    func start() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            self?.refreshLive()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        refreshLive()
        hasFullDiskAccess = Permissions.hasFullDiskAccess()
        DispatchQueue.global(qos: .utility).async {
            let trash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
            // Without Full Disk Access the Trash can't be listed; report nil rather than a misleading 0.
            let readable = (try? FileManager.default.contentsOfDirectory(atPath: trash.path)) != nil
            let size = readable ? DiskUsage.allocatedSize(of: trash) : nil
            DispatchQueue.main.async { self.trashSize = size }
        }
    }

    private func refreshLive() {
        disk = SystemInfo.volumeSpace()
        memory = SystemInfo.memory()
        uptime = SystemInfo.uptime()
        battery = BatteryInfo.current()
    }
}

struct DashboardView: View {
    @StateObject private var model = DashboardModel()
    @ObservedObject private var appManager = AppManager.shared
    @ObservedObject private var navigation = NavigationModel.shared
    @ObservedObject private var junk = CleanupStore.systemJunk
    @ObservedObject private var developer = CleanupStore.developer
    @ObservedObject private var startup = StartupStore.shared
    @ObservedObject private var security = SecurityStore.shared
    @State private var smartScanRunning = false

    private let columns = [GridItem(.adaptive(minimum: 240), spacing: 16)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                if !model.hasFullDiskAccess {
                    fullDiskAccessBanner
                }

                smartScan

                LazyVGrid(columns: columns, spacing: 16) {
                    diskCard
                    memoryCard
                    appsCard
                    trashCard
                    uptimeCard
                    if let battery = model.battery {
                        StatCard(title: "Battery", symbol: battery.isCharging ? "battery.100.bolt" : "battery.75",
                                 tint: battery.condition == "Normal" ? .green : .orange) {
                            Text("\(battery.chargePercent)%").font(.title2.bold())
                            Text("Health \(battery.healthPercent.map { "\($0)%" } ?? "—") · \(battery.cycleCount) cycles · \(battery.condition)")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
            }
            .padding(24)
        }
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Your Mac at a glance")
                    .font(.largeTitle.bold())
                Text("\(SystemInfo.modelIdentifier) · macOS \(SystemInfo.macOSVersion)")
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button {
                model.refresh()
                appManager.refreshApps()
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
    }

    // MARK: Smart Scan

    private var smartScan: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "sparkle.magnifyingglass")
                    .font(.system(size: 26))
                    .foregroundColor(.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Smart Scan").font(.title2.bold())
                    Text("Checks junk, developer caches, startup items and security settings in one go. Nothing is removed until you review it.")
                        .font(.callout).foregroundColor(.secondary)
                }
                Spacer()
                Button {
                    Task { await runSmartScan() }
                } label: {
                    if smartScanRunning {
                        ProgressView().controlSize(.small).frame(width: 90)
                    } else {
                        Label(junk.lastScanDate == nil ? "Run Smart Scan" : "Scan Again", systemImage: "play.fill")
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(smartScanRunning)
            }

            if junk.lastScanDate != nil || developer.lastScanDate != nil {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                    resultTile("System Junk", symbol: "trash", value: ByteFormat.string(junk.selectedSize),
                               caption: "ready to clean · \(ByteFormat.string(junk.totalFound)) found", section: .cleanup)
                    resultTile("Developer Cleanup", symbol: "hammer", value: ByteFormat.string(developer.selectedSize),
                               caption: "ready to clean · \(ByteFormat.string(developer.totalFound)) found", section: .developer)
                    resultTile("Startup Items", symbol: "power", value: "\(startup.items.filter { $0.scope == .userAgent }.count) agents",
                               caption: startup.orphanCount > 0 ? "\(startup.orphanCount) left by deleted apps" : "nothing broken found",
                               section: .startup, warn: startup.orphanCount > 0)
                    if !security.checks.isEmpty {
                        resultTile("Security", symbol: "lock.shield", value: security.issueCount == 0 ? "All on" : "\(security.issueCount) to review",
                                   caption: security.issueCount == 0 ? "built-in protections are on" : "protections that are off",
                                   section: .security, warn: security.issueCount > 0)
                    }
                }
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.accentColor.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.accentColor.opacity(0.2)))
    }

    private func resultTile(_ title: String, symbol: String, value: String, caption: String, section: AppSection, warn: Bool = false) -> some View {
        Button {
            navigation.selection = section
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.title3).foregroundColor(warn ? .orange : .accentColor).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.caption.weight(.semibold)).foregroundColor(.secondary)
                    Text(value).font(.title3.bold())
                    Text(caption).font(.caption2).foregroundColor(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundColor(.secondary)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        }
        .buttonStyle(.plain)
    }

    private func runSmartScan() async {
        smartScanRunning = true
        async let a: Void = junk.scan()
        async let b: Void = developer.scan()
        async let c: Void = startup.load()
        async let d: Void = security.load()
        _ = await (a, b, c, d)
        model.refresh()
        smartScanRunning = false
    }

    private var fullDiskAccessBanner: some View {
        HStack(spacing: 14) {
            Image(systemName: "lock.open.display")
                .font(.system(size: 26))
                .foregroundColor(.orange)
            VStack(alignment: .leading, spacing: 3) {
                Text("Grant Full Disk Access for complete scans")
                    .font(.headline)
                Text("Without it, Mac Assistant can't measure the Trash, Mail attachments or browser data. Open System Settings, turn on Mac Assistant, then reopen the app.")
                    .font(.callout)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button("Open Settings") {
                NSWorkspace.shared.open(Permissions.fullDiskAccessSettingsURL)
            }
            Button("Check Again") { model.refresh() }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.orange.opacity(0.3)))
    }

    private var diskCard: some View {
        StatCard(title: "Startup Disk", symbol: "internaldrive", tint: tint(for: model.disk?.usedFraction ?? 0)) {
            if let disk = model.disk {
                Text("\(ByteFormat.string(disk.available)) free")
                    .font(.title2.bold())
                ProgressView(value: disk.usedFraction)
                    .tint(tint(for: disk.usedFraction))
                Text("\(ByteFormat.string(disk.used)) of \(ByteFormat.string(disk.total)) used")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                Text("Unavailable").foregroundColor(.secondary)
            }
        }
    }

    private var memoryCard: some View {
        StatCard(title: "Memory", symbol: "memorychip", tint: tint(for: model.memory?.usedFraction ?? 0)) {
            if let mem = model.memory {
                Text("\(ByteFormat.string(Int64(mem.used))) used")
                    .font(.title2.bold())
                ProgressView(value: mem.usedFraction)
                    .tint(tint(for: mem.usedFraction))
                Text("of \(ByteFormat.string(Int64(mem.total))) · swap \(ByteFormat.string(Int64(mem.swapUsed)))")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                Text("Unavailable").foregroundColor(.secondary)
            }
        }
    }

    private var appsCard: some View {
        StatCard(title: "Open Apps", symbol: "square.stack.3d.up", tint: .blue) {
            Text("\(appManager.regularApps.count) running")
                .font(.title2.bold())
            Text("\(appManager.closableRegularApps.count) can be quit · \(SettingsManager.shared.whitelistedBundleIDs.count) protected")
                .font(.caption)
                .foregroundColor(.secondary)
            Button("Manage Apps") { navigation.selection = .quitApps }
                .buttonStyle(.link)
        }
    }

    private var trashCard: some View {
        StatCard(title: "Trash", symbol: "trash", tint: .purple) {
            if let size = model.trashSize {
                Text(ByteFormat.string(size))
                    .font(.title2.bold())
                Text(size > 0 ? "Empty the Trash in Finder to get this space back" : "Trash is empty")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                Text("—").font(.title2.bold())
                Text(model.hasFullDiskAccess ? "Measuring…" : "Needs Full Disk Access")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private var uptimeCard: some View {
        let days = model.uptime / 86_400
        return StatCard(title: "Uptime", symbol: "clock.arrow.circlepath", tint: days > 14 ? .orange : .green) {
            Text(SystemInfo.formatUptime(model.uptime))
                .font(.title2.bold())
            Text(days > 14 ? "A restart can clear stuck processes and apply updates" : "No restart needed")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    private func tint(for fraction: Double) -> Color {
        switch fraction {
        case ..<0.75: return .green
        case ..<0.9: return .orange
        default: return .red
        }
    }
}

struct StatCard<Content: View>: View {
    let title: String
    let symbol: String
    let tint: Color
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(tint)
            content()
        }
        .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.15)))
    }
}
