import SwiftUI
import AppKit
import MacAssistantCore

/// Shared scan → review → clean screen used by System Junk and Developer Cleanup.
struct CleanupModuleView<Header: View>: View {
    @ObservedObject var store: CleanupStore
    @ObservedObject private var settings = SettingsManager.shared
    let title: String
    let subtitle: String
    let symbol: String
    /// Hide categories that found nothing and have nothing to say (e.g. browsers that aren't installed).
    var hideEmpty = false
    @ViewBuilder var extraHeader: () -> Header

    @State private var confirmClean = false
    @State private var expanded: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(24)
            Divider()
            content
        }
        .task {
            if store.phase == .idle { await store.scan() }
        }
        .confirmationDialog(confirmTitle, isPresented: $confirmClean) {
            Button(store.selectionIncludesPermanent ? "Clean" : "Move to Trash", role: .destructive) {
                Task { await store.clean() }
            }
        } message: {
            Text(confirmMessage)
        }
    }

    private var confirmTitle: String {
        "Clean \(store.selectedCount) item\(store.selectedCount == 1 ? "" : "s") (\(ByteFormat.string(store.selectedSize)))?"
    }

    private var confirmMessage: String {
        if store.selectionIncludesPermanent {
            return "Some selected items (Trash contents\(settings.deleteCachesPermanently ? ", caches, logs and build folders" : "")) will be deleted permanently. Everything else goes to the Trash. Every change is recorded in the Activity Log."
        }
        return "The selected items will be moved to the Trash, so you can still restore them. Every change is recorded in the Activity Log."
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                Image(systemName: symbol)
                    .font(.system(size: 30))
                    .foregroundColor(.accentColor)
                    .frame(width: 40)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.largeTitle.bold())
                    Text(subtitle).foregroundColor(.secondary)
                }
                Spacer()
                Button {
                    Task { await store.scan() }
                } label: {
                    Label(store.phase == .idle ? "Scan" : "Rescan", systemImage: "arrow.clockwise")
                }
                .disabled(store.phase == .scanning || store.phase == .cleaning)

                Button {
                    confirmClean = true
                } label: {
                    Label("Clean \(ByteFormat.string(store.selectedSize))", systemImage: "sparkles")
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.selectedCount == 0 || store.phase != .ready)
            }

            extraHeader()

            if let result = store.lastResult {
                resultBanner(result)
            }
        }
    }

    private func resultBanner(_ result: CleanupResult) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: result.failures.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundColor(result.failures.isEmpty ? .green : .orange)
                .font(.title2)
            VStack(alignment: .leading, spacing: 4) {
                Text(result.summary).font(.headline)
                ForEach(Array(result.commandsRun.enumerated()), id: \.offset) { _, command in
                    Text("\(command.succeeded ? "✓" : "✗") \(command.title)\(command.output.isEmpty ? "" : ": " + String(command.output.prefix(160)))")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                if !result.failures.isEmpty {
                    Text("Skipped items are usually in use or protected by macOS. Details are in Settings → Activity Log.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
            Button("Dismiss") { store.dismissResult() }
                .buttonStyle(.link)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill((result.failures.isEmpty ? Color.green : Color.orange).opacity(0.1)))
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch store.phase {
        case .idle, .scanning where store.categories.isEmpty:
            VStack(spacing: 12) {
                ProgressView()
                Text("Scanning…").foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .cleaning:
            VStack(spacing: 12) {
                ProgressView()
                Text("Cleaning \(ByteFormat.string(store.selectedSize))…").foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        default:
            list
        }
    }

    private var list: some View {
        List {
            Section {
                ForEach(store.categories.filter { !hideEmpty || !$0.items.isEmpty || $0.note != nil }) { category in
                    categoryRow(category)
                    if expanded.contains(category.id) {
                        ForEach(category.items) { item in
                            itemRow(category, item)
                        }
                    }
                }
            } header: {
                HStack {
                    Text("\(ByteFormat.string(store.totalFound)) found")
                    Spacer()
                    if store.phase == .scanning { ProgressView().controlSize(.small) }
                    if let date = store.lastScanDate {
                        Text("Scanned \(date.formatted(date: .omitted, time: .shortened))")
                    }
                }
            }
        }
        .listStyle(.inset)
    }

    private func categoryRow(_ category: CleanupCategory) -> some View {
        let state = store.categoryState(category)
        return HStack(alignment: .top, spacing: 10) {
            Button {
                store.setCategory(category, selected: state != true)
            } label: {
                Image(systemName: state == true ? "checkmark.square.fill" : (state == nil ? "minus.square.fill" : "square"))
                    .foregroundColor(state == false ? .secondary : .accentColor)
                    .font(.system(size: 15))
            }
            .buttonStyle(.plain)
            .disabled(category.items.isEmpty)
            .accessibilityLabel(state == true ? "Deselect all \(category.title)" : "Select all \(category.title)")

            Image(systemName: category.symbol)
                .frame(width: 20)
                .foregroundColor(.accentColor)

            VStack(alignment: .leading, spacing: 3) {
                Text(category.title).font(.system(size: 13, weight: .semibold))
                Text(category.explanation)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let note = category.note {
                    HStack(spacing: 6) {
                        Label(note, systemImage: "lock")
                            .font(.caption)
                            .foregroundColor(.orange)
                        if note.contains("Full Disk Access") {
                            Button("Open Settings") { NSWorkspace.shared.open(Permissions.fullDiskAccessSettingsURL) }
                                .buttonStyle(.link)
                                .font(.caption)
                        }
                    }
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(category.items.isEmpty ? "Nothing found"
                     : (category.items.allSatisfy { $0.size == nil } ? "Runs a tool" : ByteFormat.string(category.totalSize)))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(category.items.isEmpty ? .secondary : .primary)
                if !category.items.isEmpty {
                    Button(expanded.contains(category.id) ? "Hide \(category.items.count)" : "Review \(category.items.count)") {
                        if expanded.contains(category.id) { expanded.remove(category.id) } else { expanded.insert(category.id) }
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func itemRow(_ category: CleanupCategory, _ item: CleanupItem) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { store.isSelected(category, item) }, set: { _ in store.toggle(category, item) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: 12))
                    .lineLimit(1)
                if !item.detail.isEmpty {
                    Text(item.detail).font(.caption2).foregroundColor(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if let url = item.url {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(.plain)
                .foregroundColor(.secondary)
                .help("Reveal in Finder")
                .accessibilityLabel("Reveal \(item.title) in Finder")
            }
            Text(item.size.map(ByteFormat.string) ?? "—")
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(.secondary)
                .frame(minWidth: 70, alignment: .trailing)
        }
        .padding(.leading, 34)
    }
}

extension CleanupModuleView where Header == EmptyView {
    init(store: CleanupStore, title: String, subtitle: String, symbol: String) {
        self.init(store: store, title: title, subtitle: subtitle, symbol: symbol, extraHeader: { EmptyView() })
    }
}

struct SystemJunkView: View {
    var body: some View {
        CleanupModuleView(store: .systemJunk, title: "System Junk",
                          subtitle: "Caches, logs, old installers and other files you don't need.",
                          symbol: "trash")
    }
}

struct DeveloperCleanupView: View {
    @ObservedObject private var settings = SettingsManager.shared

    var body: some View {
        CleanupModuleView(store: .developer, title: "Developer Cleanup",
                          subtitle: "Xcode, simulators, package caches and build folders — all rebuildable.",
                          symbol: "hammer") {
            projectFolders
        }
    }

    private var projectFolders: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("Project folders:").font(.callout.weight(.medium))
            if settings.projectFolders.isEmpty {
                Text("none yet").foregroundColor(.secondary).font(.callout)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(settings.projectFolders, id: \.self) { path in
                        HStack(spacing: 4) {
                            Image(systemName: "folder")
                            Text(path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                            Button {
                                settings.projectFolders.removeAll { $0 == path }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                            }
                            .buttonStyle(.plain)
                            .foregroundColor(.secondary)
                        }
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.secondary.opacity(0.12)))
                    }
                }
            }
            Button("Add Folder…") { addFolder() }
            Stepper("Stale after \(settings.staleProjectDays) days", value: $settings.staleProjectDays, in: 1...365, step: 7)
                .font(.caption)
                .fixedSize()
        }
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.message = "Choose folders that contain your code projects."
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !settings.projectFolders.contains(url.path) {
            settings.projectFolders.append(url.path)
        }
        Task { await CleanupStore.developer.scan() }
    }
}
