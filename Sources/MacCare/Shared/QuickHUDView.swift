import SwiftUI
import AppKit

public struct QuickHUDView: View {
    let message: String
    let iconName: String

    public var body: some View {
        VStack(spacing: 14) {
            Image(systemName: iconName)
                .font(.system(size: 44, weight: .semibold))
                .foregroundColor(iconColor)
                .shadow(color: iconColor.opacity(0.4), radius: 8, x: 0, y: 2)

            Text(message)
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .frame(minWidth: 200, minHeight: 140)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color(white: 0.1, opacity: 0.85))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.white.opacity(0.15), lineWidth: 1)
                )
        )
        .shadow(color: Color.black.opacity(0.35), radius: 24, x: 0, y: 12)
    }

    private var iconColor: Color {
        if iconName.contains("check") {
            return Color.green
        } else if iconName.contains("exclamation") {
            return Color.orange
        } else if iconName.contains("counterclockwise") {
            return Color.blue
        } else {
            return Color(red: 1.0, green: 0.35, blue: 0.3)
        }
    }
}

public final class HUDController {
    public static let shared = HUDController()

    private var hudWindow: NSPanel?
    private var hideTimer: Timer?

    private init() {}

    public func show(message: String, icon: String, duration: TimeInterval = 1.6) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.hideTimer?.invalidate()

            let contentView = QuickHUDView(message: message, iconName: icon)
            let hosting = NSHostingView(rootView: contentView)

            if self.hudWindow == nil {
                let panel = NSPanel(
                    contentRect: NSRect(x: 0, y: 0, width: 220, height: 150),
                    styleMask: [.borderless, .nonactivatingPanel],
                    backing: .buffered,
                    defer: false
                )
                panel.level = .floating
                panel.isOpaque = false
                panel.backgroundColor = .clear
                panel.hasShadow = false
                panel.ignoresMouseEvents = true
                panel.collectionBehavior = [.canJoinAllSpaces, .stationary]
                self.hudWindow = panel
            }

            guard let window = self.hudWindow else { return }
            window.contentView = hosting

            if let screen = NSScreen.main {
                let screenRect = screen.visibleFrame
                let windowRect = window.frame
                let x = screenRect.origin.x + (screenRect.width - windowRect.width) / 2
                let y = screenRect.origin.y + (screenRect.height - windowRect.height) / 2 - 40
                window.setFrameOrigin(NSPoint(x: x, y: y))
            }

            window.alphaValue = 0.0
            window.orderFrontRegardless()

            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                window.animator().alphaValue = 1.0
            }

            self.hideTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
                guard let window = self?.hudWindow else { return }
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.3
                    window.animator().alphaValue = 0.0
                }, completionHandler: {
                    window.orderOut(nil)
                })
            }
        }
    }
}
