import SwiftUI
import AppKit
import MacAssistantCore

@MainActor
final class MaintenanceStore: ObservableObject {
    static let shared = MaintenanceStore()

    let tasks = MaintenanceTasks.all().filter(\.isAvailable)
    @Published private(set) var running: Set<String> = []
    @Published private(set) var results: [String: MaintenanceResult] = [:]

    func run(_ task: MaintenanceTask) async {
        guard !running.contains(task.id) else { return }
        running.insert(task.id)
        let result = await MaintenanceTasks.run(task)
        results[task.id] = result
        running.remove(task.id)
    }

    func run(id: String) async {
        if let task = tasks.first(where: { $0.id == id }) { await run(task) }
    }
}

struct MaintenanceView: View {
    @StateObject private var store = MaintenanceStore.shared
    @State private var pending: MaintenanceTask?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Maintenance").font(.largeTitle.bold())
                    Text("Fixes for specific problems. macOS maintains itself, so run these only when you see the symptom described.")
                        .foregroundColor(.secondary)
                }

                ForEach(MaintenanceTask.Category.allCases, id: \.self) { category in
                    let tasks = store.tasks.filter { $0.category == category }
                    if !tasks.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(category.rawValue).font(.headline).foregroundColor(.secondary)
                            ForEach(tasks) { task in row(task) }
                        }
                    }
                }
            }
            .padding(24)
        }
        .confirmationDialog(pending.map { "Run “\($0.title)”?" } ?? "", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            Button("Run") {
                if let task = pending { Task { await store.run(task) } }
                pending = nil
            }
        } message: {
            if let task = pending {
                Text(task.effect + (task.requiresAdmin ? "\n\nmacOS will ask for your administrator password." : ""))
            }
        }
    }

    private func row(_ task: MaintenanceTask) -> some View {
        let isRunning = store.running.contains(task.id)
        let result = store.results[task.id]
        return HStack(alignment: .top, spacing: 14) {
            Image(systemName: task.symbol)
                .font(.system(size: 20))
                .foregroundColor(.accentColor)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(task.title).font(.system(size: 14, weight: .semibold))
                    if task.requiresAdmin {
                        Image(systemName: "lock.fill").font(.caption2).foregroundColor(.secondary)
                            .help("Asks for your administrator password")
                    }
                }
                Text("When: " + task.whenToUse).font(.callout).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let result = result {
                    Label(result.succeeded ? "Done \(result.date.formatted(date: .omitted, time: .shortened))" : "Didn't finish",
                          systemImage: result.succeeded ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .font(.caption)
                        .foregroundColor(result.succeeded ? .green : .orange)
                    if !result.output.isEmpty {
                        Text(String(result.output.suffix(400)))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.secondary)
                            .textSelection(.enabled)
                            .lineLimit(6)
                    }
                }
            }
            Spacer()
            if isRunning {
                ProgressView().controlSize(.small).frame(width: 60)
            } else {
                Button("Run") { pending = task }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.15)))
    }
}
