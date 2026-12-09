import SwiftUI
import AppKit
import MacAssistantCore

public final class MenuBarViewModel: ObservableObject {
    @Published public var searchText: String = ""
    @Published public var isForceMode: Bool = false
    @Published public var hoveredAppID: pid_t? = nil

    public init() {}
}

public struct MenuBarView: View {
    @ObservedObject var appManager = AppManager.shared
    @ObservedObject var settings = SettingsManager.shared
    @StateObject private var model = MenuBarViewModel()

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            // Header
            headerView

            Divider()
                .opacity(0.4)

            // Primary 1-Click Action Section
            primaryActionSection
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

            // Status message / pending save alert
            if !appManager.pendingSavePromptApps.isEmpty {
                pendingSaveAlert
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }

            MenuBarStatsStrip()
                .padding(.horizontal, 14)
                .padding(.bottom, 8)

            // Running Apps List Section
            runningAppsSection

            Divider()
                .opacity(0.4)

            // Footer
            footerView
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }
        .frame(width: 340, height: 560)
        .background(VisualEffectView(material: .popover, blendingMode: .behindWindow))
    }

    // MARK: - Header
    private var headerView: some View {
        HStack {
            Image(systemName: "wand.and.stars")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.accentColor)

            Text("Mac Assistant")
                .font(.system(size: 14, weight: .semibold, design: .rounded))

            Spacer()

            Text("\(appManager.closableRegularApps.count) to quit")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.secondary.opacity(0.15)))

            Button(action: {
                appManager.refreshApps()
            }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(PlainButtonStyle())
            .help("Refresh running apps")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    // MARK: - Primary Action Button
    private var primaryActionSection: some View {
        VStack(spacing: 10) {
            Button(action: {
                appManager.quitAll(force: model.isForceMode)
            }) {
                HStack(spacing: 8) {
                    Image(systemName: model.isForceMode ? "bolt.fill" : "power")
                        .font(.system(size: 15, weight: .bold))

                    Text(model.isForceMode ? "Force Quit All Apps" : "Quit All Apps (\(appManager.closableRegularApps.count))")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: model.isForceMode ?
                                    [Color(red: 0.9, green: 0.15, blue: 0.15), Color(red: 0.7, green: 0.05, blue: 0.05)] :
                                    [Color(red: 0.95, green: 0.3, blue: 0.2), Color(red: 0.85, green: 0.18, blue: 0.15)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .shadow(color: Color.red.opacity(0.35), radius: 6, x: 0, y: 3)
                )
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(appManager.closableRegularApps.isEmpty || appManager.isQuitting)
            .opacity(appManager.closableRegularApps.isEmpty ? 0.5 : 1.0)

            // Sub-actions: Force Quit toggle & Undo Reopen
            HStack {
                Toggle(isOn: $model.isForceMode) {
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.slash")
                            .font(.system(size: 10))
                        Text("Force Quit")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundColor(model.isForceMode ? .red : .secondary)
                }
                .toggleStyle(SwitchToggleStyle())
                .scaleEffect(0.8)

                Spacer()

                if !appManager.lastQuitApps.isEmpty {
                    Button(action: {
                        appManager.undoLastQuit()
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 10, weight: .semibold))
                            Text("Reopen (\(appManager.lastQuitApps.count))")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundColor(.blue)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.blue.opacity(0.12)))
                    }
                    .buttonStyle(PlainButtonStyle())
                    .help("Re-launch all recently closed applications")
                }
            }
        }
    }

    // MARK: - Pending Save Alert Banner
    private var pendingSaveAlert: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
                .font(.system(size: 12))
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text("Waiting for unsaved changes:")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.primary)

                Text(appManager.pendingSavePromptApps.joined(separator: ", "))
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
            Spacer()
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.orange.opacity(0.3), lineWidth: 1))
    }

    // MARK: - Running Apps List
    private var runningAppsSection: some View {
        VStack(spacing: 6) {
            // Search field
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                    .font(.system(size: 11))

                TextField("Filter running apps...", text: $model.searchText)
                    .textFieldStyle(PlainTextFieldStyle())
                    .font(.system(size: 12))

                if !model.searchText.isEmpty {
                    Button(action: { model.searchText = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                            .font(.system(size: 11))
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.secondary.opacity(0.1)))
            .padding(.horizontal, 14)

            // Scrollable App list
            ScrollView {
                LazyVStack(spacing: 2) {
                    let filtered = filteredApps
                    if filtered.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "checkmark.seal")
                                .font(.system(size: 28))
                                .foregroundColor(.secondary.opacity(0.7))
                            Text(model.searchText.isEmpty ? "No active applications to close" : "No matching apps found")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 180)
                    } else {
                        ForEach(filtered) { item in
                            appRow(item: item)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
            }
        }
    }

    private var filteredApps: [AppItem] {
        var list = appManager.regularApps
        if settings.closeAccessoryApps {
            list.append(contentsOf: appManager.accessoryApps)
        }

        if !model.searchText.isEmpty {
            list = list.filter {
                $0.name.localizedCaseInsensitiveContains(model.searchText) ||
                $0.bundleIdentifier.localizedCaseInsensitiveContains(model.searchText)
            }
        }
        return list
    }

    private func appRow(item: AppItem) -> some View {
        let isWhitelisted = settings.isWhitelisted(bundleIdentifier: item.bundleIdentifier)
        let isHovered = model.hoveredAppID == item.id

        return HStack(spacing: 10) {
            Image(nsImage: item.icon)
                .resizable()
                .frame(width: 22, height: 22)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(isWhitelisted ? .secondary : .primary)
                    .lineLimit(1)

                Text(item.bundleIdentifier)
                    .font(.system(size: 9))
                    .foregroundColor(.secondary.opacity(0.7))
                    .lineLimit(1)
            }

            Spacer()

            // Whitelist toggle (Shield / Pin)
            Button(action: {
                settings.toggleWhitelist(bundleIdentifier: item.bundleIdentifier)
            }) {
                Image(systemName: isWhitelisted ? "shield.fill" : "shield")
                    .font(.system(size: 12))
                    .foregroundColor(isWhitelisted ? .green : .secondary.opacity(0.4))
            }
            .buttonStyle(PlainButtonStyle())
            .help(isWhitelisted ? "Protected from quitting (click to allow quit)" : "Exclude/Protect this app from quitting")

            // Individual Quit Button
            Button(action: {
                appManager.quitApp(item, force: model.isForceMode)
            }) {
                Image(systemName: "xmark.circle")
                    .font(.system(size: 12))
                    .foregroundColor(isHovered ? .red : .secondary.opacity(0.6))
            }
            .buttonStyle(PlainButtonStyle())
            .help("Quit only this application")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isWhitelisted ? Color.secondary.opacity(0.04) : (isHovered ? Color.secondary.opacity(0.1) : Color.clear))
        )
        .onHover { hovering in
            model.hoveredAppID = hovering ? item.id : nil
        }
    }

    // MARK: - Footer
    private var footerView: some View {
        HStack {
            Button(action: {
                AppDelegate.shared?.openMainWindow()
            }) {
                HStack(spacing: 5) {
                    Image(systemName: "macwindow")
                        .font(.system(size: 11))
                    Text("Open Mac Assistant")
                        .font(.system(size: 11))
                }
                .foregroundColor(.secondary)
            }
            .buttonStyle(PlainButtonStyle())

            Button(action: {
                AppDelegate.shared?.openMainWindow(section: .settings)
            }) {
                Image(systemName: "gearshape")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(PlainButtonStyle())
            .help("Settings")

            Spacer()

            Button(action: {
                NSApp.terminate(nil)
            }) {
                Text("Quit Mac Assistant")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(PlainButtonStyle())
        }
    }
}

// Visual Effect View helper for native macOS blur
struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let visualEffectView = NSVisualEffectView()
        visualEffectView.material = material
        visualEffectView.blendingMode = blendingMode
        visualEffectView.state = .active
        return visualEffectView
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}


