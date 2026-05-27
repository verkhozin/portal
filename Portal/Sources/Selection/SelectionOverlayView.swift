import AppKit

/// Full-screen view that captures a drag-rectangle from the user.
///
/// Coordinates returned via `onComplete` are in this view's local space (bottom-left origin,
/// matching the overlay window). The caller converts to global CG screen coordinates.
///
/// Two interactions are supported:
///   - **Drag**: a region inside one window — the original behaviour.
///   - **Click**: pin the entire window under the cursor. While idle, the window the
///     cursor is over is highlighted so the user can preview what a click would grab.
final class SelectionOverlayView: NSView {
    var onComplete: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?

    /// Given a point in this view's coordinate space, returns the frame (also in view coords)
    /// of the topmost capturable window under that point, or nil if the point is over the
    /// desktop / a non-capturable surface. Drives both the hover highlight and the
    /// click-to-pin-window resolution.
    var windowFrameProvider: ((CGPoint) -> CGRect?)?

    private var startPoint: CGPoint?
    private var currentRect: CGRect?
    private var didDrag = false
    private var hoverWindowRect: CGRect?
    private var trackingArea: NSTrackingArea?
    private let dragThreshold: CGFloat = 4
    private let hintText = "Click a window to pin it · drag to select a region · Esc to cancel"

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
    }

    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        // Drag in progress takes precedence over hover preview.
        guard startPoint == nil else { return }
        let pt = convert(event.locationInWindow, from: nil)
        updateHover(at: pt)
    }

    override func mouseExited(with event: NSEvent) {
        if hoverWindowRect != nil {
            hoverWindowRect = nil
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        startPoint = pt
        currentRect = nil
        didDrag = false
        // Hide hover preview while the user might be dragging — we'll fall back to the
        // window-pick path on mouseUp if it turns out to be a click.
        hoverWindowRect = nil
        Log.debug("overlay.mouseDown at \(pt)")
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = startPoint else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let rect = CGRect(
            x: min(start.x, pt.x),
            y: min(start.y, pt.y),
            width: abs(pt.x - start.x),
            height: abs(pt.y - start.y)
        )
        if rect.width > dragThreshold || rect.height > dragThreshold {
            didDrag = true
        }
        currentRect = rect
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let upPoint = convert(event.locationInWindow, from: nil)
        let dragged = didDrag
        let dragRect = currentRect

        defer {
            startPoint = nil
            currentRect = nil
            didDrag = false
            needsDisplay = true
        }

        if dragged, let rect = dragRect, rect.width > dragThreshold, rect.height > dragThreshold {
            Log.debug("overlay.mouseUp COMPLETE drag rect=\(rect)")
            onComplete?(rect)
            return
        }

        // No real drag → treat as a click and pin the entire window under the release point.
        if let windowRect = windowFrameProvider?(upPoint) {
            Log.debug("overlay.mouseUp COMPLETE window rect=\(windowRect)")
            onComplete?(windowRect)
        } else {
            Log.debug("overlay.mouseUp CANCEL — no window under cursor")
            onCancel?()
        }
    }

    override func keyDown(with event: NSEvent) {
        Log.debug("overlay.keyDown keyCode=\(event.keyCode)")
        if event.keyCode == 53 {  // Escape
            onCancel?()
        } else {
            super.keyDown(with: event)
        }
    }

    private func updateHover(at point: CGPoint) {
        let newRect = windowFrameProvider?(point)
        if newRect != hoverWindowRect {
            hoverWindowRect = newRect
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        // Dim the entire screen, then punch a hole for whatever the user is about to grab —
        // either the in-progress drag rectangle or the window currently under the cursor.
        let dimColor = NSColor.black.withAlphaComponent(0.35)
        dimColor.setFill()

        let cutoutRect = currentRect ?? hoverWindowRect

        let mask = NSBezierPath(rect: bounds)
        mask.windingRule = .evenOdd
        if let rect = cutoutRect {
            mask.append(NSBezierPath(rect: rect))
        }
        mask.fill()

        if let rect = currentRect {
            NSColor.controlAccentColor.setStroke()
            let border = NSBezierPath(rect: rect)
            border.lineWidth = 1.5
            border.stroke()

            drawDimensionLabel(for: rect)
        } else if let rect = hoverWindowRect {
            // Thicker, slightly translucent stroke distinguishes the window-pick preview
            // from the drag-rect preview.
            NSColor.controlAccentColor.withAlphaComponent(0.9).setStroke()
            let border = NSBezierPath(rect: rect)
            border.lineWidth = 2.5
            border.stroke()
        } else {
            drawHint()
        }
    }

    private func drawHint() {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 14, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let attributed = NSAttributedString(string: hintText, attributes: attrs)
        let size = attributed.size()
        let origin = NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2)
        attributed.draw(at: origin)
    }

    private func drawDimensionLabel(for rect: CGRect) {
        let label = "\(Int(rect.width)) × \(Int(rect.height))"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let attributed = NSAttributedString(string: label, attributes: attrs)
        let size = attributed.size()
        let padding: CGFloat = 6
        let pillWidth = size.width + padding * 2
        let pillHeight = size.height + padding
        let pillRect = NSRect(
            x: rect.maxX - pillWidth - 4,
            y: max(rect.minY - pillHeight - 4, 4),
            width: pillWidth,
            height: pillHeight
        )

        NSColor.black.withAlphaComponent(0.7).setFill()
        let pill = NSBezierPath(roundedRect: pillRect, xRadius: 4, yRadius: 4)
        pill.fill()

        attributed.draw(at: NSPoint(x: pillRect.minX + padding, y: pillRect.minY + padding / 2))
    }
}
