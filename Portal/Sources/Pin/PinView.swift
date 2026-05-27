import AppKit
import AVFoundation

/// Hosts an `AVSampleBufferDisplayLayer` that receives frames directly from `CaptureEngine`.
///
/// On hover it fades in a `PinOverlayView` (close button + click-through hint over a dim
/// layer). The overlay is suppressed while the pin is in click-through mode — there's no
/// hover to detect anyway, since `ignoresMouseEvents` is on.
final class PinView: NSView {
    /// Wired from `PinWindowController` so the overlay's ✕ button can close the pin.
    var onClose: (() -> Void)? {
        didSet { overlayView.onClose = onClose }
    }

    /// Wired from `PinWindowController`. When set, mouse events on the pin are
    /// translated and posted to the source application instead of being handled here.
    var forwarder: EventForwarder?

    private let displayLayer = AVSampleBufferDisplayLayer()
    private let overlayView = PinOverlayView()
    private var hoverTrackingArea: NSTrackingArea?
    private var isClickThroughActive = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        wantsLayer = true
        layer = CALayer()
        displayLayer.videoGravity = .resizeAspect
        displayLayer.frame = bounds
        displayLayer.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(displayLayer)

        overlayView.frame = bounds
        overlayView.autoresizingMask = [.width, .height]
        overlayView.alphaValue = 0
        overlayView.isHidden = true
        addSubview(overlayView)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = hoverTrackingArea {
            removeTrackingArea(area)
        }
        let options: NSTrackingArea.Options = [.activeAlways, .mouseEnteredAndExited, .inVisibleRect]
        let area = NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func layout() {
        super.layout()
        displayLayer.frame = bounds
    }

    override func mouseEntered(with event: NSEvent) {
        guard !isClickThroughActive else { return }
        showOverlay()
    }

    override func mouseExited(with event: NSEvent) {
        hideOverlay()
    }

    // MARK: - Mouse forwarding to source app
    //
    // Default behaviour: every mouse event on the pin gets translated and posted to
    // the source application via `EventForwarder`. Holding ⌘ during mouseDown
    // intercepts that and starts a window-drag instead, so the user can still move
    // the pin around without resorting to the menu.

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            window?.performDrag(with: event)
            return
        }
        forwarder?.forward(event)
    }

    override func mouseUp(with event: NSEvent) {
        forwarder?.forward(event)
    }

    override func mouseDragged(with event: NSEvent) {
        forwarder?.forward(event)
    }

    override func rightMouseDown(with event: NSEvent) {
        forwarder?.forward(event)
    }

    override func rightMouseUp(with event: NSEvent) {
        forwarder?.forward(event)
    }

    override func rightMouseDragged(with event: NSEvent) {
        forwarder?.forward(event)
    }

    override func scrollWheel(with event: NSEvent) {
        forwarder?.forward(event)
    }

    var sampleBufferRenderer: AVSampleBufferVideoRenderer {
        displayLayer.sampleBufferRenderer
    }

    /// Draws a thin accent border around the pin so the user can tell at a glance whether
    /// click-through is on (otherwise the only feedback is "my clicks vanished"). Also
    /// force-hides the hover overlay since `ignoresMouseEvents` prevents enter/exit events.
    func setClickThroughIndicator(_ enabled: Bool) {
        isClickThroughActive = enabled
        layer?.borderWidth = enabled ? 1.5 : 0
        layer?.borderColor = enabled
            ? NSColor.controlAccentColor.withAlphaComponent(0.7).cgColor
            : NSColor.clear.cgColor
        layer?.cornerRadius = enabled ? 3 : 0
        layer?.masksToBounds = enabled

        if enabled {
            hideOverlayImmediate()
        }
    }

    private func showOverlay() {
        overlayView.isHidden = false
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            overlayView.animator().alphaValue = 1
        }
    }

    private func hideOverlay() {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            overlayView.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self else { return }
            if self.overlayView.alphaValue == 0 {
                self.overlayView.isHidden = true
            }
        })
    }

    private func hideOverlayImmediate() {
        overlayView.alphaValue = 0
        overlayView.isHidden = true
    }
}
