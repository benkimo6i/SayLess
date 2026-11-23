import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Reference images come back after quitting, exactly where they were (position, size, opacity, filters,
/// click-through and lock). Each image is copied into Application Support, so moving or deleting the
/// original file doesn't matter. Closing an image deletes its copy.
private struct SavedOverlays: Codable {
    var version = 1
    var overlays: [OverlayView.Snapshot]
    var clickThrough: Bool
    var locked: Bool
}

private enum OverlayFiles {
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SayLess/overlays", isDirectory: true)
    }
    static var index: URL { folder.appendingPathComponent("overlays.json") }
    static func image(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).png") }
}

private var pendingOverlaySave: DispatchWorkItem?
private var isRestoringOverlays = false

extension AppController {
    func scheduleOverlaySave() {
        guard !isRestoringOverlays else { return }
        pendingOverlaySave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveOverlaysNow() }
        pendingOverlaySave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func saveOverlaysNow() {
        pendingOverlaySave?.cancel()
        pendingOverlaySave = nil
        let fm = FileManager.default
        let views = overlays.map(\.overlayView).filter(\.hasImage)
        do {
            try fm.createDirectory(at: OverlayFiles.folder, withIntermediateDirectories: true)
            for v in views where !fm.fileExists(atPath: OverlayFiles.image(v.overlayID).path) {
                if let img = v.original { try writePNG(img, to: OverlayFiles.image(v.overlayID)) }
            }
            let saved = SavedOverlays(overlays: views.compactMap { $0.snapshot() },
                                      clickThrough: clickThrough, locked: locked)
            try JSONEncoder().encode(saved).write(to: OverlayFiles.index, options: .atomic)

            // Drop images that are no longer open.
            let keep = Set(views.map { OverlayFiles.image($0.overlayID).lastPathComponent })
            for f in (try? fm.contentsOfDirectory(atPath: OverlayFiles.folder.path)) ?? []
            where f.hasSuffix(".png") && !keep.contains(f) {
                try? fm.removeItem(at: OverlayFiles.folder.appendingPathComponent(f))
            }
        } catch {
            NSLog("SayLess: could not save reference images: \(error)")
        }
    }

    /// Reopens the reference images from the last session (without stealing focus).
    func restoreOverlays() {
        guard let data = try? Data(contentsOf: OverlayFiles.index),
              let saved = try? JSONDecoder().decode(SavedOverlays.self, from: data) else { return }
        isRestoringOverlays = true
        for s in saved.overlays {
            guard let src = CGImageSourceCreateWithURL(OverlayFiles.image(s.id) as CFURL, nil),
                  let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { continue }
            let w = newOverlay()
            w.overlayView.restore(s, image: img)
            w.overlayView.bringOnScreenIfLost()  // its display may have been unplugged since
            w.orderFrontRegardless()
        }
        isRestoringOverlays = false
        guard !overlays.isEmpty else { return }
        scheduleOverlaySave()  // remember any image that was brought back on screen
        if saved.locked { setLocked(true, quietly: true) }
        if saved.clickThrough { setClickThrough(true, quietly: true) }
    }

    private func writePNG(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
    }
}
