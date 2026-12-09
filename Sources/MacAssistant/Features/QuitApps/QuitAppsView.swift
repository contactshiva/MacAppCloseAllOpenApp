import SwiftUI
import AppKit
import MacAssistantCore

@MainActor
final class AppUsageModel: ObservableObject {
    @Published private(set) var usage: [String: ProcessStats.Usage] = [:]
    private let stats = ProcessStats()
    private var timer: Timer?

    func start() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        let paths = (AppManager.shared.regularApps + AppManager.shared.accessoryApps).compactMap { $0.bundleURL?.path }
        let stats = self.stats
        Task.detached(priority: .utility) {
            let result = stats.sample(bundlePaths: paths)
            await MainActor.run { self.usage = result }
        }
    }

    func usage(for item: AppItem) -> ProcessStats.Usage? {
        guard let path = item.bundleURL?.path else { return nil }
        return usage[path.hasSuffix("/") ? String(path.dropLast()) : path]
    }
}

/// Full-window version of the menu bar's running-apps list.
struct QuitAppsView: View {
    enum SortOrder: String, CaseIterable, Identifiable {
        case name = "Name", memory = "Memory", cpu = "CPU", idle = "Idle Time"
        var id: String { rawValue }
    }

    @ObservedObject private var appManager = AppManager.shared
    @ObservedObject private var settings = SettingsManager.shared
    @StateObject private var usageModel = AppUsageModel()
    @State private var search = ""
    @State private var forceMode = false
    @State private var confirmQuitAll = false
    @State private var sort: SortOrder = .memory
    @State private var idleThreshold = 60
    @State private var confirmIdle = false
    @State private var pendingProfile: QuitProfile?

    private var apps: [AppItem] {
        var list = appManager.regularApps
        if settings.closeAccessoryApps { list += appManager.accessoryApps }
        if !search.isEmpty {
            list = list.filter {
                $0.name.localizedCaseInsensitiveContains(search) || $0.bundleIdentifier.localizedCaseInsensitiveContains(search)
            }
        }
        switch sort {
        case .name: return list
        case .memory: return list.sorted { (usageModel.usage(for: $0)?.memory ?? 0) > (usageModel.usage(for: $1)?.memory ?? 0) }
        case .cpu: return list.sorted { (usageModel.usage(for: $0)?.cpu ?? 0) > (usageModel.usage(for: $1)?.cpu ?? 0) }
        case .idle: return list.sorted { appManager.idleMinutes($0) > appManager.idleMinutes($1) }
        }
    }

    private var idleApps: [AppItem] { appManager.idleApps(minutes: idleThreshold) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Quit Apps").font(.largeTitle.bold())
                    Text("\(appManager.closableRegularApps.count) apps can be quit · shielded apps are never touched")
                        .foregroundColor(.secondary)
                }
                Spacer()
                Toggle("Force Quit", isOn: $forceMode)
                    .toggleStyle(.switch)
                if !appManager.lastQuitApps.isEmpty {
                    Button {
                        appManager.undoLastQuit()
                    } label: {
                        Label("Reopen (\(appManager.lastQuitApps.count))", systemImage: "arrow.counterclockwise")
                    }
                }
                if !settings.quitProfiles.isEmpty {
                    Menu("Quit All Except…") {
                        ForEach(settings.quitProfiles) { profile in
                            Button(profile.name) { pendingProfile = profile }
                        }
                    }
                    .fixedSize()
                    .disabled(appManager.closableRegularApps.isEmpty || appManager.isQuitting)
                }
                Button(role: .destructive) {
                    confirmQuitAll = true
                } label: {
                    Label(forceMode ? "Force Quit All" : "Quit All Apps", systemImage: forceMode ? "bolt.fill" : "power")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(appManager.closableRegularApps.isEmpty || appManager.isQuitting)
            }

