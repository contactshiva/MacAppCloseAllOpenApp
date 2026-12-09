import SwiftUI
import AppKit
import MacCareCore

struct AutomationSettingsView: View {
    @ObservedObject private var settings = SettingsManager.shared
    @State private var launchAtLogin = AutomationController.shared.launchAtLogin
    @State private var needsApproval = AutomationController.shared.launchAtLoginNeedsApproval
    @State private var editingProfile: QuitProfile?
    @State private var copied: String?

    static let links: [(String, String)] = [
        ("maccare://quit-all", "Quit all apps (asks first unless allowed below)"),
        ("maccare://quit-all?profile=Coding", "Quit all except a profile's apps"),
        ("maccare://undo", "Reopen the apps closed last time"),
        ("maccare://smart-scan", "Open the Dashboard and run Smart Scan"),
        ("maccare://keep-awake?minutes=60", "Keep the Mac awake for an hour"),
        ("maccare://keep-awake?off", "Turn Keep Awake off"),
        ("maccare://maintenance/quickLook", "Run a maintenance task (no-password tasks only)"),
        ("maccare://open/cleanup", "Open a section (dashboard, cleanup, developer, updates…)")
    ]

    var body: some View {
        Form {
            Section(header: Text("Background").font(.headline)) {
                Toggle("Open Noteskart MacCare at login (menu bar only)", isOn: Binding(get: { launchAtLogin }, set: { on in
                    AutomationController.shared.launchAtLogin = on
                    launchAtLogin = AutomationController.shared.launchAtLogin
                    needsApproval = AutomationController.shared.launchAtLoginNeedsApproval
                }))
                if needsApproval {
                    HStack {
                        Text("Allow MacCare in Login Items to finish turning this on.").font(.caption).foregroundColor(.orange)
                        Button("Open Login Items") { NSWorkspace.shared.open(Permissions.loginItemsSettingsURL) }.buttonStyle(.link)
                    }
                }
                Toggle("Weekly Smart Scan with a notification when 500 MB+ can be cleaned", isOn: $settings.weeklyScan)
                    .help("Read-only: the scan never removes anything")
                Toggle("Warn me when free space is low", isOn: $settings.lowDiskAlert)
                Stepper("Warn below \(settings.lowDiskPercent)% free", value: $settings.lowDiskPercent, in: 5...30)
                    .disabled(!settings.lowDiskAlert)
                Text("Background checks run while MacCare is open in the menu bar.")
                    .font(.caption).foregroundColor(.secondary)
            }

            Section(header: Text("Quit-All profiles").font(.headline)) {
                Text("A profile keeps extra apps open when you quit all, e.g. “Coding” keeps Xcode and Terminal.")
                    .font(.caption).foregroundColor(.secondary)
                ForEach(settings.quitProfiles) { profile in
                    HStack {
                        Image(systemName: "person.crop.rectangle.stack")
                        VStack(alignment: .leading) {
                            Text(profile.name).font(.system(size: 13, weight: .medium))
                            Text(profile.keepBundleIDs.map(appName).joined(separator: ", "))
                                .font(.caption).foregroundColor(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Button("Edit") { editingProfile = profile }
                        Button(role: .destructive) {
                            settings.quitProfiles.removeAll { $0.name == profile.name }
                        } label: { Image(systemName: "trash") }
                    }
                }
                Button("New Profile…") { editingProfile = QuitProfile(name: "", keepBundleIDs: []) }
            }

            Section(header: Text("Links for Shortcuts, Raycast and Alfred").font(.headline)) {
                Toggle("Allow links to quit apps and run maintenance without asking", isOn: $settings.allowURLQuit)
                    .help("Off: a confirmation appears, so a web page can't quit your apps or restart Finder by opening a link.")
                ForEach(Self.links, id: \.0) { link, help in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(link).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                                .lineLimit(1)
                            Text(help).font(.caption).foregroundColor(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Button(copied == link ? "Copied" : "Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(link, forType: .string)
                            copied = link
                        }
                        .controlSize(.small)
                    }
                }
                Text("In Shortcuts use the “Open URLs” action with one of these links.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
        .sheet(item: $editingProfile) { profile in
            ProfileEditor(profile: profile) { updated in
                var list = settings.quitProfiles.filter { $0.name != profile.name && $0.name != updated.name }
                list.append(updated)
                settings.quitProfiles = list.sorted { $0.name < $1.name }
                editingProfile = nil
            } onCancel: { editingProfile = nil }
        }
    }

    private func appName(_ id: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return id
    }
}

private struct ProfileEditor: View {
    @State var profile: QuitProfile
    let onSave: (QuitProfile) -> Void
    let onCancel: () -> Void

    /// Running apps plus anything already in the profile.
    private var candidates: [(id: String, name: String)] {
        var seen = Set<String>()
        var list: [(String, String)] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if let id = app.bundleIdentifier, seen.insert(id).inserted { list.append((id, app.localizedName ?? id)) }
        }
        for id in profile.keepBundleIDs where seen.insert(id).inserted { list.append((id, id)) }
        return list.sorted { $0.1.localizedCaseInsensitiveCompare($1.1) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(profile.name.isEmpty ? "New Quit-All Profile" : "Edit “\(profile.name)”").font(.headline)
            TextField("Profile name (e.g. Coding)", text: $profile.name)
                .textFieldStyle(.roundedBorder)
            Text("Keep these apps open:").font(.callout)
            List(candidates, id: \.id) { candidate in
                Toggle(candidate.name, isOn: Binding(get: { profile.keepBundleIDs.contains(candidate.id) }, set: { on in
                    if on { profile.keepBundleIDs.append(candidate.id) } else { profile.keepBundleIDs.removeAll { $0 == candidate.id } }
                }))
                .toggleStyle(.checkbox)
            }
            .frame(height: 240)
            Text("Open the apps you want to choose before editing — only running apps are listed.")
                .font(.caption).foregroundColor(.secondary)
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Save") {
                    profile.name = profile.name.trimmingCharacters(in: .whitespaces)
                    onSave(profile)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(profile.name.trimmingCharacters(in: .whitespaces).isEmpty || profile.keepBundleIDs.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
