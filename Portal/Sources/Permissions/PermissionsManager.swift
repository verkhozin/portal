import AppKit
import ApplicationServices
import ScreenCaptureKit

@MainActor
final class PermissionsManager {
    enum ScreenRecordingStatus {
        case authorized
        case denied
    }

    enum AccessibilityStatus {
        case authorized
        case denied
    }

    /// Probes Screen Recording authorization by attempting to enumerate shareable content.
    /// macOS exposes no direct status API for ScreenCaptureKit; this is the canonical workaround.
    /// First call also triggers the system TCC dialog if status is undetermined.
    func probeScreenRecording() async -> ScreenRecordingStatus {
        do {
            _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            return .authorized
        } catch {
            return .denied
        }
    }

    func accessibilityStatus() -> AccessibilityStatus {
        AXIsProcessTrusted() ? .authorized : .denied
    }

    /// Triggers the system Accessibility prompt the first time, no-op on subsequent calls.
    @discardableResult
    func promptAccessibility() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func openScreenRecordingSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        NSWorkspace.shared.open(url)
    }

    func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }
}
