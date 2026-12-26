// Draws the app icon: swift design/make-icon.swift <folder>.iconset, then iconutil -c icns.
import AppKit
let folder = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let pixels = points * scale
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current!.cgContext.scaleBy(x: Double(pixels) / 1024, y: Double(pixels) / 1024)
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(srgbRed: 0.28, green: 0.56, blue: 1, alpha: 1), ending: NSColor(srgbRed: 0.08, green: 0.27, blue: 0.86, alpha: 1))!.draw(in: tile, angle: -90)
    // The menu bar's "on" icon, from its 18-point grid.
    let context = NSGraphicsContext.current!.cgContext
    context.translateBy(x: 512, y: 512); context.scaleBy(x: 33, y: 33); context.translateBy(x: -9, y: -9)
    NSColor.white.set()
    for (x, height) in [(6.8, 9.0), (9, 14), (11.2, 9)] {
        NSBezierPath(roundedRect: NSRect(x: x - 0.65, y: 9 - height / 2, width: 1.3, height: height), xRadius: 0.65, yRadius: 0.65).fill()
    }
    for (base, tip) in [(1.2, 4.4), (16.8, 13.6)] {
        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: base, y: 5.8)); arrow.line(to: NSPoint(x: tip, y: 9)); arrow.line(to: NSPoint(x: base, y: 12.2)); arrow.close()
        arrow.lineWidth = 1; arrow.lineJoinStyle = .round
        arrow.fill(); arrow.stroke()
    }
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder + "/" + name))
}
