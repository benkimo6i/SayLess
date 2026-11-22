import AppKit
import Carbon.HIToolbox

/// Optional global shortcut ⌃⌥⌘D to start/finish drawing from any app. Off by default: global shortcuts
/// can clash with other apps, so the toolbar is the primary control. Carbon hotkeys need no permissions.
enum GlobalShortcut {
    static let display = "⌃⌥⌘D"
    private static var ref: EventHotKeyRef?
    private static var handlerInstalled = false

    static func setEnabled(_ on: Bool) {
        on ? register() : unregister()
    }

    private static func register() {
        guard ref == nil else { return }
        if !handlerInstalled {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { CanvasManager.shared.toggleDrawing() }
                return noErr
            }, 1, &spec, nil, nil)
            handlerInstalled = true
        }
        let id = EventHotKeyID(signature: OSType(0x5359_4C53) /* 'SYLS' */, id: 1)
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_D), UInt32(controlKey | optionKey | cmdKey),
                                         id, GetApplicationEventTarget(), 0, &ref)
        if status != noErr {
            ref = nil
            NSLog("SayLess: could not register \(display) (status \(status))")
        }
    }

    private static func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }

    static var isRegistered: Bool { ref != nil }
}
