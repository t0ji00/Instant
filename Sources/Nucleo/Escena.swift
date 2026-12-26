import AppKit
import CoreImage
import CoreVideo

/// Lo que se dibuja encima de la grabación: burbuja de cámara, clics y teclas. Si no hay nada que enseñar, el fotograma pasa sin tocarse.
public final class Escena {
    public static let duracionClic = 0.45, duracionTecla = 1.3
    private let cerrojo = NSLock()
    private var camara: CVPixelBuffer?
    /// Centro y diámetro relativos al vídeo (diámetro respecto al lado corto), con el origen arriba.
    private var burbuja = (centro: CGPoint(x: 0.86, y: 0.8), lado: 0.26)
    private var clics: [(p: CGPoint, t: Double)] = []
    private var tecla: (imagen: CIImage, t: Double)?
    private let escala: CGFloat, acento: CGColor
    private lazy var ci = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
    private lazy var anillo: CIImage = {
        let l = 128, g = Imagen.contexto(l, l)!
        g.setFillColor(acento.copy(alpha: 0.35)!); g.fillEllipse(in: CGRect(x: 6, y: 6, width: l - 12, height: l - 12))
        g.setStrokeColor(acento); g.setLineWidth(9); g.strokeEllipse(in: CGRect(x: 8, y: 8, width: l - 16, height: l - 16))
        return CIImage(cgImage: g.makeImage()!)
    }()
    private var mascara: (lado: Int, forma: CIImage, borde: CIImage)?

    public init(escala: CGFloat, acento: CGColor) { self.escala = escala; self.acento = acento }

    public func ponerCamara(_ b: CVPixelBuffer?) { cerrojo.withLock { camara = b } }
    public func moverCamara(centro: CGPoint, lado: Double) { cerrojo.withLock { burbuja = (centro, lado) } }
    /// En píxeles del vídeo, con el origen arriba.
    public func clic(_ p: CGPoint, _ t: Double) { cerrojo.withLock { clics.removeAll { t - $0.t > Self.duracionClic }; clics.append((p, t)) } }
    public func teclear(_ s: String, _ t: Double) {
        guard let i = Self.pildora(s, escala: escala) else { return }
        cerrojo.withLock { tecla = (CIImage(cgImage: i), t) }
    }

    /// Hay algo que se mueve o que acaba de irse y hay que borrar.
    public func viva(_ t: Double) -> Bool {
        cerrojo.withLock { camara != nil || clics.contains { t - $0.t < Self.duracionClic + 0.2 } || (tecla.map { t - $0.t < Self.duracionTecla + 0.2 } ?? false) }
    }

