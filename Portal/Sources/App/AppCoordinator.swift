import AppKit
import Combine
import ScreenCaptureKit

@MainActor
final class AppCoordinator {
    /// Modifier the user holds to temporarily disengage click-through (pins catch the
    /// mouse again until the key is released).
    private static let disengageModifier: NSEvent.ModifierFlags = .option

    private let statusBar = StatusBarController()
    private let hotkeys = HotkeyManager()
    private let permissions = PermissionsManager()

    private var onboarding: OnboardingWindowController?
    private var regionSelector: RegionSelectorWindowController?
    private var activePins: [UUID: PinWindowController] = [:]
    private var isSelecting = false

    private var modifierPollingTimer: Timer?
    private var disengageHeld = false
    private var settingsCancellables: Set<AnyCancellable> = []

    func start() {
        statusBar.delegate = self
        statusBar.install()

        if SettingsStore.shared.hasCompletedOnboarding {
            installHotkeys()
        } else {
            showOnboarding()
        }

        observeSettings()
        syncClickThroughInfrastructure()
    }

    func stop() {
        hotkeys.unregisterAll()
        statusBar.uninstall()
        removeFlagsMonitors()
        settingsCancellables.removeAll()
        for controller in activePins.values {
            controller.close()
        }
        activePins.removeAll()
    }

    // MARK: - Settings → live pins

    /// Pushes the user's preference changes (opacity, always-on-top) to every active pin
    /// in real time so a slider drag is reflected immediately, not only on the next pin.
    private func observeSettings() {
        let store = SettingsStore.shared

        store.$defaultOpacity
            .dropFirst()
            .sink { [weak self] value in
                guard let self else { return }
                for controller in self.activePins.values {
                    controller.setOpacity(value)
                }
            }
            .store(in: &settingsCancellables)

        store.$alwaysOnTop
            .dropFirst()
            .sink { [weak self] enabled in
                guard let self else { return }
                for controller in self.activePins.values {
                    controller.setAlwaysOnTop(enabled)
                }
            }
            .store(in: &settingsCancellables)
    }

    // MARK: - Onboarding

    private func showOnboarding() {
        let controller = OnboardingWindowController(permissions: permissions) { [weak self] in
            guard let self else { return }
            SettingsStore.shared.hasCompletedOnboarding = true
            self.onboarding = nil
            self.installHotkeys()
        }
        onboarding = controller
        controller.show()
    }

    // MARK: - Hotkeys

    private func installHotkeys() {
        hotkeys.registerPinRegion { [weak self] in
            self?.startRegionSelection()
        }
        hotkeys.registerToggleClickThrough { [weak self] in
            self?.toggleClickThrough()
        }
    }

    // MARK: - Click-through

    fileprivate func toggleClickThrough() {
        let next = !SettingsStore.shared.pinsClickThrough
        Log.debug("toggleClickThrough \(SettingsStore.shared.pinsClickThrough) -> \(next)")
        setClickThrough(next)
    }

    private func setClickThrough(_ enabled: Bool) {
        SettingsStore.shared.pinsClickThrough = enabled
        syncClickThroughInfrastructure()
    }

    /// Reconciles all click-through derived state (status-bar checkmark, flags-monitor
    /// installation, pin window state) with the persisted preference + currently held
    /// modifier. Called on app launch, on every toggle, and when a new pin is created.
    private func syncClickThroughInfrastructure() {
        let enabled = SettingsStore.shared.pinsClickThrough
        statusBar.setClickThroughChecked(enabled)
        updateFlagsMonitorState()
        applyEffectiveClickThrough()
    }

    /// Install the modifier poller as long as at least one pin exists. ⌥ toggles
    /// click-through in both directions (engages from default mode, disengages from
    /// sticky mode), so we need to track the modifier whenever any pin is on screen.
    private func updateFlagsMonitorState() {
        let needed = !activePins.isEmpty
        if needed && modifierPollingTimer == nil {
            installFlagsMonitors()
            disengageHeld = NSEvent.modifierFlags.contains(Self.disengageModifier)
        } else if !needed && modifierPollingTimer != nil {
            removeFlagsMonitors()
            disengageHeld = false
        }
    }

