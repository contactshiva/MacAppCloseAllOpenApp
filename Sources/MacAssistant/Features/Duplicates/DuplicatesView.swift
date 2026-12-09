import SwiftUI
import AppKit
import MacAssistantCore

@MainActor
final class DuplicatesStore: ObservableObject {
    static let shared = DuplicatesStore()

    @Published var folders: [URL] = DuplicateFinder.defaultFolders()
    @Published var minimumMB: Int = 1
    @Published private(set) var groups: [DuplicateGroup] = []
    @Published private(set) var scanning = false
    @Published private(set) var status = ""
    @Published private(set) var scanned = false
    /// Paths chosen for removal. By default every copy except the first (oldest) in each group.
    @Published var selected: Set<String> = []
    @Published var message: String?

    var selectedSize: Int64 {
        groups.reduce(0) { total, group in
            total + group.files.filter { selected.contains($0.id) }.reduce(0) { $0 + $1.size }
        }
    }

    func scan() async {
        scanning = true
        message = nil
        status = "Starting…"
        let folders = self.folders
        let options = DuplicateFinder.Options(minimumSize: Int64(minimumMB) * 1_000_000)
        let found = await DuplicateFinder.find(in: folders, options: options) { text in
            Task { @MainActor in DuplicatesStore.shared.status = text }
        }
        groups = found
        selected = Set(found.flatMap { $0.files.dropFirst().map(\.id) })
        scanning = false
        scanned = true
    }

    func toggle(_ file: DuplicateFile, in group: DuplicateGroup) {
        if selected.contains(file.id) {
            selected.remove(file.id)
        } else {
            // Never allow every copy in a group to be selected: one always stays.
            let others = group.files.filter { $0.id != file.id }
            if others.allSatisfy({ selected.contains($0.id) }) {
                message = "At least one copy of each file is always kept."
                return
            }
            selected.insert(file.id)
        }
    }

    func keepOnly(_ file: DuplicateFile, in group: DuplicateGroup) {
        for other in group.files { if other.id == file.id { selected.remove(other.id) } else { selected.insert(other.id) } }
    }

    func trashSelected() async {
        // Safety net: drop any group where everything ended up selected.
        let urls = groups.flatMap { group -> [URL] in
            let chosen = group.files.filter { selected.contains($0.id) }
            return chosen.count < group.files.count ? chosen.map(\.url) : []
        }
        let service = TrashService(guardrail: PathGuard(allowedRoots: folders))
        let outcome = await Task.detached { service.trash(urls) }.value
        message = "Moved \(outcome.trashed.count) duplicate\(outcome.trashed.count == 1 ? "" : "s") (\(ByteFormat.string(outcome.bytesFreed))) to the Trash."
            + (outcome.skipped.isEmpty ? "" : " \(outcome.skipped.count) couldn't be moved.")
        await scan()
    }
}

struct DuplicatesView: View {
    @StateObject private var store = DuplicatesStore.shared
    @State private var confirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Duplicates").font(.largeTitle.bold())
                    Text("Files with exactly the same content. The oldest copy is kept; the others are pre-selected. Code projects and build folders are skipped.")
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button {
                    Task { await store.scan() }
                } label: { Label(store.scanned ? "Scan Again" : "Find Duplicates", systemImage: "doc.on.doc") }
                    .disabled(store.scanning || store.folders.isEmpty)
                Button {
                    confirm = true
                } label: { Label("Move \(ByteFormat.string(store.selectedSize)) to Trash", systemImage: "trash") }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.selected.isEmpty || store.scanning)
            }

            HStack(spacing: 8) {
                Text("Search in:").font(.callout.weight(.medium))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(store.folders, id: \.self) { folder in
                            HStack(spacing: 4) {
                                Image(systemName: "folder")
                                Text(folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                Button { store.folders.removeAll { $0 == folder } } label: { Image(systemName: "xmark.circle.fill") }
                                    .buttonStyle(.plain).foregroundColor(.secondary)
                            }
                            .font(.caption)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Capsule().fill(Color.secondary.opacity(0.12)))
                        }
                    }
                }
                Button("Add Folder…") { addFolder() }
                Picker("Min size", selection: $store.minimumMB) {
                    ForEach([1, 10, 100], id: \.self) { Text("\($0) MB").tag($0) }
                }
                .frame(width: 140)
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

            if store.scanning {
                VStack(spacing: 10) {
                    ProgressView()
                    Text(store.status).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !store.scanned {
                VStack(spacing: 10) {
                    Image(systemName: "doc.on.doc").font(.system(size: 40)).foregroundColor(.secondary)
                    Text("Choose folders and press “Find Duplicates”.").foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.groups.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 40)).foregroundColor(.green)
                    Text("No duplicates found.").foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("\(store.groups.count) sets of duplicates · \(ByteFormat.string(store.groups.reduce(0) { $0 + $1.wasted })) could be freed")
                    .font(.caption).foregroundColor(.secondary)
                List {
                    ForEach(store.groups) { group in
                        Section {
                            ForEach(group.files) { file in fileRow(file, group) }
                        } header: {
                            Text("\(group.files.first?.url.lastPathComponent ?? "") · \(ByteFormat.string(group.size)) × \(group.files.count)")
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .padding(24)
        .confirmationDialog("Move \(store.selected.count) duplicates (\(ByteFormat.string(store.selectedSize))) to the Trash?", isPresented: $confirm) {
            Button("Move to Trash", role: .destructive) { Task { await store.trashSelected() } }
        } message: {
            Text("One copy of every file is always kept. You can restore the others from the Trash.")
        }
    }

    private func fileRow(_ file: DuplicateFile, _ group: DuplicateGroup) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { store.selected.contains(file.id) }, set: { _ in store.toggle(file, in: group) }))
                .toggleStyle(.checkbox).labelsHidden()
            Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path)).resizable().frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~") + "/" + file.url.lastPathComponent)
                    .lineLimit(1).truncationMode(.middle)
                Text(file.modified.map { "Modified " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "")
                    .font(.caption2).foregroundColor(.secondary)
            }
            Spacer()
            if !store.selected.contains(file.id) {
                Text("Keep").font(.caption.weight(.semibold)).foregroundColor(.green)
            }
            Button("Keep Only This") { store.keepOnly(file, in: group) }.buttonStyle(.link).font(.caption)
            Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.plain).foregroundColor(.secondary)
        }
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !store.folders.contains(url) { store.folders.append(url) }
    }
}
