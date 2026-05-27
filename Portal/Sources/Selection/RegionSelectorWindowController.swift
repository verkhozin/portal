import AppKit
import ScreenCaptureKit

/// Full-screen transparent overlay that lets the user drag a rectangle.
///
/// Returns `Selection` containing both the global CG screen rect and the `SCWindow`
/// the drag started on top of (if any) — the capture pipeline needs that window
/// reference so it can keep capturing the source even when it gets occluded later.
///
/// V1 limitations:
///   - main screen only (multi-monitor support is a follow-up)
///   - if the drag does not start over a window, the selection is rejected
@MainActor
final class RegionSelectorWindowController {
    struct Selection {
        /// Rect in global CG screen coordinates (top-left origin, points).
        let screenRect: CGRect
        let sourceWindow: SCWindow
    }

    private var window: NSWindow?
    private var overlayView: SelectionOverlayView?
    private var continuation: CheckedContinuation<Selection?, Never>?
    private var shareableContent: SCShareableContent?

    func selectRegion() async -> Selection? {
        Log.debug("selectRegion: start")
        do {
            shareableContent = try await SCShareableContent.excludingDesktopWindows(
                true,
                onScreenWindowsOnly: true
            )
            Log.debug("selectRegion: got \(shareableContent?.windows.count ?? 0) shareable windows")
        } catch {
            Log.debug("SCShareableContent failed: \(error.localizedDescription)")
            return nil
        }

        let result: Selection? = await withCheckedContinuation { (cont: CheckedContinuation<Selection?, Never>) in
            self.continuation = cont
            self.presentOverlay()
        }
        Log.debug("selectRegion: end result=\(result == nil ? "nil" : "Selection(\(result!.screenRect))")")
        return result
    }

    private func presentOverlay() {
        guard let screen = NSScreen.main else {
            resume(with: nil)
            return
        }

        let frame = screen.frame
        let window = KeyableBorderlessWindow(
            contentRect: frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        window.ignoresMouseEvents = false
        window.acceptsMouseMovedEvents = true
        window.isReleasedWhenClosed = false

        let overlay = SelectionOverlayView(frame: NSRect(origin: .zero, size: frame.size))
        overlay.autoresizingMask = [.width, .height]
        overlay.onComplete = { [weak self] viewRect in
            self?.handleSelection(viewRect: viewRect, on: screen)
        }
        overlay.onCancel = { [weak self] in
            self?.resume(with: nil)
        }
        overlay.windowFrameProvider = { [weak self] viewPoint in
            self?.windowFrameInView(at: viewPoint, on: screen)
        }
        window.contentView = overlay

        self.window = window
        self.overlayView = overlay

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(overlay)
    }

    private func handleSelection(viewRect: CGRect, on screen: NSScreen) {
        let cgRect = Self.cgRect(fromViewRect: viewRect, on: screen)
        Log.debug("handleSelection cgRect=\(cgRect)")

        guard let window = bestWindowOverlapping(cgRect) else {
            Log.debug("handleSelection: NO window overlaps \(cgRect)")
            resume(with: nil)
            return
        }

        // Clamp the selection to lie inside the chosen window — otherwise SCStream
        // sourceRect can fall partly outside the captured content's bounds.
        let clampedScreenRect = cgRect.intersection(window.frame)
        Log.debug("handleSelection: matched \(window.owningApplication?.applicationName ?? "?") '\(window.title ?? "")' frame=\(window.frame) clampedSelection=\(clampedScreenRect)")
        resume(with: Selection(screenRect: clampedScreenRect, sourceWindow: window))
    }

    private func resume(with selection: Selection?) {
        let cont = continuation
        continuation = nil

        window?.orderOut(nil)
        window?.close()
        window = nil
        overlayView = nil

        cont?.resume(returning: selection)
    }

    /// Picks the best window for the drag. SCShareableContent returns windows roughly
    /// front-to-back, so we walk the list and return the first one with non-trivial
    /// intersection — this catches cases where the user started the drag a few pixels
    /// outside the window they meant to grab.
    private func bestWindowOverlapping(_ rect: CGRect) -> SCWindow? {
        guard let windows = shareableContent?.windows else { return nil }

        let minOverlap: CGFloat = 100  // square points; ignore 1-px grazes on neighbouring windows

        return windows.first { window in
            guard isCapturable(window) else { return false }
            let overlap = window.frame.intersection(rect)
            guard !overlap.isNull, !overlap.isEmpty else { return false }
            return overlap.width * overlap.height >= minOverlap
        }
    }

    /// Topmost window that contains a single point, used by the hover preview and the
    /// click-to-pin-window path. SCShareableContent's window list is ordered front-to-back,
    /// so the first match is the one the user visually sees under the cursor.
    private func topmostWindowContaining(_ point: CGPoint) -> SCWindow? {
        guard let windows = shareableContent?.windows else { return nil }
        return windows.first { window in
            guard isCapturable(window) else { return false }
            return window.frame.contains(point)
        }
    }

    private func isCapturable(_ window: SCWindow) -> Bool {
        window.isOnScreen && window.windowLayer == 0
    }

    /// Looks up the window under a cursor in overlay-view coordinates and returns its frame
    /// expressed in those same view coordinates, ready to be drawn / completed without any
    /// further conversion by the view.
    private func windowFrameInView(at viewPoint: CGPoint, on screen: NSScreen) -> CGRect? {
        let cgPoint = Self.cgPoint(fromViewPoint: viewPoint, on: screen)
        guard let window = topmostWindowContaining(cgPoint) else { return nil }
        return Self.viewRect(fromCgRect: window.frame, on: screen)
    }

    /// Converts a rect from `SelectionOverlayView` (NSView, bottom-left origin) to the
    /// global CG screen rect (top-left origin) used by `SCWindow.frame` and SCK config.
    private static func cgRect(fromViewRect viewRect: CGRect, on screen: NSScreen) -> CGRect {
        let primaryScreenHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let cgY = primaryScreenHeight - viewRect.origin.y - viewRect.height
        let cgX = viewRect.origin.x + screen.frame.origin.x
        return CGRect(x: cgX, y: cgY, width: viewRect.width, height: viewRect.height)
    }

    /// Inverse of `cgRect(fromViewRect:on:)` — projects an `SCWindow.frame`-style global
    /// rect back into the overlay view's bottom-left coordinate space for drawing.
    private static func viewRect(fromCgRect cgRect: CGRect, on screen: NSScreen) -> CGRect {
        let primaryScreenHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let viewY = primaryScreenHeight - cgRect.origin.y - cgRect.height
        let viewX = cgRect.origin.x - screen.frame.origin.x
        return CGRect(x: viewX, y: viewY, width: cgRect.width, height: cgRect.height)
    }

    /// Maps a single overlay-view point (bottom-left origin) to a global CG screen point
    /// (top-left origin), so we can ask `SCShareableContent` which window sits there.
    private static func cgPoint(fromViewPoint viewPoint: CGPoint, on screen: NSScreen) -> CGPoint {
        let primaryScreenHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        return CGPoint(
            x: viewPoint.x + screen.frame.origin.x,
            y: primaryScreenHeight - viewPoint.y
        )
    }
}

/// `NSWindow` defaults `canBecomeKey` to `false` for borderless windows, which would prevent
/// the overlay from receiving the Esc-to-cancel `keyDown`. This subclass flips it on without
/// having to add a real titlebar.
private final class KeyableBorderlessWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