    private func applyEffectiveClickThrough() {
        // ⌥ flips the persisted preference: holding it engages click-through from default
        // mode, and disengages it while sticky-on. Pure XOR.
        let effective = SettingsStore.shared.pinsClickThrough != disengageHeld
        Log.debug("applyEffectiveClickThrough sticky=\(SettingsStore.shared.pinsClickThrough) held=\(disengageHeld) effective=\(effective) pins=\(activePins.count)")
        for controller in activePins.values {
            controller.setClickThrough(effective)
        }
    }

    private func installFlagsMonitors() {
        guard modifierPollingTimer == nil else { return }

        // Why polling instead of NSEvent.addGlobalMonitorForEvents:
        //   `addGlobalMonitorForEvents` for `.flagsChanged` requires Accessibility access
        //   to receive key events while another app is frontmost — which is exactly when
        //   ⌥-hold needs to register. AX is also brittle across ad-hoc rebuilds (binary
        //   hash changes invalidate the trust entry).
        //   `NSEvent.modifierFlags` (class property) reads the current modifier state from
        //   the system synchronously, no permission required. 20 Hz polling is well below
        //   human perception (~50ms) and costs tens of microseconds per tick.
        // 60 Hz keeps worst-case latency under 17ms — below the threshold where a fast
        // ⌥-press → click sequence would race the timer.
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkModifierState()
            }
        }
        // .common so the timer keeps firing during menu/scroll tracking too.
        RunLoop.main.add(timer, forMode: .common)
        modifierPollingTimer = timer
    }

    private func removeFlagsMonitors() {
        modifierPollingTimer?.invalidate()
        modifierPollingTimer = nil
    }

    private func checkModifierState() {
        let isHeld = NSEvent.modifierFlags.contains(Self.disengageModifier)
        guard isHeld != disengageHeld else { return }
        disengageHeld = isHeld
        applyEffectiveClickThrough()
    }

    // MARK: - Region selection → new pin

    fileprivate func startRegionSelection() {
        guard !isSelecting else { return }
        isSelecting = true

        Task { @MainActor in
            defer { isSelecting = false }

            let selector = RegionSelectorWindowController()
            regionSelector = selector
            let selection = await selector.selectRegion()
            regionSelector = nil

            guard let selection else { return }

            let cropInWindow = CGRect(
                x: selection.screenRect.origin.x - selection.sourceWindow.frame.origin.x,
                y: selection.screenRect.origin.y - selection.sourceWindow.frame.origin.y,
                width: selection.screenRect.width,
                height: selection.screenRect.height
            )

            let session = PinSession(
                sourceWindow: selection.sourceWindow,
                cropRectInWindow: cropInWindow
            )

            let initialFrame = nsScreenFrame(forCGRect: selection.screenRect)
            let controller = PinWindowController(session: session)
            controller.show(
                initialFrame: initialFrame,
                fps: SettingsStore.shared.defaultFPS
            ) { [weak self] in
                guard let self else { return }
                self.activePins.removeValue(forKey: session.id)
                self.updateFlagsMonitorState()
            }
            activePins[session.id] = controller
            updateFlagsMonitorState()
            applyEffectiveClickThrough()
        }
    }

    fileprivate func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        if #available(macOS 14, *) {
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        } else {
            NSApp.sendAction(Selector(("showPreferencesWindow:")), to: nil, from: nil)
        }
    }

    /// Convert a global CG screen rect (top-left origin) to an NSWindow frame
    /// (bottom-left origin), so the pin window appears exactly over the selected region.
    private func nsScreenFrame(forCGRect cgRect: CGRect) -> NSRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return NSRect(
            x: cgRect.origin.x,
            y: primaryHeight - cgRect.origin.y - cgRect.height,
            width: cgRect.width,
            height: cgRect.height
        )
    }
}

extension AppCoordinator: StatusBarControllerDelegate {
    func statusBarDidRequestPin() {
        startRegionSelection()
    }

    func statusBarDidRequestToggleClickThrough() {
        toggleClickThrough()
    }

    func statusBarDidRequestSettings() {
        openSettings()
    }

    func statusBarDidRequestQuit() {
        NSApp.terminate(nil)
    }
}
