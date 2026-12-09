import SwiftUI
import AppKit
import MacCareCore

@MainActor
final class UninstallerStore: ObservableObject {
    static let shared = UninstallerStore()

    enum Tab: String, CaseIterable, Identifiable {
        case apps = "Applications", orphans = "Leftovers of Deleted Apps"
        var id: String { rawValue }
    }

    @Published var tab: Tab = .apps
    @Published private(set) var apps: [InstalledApp] = []
    @Published private(set) var loadingApps = false
    @Published var selectedAppID: String?
    @Published private(set) var leftovers: [Leftover] = []
    /// Which app `leftovers` belongs to.
    private var leftoversAppID: String?
    @Published var selectedLeftovers: Set<String> = []
    @Published private(set) var loadingLeftovers = false
    @Published private(set) var orphans: [Leftover] = []
    @Published var selectedOrphans: Set<String> = []
    @Published private(set) var loadingOrphans = false
    @Published var message: String?
    @Published var search = ""

    var selectedApp: InstalledApp? { apps.first { $0.id == selectedAppID } }

    var visibleApps: [InstalledApp] {
        let list = apps.filter { !$0.isApple && $0.bundleID != Bundle.main.bundleIdentifier }
        guard !search.isEmpty else { return list }
        return list.filter { $0.name.localizedCaseInsensitiveContains(search) || $0.bundleID.localizedCaseInsensitiveContains(search) }
    }

    func loadApps() async {
        loadingApps = true
        let found = await Task.detached { InstalledApps.scan(folders: InstalledApps.defaultFolders()) }.value
        apps = found
        loadingApps = false
        // Sizes and last-used dates fill in progressively. Look each app up by ID afterwards:
        // the list can change meanwhile (an uninstall), and the remaining apps must still fill in.
        for id in apps.map(\.id) {
            guard let url = apps.first(where: { $0.id == id })?.url else { continue }
            let (size, used) = await Task.detached { (DiskUsage.allocatedSize(of: url), InstalledApps.lastUsed(url)) }.value
            guard let index = apps.firstIndex(where: { $0.id == id }) else { continue }
            apps[index].size = size
            apps[index].lastUsed = used
        }
    }

    func select(_ app: InstalledApp?) async {
        selectedAppID = app?.id
        leftovers = []
        selectedLeftovers = []
        guard let app = app else { return }
        loadingLeftovers = true
        let others = Set(apps.map(\.bundleID)).subtracting([app.bundleID])
        let found = await LeftoverFinder.find(bundleID: app.bundleID, appName: app.name, otherInstalledIDs: others)
        // The user may have selected another app while this one was scanning: never show its files under the new name.
        guard selectedAppID == app.id else { return }
        leftovers = found
        leftoversAppID = app.id
        selectedLeftovers = Set(found.filter(\.confident).map(\.id))
        loadingLeftovers = false
    }

    func loadOrphans() async {
        loadingOrphans = true
        let installed = Set(apps.map(\.bundleID))
        orphans = await LeftoverFinder.orphans(installedBundleIDs: installed, isInstalled: { id in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil
        })
        selectedOrphans = []
        loadingOrphans = false
    }

    private static var leftoverGuard: PathGuard {
        PathGuard(allowedRoots: LeftoverFinder.roots(home: FileManager.default.homeDirectoryForCurrentUser))
    }

    /// Moves the app bundle and the checked leftovers to the Trash.
    func uninstall(_ app: InstalledApp, keepApp: Bool) async {
        if NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).contains(where: { !$0.isTerminated }) {
            message = "\(app.name) is running. Quit it first, then uninstall."
            return
        }
        // Only ever remove leftovers that were found for this exact app.
        guard leftoversAppID == app.id, !loadingLeftovers else {
            message = "Still looking for \(app.name)'s files — try again in a moment."
            return
        }
        let chosen = leftovers.filter { selectedLeftovers.contains($0.id) }.map(\.url)
        let outcome = TrashService(guardrail: Self.leftoverGuard).trash(chosen)
        var freed = outcome.bytesFreed
        var problems = outcome.skipped.map { $0.url.lastPathComponent }

