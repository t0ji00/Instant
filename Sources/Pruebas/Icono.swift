import AppKit

/// Dibuja el icono de la app: un visor de captura con un destello sobre un degradado violeta.
enum Icono {
    static func hacer(_ salida: URL) -> Never {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Icono-\(UUID().uuidString).iconset")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (n, l) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
            let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: l, pixelsHigh: l, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
            let t = NSAffineTransform(); t.scale(by: CGFloat(l) / 1024); t.concat()
            func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
            NSGradient(colors: [c(0.36, 0.40, 0.97), c(0.55, 0.36, 0.94), c(0.80, 0.42, 0.86)])!.draw(in: NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 190, yRadius: 190), angle: -60)
            c(1, 1, 1, 0.24).setFill(); NSBezierPath(roundedRect: NSRect(x: 318, y: 318, width: 388, height: 388), xRadius: 70, yRadius: 70).fill()
            let p = NSBezierPath(); p.lineWidth = 58; p.lineCapStyle = .round; p.lineJoinStyle = .round
            for (x, y, sx, sy) in [(262.0, 262.0, 1.0, 1.0), (762, 262, -1, 1), (762, 762, -1, -1), (262, 762, 1, -1)] {
                p.move(to: NSPoint(x: x + 140 * sx, y: y)); p.curve(to: NSPoint(x: x, y: y + 140 * sy), controlPoint1: NSPoint(x: x + 30 * sx, y: y), controlPoint2: NSPoint(x: x, y: y + 30 * sy))
            }
            c(1, 1, 1, 0.96).setStroke(); p.stroke()
            c(1, 1, 1, 0.96).setFill(); NSBezierPath(ovalIn: NSRect(x: 432, y: 432, width: 160, height: 160)).fill()
            NSGraphicsContext.restoreGraphicsState()
            try! r.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("icon_\(n).png"))
        }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil"); p.arguments = ["-c", "icns", dir.path, "-o", salida.path]
        try! p.run(); p.waitUntilExit()
        try? FileManager.default.removeItem(at: dir)
        exit(p.terminationStatus)
    }
}
