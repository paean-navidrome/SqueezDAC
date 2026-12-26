import AppKit

/// The menu bar icons: a sound wave that is spread out and faint while LDAC is off, squeezed
/// between two arrows while it is on.
@MainActor
enum MenuBarIcon {
    static let off = image {
        NSColor.black.withAlphaComponent(0.4).set()
        for (x, height) in [(2.0, 4.0), (5.5, 9), (9, 14), (12.5, 9), (16, 4)] { bar(x, height) }
    }

    static let on = image {
        for (x, height) in [(6.8, 9.0), (9, 14), (11.2, 9)] { bar(x, height) }
        arrow(from: 1.2, to: 4.4)
        arrow(from: 16.8, to: 13.6)
    }

    /// The bitrate next to the icon, padded to three digits so the icon stays put while it changes.
    static func title(kbps: Int?) -> String {
        guard let digits = kbps.map(String.init) else { return "" }
        return " " + String(repeating: "\u{2007}", count: max(0, 3 - digits.count)) + digits
    }

    /// Draws on an 18-point grid, shown at 16 points.
    private static func image(_ draw: @escaping () -> Void) -> NSImage {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { bounds in
            NSGraphicsContext.current?.cgContext.scaleBy(x: bounds.width / 18, y: bounds.height / 18)
            NSColor.black.set()
            draw()
            return true
        }
        // Lets macOS color it to match the menu bar.
        image.isTemplate = true
        return image
    }

    private nonisolated static func bar(_ x: Double, _ height: Double) {
        let box = NSRect(x: x - 0.65, y: 9 - height / 2, width: 1.3, height: height)
        NSBezierPath(roundedRect: box, xRadius: 0.65, yRadius: 0.65).fill()
    }

    private nonisolated static func arrow(from base: Double, to tip: Double) {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: base, y: 5.8))
        path.line(to: NSPoint(x: tip, y: 9))
        path.line(to: NSPoint(x: base, y: 12.2))
        path.close()
        path.lineWidth = 1
        path.lineJoinStyle = .round
        path.fill()
        path.stroke()
    }
}
