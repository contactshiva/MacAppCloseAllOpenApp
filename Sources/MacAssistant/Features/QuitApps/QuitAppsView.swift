import SwiftUI
import AppKit
import MacAssistantCore

/// Full-window version of the menu bar's running-apps list.
struct QuitAppsView: View {
    @ObservedObject private var appManager = AppManager.shared
    @ObservedObject private var settings = SettingsManager.shared
    @State private var search = ""
    @State private var forceMode = false
    @State private var confirmQuitAll = false

    private var apps: [AppItem] {
        var list = appManager.regularApps
        if settings.closeAccessoryApps { list += appManager.accessoryApps }
        guard !search.isEmpty else { return list }
        return list.filter {
            $0.name.localizedCaseInsensitiveContains(search) || $0.bundleIdentifier.localizedCaseInsensitiveContains(search)
        }
    }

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
                Button(role: .destructive) {
                    confirmQuitAll = true
                } label: {
                    Label(forceMode ? "Force Quit All" : "Quit All Apps", systemImage: forceMode ? "bolt.fill" : "power")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(appManager.closableRegularApps.isEmpty || appManager.isQuitting)
            }

            TextField("Filter running apps…", text: $search)
                .textFieldStyle(.roundedBorder)

            if !appManager.pendingSavePromptApps.isEmpty {
                Label("Waiting for unsaved changes: \(appManager.pendingSavePromptApps.joined(separator: ", "))", systemImage: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
            }

            List(apps) { item in
                row(item)
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
        .padding(24)
        .onAppear { appManager.refreshApps() }
        .confirmationDialog(
            "Quit \(appManager.closableRegularApps.count) apps?",
            isPresented: $confirmQuitAll
        ) {
            Button(forceMode ? "Force Quit All" : "Quit All", role: .destructive) {
                appManager.quitAll(force: forceMode)
            }
        } message: {
            Text("Every app that isn't shielded will be asked to quit. Apps with unsaved documents will ask you first\(forceMode ? " — except in Force Quit mode, where unsaved work is lost" : "").")
        }
    }

    private func row(_ item: AppItem) -> some View {
        let shielded = settings.isWhitelisted(bundleIdentifier: item.bundleIdentifier)
        return HStack(spacing: 12) {
            Image(nsImage: item.icon)
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.system(size: 13, weight: .medium))
                Text(item.bundleIdentifier).font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            if item.activationPolicy == .accessory {
                Text("Menu bar").font(.caption).foregroundColor(.secondary)
            }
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
