import AppKit
import CoreGraphics
import ScreenCaptureKit

/// Synthesises mouse / scroll events targeted at the pin's source application via
/// `CGEvent.postToPid`. Lets the user click on the captured representation and have
/// the click reach the original window, even when it's occluded or on another Space.
///
/// How it works:
///   1. PinView captures an `NSEvent` (mouseDown, scroll, etc.) when the pin is
///      interactive.
///   2. We translate the click's location from pin-local coords to the source window's
///      current screen coords, accounting for the user's selected `cropRectInWindow`
///      (which is fixed in the source window's local space) and the pin's current size
///      (which the user may have resized).
///   3. We build a `CGEvent` of the matching type and `postToPid(sourceApp.pid)`.
///   4. The source application's run loop receives the event as if the user had
///      clicked on it directly. This works regardless of frontmost app, occlusion,
///      or which Space the source lives on.
///
/// Requires Accessibility permission (already requested during onboarding) — without
/// it, `postToPid` silently no-ops for cross-application event injection.
@MainActor
final class EventForwarder {
    private let sourceWindow: SCWindow
    private let cropRectInWindow: CGRect
    private weak var pinView: NSView?

    init(sourceWindow: SCWindow, cropRectInWindow: CGRect, pinView: NSView) {
        self.sourceWindow = sourceWindow
        self.cropRectInWindow = cropRectInWindow
        self.pinView = pinView

        let ax = AXIsProcessTrusted()
        Log.debug("EventForwarder ready: source=\(sourceWindow.owningApplication?.applicationName ?? "?") pid=\(sourceWindow.owningApplication?.processID ?? -1) windowID=\(sourceWindow.windowID) AX=\(ax)")
        if !ax {
            Log.debug("WARN: Accessibility NOT granted — CGEvent.postToPid will silently fail for cross-app injection")
        }
    }

    /// Translate + synthesise + post. Returns `true` if the event was forwarded.
    @discardableResult
    func forward(_ event: NSEvent) -> Bool {
        guard let pinView else {
            Log.debug("forward: pinView is nil")
            return false
        }
        guard let pid = sourceWindow.owningApplication?.processID else {
            Log.debug("forward: source has no PID")
            return false
        }
        guard let location = translate(event.locationInWindow, in: pinView) else {
            Log.debug("forward: translate failed")
            return false
        }
        guard let cgEvent = makeCGEvent(from: event, at: location) else {
            return false
        }

        cgEvent.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(pid))
        applyModifiers(of: event, to: cgEvent)

        Log.debug("forward type=\(eventTypeName(event.type)) cgPoint=(\(Int(location.x)),\(Int(location.y))) pid=\(pid) winID=\(sourceWindow.windowID)")
        cgEvent.postToPid(pid)
        return true
    }

    private func eventTypeName(_ type: NSEvent.EventType) -> String {
        switch type {
        case .leftMouseDown: return "leftMouseDown"
        case .leftMouseUp: return "leftMouseUp"
        case .leftMouseDragged: return "leftMouseDragged"
        case .rightMouseDown: return "rightMouseDown"
        case .rightMouseUp: return "rightMouseUp"
        case .scrollWheel: return "scrollWheel"
        default: return "type-\(type.rawValue)"
        }
    }

    // MARK: - Coordinate math

    private func translate(_ pinWindowPoint: NSPoint, in view: NSView) -> CGPoint? {
        let pointInView = view.convert(pinWindowPoint, from: nil)
        guard view.bounds.width > 0, view.bounds.height > 0 else { return nil }

        // Normalize the click into 0..1 inside the pin view, flipping Y to top-left
        // because that's the coordinate system SCWindow.frame and CGEvent.location use.
        let nx = pointInView.x / view.bounds.width
        let ny = (view.bounds.height - pointInView.y) / view.bounds.height

        // Map normalized point to the cropped region inside the source window
        // (cropRectInWindow is the user's selection, in source-window-local top-left
        // coords).
        let sourceLocalX = cropRectInWindow.origin.x + nx * cropRectInWindow.width
        let sourceLocalY = cropRectInWindow.origin.y + ny * cropRectInWindow.height

        // Get the source window's current screen frame — it may have moved since the
        // pin was created. Fresh frames let the click track the source's true position.
        let frame = currentSourceFrame() ?? sourceWindow.frame

        return CGPoint(
            x: frame.origin.x + sourceLocalX,
            y: frame.origin.y + sourceLocalY
        )
    }

    private func currentSourceFrame() -> CGRect? {
        let windowID = sourceWindow.windowID
        guard let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, windowID) as? [[String: Any]],
              let dict = info.first,
              let bounds = dict[kCGWindowBounds as String] as? [String: CGFloat] else {
            return nil
        }
        return CGRect(
            x: bounds["X"] ?? 0,
            y: bounds["Y"] ?? 0,
            width: bounds["Width"] ?? 0,
            height: bounds["Height"] ?? 0
        )
    }

    // MARK: - Event synthesis

    private func makeCGEvent(from nsEvent: NSEvent, at point: CGPoint) -> CGEvent? {
        switch nsEvent.type {
        case .leftMouseDown:
            return CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left)
        case .leftMouseUp:
            return CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left)
        case .leftMouseDragged:
            return CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: point, mouseButton: .left)
        case .rightMouseDown:
            return CGEvent(mouseEventSource: nil, mouseType: .rightMouseDown, mouseCursorPosition: point, mouseButton: .right)
        case .rightMouseUp:
            return CGEvent(mouseEventSource: nil, mouseType: .rightMouseUp, mouseCursorPosition: point, mouseButton: .right)
        case .rightMouseDragged:
            return CGEvent(mouseEventSource: nil, mouseType: .rightMouseDragged, mouseCursorPosition: point, mouseButton: .right)
        case .scrollWheel:
            // wheel1 = vertical, wheel2 = horizontal. NSEvent's deltas are in points.
            let event = CGEvent(
                scrollWheelEvent2Source: nil,
                units: .pixel,
                wheelCount: 2,
                wheel1: Int32(nsEvent.scrollingDeltaY),
                wheel2: Int32(nsEvent.scrollingDeltaX),
                wheel3: 0
            )
            event?.location = point
            return event
        default:
            return nil
        }
    }

    private func applyModifiers(of nsEvent: NSEvent, to cgEvent: CGEvent) {
        var flags: CGEventFlags = []
        if nsEvent.modifierFlags.contains(.shift)    { flags.insert(.maskShift) }
        if nsEvent.modifierFlags.contains(.command)  { flags.insert(.maskCommand) }
        if nsEvent.modifierFlags.contains(.control)  { flags.insert(.maskControl) }
        if nsEvent.modifierFlags.contains(.option)   { flags.insert(.maskAlternate) }
        if nsEvent.modifierFlags.contains(.capsLock) { flags.insert(.maskAlphaShift) }
        cgEvent.flags = flags
    }
}