        if !keepApp {
            let appGuard = PathGuard(allowedRoots: InstalledApps.defaultFolders())
            let appOutcome = TrashService(guardrail: appGuard).trash([app.url])
            if appOutcome.trashed.isEmpty, appGuard.isAllowed(app.url) {
                // The guard allowed it but the move failed (apps installed by a .pkg are often owned by root):
                // Finder's recycle asks for the password. Never used for paths the guard refused.
                let recycled = await recycleWithFinder(app.url)
                if recycled {
                    freed += app.size ?? 0
                    OperationLog.shared.record("trash", "\(app.url.path) (via Finder)")
                } else {
                    problems.append(app.url.lastPathComponent)
                }
            } else if appOutcome.trashed.isEmpty {
                problems.append(app.url.lastPathComponent)
            } else {
                freed += appOutcome.bytesFreed
            }
        }

        let verb = keepApp ? "Reset \(app.name)" : "Uninstalled \(app.name)"
        message = problems.isEmpty
            ? "\(verb) — moved \(ByteFormat.string(freed)) to the Trash."
            : "\(verb) — moved \(ByteFormat.string(freed)) to the Trash. Couldn't move: \(problems.joined(separator: ", "))."
        if !keepApp {
            apps.removeAll { $0.id == app.id }
            selectedAppID = nil
            leftovers = []
        } else {
            await select(app)
        }
    }

    func trashOrphans() async {
        let chosen = orphans.filter { selectedOrphans.contains($0.id) }.map(\.url)
        let outcome = TrashService(guardrail: Self.leftoverGuard).trash(chosen)
        message = "Moved \(outcome.trashed.count) leftover item\(outcome.trashed.count == 1 ? "" : "s") (\(ByteFormat.string(outcome.bytesFreed))) to the Trash."
        await loadOrphans()
    }

    private func recycleWithFinder(_ url: URL) async -> Bool {
        await withCheckedContinuation { continuation in
            NSWorkspace.shared.recycle([url]) { trashed, error in
                continuation.resume(returning: error == nil && !trashed.isEmpty)
            }
        }
    }
}