            HStack(spacing: 12) {
                TextField("Filter running apps…", text: $search)
                    .textFieldStyle(.roundedBorder)
                Picker("Sort by", selection: $sort) {
                    ForEach(SortOrder.allCases) { Text($0.rawValue).tag($0) }
                }
                .frame(width: 170)
                Divider().frame(height: 18)
                Picker("Idle for", selection: $idleThreshold) {
                    ForEach([15, 30, 60, 120, 240], id: \.self) { Text($0 < 60 ? "\($0) min" : "\($0 / 60) h").tag($0) }
                }
                .frame(width: 140)
                Button("Quit \(idleApps.count) Idle") { confirmIdle = true }
                    .disabled(idleApps.isEmpty || appManager.isQuitting)
                    .help("Quit unshielded apps you haven't switched to in this long (tracked while Mac Assistant runs)")
            }

            if !appManager.pendingSavePromptApps.isEmpty {
                Label("Waiting for unsaved changes: \(appManager.pendingSavePromptApps.joined(separator: ", "))", systemImage: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
            }

            List(apps) { item in
                row(item)
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))

            Text("Memory and CPU include each app's helper processes. Tip: turn on the \(HotKeyManager.displayString) shortcut for Quit All in Settings.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(24)
        .onAppear {
            appManager.refreshApps()
            usageModel.start()
        }
        .onDisappear { usageModel.stop() }
        .confirmationDialog("Quit \(appManager.closableRegularApps.count) apps?", isPresented: $confirmQuitAll) {
            Button(forceMode ? "Force Quit All" : "Quit All", role: .destructive) {
                appManager.quitAll(force: forceMode)
            }
        } message: {
            Text("Every app that isn't shielded will be asked to quit. Apps with unsaved documents will ask you first\(forceMode ? " — except in Force Quit mode, where unsaved work is lost" : "").")
        }
        .confirmationDialog("Quit all except “\(pendingProfile?.name ?? "")”?", isPresented: Binding(get: { pendingProfile != nil }, set: { if !$0 { pendingProfile = nil } })) {
            Button("Quit All", role: .destructive) {
                if let profile = pendingProfile {
                    appManager.quitAll(force: forceMode, alsoKeep: Set(profile.keepBundleIDs))
                }
                pendingProfile = nil
            }
        } message: {
            Text("Protected apps and the profile's apps stay open.")
        }
        .confirmationDialog("Quit \(idleApps.count) idle apps?", isPresented: $confirmIdle) {
            Button("Quit Idle Apps", role: .destructive) {
                for app in idleApps { appManager.quitApp(app, force: false) }
            }
        } message: {
            Text(idleApps.map(\.name).joined(separator: ", "))
        }
    }

    private func row(_ item: AppItem) -> some View {
        let shielded = settings.isWhitelisted(bundleIdentifier: item.bundleIdentifier)
        let usage = usageModel.usage(for: item)
        let idle = appManager.idleMinutes(item)
        return HStack(spacing: 12) {
            Image(nsImage: item.icon)
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.system(size: 13, weight: .medium))
                Text(idle == 0 ? "In use" : "Idle \(idle < 60 ? "\(idle) min" : "\(idle / 60) h \(idle % 60) min")")
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            if item.activationPolicy == .accessory {
                Text("Menu bar").font(.caption).foregroundColor(.secondary)
            }
            Text(usage.map { ByteFormat.string(Int64($0.memory)) } ?? "—")
                .font(.system(size: 12, design: .monospaced))
                .frame(width: 80, alignment: .trailing)
                .help(usage.map { "\($0.processCount) process\($0.processCount == 1 ? "" : "es")" } ?? "")
            Text(usage.map { String(format: "%.0f%%", $0.cpu) } ?? "—")
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor((usage?.cpu ?? 0) > 50 ? .orange : .secondary)
                .frame(width: 50, alignment: .trailing)
            Button {
                settings.toggleWhitelist(bundleIdentifier: item.bundleIdentifier)
            } label: {
                Image(systemName: shielded ? "shield.fill" : "shield")
                    .foregroundColor(shielded ? .green : .secondary)
            }
            .buttonStyle(.plain)
            .help(shielded ? "Protected from Quit All (click to unprotect)" : "Protect from Quit All")

            Button("Quit") {
                appManager.quitApp(item, force: forceMode)
            }
        }
        .padding(.vertical, 3)
    }
}
