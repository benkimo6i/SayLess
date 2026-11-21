import AppKit
import Carbon.HIToolbox
import UniformTypeIdentifiers

/// Owns all overlays, the global click-through / lock state, the menu bar item and the global hotkey.
/// Menu building lives in StatusMenu.swift, the hotkey in HotKeys.swift.
final class AppController: NSObject, NSApplicationDelegate {
    static let shared = AppController()

    private(set) var overlays: [OverlayWindow] = []
    private(set) var clickThrough = false
    private(set) var locked = false
    var statusItem: NSStatusItem!
    var hotKeyRef: EventHotKeyRef?

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMainMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateStatusIcon()
        registerHotKey()

        // Files passed on launch (e.g. `open -a SayLess img.png`) arrive first; otherwise show a drop target.
        DispatchQueue.main.async {
            if self.overlays.isEmpty { self.newOverlay().makeKeyAndOrderFront(nil); self.activate() }
        }
    }

    func application(_ app: NSApplication, open urls: [URL]) {
        let images = urls.compactMap { u in NSImage(contentsOf: u).map { ($0, u.lastPathComponent) } }
        open(images, target: overlays.first { !$0.overlayView.hasImage })
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }

    // MARK: - Overlays

    @discardableResult
    func newOverlay(near: OverlayWindow? = nil) -> OverlayWindow {
        let base: NSPoint
        if let near {
            base = NSPoint(x: near.overlayView.center.x + 30, y: near.overlayView.center.y - 30)
        } else {
            let f = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
            let offset = CGFloat(overlays.count % 8) * 30
            base = NSPoint(x: f.midX + offset, y: f.midY - offset)
        }
        let w = OverlayWindow(center: base)
        w.ignoresMouseEvents = clickThrough
        overlays.append(w)
        return w
    }

    /// Fills `target` if it's an empty placeholder; every other image gets a new overlay window.
    func open(_ images: [(NSImage, String)], target: OverlayWindow?) {
        var target = target
        var last: OverlayWindow?
        for (image, name) in images {
            let w: OverlayWindow
            if let t = target, !t.overlayView.hasImage { w = t } else { w = newOverlay(near: last ?? target) }
            target = nil
            w.orderFront(nil)
            w.overlayView.setImage(image, name: name)
            last = w
        }
        if let last, !clickThrough { activate(); last.makeKeyAndOrderFront(nil) }
    }

    @discardableResult
    func openImages(from pb: NSPasteboard, target: OverlayWindow?) -> Bool {
        var images: [(NSImage, String)] = []
        let opts: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ]
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: opts) as? [URL], !urls.isEmpty {
            images = urls.compactMap { u in NSImage(contentsOf: u).map { ($0, u.lastPathComponent) } }
        } else if let img = NSImage(pasteboard: pb) {
            images = [(img, "Pasted image")]
        }
        if images.isEmpty { NSSound.beep(); return false }
        open(images, target: target)
        return true
    }

    func openImagePanel(target: OverlayWindow?) {
        activate()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.level = .modalPanel
        guard panel.runModal() == .OK else { return }
        let images = panel.urls.compactMap { u in NSImage(contentsOf: u).map { ($0, u.lastPathComponent) } }
        open(images, target: target)
    }

    func close(_ w: OverlayWindow?) {
        guard let w else { return }
        w.close()
        overlays.removeAll { $0 === w }
        if !clickThrough { overlays.last?.makeKeyAndOrderFront(nil) }
    }

    // MARK: - Global modes

    func setClickThrough(_ on: Bool) {
        clickThrough = on
        for w in overlays {
            w.ignoresMouseEvents = on
            w.overlayView.flash(on ? .systemTeal : .systemGray, on ? "Click-through ON" : "Click-through OFF")
        }
        if on {
            NSApp.deactivate()  // hand keyboard focus back to the app underneath
        } else {
            activate()
            overlays.last?.makeKeyAndOrderFront(nil)
        }
        updateStatusIcon()
    }

    func setLocked(_ on: Bool) {
        locked = on
        for w in overlays {
            w.overlayView.flash(on ? .systemOrange : .systemGray, on ? "Locked" : "Unlocked")
        }
        updateStatusIcon()
    }

    func activate() {
        NSApp.activate()
    }
}
