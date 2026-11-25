import AppKit
import Carbon.HIToolbox
import UniformTypeIdentifiers

/// Owns the reference-image overlays and their click-through / lock state, the menu bar item and the toolbar.
/// Drawing lives in CanvasManager, menu building in StatusMenu.swift.
final class AppController: NSObject, NSApplicationDelegate {
    static let shared = AppController()

    private(set) var overlays: [OverlayWindow] = [] { didSet { notifyStateChanged() } }
    private(set) var clickThrough = false
    private(set) var locked = false
    var statusItem: NSStatusItem!
    private(set) var toolbar: ToolbarPanel!

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMainMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateStatusIcon()
        NotificationCenter.default.addObserver(forName: .sayLessStateChanged, object: nil, queue: .main) { [weak self] _ in
            self?.updateStatusIcon()
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.overlays.forEach { $0.overlayView.bringOnScreenIfLost() }  // a display was unplugged
        }

        CanvasManager.shared.start()  // brings back annotations from the last session
        restoreOverlays()             // and reference images
        Settings.apply()
        toolbar = ToolbarPanel()
        toolbar.orderFrontRegardless()
        WelcomeWindow.showIfFirstLaunch()
    }

    func application(_ app: NSApplication, open urls: [URL]) {
        let images = urls.compactMap { u in NSImage(contentsOf: u).map { ($0, u.lastPathComponent) } }
        CanvasManager.shared.setDrawing(false)
        open(images, target: overlays.first { !$0.overlayView.hasImage })
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }

    /// Opening the app again (Finder, Spotlight, Dock) brings the toolbar back if it was hidden.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        setToolbarVisible(true)
        return true
    }

    /// Switching to another app (⌘Tab, Dock, …) ends draw mode so the screen is never left "captured".
    func applicationDidResignActive(_ note: Notification) {
        CanvasManager.shared.setDrawing(false)
        ShortcutSheet.shared.close()
    }

    func applicationWillTerminate(_ note: Notification) {
        CanvasManager.shared.store.saveNow()
        saveOverlaysNow()
    }

    func setToolbarVisible(_ visible: Bool) {
        if visible { toolbar.orderFrontRegardless() } else { toolbar.orderOut(nil) }
    }

    /// From the toolbar, the menu or ⇧⌘C.
    func copyNotes() {
        let count = CanvasManager.shared.copyNotes()
        if count == 0 { NSSound.beep() }
        toolbar.showCopied(count: count)
    }

    func notifyStateChanged() {
        NotificationCenter.default.post(name: .sayLessStateChanged, object: nil)
    }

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
        scheduleOverlaySave()
        if !clickThrough { overlays.last?.makeKeyAndOrderFront(nil) }
    }

    // MARK: - Global modes

    /// `quietly`: no flash and no focus change (used when restoring the last session).
    func setClickThrough(_ on: Bool, quietly: Bool = false) {
        clickThrough = on
        for w in overlays {
            w.ignoresMouseEvents = on
            if !quietly { w.overlayView.flash(on ? .systemTeal : .systemGray, on ? "Click-through ON" : "Click-through OFF") }
        }
        scheduleOverlaySave()
        if !quietly { handOffFocus(clickThrough: on) }
        notifyStateChanged()
    }

    private func handOffFocus(clickThrough on: Bool) {
        if on {
            NSApp.deactivate()  // hand keyboard focus back to the app underneath
        } else {
            activate()
            overlays.last?.makeKeyAndOrderFront(nil)
        }
    }

    func setLocked(_ on: Bool, quietly: Bool = false) {
        locked = on
        for w in overlays where !quietly {
            w.overlayView.flash(on ? .systemOrange : .systemGray, on ? "Locked" : "Unlocked")
        }
        scheduleOverlaySave()
        notifyStateChanged()
    }

    func activate() {
        NSApp.activate()
    }
}