/// Live stats and quick actions shown in the menu bar popover.
struct MenuBarStatsStrip: View {
    @ObservedObject private var live = LiveStatsModel.shared
    @ObservedObject private var keepAwake = KeepAwake.shared
    @ObservedObject private var maintenance = MaintenanceStore.shared

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                stat("cpu", String(format: "%.0f%%", live.snapshot?.cpuPercent ?? 0))
                stat("memorychip", live.snapshot?.memory.map { String(format: "%.0f%%", $0.usedFraction * 100) } ?? "—")
                stat("internaldrive", SystemInfo.volumeSpace().map { ByteFormat.string($0.available) } ?? "—")
                stat("arrow.down", LiveStats.formatRate(live.snapshot?.downloadBytesPerSecond ?? 0))
                if let battery = live.battery {
                    stat(battery.isCharging ? "battery.100.bolt" : "battery.75", "\(battery.chargePercent)%")
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                if keepAwake.isActive {
                    quickButton("cup.and.saucer.fill", "Awake", active: true) { keepAwake.stop() }
                        .help("Keep Awake is on — click to turn off")
                } else {
                    quickButton("cup.and.saucer", "Awake 1h") { keepAwake.start(duration: 3600) }
                        .help("Keep your Mac awake for an hour")
                }
                quickButton("network", maintenance.running.contains("flushDNS") ? "…" : "DNS") {
                    Task { await maintenance.run(id: "flushDNS") }
                }
                .help("Flush DNS cache (asks for your password)")
                quickButton("sparkle.magnifyingglass", "Scan") {
                    AppDelegate.shared?.openMainWindow(section: .dashboard)
                }
                .help("Open the Dashboard to run Smart Scan")
                quickButton("gauge.with.dots.needle.67percent", "Stats") {
                    AppDelegate.shared?.openMainWindow(section: .performance)
                }
                .help("Open Performance")
            }
        }
        .onAppear { live.start() }
        .onDisappear { live.stop() }
    }

    private func stat(_ symbol: String, _ value: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 9)).foregroundColor(.secondary)
            Text(value).font(.system(size: 10, weight: .medium, design: .monospaced)).lineLimit(1)
        }
    }

    private func quickButton(_ symbol: String, _ title: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 10))
                Text(title).font(.system(size: 10, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(active ? Color.orange.opacity(0.2) : Color.secondary.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }
}
