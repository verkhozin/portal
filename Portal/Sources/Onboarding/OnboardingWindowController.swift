import AppKit
import SwiftUI

@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private let permissions: PermissionsManager
    private let onComplete: () -> Void
    private var window: NSWindow?

    init(permissions: PermissionsManager, onComplete: @escaping () -> Void) {
        self.permissions = permissions
        self.onComplete = onComplete
    }

    func show() {
        let view = OnboardingView(
            permissions: permissions,
            onFinish: { [weak self] in
                self?.finish()
            }
        )

        let hosting = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hosting)
        window.title = "Welcome to Portal"
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.setContentSize(NSSize(width: 560, height: 440))
        window.center()
        window.delegate = self
        window.isReleasedWhenClosed = false
        self.window = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func finish() {
        window?.close()
        window = nil
        onComplete()
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        Task { @MainActor [weak self] in
            guard let self, self.window != nil else { return }
            self.window = nil
            self.onComplete()
        }
    }
}
