import AppKit

/// The app's main menu (for standard editing shortcuts) and the menu bar status item menu.
extension AppController: NSMenuDelegate {
    func buildMainMenu() {
        // Minimal main menu so text fields (e.g. in the Open panel) get standard editing shortcuts.
        let main = NSMenu()
        let appItem = NSMenuItem()
        appItem.submenu = NSMenu()
        appItem.submenu!.addItem(withTitle: "Quit SayLess", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(appItem)
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    func updateStatusIcon() {
        guard statusItem != nil else { return }
        let symbol = CanvasManager.shared.isDrawing ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle"
        let button = statusItem.button
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "SayLess") {
            img.isTemplate = true
            button?.image = img
            button?.title = ""
        } else {
            button?.title = "SL"
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let canvas = CanvasManager.shared
        menu.addItem(.sectionHeader(title: "Annotations"))
        menu.addItem(withTitle: canvas.isDrawing ? "Finish Drawing" : "Draw", action: #selector(toggleDrawMenu), keyEquivalent: "")
        menu.addItem(withTitle: canvas.annotationsVisible ? "Hide Annotations" : "Show Annotations",
                     action: #selector(toggleAnnotationsMenu), keyEquivalent: "")
        menu.addItem(withTitle: "Clear Annotations", action: #selector(clearAnnotationsMenu), keyEquivalent: "")
        menu.addItem(withTitle: "Copy Notes", action: #selector(copyNotesMenu), keyEquivalent: "")
        let tb = menu.addItem(withTitle: "Show Toolbar", action: #selector(toggleToolbarMenu), keyEquivalent: "")
        tb.state = toolbar.isVisible ? .on : .off
        menu.addItem(.separator())

        menu.addItem(.sectionHeader(title: overlays.isEmpty ? "No reference images" : "Reference images"))
        for (i, w) in overlays.enumerated() {
            let v = w.overlayView
            let item = NSMenuItem(title: "\(i + 1). \(v.name) — \(Int(round(v.opacity * 100)))%", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            let front = sub.addItem(withTitle: "Bring to Front", action: #selector(bringToFront(_:)), keyEquivalent: "")
            let close = sub.addItem(withTitle: "Close", action: #selector(closeFromMenu(_:)), keyEquivalent: "")
            for it in [front, close] { it.target = self; it.representedObject = w }
            item.submenu = sub
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let ct = menu.addItem(withTitle: "Click-through", action: #selector(toggleClickThroughMenu), keyEquivalent: "")
        ct.state = clickThrough ? .on : .off
        let lock = menu.addItem(withTitle: "Lock", action: #selector(toggleLockMenu), keyEquivalent: "l")
        lock.keyEquivalentModifierMask = []
        lock.state = locked ? .on : .off

        let opacityItem = NSMenuItem(title: "Opacity (all overlays)", action: nil, keyEquivalent: "")
        let opMenu = NSMenu()
        for pct in stride(from: 10, through: 100, by: 10) {
            let it = opMenu.addItem(withTitle: "\(pct)%", action: #selector(setOpacityMenu(_:)), keyEquivalent: "")
            it.tag = pct
            it.target = self
        }
        opacityItem.submenu = opMenu
        menu.addItem(opacityItem)
        menu.addItem(.separator())

        menu.addItem(withTitle: "Add Reference Image…", action: #selector(openMenu), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Keyboard Shortcuts", action: #selector(shortcutsMenu), keyEquivalent: "")
        menu.addItem(withTitle: "Welcome Guide", action: #selector(welcomeMenu), keyEquivalent: "")
        menu.addItem(withTitle: "Settings…", action: #selector(settingsMenu), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit SayLess", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        for item in menu.items where item.action != nil && item.action != #selector(NSApplication.terminate(_:)) {
            item.target = self
        }
    }

    @objc func shortcutsMenu() {
        ShortcutSheet.shared.show()
        NSApp.activate()
        ShortcutSheet.shared.makeKey()
    }
    @objc func settingsMenu() { SettingsWindow.shared.show() }
    @objc func welcomeMenu() { WelcomeWindow.shared.show() }
    @objc func toggleDrawMenu() { CanvasManager.shared.toggleDrawing() }
    @objc func toggleAnnotationsMenu() {
        CanvasManager.shared.setAnnotationsVisible(!CanvasManager.shared.annotationsVisible)
    }
    @objc func clearAnnotationsMenu() { CanvasManager.shared.clear() }
    @objc func copyNotesMenu() { copyNotes() }
    @objc func toggleToolbarMenu() { setToolbarVisible(!toolbar.isVisible) }
    @objc func toggleClickThroughMenu() { setClickThrough(!clickThrough) }
    @objc func toggleLockMenu() { setLocked(!locked) }
    @objc func openMenu() {
        CanvasManager.shared.setDrawing(false)
        openImagePanel(target: overlays.first { !$0.overlayView.hasImage })
    }
    @objc func setOpacityMenu(_ item: NSMenuItem) {
        for w in overlays { w.overlayView.setOpacity(CGFloat(item.tag) / 100) }
    }
    @objc func bringToFront(_ item: NSMenuItem) {
        guard let w = item.representedObject as? OverlayWindow else { return }
        if !clickThrough { activate(); w.makeKeyAndOrderFront(nil) } else { w.orderFrontRegardless() }
    }
    @objc func closeFromMenu(_ item: NSMenuItem) { close(item.representedObject as? OverlayWindow) }
}
