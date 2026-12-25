// The shield icons, drawn in code so they stay sharp at every size. Filled means one VPN is on; an outline means anything else.
import AppKit

enum Shield: String, CaseIterable {
    case lock, nodes, slash, arrows, warning

    var filled: Bool { self == .lock || self == .nodes }

    /// The menu bar icon. macOS colors it to suit the menu bar. The dot means both apps are open.
    func menuBarImage(_ description: String, dot: Bool = false) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in self.draw(dot: dot); return true }
        image.isTemplate = true
        image.accessibilityDescription = description
        return image
    }

    /// Draws in an 18 by 18 square, in the given color.
    func draw(_ color: NSColor = .black, dot: Bool = false) {
        guard let context = NSGraphicsContext.current else { return }
        // A layer, so that cutting a shape out of the shield doesn't cut through whatever is behind it.
        context.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
        color.set()
        let shield = Self.outline()
        if filled { shield.fill(); context.compositingOperation = .destinationOut }
        else { shield.lineWidth = 1.4; shield.stroke() }
        inside(context)
        if dot { Self.badge(context) }
        context.cgContext.endTransparencyLayer()
    }

    private static func outline() -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 9, y: 17))
        path.curve(to: NSPoint(x: 2, y: 14.4), controlPoint1: NSPoint(x: 7, y: 15.6), controlPoint2: NSPoint(x: 4.6, y: 14.6))
        path.line(to: NSPoint(x: 2, y: 9))
        path.curve(to: NSPoint(x: 9, y: 1), controlPoint1: NSPoint(x: 2, y: 5), controlPoint2: NSPoint(x: 5, y: 2.4))
        path.curve(to: NSPoint(x: 16, y: 9), controlPoint1: NSPoint(x: 13, y: 2.4), controlPoint2: NSPoint(x: 16, y: 5))
        path.line(to: NSPoint(x: 16, y: 14.4))
        path.curve(to: NSPoint(x: 9, y: 17), controlPoint1: NSPoint(x: 13.4, y: 14.6), controlPoint2: NSPoint(x: 11, y: 15.6))
        path.close()
        path.lineJoinStyle = .round
        return path
    }

    /// Clears a ring first, so the dot stands apart from the shield.
    private static func badge(_ context: NSGraphicsContext) {
        func circle(_ radius: CGFloat) { NSBezierPath(ovalIn: NSRect(x: 15 - radius, y: 15 - radius, width: radius * 2, height: radius * 2)).fill() }
        context.compositingOperation = .destinationOut
        circle(4.2)
        context.compositingOperation = .sourceOver
        circle(2.8)
    }

    private func inside(_ context: NSGraphicsContext) {
        func line(_ width: CGFloat, _ points: (CGFloat, CGFloat)...) {
            let path = NSBezierPath()
            path.lineWidth = width; path.lineCapStyle = .round; path.lineJoinStyle = .round
            path.move(to: NSPoint(x: points[0].0, y: points[0].1))
            for point in points.dropFirst() { path.line(to: NSPoint(x: point.0, y: point.1)) }
            path.stroke()
        }
        func dot(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) {
            NSBezierPath(ovalIn: NSRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)).fill()
        }
        switch self {
        case .lock:
            NSBezierPath(roundedRect: NSRect(x: 5.75, y: 5, width: 6.5, height: 5), xRadius: 1, yRadius: 1).fill()
            let shackle = NSBezierPath()
            shackle.lineWidth = 1.3
            shackle.move(to: NSPoint(x: 7, y: 9.5))
            shackle.line(to: NSPoint(x: 7, y: 11))
            shackle.appendArc(withCenter: NSPoint(x: 9, y: 11), radius: 2, startAngle: 180, endAngle: 0, clockwise: true)
            shackle.line(to: NSPoint(x: 11, y: 9.5))
            shackle.stroke()
        case .nodes:
            line(1, (5.6, 11.6), (12.4, 11.6), (9, 5.6), (5.6, 11.6))
            dot(5.6, 11.6, 1.7); dot(12.4, 11.6, 1.7); dot(9, 5.6, 1.7)
        case .slash:
            // Clear a wider line first, so the slash stands apart from the shield.
            context.compositingOperation = .destinationOut
            line(4, (2.5, 16), (15.5, 2))
            context.compositingOperation = .sourceOver
            line(1.4, (2.5, 16), (15.5, 2))
        case .arrows:
            line(1.3, (5.4, 10.9), (12.4, 10.9)); line(1.3, (10.5, 12.8), (12.4, 10.9), (10.5, 9))
            line(1.3, (12.6, 6.7), (5.6, 6.7)); line(1.3, (7.5, 8.6), (5.6, 6.7), (7.5, 4.8))
        case .warning:
            line(1.7, (9, 13), (9, 8.6)); dot(9, 5.4, 1.1)
        }
    }

    // MARK: - Files

    static func png(_ pixels: Int, _ draw: () -> Void) -> Data? {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        draw()
        return bitmap.representation(using: .png, properties: [:])
    }

    /// The app icon: the shield with the two arrows, white on black.
    static func appIcon(_ pixels: Int) -> Data? {
        png(pixels) {
            let scale = NSAffineTransform()
            scale.scale(by: CGFloat(pixels) / 1024)
            scale.concat()
            NSColor(white: 0.09, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185).fill()
            let place = NSAffineTransform()
            place.translateX(by: 512 - 9 * 31, yBy: 512 - 9 * 31)
            place.scale(by: 31)
            place.concat()
            Shield.arrows.draw(.white)
        }
    }

    /// Writes the files `iconutil` turns into AppIcon.icns. build.sh runs this.
    static func writeIconset(to folder: String) throws {
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                guard let data = appIcon(points * scale) else { throw CocoaError(.fileWriteUnknown) }
                let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
                try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
            }
        }
    }
}
