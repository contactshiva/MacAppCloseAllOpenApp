import SwiftUI
import AppKit
import MacAssistantCore

@MainActor
final class PermissionsStore: ObservableObject {
    static let shared = PermissionsStore()

    @Published private(set) var permissions: [AppPermission]?
    @Published private(set) var loaded = false

    func load() async {
        permissions = await AppPermissions.read()
        loaded = true
    }

    func apps(for service: String) -> [String] {
        (permissions ?? []).filter { $0.serviceName == service }.map(\.client)
    }
}

struct PrivacyView: View {
    @StateObject private var permissions = PermissionsStore.shared
    @State private var showClipboardDone = false

    static let watchedServices = ["Camera", "Microphone", "Screen Recording", "Accessibility", "Full Disk Access", "Input Monitoring"]

    var body: some View {
        CleanupModuleView(store: .privacy, title: "Privacy",
                          subtitle: "Clear browsing traces and see which apps can use your camera, microphone and screen.",
                          symbol: "hand.raised", hideEmpty: true) {
            VStack(alignment: .leading, spacing: 10) {
                permissionsStrip
                HStack(spacing: 10) {
                    Button {
                        NSPasteboard.general.clearContents()
                        OperationLog.shared.record("clipboard-clear")
                        showClipboardDone = true
                    } label: { Label(showClipboardDone ? "Clipboard cleared" : "Clear Clipboard", systemImage: showClipboardDone ? "checkmark" : "doc.on.clipboard") }
                    Text("Nothing is pre-selected below: pick what to remove. Quit a browser to clean it.")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
        }
        .task { if !permissions.loaded { await permissions.load() } }
    }

    private var permissionsStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("App permissions").font(.callout.weight(.semibold))
                if permissions.permissions == nil && permissions.loaded {
                    Text("· grant Full Disk Access to see which apps have each permission")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Self.watchedServices, id: \.self) { service in
                        let apps = permissions.apps(for: service)
                        Button {
                            if let url = AppPermissions.settingsURLs[service] { NSWorkspace.shared.open(url) }
                        } label: {
                            HStack(spacing: 4) {
                                Text(service)
                                if permissions.permissions != nil {
                                    Text("\(apps.count)")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 5)
                                        .background(Capsule().fill(Color.accentColor.opacity(0.2)))
                                }
                            }
                        }
                        .help(apps.isEmpty ? "Open \(service) settings" : apps.joined(separator: "\n"))
                    }
                }
            }
        }
    }
}
