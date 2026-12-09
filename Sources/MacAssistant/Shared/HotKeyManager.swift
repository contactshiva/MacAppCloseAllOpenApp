import AppKit
import Carbon.HIToolbox
import Combine
import MacAssistantCore

/// Optional global shortcut ⌃⌥⌘Q for Quit All. Registered only while the setting is on.
final class HotKeyManager {
    static let shared = HotKeyManager()

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var cancellable: AnyCancellable?

    static let displayString = "⌃⌥⌘Q"

    func start() {
        cancellable = SettingsManager.shared.$quitAllHotKeyEnabled
            .removeDuplicates()
            .sink { [weak self] enabled in
                enabled ? self?.register() : self?.unregister()
            }
    }

    private func register() {
        guard hotKeyRef == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async {
                AppManager.shared.refreshApps()
                if AppManager.shared.closableRegularApps.isEmpty {
                    HUDController.shared.show(message: "All applications already closed!", icon: "checkmark.circle.fill")
                } else {
                    AppManager.shared.quitAll()
                }
            }
            return noErr
        }, 1, &eventType, nil, &handlerRef)

        let id = EventHotKeyID(signature: OSType(0x4D41_5141), id: 1) // 'MAQA'
        let modifiers = UInt32(cmdKey | optionKey | controlKey)
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_Q), modifiers, id, GetApplicationEventTarget(), 0, &hotKeyRef)
        if status != noErr {
            OperationLog.shared.record("hotkey-failed", "RegisterEventHotKey returned \(status)")
        }
    }

    private func unregister() {
        if let ref = hotKeyRef { UnregisterEventHotKey(ref) }
        if let handler = handlerRef { RemoveEventHandler(handler) }
        hotKeyRef = nil
        handlerRef = nil
    }
}
