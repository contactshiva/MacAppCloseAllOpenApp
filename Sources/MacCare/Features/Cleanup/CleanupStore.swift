import AppKit
import MacCareCore

/// Scan → review → clean state for one cleanup module. Shared so results survive switching sidebar sections.
@MainActor
final class CleanupStore: ObservableObject {
    enum Phase: Equatable { case idle, scanning, ready, cleaning, done }

    static let systemJunk = CleanupStore(rules: { SystemJunkRules.all })
    static let developer = CleanupStore(rules: { DeveloperRules.all })
    static let privacy = CleanupStore(rules: { PrivacyRules.all })

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var categories: [CleanupCategory] = []
    @Published var selected: Set<String> = []
    @Published private(set) var lastResult: CleanupResult?
    @Published private(set) var lastScanDate: Date?

    private let rules: () -> [CleanupRule]

    init(rules: @escaping () -> [CleanupRule]) {
        self.rules = rules
    }

    static func key(_ category: CleanupCategory, _ item: CleanupItem) -> String { category.id + "|" + item.id }

    static func makeContext() -> CleanupContext {
        let settings = SettingsManager.shared
        let apps = NSWorkspace.shared.runningApplications
        return CleanupContext(runningBundleIDs: Set(apps.compactMap(\.bundleIdentifier)),
                              runningAppNames: Set(apps.compactMap(\.localizedName)),
                              projectRoots: settings.projectFolders.map { URL(fileURLWithPath: $0) },
                              staleDays: settings.staleProjectDays)
    }

    /// Set once the user ticks or unticks something; later scans then keep their choices.
    private var userEdited = false

    func scan() async {
        guard phase != .scanning, phase != .cleaning else { return }
        phase = .scanning
        lastResult = nil
        await rescan()
        phase = .ready
    }

    /// Scans and merges the selection: the user's own choices survive for items that still exist,
    /// new items get their defaults. (A background weekly scan must never re-tick what the user unticked.)
    private func rescan() async {
        let found = await CleanupEngine.scan(rules(), context: Self.makeContext())
        let previousKeys = Set(categories.flatMap { c in c.items.map { Self.key(c, $0) } })
        var merged = Set<String>()
        for category in found {
            for item in category.items where !item.inUse {
                let key = Self.key(category, item)
                if userEdited && previousKeys.contains(key) {
                    if selected.contains(key) { merged.insert(key) }
                } else if item.selectedByDefault {
                    merged.insert(key)
                }
            }
        }
        categories = found
        selected = merged
        lastScanDate = Date()
    }

    // MARK: - Selection

    func isSelected(_ category: CleanupCategory, _ item: CleanupItem) -> Bool {
        selected.contains(Self.key(category, item))
    }

    func toggle(_ category: CleanupCategory, _ item: CleanupItem) {
        userEdited = true
        let key = Self.key(category, item)
        if selected.contains(key) { selected.remove(key) } else { selected.insert(key) }
    }

    /// nil = some items selected.
    func categoryState(_ category: CleanupCategory) -> Bool? {
        let count = category.items.filter { isSelected(category, $0) }.count
        if count == 0 { return false }
        return count == category.items.count ? true : nil
    }

    func setCategory(_ category: CleanupCategory, selected on: Bool) {
        userEdited = true
        for item in category.items where !(on && item.inUse) {
            let key = Self.key(category, item)
            if on { selected.insert(key) } else { selected.remove(key) }
        }
    }

    func selectedItems(in category: CleanupCategory) -> [CleanupItem] {
        category.items.filter { isSelected(category, $0) }
    }

    var selectedSize: Int64 {
        categories.reduce(0) { total, category in
            total + selectedItems(in: category).reduce(0) { $0 + ($1.size ?? 0) }
        }
    }

    var selectedCount: Int { categories.reduce(0) { $0 + selectedItems(in: $1).count } }

    var totalFound: Int64 { categories.reduce(0) { $0 + $1.totalSize } }

    /// Whether the clean will delete anything outright (vs. moving it to the Trash).
    var selectionIncludesPermanent: Bool {
        let preferPermanent = SettingsManager.shared.deleteCachesPermanently
        return categories.contains { category in
            !selectedItems(in: category).isEmpty && (category.alwaysPermanent || (preferPermanent && category.allowsPermanentDelete))
        }
    }

    // MARK: - Clean

    func clean() async {
        guard phase == .ready else { return }
        phase = .cleaning
        let wanted = selected
        // Re-check right before removing: an app or browser may have been opened since the scan.
        // Items that are now in use, or gone, are dropped; only what the user ticked is considered.
        let fresh = await CleanupEngine.scan(rules(), context: Self.makeContext())
        let selection = fresh.map { category in
            (category, category.items.filter { wanted.contains(Self.key(category, $0)) })
        }.filter { !$0.1.isEmpty }
        var result = await CleanupEngine.clean(selection, preferPermanent: SettingsManager.shared.deleteCachesPermanently)
        // Ticked items that disappeared from the fresh scan (e.g. a browser was opened, so its data is no longer offered).
        let stillOffered = selection.reduce(0) { $0 + $1.1.count }
        if wanted.count > stillOffered {
            result.failures.append(("\(wanted.count - stillOffered) item(s)", "no longer available, or their app was opened since the scan"))
        }
        if SettingsManager.shared.playSound { NSSound(named: "Glass")?.play() }
        // Rescan so the list reflects what's left; stay "scanning" so nothing else starts meanwhile.
        phase = .scanning
        userEdited = false
        selected = []
        await rescan()
        lastResult = result
        phase = .ready
    }

    func dismissResult() {
        lastResult = nil
    }
}
