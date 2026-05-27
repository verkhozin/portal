import AppKit

@MainActor
protocol StatusBarControllerDelegate: AnyObject {
    func statusBarDidRequestPin()
    func statusBarDidRequestToggleClickThrough()
    func statusBarDidRequestSettings()
    func statusBarDidRequestQuit()
}

@MainActor
final class StatusBarController: NSObject {
    weak var delegate: StatusBarControllerDelegate?

    private var statusItem: NSStatusItem?
    private var clickThroughItem: NSMenuItem?

    func install() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let image = NSImage(
                systemSymbolName: "pin.fill",
                accessibilityDescription: "Portal"
            )
            image?.isTemplate = true
            button.image = image
        }
        item.menu = buildMenu()
        statusItem = item
    }

    func uninstall() {
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        statusItem = nil
        clickThroughItem = nil
    }

    func setClickThroughChecked(_ checked: Bool) {
        clickThroughItem?.state = checked ? .on : .off
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()

        let pinItem = NSMenuItem(
            title: "Pin a region…",
            action: #selector(handlePin),
            keyEquivalent: "p"
        )
        pinItem.keyEquivalentModifierMask = [.command, .shift]
        pinItem.target = self
        menu.addItem(pinItem)

        let clickThroughItem = NSMenuItem(
            title: "Click-through pins",
            action: #selector(handleToggleClickThrough),
            keyEquivalent: "c"
        )
        clickThroughItem.keyEquivalentModifierMask = [.command, .shift]
        clickThroughItem.target = self
        clickThroughItem.state = .off
        menu.addItem(clickThroughItem)
        self.clickThroughItem = clickThroughItem

        menu.addItem(NSMenuItem.separator())

        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(handleSettings),
            keyEquivalent: ","
        )
        settingsItem.keyEquivalentModifierMask = [.command]
        settingsItem.target = self
        menu.addItem(settingsItem)

        let aboutItem = NSMenuItem(
            title: "About Portal",
            action: #selector(handleAbout),
            keyEquivalent: ""
        )
        aboutItem.target = self
        menu.addItem(aboutItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(
            title: "Quit Portal",
            action: #selector(handleQuit),
            keyEquivalent: "q"
        )
        quitItem.keyEquivalentModifierMask = [.command]
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    @objc private func handlePin() { delegate?.statusBarDidRequestPin() }
    @objc private func handleToggleClickThrough() { delegate?.statusBarDidRequestToggleClickThrough() }
    @objc private func handleSettings() { delegate?.statusBarDidRequestSettings() }
    @objc private func handleAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
    }
    @objc private func handleQuit() { delegate?.statusBarDidRequestQuit() }
}