    func componer(_ b: CVPixelBuffer, _ t: Double, tamano: CGSize, _ pool: CVPixelBufferPool?) -> CVPixelBuffer {
        cerrojo.lock(); let cam = camara, burbuja = burbuja, clics = clics.filter { t >= $0.t && t - $0.t < Self.duracionClic }, tecla = tecla.flatMap { t >= $0.t && t - $0.t < Self.duracionTecla ? $0 : nil }; cerrojo.unlock()
        guard cam != nil || !clics.isEmpty || tecla != nil, let pool else { return b }
        var s: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &s) == kCVReturnSuccess, let s else { return b }
        let W = tamano.width, H = tamano.height
        var i = CIImage(cvPixelBuffer: b, options: [.colorSpace: NSNull()])
        for c in clics {
            let k = (t - c.t) / Self.duracionClic, d = (16 + 30 * CGFloat(1 - pow(1 - k, 3))) * escala, q = anillo.extent.width
            let m = CGAffineTransform(translationX: c.p.x - d / 2, y: H - c.p.y - d / 2).scaledBy(x: d / q, y: d / q)
            i = anillo.transformed(by: m).apagar(1 - k).composited(over: i)
        }
        if let cam {
            let l = (min(W, H) * burbuja.lado).rounded(), x = min(max(burbuja.centro.x * W - l / 2, 0), W - l).rounded(), y = min(max(H - burbuja.centro.y * H - l / 2, 0), H - l).rounded()
            if mascara?.lado != Int(l) { mascara = Self.mascara(Int(l), borde: 3 * escala) }
            let c = CIImage(cvPixelBuffer: cam, options: [.colorSpace: NSNull()]), e = c.extent, k = l / min(e.width, e.height)
            // En espejo, como se ve uno en la vista previa.
            let v = c.transformed(by: CGAffineTransform(a: -k, b: 0, c: 0, d: k, tx: x + l / 2 + e.midX * k, ty: y + l / 2 - e.midY * k)), a = CGAffineTransform(translationX: x, y: y)
            if let m = mascara {
                i = v.applyingFilter("CIBlendWithAlphaMask", parameters: [kCIInputBackgroundImageKey: i, kCIInputMaskImageKey: m.forma.transformed(by: a)])
                i = m.borde.transformed(by: a).composited(over: i)
            }
        }
        if let k = tecla {
            let e = k.imagen.extent, q = min(1, W * 0.9 / e.width), resto = Self.duracionTecla - (t - k.t)
            i = k.imagen.transformed(by: CGAffineTransform(translationX: ((W - e.width * q) / 2).rounded(), y: (24 * escala).rounded()).scaledBy(x: q, y: q)).apagar(min(1, resto / 0.25)).composited(over: i)
        }
        ci.render(i, to: s, bounds: CGRect(origin: .zero, size: tamano), colorSpace: nil)
        return s
    }

    private static func mascara(_ l: Int, borde: CGFloat) -> (Int, CIImage, CIImage) {
        let r = CGRect(x: 0, y: 0, width: l, height: l).insetBy(dx: borde / 2, dy: borde / 2), a = Imagen.contexto(l, l)!, b = Imagen.contexto(l, l)!
        a.setFillColor(CGColor(gray: 1, alpha: 1)); a.fillEllipse(in: r)
        b.setStrokeColor(CGColor(gray: 1, alpha: 0.95)); b.setLineWidth(borde); b.strokeEllipse(in: r)
        return (l, CIImage(cgImage: a.makeImage()!), CIImage(cgImage: b.makeImage()!))
    }
    public static func pildora(_ s: String, escala: CGFloat) -> CGImage? {
        let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 24, weight: .semibold), .foregroundColor: NSColor.white]), t = a.size()
        let w = ceil(t.width) + 40, h: CGFloat = 48
        guard let g = Imagen.contexto(Int(w * escala), Int(h * escala)) else { return nil }
        g.scaleBy(x: escala, y: escala)
        g.setFillColor(CGColor(srgbRed: 0.07, green: 0.07, blue: 0.1, alpha: 0.86)); g.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerWidth: 15, cornerHeight: 15, transform: nil)); g.fillPath()
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true)
        a.draw(at: CGPoint(x: 20, y: (h - t.height) / 2)); NSGraphicsContext.restoreGraphicsState()
        return g.makeImage()
    }
}
private extension CIImage {
    func apagar(_ k: Double) -> CIImage { k >= 1 ? self : applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: k, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: k, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: k, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: k)]) }
}

/// Qué teclas se enseñan: solo atajos y teclas especiales, nunca texto escrito. Con entrada segura (contraseñas), nada.
public enum TeclaVisible {
    public struct Mods: OptionSet {
        public let rawValue: Int
        public init(rawValue r: Int) { rawValue = r }
        public static let control = Mods(rawValue: 1), opcion = Mods(rawValue: 2), mayus = Mods(rawValue: 4), comando = Mods(rawValue: 8)
    }
    private static let especiales: [Int: String] = [36: "↩", 76: "⌅", 48: "⇥", 49: "Espacio", 51: "⌫", 53: "esc", 117: "⌦", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟", 123: "←", 124: "→", 125: "↓", 126: "↑",
                                                     122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"]
    public static func texto(codigo: Int, caracter: String, _ m: Mods, segura: Bool) -> String? {
        guard !segura else { return nil }
        let atajo = m.contains(.comando) || m.contains(.control)
        let n: String
        if let e = especiales[codigo] {
            // El espacio y el borrado sueltos dirían cuánto se escribe.
            if !atajo, [49, 51, 117].contains(codigo) { return nil }
            n = e
        } else {
            // ⌥ o ⇧ con una letra escriben caracteres («@», «€»): también son texto.
            let c = caracter.uppercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
            guard atajo, !c.isEmpty else { return nil }
            n = c
        }
        return (m.contains(.control) ? "⌃" : "") + (m.contains(.opcion) ? "⌥" : "") + (m.contains(.mayus) ? "⇧" : "") + (m.contains(.comando) ? "⌘" : "") + n
    }
}
