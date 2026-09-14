import SwiftUI
import AppKit

public final class SettingsViewModel: ObservableObject {
    @Published public var newBundleIDText: String = ""
    @Published public var selectedTab: Int = 0

    public init() {}
}

public struct SettingsView: View {
    @ObservedObject var settings = SettingsManager.shared
    @StateObject private var model = SettingsViewModel()

    public init() {}

    public var body: some View {
        TabView(selection: $model.selectedTab) {
            generalTab
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }
                .tag(0)

            whitelistTab
                .tabItem {
                    Label("Whitelist", systemImage: "shield.checkered")
                }
                .tag(1)

            aboutTab
                .tabItem {
                    Label("About", systemImage: "info.circle")
                }
                .tag(2)
        }
        .frame(width: 480, height: 380)
        .padding()
    }

    // MARK: - General Tab
    private var generalTab: some View {
        Form {
            Section(header: Text("Actions & Behavior").font(.headline)) {
                Toggle("Play sound effect when quitting apps", isOn: $settings.playSound)
                    .help("Plays a subtle confirmation sound when Quit All is executed")

                Toggle("Show floating visual HUD overlay", isOn: $settings.showHUD)
                    .help("Displays a translucent status overlay showing how many apps were closed")

                Toggle("Include Menu Bar / Accessory apps", isOn: $settings.closeAccessoryApps)
                    .help("When checked, also closes non-system menu bar utility apps")

                Toggle("Automatically terminate stubborn/unresponsive apps", isOn: $settings.escalateToForceQuit)
                    .help("If an application ignores standard quit requests (e.g. background Electron/Qt/browser processes), automatically escalate to force terminate")
            }

            Section(header: Text("Dock & Shortcut Behavior").font(.headline)) {
                Toggle("Launch as 1-Click Instant Action from Dock", isOn: $settings.dockActionInstantQuit)
                    .help("When clicking CloseAll from Dock or Spotlight, immediately quits all apps and exits")

                Toggle("Single left-click on Menu Bar icon quits all apps", isOn: $settings.singleClickMenuBarQuits)
                    .help("Immediately quits all apps when clicking the menu bar icon without opening menu (Right-click opens menu)")
            }
        }
        .padding()
    }

    // MARK: - Whitelist Tab
    private var whitelistTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Protected Applications")
                .font(.headline)

            Text("Apps listed here will never be quit when you click Quit All.")
                .font(.subheadline)
                .foregroundColor(.secondary)

            // Whitelist list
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
                        .help("Remove from whitelist")
                    }
                    .padding(.vertical, 2)
                }
            }
            .listStyle(InsetListStyle())
            .frame(height: 170)

            // Add custom bundle ID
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
        switch bundleID {
        case "com.apple.finder":
            return "Finder"
        case "com.google.antigravity-ide", "com.google.antigravity":
            return "Antigravity IDE"
        case "com.apple.Terminal":
            return "Terminal"
        case "com.googlecode.iterm2":
            return "iTerm2"
        default:
            return bundleID.components(separatedBy: ".").last?.capitalized ?? bundleID
        }
    }

    // MARK: - About Tab
    private var aboutTab: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 52))
                .foregroundColor(Color(red: 1.0, green: 0.35, blue: 0.3))

            Text("CloseAll for macOS")
                .font(.title2.bold())

            Text("Version 1.0.0 (Apple Silicon Native)")
                .font(.subheadline)
                .foregroundColor(.secondary)

            Text("The fastest way to quit all open applications with a single click.\nPreserves Finder, active developer IDEs, and system daemons.")
                .multilineTextAlignment(.center)
                .font(.callout)
                .foregroundColor(.secondary)
                .padding(.horizontal)

            Spacer()
        }
        .padding()
    }
}
