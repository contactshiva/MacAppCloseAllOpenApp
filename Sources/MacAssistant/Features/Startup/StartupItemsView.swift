import SwiftUI
import AppKit
import MacAssistantCore

@MainActor
final class StartupStore: ObservableObject {
    static let shared = StartupStore()

    @Published private(set) var items: [LaunchItem] = []
    @Published private(set) var loading = false
    @Published var message: String?

    func load() async {
        loading = true
        let scanned = await Task.detached { LaunchItems.scan(folders: LaunchItems.folders()) }.value
        items = await LaunchItems.loadStates(scanned)
        loading = false
    }

    func setEnabled(_ item: LaunchItem, _ enabled: Bool) async {
        let ok = enabled ? await LaunchItems.enable(item) : await LaunchItems.disable(item)
        message = ok ? "\(enabled ? "Enabled" : "Disabled") \(item.label)." : "Couldn't change \(item.label). See the Activity Log."
        await load()
    }

    func remove(_ item: LaunchItem) async {
        let ok = await LaunchItems.remove(item)
        message = ok ? "Moved \(item.plistURL.lastPathComponent) to the Trash." : "Couldn't remove \(item.label)."
        await load()
    }

    var orphanCount: Int { items.filter(\.isOrphaned).count }
}

struct StartupItemsView: View {
    @StateObject private var store = StartupStore.shared
    @State private var pendingRemove: LaunchItem?

    private var groups: [(LaunchItem.Scope, [LaunchItem])] {
        [LaunchItem.Scope.userAgent, .systemAgent, .systemDaemon].map { scope in
            (scope, store.items.filter { $0.scope == scope })
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Startup Items").font(.largeTitle.bold())
                    Text("Background helpers that start when you log in or when your Mac starts.").foregroundColor(.secondary)
                }
                Spacer()
                Button("Login Items Settings…") { NSWorkspace.shared.open(Permissions.loginItemsSettingsURL) }
                    .help("Apps that open at login and apps allowed in the background are managed by macOS here")
                Button { Task { await store.load() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
            }

            if store.orphanCount > 0 {
                Label("\(store.orphanCount) item\(store.orphanCount == 1 ? "" : "s") point to programs that no longer exist — usually left behind by deleted apps.",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
            }

            if let message = store.message {
                HStack {
                    Text(message).font(.callout)
                    Spacer()
                    Button("OK") { store.message = nil }.buttonStyle(.link)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.1)))
            }

            List {
                ForEach(groups, id: \.0) { scope, items in
                    Section {
                        if items.isEmpty {
                            Text("None").foregroundColor(.secondary)
                        }
                        ForEach(items) { row($0) }
                    } header: {
                        HStack {
                            Text(scope.rawValue)
                            if !scope.isEditable {
                                Text("· read-only, installed for all users").foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            .listStyle(.inset)
            .overlay { if store.loading && store.items.isEmpty { ProgressView() } }
        }
        .padding(24)
        .task { if store.items.isEmpty { await store.load() } }
        .confirmationDialog("Remove \(pendingRemove?.label ?? "")?", isPresented: Binding(get: { pendingRemove != nil }, set: { if !$0 { pendingRemove = nil } })) {
            Button("Move to Trash", role: .destructive) {
                if let item = pendingRemove { Task { await store.remove(item) } }
                pendingRemove = nil
            }
        } message: {
            Text("The agent is stopped and its file is moved to the Trash.")
        }
    }

    private func row(_ item: LaunchItem) -> some View {
        let enabled = !item.isDisabledByLaunchd && !item.disabledInPlist
        return HStack(spacing: 10) {
            Image(systemName: item.isOrphaned ? "exclamationmark.triangle.fill" : (item.scope == .systemDaemon ? "gearshape.2" : "gearshape"))
                .foregroundColor(item.isOrphaned ? .orange : .secondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.label).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Text(detail(item)).font(.caption2).foregroundColor(.secondary).lineLimit(1)
            }
            Spacer()
            if let loaded = item.isLoaded {
                Text(loaded ? "Running" : "Not running")
                    .font(.caption2)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill((loaded ? Color.green : Color.secondary).opacity(0.15)))
            }
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.plistURL]) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.plain).foregroundColor(.secondary).help("Reveal in Finder")
            if item.scope.isEditable {
                if item.isOrphaned {
                    Button("Remove") { pendingRemove = item }
                }
                Toggle("", isOn: Binding(get: { enabled }, set: { on in Task { await store.setEnabled(item, on) } }))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.small)
                    .help(enabled ? "Stop it and don't start it at login" : "Allow it to start again")
            }
        }
        .padding(.vertical, 2)
    }

    private func detail(_ item: LaunchItem) -> String {
        var parts: [String] = []
        if let program = item.program { parts.append(item.isOrphaned ? "Missing: \(program)" : program) }
        if item.runAtLoad { parts.append("starts at login") }
        if item.keepAlive { parts.append("kept running") }
        return parts.joined(separator: " · ")
    }
}
