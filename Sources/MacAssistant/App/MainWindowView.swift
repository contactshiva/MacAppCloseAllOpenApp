import SwiftUI
import MacAssistantCore

/// Every module in the sidebar. Order = sidebar order.
enum AppSection: String, CaseIterable, Identifiable {
    case dashboard, quitApps, cleanup, developer, spaceLens, duplicates, uninstaller, startup
    case performance, maintenance, updates, privacy, security, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .quitApps: return "Quit Apps"
        case .cleanup: return "System Junk"
        case .developer: return "Developer Cleanup"
        case .spaceLens: return "Space Lens"
        case .duplicates: return "Duplicates"
        case .updates: return "Updates"
        case .uninstaller: return "Uninstaller"
        case .startup: return "Startup Items"
        case .performance: return "Performance"
        case .maintenance: return "Maintenance"
        case .privacy: return "Privacy"
        case .security: return "Security Checkup"
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.67percent"
        case .quitApps: return "xmark.circle"
        case .cleanup: return "trash"
        case .developer: return "hammer"
        case .spaceLens: return "circle.circle"
        case .duplicates: return "doc.on.doc"
        case .updates: return "arrow.down.app"
        case .uninstaller: return "app.badge.checkmark"
        case .startup: return "power"
        case .performance: return "memorychip"
        case .maintenance: return "wrench.and.screwdriver"
        case .privacy: return "hand.raised"
        case .security: return "lock.shield"
        case .settings: return "gearshape"
        }
    }

    var group: String {
        switch self {
        case .dashboard, .quitApps: return "Overview"
        case .cleanup, .developer, .spaceLens, .duplicates, .uninstaller: return "Clean Up"
        case .startup, .performance, .maintenance, .updates: return "Speed & Care"
        case .privacy, .security: return "Protect"
        case .settings: return "App"
        }
    }

    /// Short description used on placeholder screens for modules that ship in later phases.
    var plannedSummary: (phase: String, bullets: [String])? {
        switch self {
        case .cleanup:
            return ("v2.0", ["User caches, logs and old crash reports", "Old Downloads and leftover installers (.dmg / .pkg)", "Mail attachments, iOS backups and .ipsw files", "Browser caches", "Preview first, then move to Trash"])
        case .developer:
            return ("v2.0", ["Xcode DerivedData, Archives, iOS DeviceSupport", "Unused simulators and runtimes", "Stale node_modules, build, .dart_tool, target folders", "npm / yarn / pnpm / pip / Gradle / CocoaPods / Cargo / Homebrew caches", "Docker build cache and dangling images"])
        case .spaceLens:
            return ("v2.0", ["Interactive map of what fills your disk", "Large & old files finder", "Reveal in Finder or move to Trash"])
        case .uninstaller:
            return ("v2.0", ["Remove apps together with their leftover files", "Find leftovers of apps you already deleted", "Reset a misbehaving app without reinstalling"])
        case .startup:
            return ("v2.0", ["Login items and background LaunchAgents", "Disable agents you don't need", "Flag agents left behind by deleted apps"])
        case .performance:
            return ("v2.1", ["Memory pressure and swap", "Top processes by memory and CPU", "Battery health and cycle count", "Keep Awake"])
        case .maintenance:
            return ("v2.1", ["Flush DNS cache", "Reindex Spotlight", "Rebuild Open With menu (LaunchServices)", "Clear font & QuickLook caches", "Thin Time Machine local snapshots"])
        case .privacy:
            return ("v2.1", ["Clear browser history and cookies", "Clear recent items", "Review camera / microphone / screen recording access"])
        case .security:
            return ("v2.1", ["FileVault, Firewall, SIP, Gatekeeper status", "XProtect version and pending macOS updates", "One-click links to fix each item"])
        default:
            return nil
        }
    }
}

final class NavigationModel: ObservableObject {
    static let shared = NavigationModel()
    @Published var selection: AppSection? = .dashboard
}

struct MainWindowView: View {
    @ObservedObject var navigation = NavigationModel.shared

    private var groups: [(String, [AppSection])] {
        var result: [(String, [AppSection])] = []
        for section in AppSection.allCases {
            if let index = result.firstIndex(where: { $0.0 == section.group }) {
                result[index].1.append(section)
            } else {
                result.append((section.group, [section]))
            }
        }
        return result
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $navigation.selection) {
                ForEach(groups, id: \.0) { group in
                    Section(group.0) {
                        ForEach(group.1) { section in
                            Label(section.title, systemImage: section.symbol)
                                .tag(section)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
        } detail: {
            detailView(for: navigation.selection ?? .dashboard)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 860, minHeight: 560)
    }

    @ViewBuilder
    private func detailView(for section: AppSection) -> some View {
        switch section {
        case .dashboard: DashboardView()
        case .quitApps: QuitAppsView()
        case .cleanup: SystemJunkView()
        case .developer: DeveloperCleanupView()
        case .spaceLens: SpaceLensView()
        case .uninstaller: UninstallerView()
        case .startup: StartupItemsView()
        case .performance: PerformanceView()
        case .maintenance: MaintenanceView()
        case .privacy: PrivacyView()
        case .security: SecurityView()
        case .updates: UpdatesView()
        case .duplicates: DuplicatesView()
        case .settings: SettingsView()
        default: ComingSoonView(section: section)
        }
    }
}

struct ComingSoonView: View {
    let section: AppSection

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: section.symbol)
                .font(.system(size: 46, weight: .light))
                .foregroundColor(.accentColor)

            Text(section.title)
                .font(.largeTitle.bold())

            if let plan = section.plannedSummary {
                Text("Coming in \(plan.phase)")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.accentColor.opacity(0.15)))

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(plan.bullets, id: \.self) { bullet in
                        Label(bullet, systemImage: "checkmark.circle")
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(40)
    }
}
