import AppKit
import Carbon.HIToolbox

/// Global hotkey (Carbon — no Accessibility permission needed).
/// Not registered by default: global shortcuts can clash with other apps, so the toolbar is the primary control.
/// Kept for the opt-in hotkey setting planned for Phase 4.
extension AppController {
    func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { AppController.shared.setClickThrough(!AppController.shared.clickThrough) }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x5359_4C53) /* 'SYLS' */, id: 1)
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_T), UInt32(controlKey | optionKey | cmdKey),
                                         id, GetApplicationEventTarget(), 0, &hotKeyRef)
        if status != noErr { NSLog("SayLess: could not register ⌃⌥⌘T (status \(status))") }
    }
}
