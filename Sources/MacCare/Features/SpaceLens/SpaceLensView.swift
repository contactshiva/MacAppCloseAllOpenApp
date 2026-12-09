import SwiftUI
import AppKit
import MacCareCore

@MainActor
final class SpaceLensStore: ObservableObject {
    static let shared = SpaceLensStore()

    enum Mode: String, CaseIterable, Identifiable {
        case browse = "Browse Folders", large = "Large Files", old = "Large & Unused"
        var id: String { rawValue }
    }

    @Published var mode: Mode = .browse
    @Published private(set) var path: [URL] = [FileManager.default.homeDirectoryForCurrentUser]
    @Published private(set) var listing: SpaceListing?
    @Published private(set) var files: [SpaceNode] = []
    @Published private(set) var loading = false
    @Published var minimumMB: Int = 500
    @Published var message: String?

    private var cache: [URL: SpaceListing] = [:]

    var current: URL { path.last! }

    private var loadToken = 0

    func load(force: Bool = false) async {
        loadToken += 1
        let token = loadToken
        loading = true
        // Only the latest load clears the spinner.
        defer { if token == loadToken { loading = false } }
        switch mode {
        case .browse:
            if !force, let cached = cache[current] {
                listing = cached
                return
            }
            listing = nil
            let target = current
            let result = await SpaceLens.list(target) { partial in
                await MainActor.run {
                    if self.current == target { self.listing = partial }
                }
            }
            // Cache under the folder that was measured, not whatever is open now.
            cache[target] = result
            if target == current { listing = result }
        case .large, .old:
            let found = await SpaceLens.largeFiles(in: FileManager.default.homeDirectoryForCurrentUser,
                                                minimumBytes: Int64(minimumMB) * 1_000_000,
                                                notUsedForDays: mode == .old ? 365 : nil)
            if token == loadToken { files = found }
        }
    }

    func open(_ node: SpaceNode) async {
        guard node.isBrowsable else { return }
        path.append(node.url)
        await load()
    }

    func goTo(index: Int) async {
        path = Array(path.prefix(index + 1))
        await load()
    }

    func chooseRoot() async {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Analyze"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        path = [url]
        mode = .browse
        await load()
    }

    /// Moves to Trash after the same PathGuard checks as every other module (home only, never ~/Library or the standard folders themselves).
    func trash(_ node: SpaceNode) async {
        if SpaceLens.isProtectedHomeLocation(node.url) {
            message = "\(node.name) is a standard macOS folder and can't be removed here."
            return
        }
        let outcome = TrashService(guardrail: SpaceLens.removalGuard()).trash([node.url])
        if let skipped = outcome.skipped.first {
            message = "Couldn't move \(node.name) to the Trash: \(skipped.reason)"
        } else {
            message = "Moved \(node.name) (\(ByteFormat.string(outcome.bytesFreed))) to the Trash."
            cache.removeAll()
            await load(force: true)
        }
    }
}

