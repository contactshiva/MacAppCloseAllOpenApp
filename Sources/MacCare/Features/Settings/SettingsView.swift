import SwiftUI
import AppKit
import MacCareCore

public final class SettingsViewModel: ObservableObject {
    @Published public var newBundleIDText: String = ""
    @Published public var selectedTab: Int = 0
    @Published public var logEntries: [OperationLog.Entry] = []

    public init() {}

    func reloadLog() {
        logEntries = OperationLog.shared.recentEntries()
    }
}

public struct SettingsView: View {
    @ObservedObject var settings = SettingsManager.shared
    @StateObject private var model = SettingsViewModel()

    public init() {}

    public var body: some View {
        TabView(selection: $model.selectedTab) {
            generalTab
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(0)

            whitelistTab
                .tabItem { Label("Protected Apps", systemImage: "shield.checkered") }
                .tag(1)

            AutomationSettingsView()
                .tabItem { Label("Automation", systemImage: "gearshape.2") }
                .tag(4)

            activityTab
                .tabItem { Label("Activity Log", systemImage: "list.bullet.rectangle") }
                .tag(2)

            aboutTab
                .tabItem { Label("About", systemImage: "info.circle") }
                .tag(3)
        }
        .padding()
        .frame(minWidth: 480, minHeight: 380)
    }

    // MARK: - General Tab
    private var generalTab: some View {
        Form {
            Section(header: Text("Quit All Apps").font(.headline)) {
                Toggle("Play sound effect when quitting apps", isOn: $settings.playSound)
                Toggle("Show floating HUD overlay", isOn: $settings.showHUD)
                Toggle("Include menu bar / accessory apps", isOn: $settings.closeAccessoryApps)
                    .help("Also closes non-system menu bar utility apps")
                Toggle("Force-quit apps that are still open after 10 seconds", isOn: $settings.escalateToForceQuit)
                    .help("For apps that ignore the normal quit request. Unsaved changes in an app that is still showing a Save dialog after 10 seconds are lost.")
            }

            Section(header: Text("Dock & Menu Bar").font(.headline)) {
                Toggle("Classic CloseAll mode: Dock icon instantly quits all apps", isOn: $settings.dockActionInstantQuit)
                    .help("When on, opening MacCare from the Dock or Spotlight quits all apps instead of showing the main window")
                Toggle("Single left-click on menu bar icon quits all apps", isOn: $settings.singleClickMenuBarQuits)
                    .help("Right-click still opens the menu")
                Toggle("Show CPU and memory in the menu bar", isOn: $settings.menuBarStats)
                Toggle("Global shortcut \(HotKeyManager.displayString) quits all apps", isOn: $settings.quitAllHotKeyEnabled)
                    .help("Works from any app while MacCare is running")
            }

            Section(header: Text("Cleanup").font(.headline)) {
                Toggle("Delete caches, logs and build folders permanently (skip the Trash)", isOn: $settings.deleteCachesPermanently)
                    .help("Off: everything goes to the Trash first. Personal files such as Downloads and app bundles always go to the Trash.")
            }
        }
        .padding()
    }

    // MARK: - Whitelist Tab
    private var whitelistTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Protected Applications")
                .font(.headline)

            Text("Apps listed here are never quit by Quit All.")
                .font(.subheadline)
                .foregroundColor(.secondary)

            List {
                ForEach(Array(settings.whitelistedBundleIDs).sorted(), id: \.self) { bundleID in
                    HStack {
                        Image(systemName: "shield.fill")
                            .foregroundColor(.green)
                            .font(.system(size: 13))

                        Text(displayName(for: bundleID))
                            .font(.system(size: 13, weight: .medium))

                        Text("(\(bundleID))")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)

                        Spacer()

                        Button(action: {
                            settings.toggleWhitelist(bundleIdentifier: bundleID)
                        }) {
                            Image(systemName: "trash")
                                .foregroundColor(.red.opacity(0.8))
                                .font(.system(size: 12))
                        }
                        .buttonStyle(PlainButtonStyle())
                        .help("Remove from protected apps")
                    }
                    .padding(.vertical, 2)
                }
            }
            .listStyle(InsetListStyle())

            HStack {
                TextField("Add bundle ID (e.g. com.apple.Music)", text: $model.newBundleIDText)
                    .textFieldStyle(RoundedBorderTextFieldStyle())

                Button("Add") {
                    let trimmed = model.newBundleIDText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        settings.toggleWhitelist(bundleIdentifier: trimmed)
                        model.newBundleIDText = ""
                    }
                }
                .disabled(model.newBundleIDText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()

                Button("Reset Defaults") {
                    settings.resetWhitelistToDefaults()
                }
            }
        }
        .padding()
    }

    private func displayName(for bundleID: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return bundleID.components(separatedBy: ".").last?.capitalized ?? bundleID
    }

    // MARK: - Activity Log Tab
    private var activityTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Everything MacCare changes is recorded here.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Spacer()
                Button("Reveal Log File") {
                    let url = OperationLog.shared.fileURL
                    if FileManager.default.fileExists(atPath: url.path) {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } else {
                        NSWorkspace.shared.open(url.deletingLastPathComponent().deletingLastPathComponent())
                    }
                }
                Button("Refresh") { model.reloadLog() }
            }

            if model.logEntries.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.system(size: 28))
                        .foregroundColor(.secondary)
                    Text("No operations yet")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(Array(model.logEntries.enumerated()), id: \.offset) { _, entry in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(entry.action).font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Text(entry.date, style: .relative)
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                        }
                        if !entry.detail.isEmpty {
                            Text(entry.detail)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
        }
        .padding()
        .onAppear { model.reloadLog() }
    }

    // MARK: - About Tab
    private var aboutTab: some View {
        VStack(spacing: 14) {
            Spacer()

            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)

            Text(AppInfo.productName)
                .font(.title2.bold())

            Text("Version \(AppInfo.version) · formerly CloseAll")
                .font(.subheadline)
                .foregroundColor(.secondary)

            Text("Free, native Mac care: quit apps in one click, clean up space,\nand run the routine maintenance macOS doesn't offer in one place.")
                .multilineTextAlignment(.center)
                .font(.callout)
                .foregroundColor(.secondary)
                .padding(.horizontal)

            Spacer()
        }
        .padding()
    }
}

enum AppInfo {
    static let productName = "Noteskart MacCare"

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}
