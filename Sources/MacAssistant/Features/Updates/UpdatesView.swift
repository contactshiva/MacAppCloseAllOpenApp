import SwiftUI
import AppKit
import MacAssistantCore

@MainActor
final class UpdatesStore: ObservableObject {
    static let shared = UpdatesStore()

    @Published private(set) var updates: [AvailableUpdate] = []
    @Published private(set) var checking = false
    @Published private(set) var lastChecked: Date?
    @Published private(set) var upgrading: Set<String> = []
    @Published var message: String?
    @Published private(set) var sources: [String] = []

    var hasBrew: Bool { HomebrewUpdates.brewPath != nil }
    var hasMas: Bool { AppStoreUpdates.masPath != nil }

    /// Contacts Homebrew and the apps' own update feeds — only when the user asks.
    func check() async {
        checking = true
        message = nil
        var found: [AvailableUpdate] = []
        var checked: [String] = []

        async let brew = HomebrewUpdates.outdated()
        async let mas = AppStoreUpdates.outdated()
        let apps = await Task.detached { InstalledApps.scan(folders: InstalledApps.defaultFolders()) }.value
        let candidates = SparkleUpdates.candidates(apps)
        async let sparkle = SparkleUpdates.check(candidates)

        found += await sparkle
        checked.append("\(candidates.count) apps with their own updater")
        if let brewUpdates = await brew {
            found += brewUpdates
            checked.append("Homebrew")
        }
        if let masUpdates = await mas {
            found += masUpdates
            checked.append("App Store (mas)")
        }
        updates = found
        sources = checked
        lastChecked = Date()
        checking = false
        OperationLog.shared.record("update-check", "\(found.count) updates")
    }

    func upgrade(_ update: AvailableUpdate) async {
        switch update.source {
        case .homebrewFormula, .homebrewCask:
            upgrading.insert(update.id)
            let result = await HomebrewUpdates.upgrade(update)
            upgrading.remove(update.id)
            if result?.succeeded == true {
                updates.removeAll { $0.id == update.id }
                message = "Updated \(update.name) to \(update.latestVersion)."
            } else {
                message = "Homebrew couldn't update \(update.name). " + String((result?.stderr ?? "").suffix(200))
            }
        case .sparkle:
            // The app updates itself: open it and it offers the update (or use its "Check for Updates…" menu).
            if let url = update.appURL { NSWorkspace.shared.open(url) }
            message = "Opened \(update.name). Use its “Check for Updates…” menu if it doesn't offer the update right away."
        case .appStore:
            NSWorkspace.shared.open(AppStoreUpdates.updatesPageURL)
        }
    }

    func upgradeAllHomebrew() async {
        let brewItems = updates.filter { ($0.source == .homebrewFormula || $0.source == .homebrewCask) && !$0.pinned }
        guard !brewItems.isEmpty else { return }
        upgrading.formUnion(brewItems.map(\.id))
        let result = await HomebrewUpdates.upgrade(nil)
        upgrading.subtract(brewItems.map(\.id))
        message = result?.succeeded == true ? "Homebrew updated \(brewItems.count) packages." : "Homebrew reported a problem; see the Activity Log."
        await check()
    }
}

struct UpdatesView: View {
    @StateObject private var store = UpdatesStore.shared

    private var groups: [(AvailableUpdate.Source, [AvailableUpdate])] {
        [AvailableUpdate.Source.sparkle, .appStore, .homebrewCask, .homebrewFormula].compactMap { source in
            let items = store.updates.filter { $0.source == source }
            return items.isEmpty ? nil : (source, items)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Updates").font(.largeTitle.bold())
                    Text("Newer versions of your apps and Homebrew tools. Checking contacts their update servers, only when you press the button.")
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button {
                    Task { await store.check() }
                } label: {
                    if store.checking { ProgressView().controlSize(.small).frame(width: 120) }
                    else { Label("Check for Updates", systemImage: "arrow.triangle.2.circlepath") }
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.checking)
            }

            HStack(spacing: 12) {
                Button("macOS Software Update…") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Software-Update-Settings.extension")!)
                }
                Button("App Store Updates…") { NSWorkspace.shared.open(AppStoreUpdates.updatesPageURL) }
                Spacer()
                if let date = store.lastChecked {
                    Text("Checked \(date.formatted(date: .omitted, time: .shortened)): \(store.sources.joined(separator: ", "))")
                        .font(.caption).foregroundColor(.secondary).lineLimit(1)
                } else if !store.hasMas {
                    Text("Tip: install “mas” with Homebrew to list App Store updates too.")
                        .font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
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

            if store.lastChecked == nil && !store.checking {
                VStack(spacing: 10) {
                    Image(systemName: "arrow.down.app").font(.system(size: 40)).foregroundColor(.secondary)
                    Text("Press “Check for Updates” to look for new versions.").foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.updates.isEmpty && !store.checking {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 40)).foregroundColor(.green)
                    Text("Everything is up to date.").foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(groups, id: \.0) { source, items in
                        Section {
                            ForEach(items) { row($0) }
                        } header: {
                            HStack {
                                Text(title(for: source) + " (\(items.count))")
                                Spacer()
                                // One "Update All" (it upgrades casks and formulae together): on the last Homebrew section.
                                if source == groups.last(where: { $0.0 == .homebrewFormula || $0.0 == .homebrewCask })?.0 {
                                    Button("Update All Homebrew") { Task { await store.upgradeAllHomebrew() } }
                                        .disabled(!store.upgrading.isEmpty)
                                }
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .padding(24)
    }

    private func title(for source: AvailableUpdate.Source) -> String {
        switch source {
        case .sparkle: return "Apps"
        case .appStore: return "App Store"
        case .homebrewCask: return "Homebrew apps"
        case .homebrewFormula: return "Homebrew command-line tools"
        }
    }

    private func row(_ update: AvailableUpdate) -> some View {
        HStack(spacing: 10) {
            if let url = update.appURL {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 24, height: 24)
            } else {
                Image(systemName: update.source == .homebrewCask ? "macwindow" : "terminal")
                    .frame(width: 24).foregroundColor(.secondary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(update.name).font(.system(size: 13, weight: .medium))
                Text("\(update.installedVersion) → \(update.latestVersion)\(update.pinned ? " · pinned" : "")")
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            if store.upgrading.contains(update.id) {
                ProgressView().controlSize(.small)
            } else {
                Button(update.source == .sparkle ? "Open App" : (update.source == .appStore ? "App Store" : "Update")) {
                    Task { await store.upgrade(update) }
                }
                .disabled(update.pinned)
            }
        }
        .padding(.vertical, 2)
    }
}
