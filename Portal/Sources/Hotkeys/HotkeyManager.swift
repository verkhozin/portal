import AppKit
import Carbon.HIToolbox

/// Owns global keyboard shortcuts via Carbon `RegisterEventHotKey`.
///
/// Carbon hot-keys remain the system-blessed way to register process-wide shortcuts
/// from a non-accessibility-using app. The handler fires regardless of which app is
/// frontmost, which is exactly what we need for a status-bar utility.
///
/// V1 shortcuts:
///   - ⌘⇧P → "Pin a region"
///   - ⌘⇧C → toggle click-through on all active pins
///
/// Customisable bindings will land via the Settings → Hotkeys tab later.
@MainActor
final class HotkeyManager {
    private struct Binding {
        let id: UInt32
        let keyCode: UInt32
        let modifiers: UInt32
    }

    private static let signature: OSType = 0x5052_544C  // 'PRTL' = Portal

    private static let pinRegionBinding = Binding(
        id: 1,
        keyCode: UInt32(kVK_ANSI_P),
        modifiers: UInt32(cmdKey | shiftKey)
    )

    private static let toggleClickThroughBinding = Binding(
        id: 2,
        keyCode: UInt32(kVK_ANSI_C),
        modifiers: UInt32(cmdKey | shiftKey)
    )

    private var registrations: [UInt32: EventHotKeyRef] = [:]
    private var eventHandlerRef: EventHandlerRef?

    func registerPinRegion(handler: @escaping () -> Void) {
        register(binding: Self.pinRegionBinding, handler: handler)
    }

    func registerToggleClickThrough(handler: @escaping () -> Void) {
        register(binding: Self.toggleClickThroughBinding, handler: handler)
    }

    func unregisterAll() {
        for ref in registrations.values {
            UnregisterEventHotKey(ref)
        }
        registrations.removeAll()
        HotkeyDispatcher.shared.handlers.removeAll()

        if let handlerRef = eventHandlerRef {
            RemoveEventHandler(handlerRef)
            eventHandlerRef = nil
        }
    }

    // MARK: - Private

    private func register(binding: Binding, handler: @escaping () -> Void) {
        installEventHandlerIfNeeded()

        if let existing = registrations[binding.id] {
            UnregisterEventHotKey(existing)
            registrations.removeValue(forKey: binding.id)
        }

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: binding.id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            binding.keyCode,
            binding.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )

        guard status == noErr, let ref else {
            Log.debug("RegisterEventHotKey id=\(binding.id) failed: \(status)")
            return
        }

        registrations[binding.id] = ref
        HotkeyDispatcher.shared.handlers[binding.id] = handler
    }

    private func installEventHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        var ref: EventHandlerRef?
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, eventRef, _ in
                guard let eventRef else { return noErr }

                var hotKeyID = EventHotKeyID()
                let getStatus = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard getStatus == noErr else { return noErr }

                DispatchQueue.main.async {
                    HotkeyDispatcher.shared.handlers[hotKeyID.id]?()
                }
                return noErr
            },
            1,
            &spec,
            nil,
            &ref
        )

        if status == noErr {
            eventHandlerRef = ref
        } else {
            Log.debug("InstallEventHandler failed with status: \(status)")
        }
    }
}

/// Bridges the Carbon C-callback (which can't capture Swift context) to our handler closures.
/// All access goes through the main thread (callers either run on `@MainActor` or hop via
/// `DispatchQueue.main.async`), so the dictionary is safe without further locking.
private final class HotkeyDispatcher {
    static let shared = HotkeyDispatcher()
    var handlers: [UInt32: () -> Void] = [:]
}
