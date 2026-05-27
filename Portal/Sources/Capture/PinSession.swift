import Foundation
import CoreGraphics
import ScreenCaptureKit

/// One active pin = one immutable description of what is being captured + how.
///
/// `cropRectInWindow` is in the source window's local coordinate space (top-left origin,
/// points), so it stays meaningful when the source window moves around the screen.
struct PinSession: Identifiable, Hashable {
    let id: UUID
    let sourceWindow: SCWindow
    let cropRectInWindow: CGRect
    let createdAt: Date

    init(sourceWindow: SCWindow, cropRectInWindow: CGRect) {
        self.id = UUID()
        self.sourceWindow = sourceWindow
        self.cropRectInWindow = cropRectInWindow
        self.createdAt = Date()
    }

    static func == (lhs: PinSession, rhs: PinSession) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
