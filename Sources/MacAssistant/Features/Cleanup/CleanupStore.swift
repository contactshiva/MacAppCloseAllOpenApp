import AppKit
import MacAssistantCore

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

    func scan() async {
        guard phase != .scanning, phase != .cleaning else { return }
        phase = .scanning
        lastResult = nil
        let found = await CleanupEngine.scan(rules(), context: Self.makeContext())
        categories = found
        selected = Set(found.flatMap { category in
            category.items.filter(\.selectedByDefault).map { Self.key(category, $0) }
        })
        lastScanDate = Date()
        phase = .ready
    }

    // MARK: - Selection

    func isSelected(_ category: CleanupCategory, _ item: CleanupItem) -> Bool {
        selected.contains(Self.key(category, item))
    }

    func toggle(_ category: CleanupCategory, _ item: CleanupItem) {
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
        for item in category.items {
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
        let selection = categories.map { ($0, selectedItems(in: $0)) }.filter { !$0.1.isEmpty }
        let result = await CleanupEngine.clean(selection, preferPermanent: SettingsManager.shared.deleteCachesPermanently)
        lastResult = result
        phase = .done
        if SettingsManager.shared.playSound { NSSound(named: "Glass")?.play() }
        // Re-scan so the list reflects what's left.
        let found = await CleanupEngine.scan(rules(), context: Self.makeContext())
        categories = found
        selected = []
        lastScanDate = Date()
    }

    func dismissResult() {
        lastResult = nil
        if phase == .done { phase = .ready }
    }
}
