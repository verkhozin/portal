import AppKit

/// Owns the lifecycle of one pin: its session, capture engine, and floating window.
@MainActor
final class PinWindowController: NSObject, NSWindowDelegate {
    let session: PinSession

    private let captureEngine = CaptureEngine()
    private var window: PinWindow?
    private var pinView: PinView?
    private var onClose: (() -> Void)?

    init(session: PinSession) {
        self.session = session
        super.init()
        captureEngine.delegate = self
    }

    func show(initialFrame: NSRect, fps: Int, onClose: @escaping () -> Void) {
        self.onClose = onClose

        let settings = SettingsStore.shared
        let window = PinWindow(contentRect: initialFrame)
        window.delegate = self
        window.title = session.sourceWindow.title ?? "Pin"
        window.level = settings.alwaysOnTop ? .floating : .normal
        window.alphaValue = CGFloat(settings.defaultOpacity)

        // Lock the pin's aspect ratio to the captured crop's aspect ratio. This keeps
        // the displayed video filling the view edge-to-edge (no letterboxing) so click
        // forwarding can map pin-local coords directly to source-window coords.
        let crop = session.cropRectInWindow
        if crop.width > 0 && crop.height > 0 {
            window.contentAspectRatio = NSSize(width: crop.width, height: crop.height)
        }

        let view = PinView(frame: NSRect(origin: .zero, size: initialFrame.size))
        view.autoresizingMask = [.width, .height]
        view.onClose = { [weak self] in
            self?.close()
        }
        view.forwarder = EventForwarder(
            sourceWindow: session.sourceWindow,
            cropRectInWindow: crop,
            pinView: view
        )
        window.contentView = view

        self.window = window
        self.pinView = view

        window.orderFrontRegardless()

        let renderer = view.sampleBufferRenderer
        Task { [captureEngine, session] in
            do {
                try await captureEngine.start(session: session, fps: fps, renderer: renderer)
            } catch {
                Log.debug("CaptureEngine.start failed: \(error)")
            }
        }
    }

    func close() {
        Task { [captureEngine] in await captureEngine.stop() }
        window?.close()
        window = nil
        pinView = nil
    }

    func setClickThrough(_ enabled: Bool) {
        let before = window?.ignoresMouseEvents ?? false
        window?.ignoresMouseEvents = enabled
        let after = window?.ignoresMouseEvents ?? false
        Log.debug("PinWindowController.setClickThrough(\(enabled)) window=\(window != nil) ignoresMouseEvents \(before) -> \(after)")
        pinView?.setClickThroughIndicator(enabled)
    }

    func setAlwaysOnTop(_ enabled: Bool) {
        window?.level = enabled ? .floating : .normal
    }

    func setOpacity(_ value: Double) {
        window?.alphaValue = CGFloat(value)
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.captureEngine.stop()
            self.pinView = nil
            self.window = nil
            self.onClose?()
            self.onClose = nil
        }
    }
}

extension PinWindowController: CaptureEngineDelegate {
    nonisolated func captureEngine(_ engine: CaptureEngine, didFailWith error: Error) {
        Task { @MainActor in
            Log.debug("capture failed: \(error.localizedDescription)")
        }
    }

    nonisolated func captureEngineDidDetectStall(_ engine: CaptureEngine) {
        Task { @MainActor in
            Log.debug("restarting stalled capture stream")
            await engine.restart()
        }
    }
}