struct UninstallerView: View {
    @StateObject private var store = UninstallerStore.shared
    @State private var confirm: (app: InstalledApp, keepApp: Bool)?
    @State private var confirmOrphans = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Uninstaller").font(.largeTitle.bold())
                    Text("Remove apps together with the files they leave behind.").foregroundColor(.secondary)
                }
                Spacer()
                Picker("", selection: $store.tab) {
                    ForEach(UninstallerStore.Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 340)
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

            if store.tab == .apps { appsPane } else { orphansPane }
        }
        .padding(24)
        .task { if store.apps.isEmpty { await store.loadApps() } }
        .onChange(of: store.tab) { tab in
            if tab == .orphans && store.orphans.isEmpty { Task { await store.loadOrphans() } }
        }
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })) {
            Button(confirm?.keepApp == true ? "Reset" : "Uninstall", role: .destructive) {
                if let c = confirm { Task { await store.uninstall(c.app, keepApp: c.keepApp) } }
                confirm = nil
            }
        } message: {
            Text("Everything is moved to the Trash, so you can restore it until you empty the Trash.")
        }
        .confirmationDialog("Move \(store.selectedOrphans.count) leftover items to the Trash?", isPresented: $confirmOrphans) {
            Button("Move to Trash", role: .destructive) { Task { await store.trashOrphans() } }
        }
    }

    private var confirmTitle: String {
        guard let c = confirm else { return "" }
        let count = store.selectedLeftovers.count
        return c.keepApp
            ? "Reset \(c.app.name) by removing \(count) support item\(count == 1 ? "" : "s")?"
            : "Uninstall \(c.app.name) and \(count) support item\(count == 1 ? "" : "s")?"
    }

    // MARK: Apps

    private var appsPane: some View {
        HSplitView {
            VStack(spacing: 8) {
                TextField("Search apps…", text: $store.search).textFieldStyle(.roundedBorder)
                List(store.visibleApps, selection: Binding(get: { store.selectedAppID }, set: { id in
                    Task { await store.select(store.apps.first { $0.id == id }) }
                })) { app in
                    HStack(spacing: 10) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                            .resizable().frame(width: 26, height: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name).lineLimit(1)
                            Text(lastUsedText(app)).font(.caption2).foregroundColor(.secondary)
                        }
                        Spacer()
                        Text(app.size.map(ByteFormat.string) ?? "…")
                            .font(.system(size: 11, design: .monospaced)).foregroundColor(.secondary)
                    }
                    .tag(app.id)
                }
                .overlay { if store.loadingApps { ProgressView() } }
                Text("Apple apps are hidden: macOS needs them.").font(.caption2).foregroundColor(.secondary)
            }
            .frame(minWidth: 280, idealWidth: 320)

            detailPane
                .frame(minWidth: 360, maxWidth: .infinity)
                .padding(.leading, 12)
        }
    }

    private func lastUsedText(_ app: InstalledApp) -> String {
        var parts = [app.source.rawValue]
        if !app.version.isEmpty { parts.append("v" + app.version) }
        if let used = app.lastUsed {
            parts.append("used " + used.formatted(.relative(presentation: .named)))
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var detailPane: some View {
        if let app = store.selectedApp {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name).font(.title2.bold())
                        Text(app.bundleID).font(.caption).foregroundColor(.secondary).textSelection(.enabled)
                    }
                }
                Text("Support files").font(.headline)
                if store.loadingLeftovers {
                    ProgressView().frame(maxWidth: .infinity)
                } else if store.leftovers.isEmpty {
                    Text("No support files found.").foregroundColor(.secondary)
                } else {
                    List(store.leftovers) { leftover in
                        HStack {
                            Toggle("", isOn: Binding(get: { store.selectedLeftovers.contains(leftover.id) }, set: { on in
                                if on { store.selectedLeftovers.insert(leftover.id) } else { store.selectedLeftovers.remove(leftover.id) }
                            }))
                            .toggleStyle(.checkbox).labelsHidden()
                            VStack(alignment: .leading, spacing: 1) {
                                Text(leftover.url.lastPathComponent).lineLimit(1)
                                Text(leftover.kind + (leftover.confident ? "" : " · matched by name only — check before removing"))
                                    .font(.caption2).foregroundColor(leftover.confident ? .secondary : .orange)
                            }
                            Spacer()
                            Button { NSWorkspace.shared.activateFileViewerSelecting([leftover.url]) } label: { Image(systemName: "magnifyingglass") }
                                .buttonStyle(.plain).foregroundColor(.secondary)
                            Text(ByteFormat.string(leftover.size)).font(.system(size: 11, design: .monospaced)).foregroundColor(.secondary)
                        }
                    }
                    .listStyle(.inset)
                }
                let leftoverSize = store.leftovers.filter { store.selectedLeftovers.contains($0.id) }.reduce(0) { $0 + $1.size }
                HStack {
                    Text("App \(ByteFormat.string(app.size ?? 0)) + support files \(ByteFormat.string(leftoverSize))")
                        .font(.caption).foregroundColor(.secondary)
                    Spacer()
                    Button("Reset App") { confirm = (app, true) }
                        .help("Remove only the selected support files: fixes many misbehaving apps without reinstalling")
                        .disabled(store.selectedLeftovers.isEmpty)
                    Button("Uninstall") { confirm = (app, false) }
                        .buttonStyle(.borderedProminent).tint(.red)
                }
            }
        } else {
            VStack(spacing: 10) {
                Image(systemName: "app.badge.checkmark").font(.system(size: 40)).foregroundColor(.secondary)
                Text("Select an app to see its support files").foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Orphans

    private var orphansPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Support files named after apps that are no longer installed. Nothing is pre-selected: some belong to command-line tools or plug-ins.")
                    .font(.callout).foregroundColor(.secondary)
                Spacer()
                Button("Select All") { store.selectedOrphans = Set(store.orphans.map(\.id)) }
                Button { Task { await store.loadOrphans() } } label: { Image(systemName: "arrow.clockwise") }
                Button("Move \(store.selectedOrphans.count) to Trash") { confirmOrphans = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.selectedOrphans.isEmpty)
            }
            List(store.orphans) { leftover in
                HStack {
                    Toggle("", isOn: Binding(get: { store.selectedOrphans.contains(leftover.id) }, set: { on in
                        if on { store.selectedOrphans.insert(leftover.id) } else { store.selectedOrphans.remove(leftover.id) }
                    }))
                    .toggleStyle(.checkbox).labelsHidden()
                    VStack(alignment: .leading, spacing: 1) {
                        Text(leftover.url.lastPathComponent).lineLimit(1)
                        Text(leftover.kind).font(.caption2).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button { NSWorkspace.shared.activateFileViewerSelecting([leftover.url]) } label: { Image(systemName: "magnifyingglass") }
                        .buttonStyle(.plain).foregroundColor(.secondary)
                    Text(ByteFormat.string(leftover.size)).font(.system(size: 11, design: .monospaced)).foregroundColor(.secondary)
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            .overlay {
                if store.loadingOrphans { ProgressView() }
                else if store.orphans.isEmpty { Text("No leftovers found.").foregroundColor(.secondary) }
            }
        }
    }
}
