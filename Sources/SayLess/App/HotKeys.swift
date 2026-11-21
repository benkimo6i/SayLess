import AppKit
import Carbon.HIToolbox

/// Global hotkey (Carbon — no Accessibility permission needed).
/// Temporary: ⌃⌥⌘T toggles click-through until the floating toolbar replaces it in Phase 1,
/// after which global hotkeys become opt-in.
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
