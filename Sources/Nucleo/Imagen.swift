import AppKit
import CoreGraphics

/// Píxeles RGBA de 8 bits en sRGB, con la primera fila arriba.
public struct Pixeles {
    public let ancho: Int, alto: Int
    public var bytes: [UInt8]
    public func rgb(_ x: Int, _ y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
        let i = (y * ancho + x) * 4
        return (bytes[i], bytes[i + 1], bytes[i + 2])
    }
}

public enum Imagen {
    public static let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Espacio de color de la imagen si se puede dibujar en él; si no, sRGB.
    public static func espacio(_ i: CGImage) -> CGColorSpace {
        guard let e = i.colorSpace, e.model == .rgb, e.supportsOutput else { return srgb }
        return e
    }

    /// Contexto RGBA. Con `volteado`, el origen está arriba a la izquierda, como en el resto de la app.
    public static func contexto(_ w: Int, _ h: Int, espacio: CGColorSpace = srgb, volteado: Bool = true) -> CGContext? {
        guard w > 0, h > 0, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: espacio,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        if volteado { c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1) }
        return c
    }

    /// Dibuja la imagen derecha en un contexto con el origen arriba.
    public static func dibujar(_ i: CGImage, _ r: CGRect, en c: CGContext) {
        c.saveGState()
        c.translateBy(x: r.minX, y: r.maxY); c.scaleBy(x: 1, y: -1)
        c.draw(i, in: CGRect(origin: .zero, size: r.size))
        c.restoreGState()
    }

    public static func bytes(_ i: CGImage, espacio: CGColorSpace = srgb) -> [UInt8]? {
        let w = i.width, h = i.height
        var b = [UInt8](repeating: 0, count: w * h * 4)
        let bien = b.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: espacio,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.setBlendMode(.copy); c.interpolationQuality = .none
            c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return bien ? b : nil
    }

    public static func pixeles(_ i: CGImage) -> Pixeles? { bytes(i).map { Pixeles(ancho: i.width, alto: i.height, bytes: $0) } }

    public static func desdeBytes(_ b: Data, _ w: Int, _ h: Int, espacio: CGColorSpace = srgb) -> CGImage? {
        guard w > 0, h > 0, b.count >= w * h * 4, let p = CGDataProvider(data: b as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: espacio,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Copia independiente: no retiene la imagen de la que se recorta.
    public static func recortar(_ i: CGImage, _ r: CGRect) -> CGImage? {
        let z = r.integral.intersection(CGRect(x: 0, y: 0, width: i.width, height: i.height))
        guard !z.isNull, z.width >= 1, z.height >= 1, let t = i.cropping(to: z), let c = contexto(Int(z.width), Int(z.height), espacio: espacio(i), volteado: false) else { return nil }
        c.setBlendMode(.copy); c.interpolationQuality = .none
        c.draw(t, in: CGRect(origin: .zero, size: z.size))
        return c.makeImage()
    }

    /// Reduce para que quepa en `lado`.
    public static func reducir(_ i: CGImage, lado: CGFloat) -> CGImage {
        let k = min(1, lado / CGFloat(max(i.width, i.height)))
        guard k < 1, let c = contexto(max(1, Int(CGFloat(i.width) * k)), max(1, Int(CGFloat(i.height) * k)), espacio: espacio(i), volteado: false) else { return i }
        c.interpolationQuality = .high
        c.draw(i, in: CGRect(x: 0, y: 0, width: c.width, height: c.height))
        return c.makeImage() ?? i
    }

    /// Color sRGB de un píxel, sin convertir la imagen entera.
    public static func color(_ i: CGImage, _ x: Int, _ y: Int) -> Muestra? {
        guard x >= 0, y >= 0, x < i.width, y < i.height, let t = i.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)), let b = bytes(t) else { return nil }
        return Muestra(r: b[0], g: b[1], b: b[2])
    }
}

/// Color tomado de la captura, con sus formatos para copiar.
public struct Muestra: Equatable, Hashable {
    public let r: UInt8, g: UInt8, b: UInt8
    public init(r: UInt8, g: UInt8, b: UInt8) { self.r = r; self.g = g; self.b = b }
    public var hex: String { String(format: "#%02X%02X%02X", r, g, b) }
    public var rgb: String { "rgb(\(r), \(g), \(b))" }
    public var hsl: String {
        let x = Double(r) / 255, y = Double(g) / 255, z = Double(b) / 255
        let M = max(x, y, z), m = min(x, y, z), l = (M + m) / 2, d = M - m
        guard d > 0 else { return "hsl(0, 0%, \(Int((l * 100).rounded()))%)" }
        let s = d / (1 - abs(2 * l - 1))
        var h = M == x ? (y - z) / d : M == y ? (z - x) / d + 2 : (x - y) / d + 4
        h *= 60; if h < 0 { h += 360 }
        return "hsl(\(Int(h.rounded()) % 360), \(Int((s * 100).rounded()))%, \(Int((l * 100).rounded()))%)"
    }
    public var nsColor: NSColor { NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1) }
}
