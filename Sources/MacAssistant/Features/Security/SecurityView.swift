import SwiftUI
import AppKit
import MacAssistantCore

@MainActor
final class SecurityStore: ObservableObject {
    static let shared = SecurityStore()

    @Published private(set) var checks: [SecurityCheck] = []
    @Published private(set) var loading = false
    @Published private(set) var updates: [String]?
    @Published private(set) var checkingUpdates = false

    var issueCount: Int { checks.filter { $0.status == .bad || $0.status == .warning }.count }

    func load() async {
        loading = true
        checks = await SecurityChecks.runAll()
        loading = false
    }

    func checkUpdates() async {
        checkingUpdates = true
        updates = await SecurityChecks.pendingUpdates() ?? []
        checkingUpdates = false
    }
}

struct SecurityView: View {
    @StateObject private var store = SecurityStore.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Security Checkup").font(.largeTitle.bold())
                        Text("A read-only look at the protections built into macOS. Mac Assistant never changes these settings for you.")
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button { Task { await store.load() } } label: { Label("Check Again", systemImage: "arrow.clockwise") }
                        .disabled(store.loading)
                }

                if !store.checks.isEmpty {
                    summary
                }

                if store.loading && store.checks.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                }

                ForEach(store.checks.sorted { $0.status < $1.status }) { check in
                    row(check)
                }

                updatesCard
            }
            .padding(24)
        }
        .task { if store.checks.isEmpty { await store.load() } }
    }

    private var summary: some View {
        let issues = store.issueCount
        return Label(issues == 0 ? "All built-in protections are on." : "\(issues) protection\(issues == 1 ? " needs" : "s need") your attention.",
                     systemImage: issues == 0 ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
            .font(.title3.weight(.semibold))
            .foregroundColor(issues == 0 ? .green : .orange)
    }

    private func row(_ check: SecurityCheck) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol(check.status))
                .font(.system(size: 22))
                .foregroundColor(color(check.status))
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 4) {
                Text(check.title).font(.system(size: 14, weight: .semibold))
                Text(check.detail).font(.callout)
                if check.status != .good {
                    Text(check.advice).font(.caption).foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            Spacer()
            if check.status != .good, let url = check.settingsURL {
                Button("Open Settings") { NSWorkspace.shared.open(url) }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(color(check.status).opacity(check.status == .good ? 0.15 : 0.4)))
    }

    private var updatesCard: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "arrow.down.app")
                .font(.system(size: 22))
                .foregroundColor(.accentColor)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 4) {
                Text("macOS updates").font(.system(size: 14, weight: .semibold))
                if let updates = store.updates {
                    if updates.isEmpty {
                        Text("Your Mac is up to date.").font(.callout)
                    } else {
                        Text("\(updates.count) update\(updates.count == 1 ? "" : "s") available:").font(.callout)
                        ForEach(updates, id: \.self) { Text("• " + $0).font(.caption) }
                    }
                } else {
                    Text("Asks Apple's servers for pending updates (takes up to a minute).").font(.callout).foregroundColor(.secondary)
                }
            }
            Spacer()
            if store.checkingUpdates {
                ProgressView().controlSize(.small)
            } else if let updates = store.updates, !updates.isEmpty {
                Button("Open Software Update") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Software-Update-Settings.extension")!)
                }
            } else {
                Button("Check for Updates") { Task { await store.checkUpdates() } }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.15)))
    }

    private func symbol(_ status: SecurityCheck.Status) -> String {
        switch status {
        case .good: return "checkmark.shield.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .bad: return "xmark.shield.fill"
        case .unknown: return "questionmark.circle"
        }
    }

    private func color(_ status: SecurityCheck.Status) -> Color {
        switch status {
        case .good: return .green
        case .warning: return .orange
        case .bad: return .red
        case .unknown: return .secondary
        }
    }
}