struct SpaceLensView: View {
    @StateObject private var store = SpaceLensStore.shared
    @State private var pendingTrash: SpaceNode?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Space Lens").font(.largeTitle.bold())
                    Text("See what fills your disk and move what you don't need to the Trash.")
                        .foregroundColor(.secondary)
                }
                Spacer()
                Picker("", selection: $store.mode) {
                    ForEach(SpaceLensStore.Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 360)
            }

            toolbar

            if let message = store.message {
                HStack {
                    Text(message).font(.callout)
                    Spacer()
                    Button("OK") { store.message = nil }.buttonStyle(.link)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.1)))
            }

            if store.loading && (store.mode != .browse || (store.listing?.children.isEmpty ?? true)) {
                VStack(spacing: 10) {
                    ProgressView()
                    Text(store.mode == .browse ? "Measuring \(store.current.lastPathComponent)…" : "Searching with Spotlight…")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.mode == .browse {
                browseList
            } else {
                filesList
            }
        }
        .padding(24)
        .task { if store.listing == nil { await store.load() } }
        .onChange(of: store.mode) { _ in Task { await store.load() } }
        .confirmationDialog("Move \(pendingTrash?.name ?? "") to the Trash?", isPresented: Binding(get: { pendingTrash != nil }, set: { if !$0 { pendingTrash = nil } })) {
            Button("Move to Trash", role: .destructive) {
                if let node = pendingTrash { Task { await store.trash(node) } }
                pendingTrash = nil
            }
        } message: {
            Text("\(ByteFormat.string(pendingTrash?.size ?? 0)). You can restore it from the Trash until you empty it."
                 + ((pendingTrash?.name.hasPrefix(".") ?? false) ? " Hidden folders like this usually hold settings or data for a tool — make sure you no longer need it." : ""))
        }
    }

    @ViewBuilder
    private var toolbar: some View {
        if store.mode == .browse {
            HStack(spacing: 4) {
                ForEach(Array(store.path.enumerated()), id: \.offset) { index, url in
                    if index > 0 { Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary) }
                    Button(index == 0 ? url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") : url.lastPathComponent) {
                        Task { await store.goTo(index: index) }
                    }
                    .buttonStyle(.link)
                }
                Spacer()
                if store.loading && store.mode == .browse {
                    ProgressView().controlSize(.small)
                }
                if let listing = store.listing {
                    Text("\(ByteFormat.string(listing.total)) in \(listing.children.count) items\(store.loading ? " so far" : "")")
                        .font(.caption).foregroundColor(.secondary)
                }
                Button("Choose Folder…") { Task { await store.chooseRoot() } }
                Button { Task { await store.load(force: true) } } label: { Image(systemName: "arrow.clockwise") }
                    .help("Measure again")
            }
        } else {
            HStack {
                Text("Files in your home folder larger than")
                Picker("", selection: $store.minimumMB) {
                    ForEach([100, 250, 500, 1000, 5000], id: \.self) { Text($0 >= 1000 ? "\($0 / 1000) GB" : "\($0) MB").tag($0) }
                }
                .frame(width: 100)
                if store.mode == .old { Text("and not opened for a year") }
                Spacer()
                Text("\(store.files.count) files · \(ByteFormat.string(store.files.reduce(0) { $0 + $1.size }))")
                    .font(.caption).foregroundColor(.secondary)
            }
            .onChange(of: store.minimumMB) { _ in Task { await store.load() } }
        }
    }

    private var browseList: some View {
        let listing = store.listing
        let maxSize = max(listing?.children.first?.size ?? 1, 1)
        return List(listing?.children ?? []) { node in
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: node.url.path))
                    .resizable()
                    .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text(node.name).lineLimit(1)
                    GeometryReader { geo in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.accentColor.opacity(0.7))
                            .frame(width: max(2, geo.size.width * CGFloat(Double(node.size) / Double(maxSize))))
                    }
                    .frame(height: 5)
                }
                Text(ByteFormat.string(node.size))
                    .font(.system(size: 12, design: .monospaced))
                    .frame(width: 80, alignment: .trailing)
                rowActions(node)
                if node.isBrowsable {
                    Image(systemName: "chevron.right").foregroundColor(.secondary)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { Task { await store.open(node) } }
            .onTapGesture { if node.isBrowsable { Task { await store.open(node) } } }
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
        .overlay {
            if listing?.unreadableCount ?? 0 > 0 {
                Text("This folder can't be read. Grant Full Disk Access to analyze it.").foregroundColor(.secondary)
            }
        }
    }

    private var filesList: some View {
        List(store.files) { node in
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: node.url.path))
                    .resizable()
                    .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(node.name).lineLimit(1)
                    Text(node.url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(.caption2).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer()
                if let date = node.lastModified {
                    Text(date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundColor(.secondary)
                }
                Text(ByteFormat.string(node.size))
                    .font(.system(size: 12, design: .monospaced))
                    .frame(width: 80, alignment: .trailing)
                rowActions(node)
            }
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
        .overlay {
            if store.files.isEmpty && !store.loading {
                Text("No files match. Spotlight indexing must be on for this search.").foregroundColor(.secondary)
            }
        }
    }

    private func rowActions(_ node: SpaceNode) -> some View {
        HStack(spacing: 8) {
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([node.url])
            } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.plain)
                .help("Reveal in Finder")
            Button {
                pendingTrash = node
            } label: { Image(systemName: "trash") }
                .buttonStyle(.plain)
                .foregroundColor(.red.opacity(0.8))
                .help("Move to Trash")
                .disabled(SpaceLens.isProtectedHomeLocation(node.url) || !SpaceLens.removalGuard().isAllowed(node.url))
        }
        .foregroundColor(.secondary)
    }
}
