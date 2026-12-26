import AppKit

/// Dibuja el documento. La vista previa y la exportación usan el mismo código.
public enum Pintor {
    // MARK: Tapado

    /// Generador simple y repetible para que el mosaico no baile al redibujar.
    struct Azar: RandomNumberGenerator {
        var s: UInt64
        mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
    }

    /// Color medio de los píxeles que rodean la zona por fuera. No lee nada de dentro, ni de otras zonas tapadas.
    static func entorno(_ i: CGImage, _ z: CGRect, tapados: [CGRect]) -> (CGFloat, CGFloat, CGFloat) {
        let imagen = CGRect(x: 0, y: 0, width: i.width, height: i.height)
        let v = z.intersection(imagen); guard !v.isNull, v.width >= 1, v.height >= 1 else { return (0.6, 0.6, 0.65) }
        var t = (0.0, 0.0, 0.0), n = 0.0
        let franjas = [CGRect(x: v.minX, y: z.minY - 2, width: v.width, height: 2), CGRect(x: v.minX, y: z.maxY, width: v.width, height: 2),
                       CGRect(x: z.minX - 2, y: v.minY, width: 2, height: v.height), CGRect(x: z.maxX, y: v.minY, width: 2, height: v.height)]
        for f in franjas {
            let q = f.intersection(imagen)
            guard !q.isNull, q.width >= 1, q.height >= 1, let c = i.cropping(to: q), let b = Imagen.bytes(c) else { continue }
            for y in 0..<c.height { for x in 0..<c.width {
                let p = CGPoint(x: q.minX + CGFloat(x) + 0.5, y: q.minY + CGFloat(y) + 0.5)
                if tapados.contains(where: { $0.contains(p) }) { continue }
                let k = (y * c.width + x) * 4
                t.0 += Double(b[k]); t.1 += Double(b[k + 1]); t.2 += Double(b[k + 2]); n += 255
            } }
        }
        return n == 0 ? (0.6, 0.6, 0.65) : (CGFloat(t.0 / n), CGFloat(t.1 / n), CGFloat(t.2 / n))
    }

    /// Mosaico inventado: solo depende del color de alrededor y del azar, nunca de lo que tapa.
    static func mosaico(_ an: Anotacion, _ d: Documento) -> CGImage? {
        let z = an.zonaTapada, bloque = max(6, min(z.width, z.height) / (an.tipo == .pixelar ? 5 : 3.5))
        let w = min(400, max(2, Int((z.width / bloque).rounded(.up)))), h = min(400, max(2, Int((z.height / bloque).rounded(.up))))
        let c = entorno(d.base.cg, z, tapados: d.tapados)
        let tinta: CGFloat = 0.3 * c.0 + 0.59 * c.1 + 0.11 * c.2 > 0.5 ? 0.12 : 0.9
        var g = Azar(s: an.semilla), b = Data(capacity: w * h * 4)
        for y in 0..<h { for _ in 0..<w {
            let borde = y == 0 || y == h - 1
            let k = CGFloat.random(in: 0...1, using: &g) * (borde ? 0.18 : 0.5)
            for v in [c.0, c.1, c.2] { b.append(UInt8(min(max(v + (tinta - v) * k, 0), 1) * 255)) }
            b.append(255)
        } }
        return Imagen.desdeBytes(b, w, h)
    }

    /// Mosaicos ya calculados, para no repetirlos en cada fotograma del editor.
    public final class Memoria {
        private var hechos: [UUID: (Anotacion, [CGRect], Foto, CGImage)] = [:]
        public init() {}
        func mosaico(_ a: Anotacion, _ d: Documento) -> CGImage? {
            let t = d.tapados
            if let h = hechos[a.id], h.0 == a, h.1 == t, h.2 == d.base { return h.3 }
            guard let m = Pintor.mosaico(a, d) else { return nil }
            if hechos.count > 300 { hechos.removeAll() }
            hechos[a.id] = (a, t, d.base, m)
            return m
        }
    }

    static func tapar(_ a: Anotacion, _ d: Documento, _ g: CGContext, _ m: Memoria?) {
        let z = a.zonaTapada
        guard z.width > 0, z.height > 0 else { return }
        g.saveGState()
        g.setShouldAntialias(false); g.setBlendMode(.normal)
        // Primero un relleno opaco: aunque el mosaico fallase, lo de debajo ya no está.
        g.setFillColor(a.tipo == .tapar ? a.ns.cgColor : CGColor(srgbRed: 0.6, green: 0.6, blue: 0.65, alpha: 1)); g.fill(z)
        if a.tipo != .tapar, let i = m?.mosaico(a, d) ?? mosaico(a, d) {
            g.clip(to: z); g.interpolationQuality = a.tipo == .pixelar ? .none : .high
            Imagen.dibujar(i, z, en: g)
        }
        g.restoreGState()
    }

    // MARK: Elementos

    public static func flecha(_ a: CGPoint, _ b: CGPoint, _ g: CGFloat) -> CGPath {
        let p = CGMutablePath(), l = hypot(b.x - a.x, b.y - a.y)
        guard l > 0.5 else { return p }
        let u = CGPoint(x: (b.x - a.x) / l, y: (b.y - a.y) / l), n = CGPoint(x: -u.y, y: u.x)
        let punta = min(g * 4.2, l * 0.6), ala = punta * 0.62, cuello = min(g * 0.62, ala * 0.5), cola = cuello * 0.35
        func q(_ s: CGFloat, _ t: CGFloat) -> CGPoint { CGPoint(x: a.x + u.x * s + n.x * t, y: a.y + u.y * s + n.y * t) }
        let base = l - punta
        p.addLines(between: [q(0, cola), q(base + punta * 0.14, cuello), q(base, ala), q(l, 0), q(base, -ala), q(base + punta * 0.14, -cuello), q(0, -cola)])
        p.closeSubpath()
        return p
    }

    static func curva(_ t: [CGPoint]) -> CGPath {
        let p = CGMutablePath()
        guard let a = t.first else { return p }
        p.move(to: a)
        if t.count < 3 { p.addLine(to: t.count > 1 ? t[1] : CGPoint(x: a.x + 0.01, y: a.y)); return p }
        for i in 1..<(t.count - 1) { p.addQuadCurve(to: CGPoint(x: (t[i].x + t[i + 1].x) / 2, y: (t[i].y + t[i + 1].y) / 2), control: t[i]) }
        p.addLine(to: t[t.count - 1])
        return p
    }

    static func base(_ d: Documento, _ g: CGContext) { Imagen.dibujar(d.base.cg, d.completa, en: g) }

    /// Dibuja los elementos en píxeles de la imagen. El contexto debe tener el origen arriba.
    public static func elementos(_ d: Documento, en g: CGContext, salvo: UUID? = nil, solo: UUID? = nil, memoria: Memoria? = nil) {
        let focos = d.anotaciones.filter { $0.tipo == .foco && $0.rect.width > 1 && $0.rect.height > 1 }
        var focoHecho = false
        for a in d.anotaciones where a.id != salvo && (solo == nil || a.id == solo) {
            g.saveGState(); defer { g.restoreGState() }
            g.setStrokeColor(a.ns.cgColor); g.setFillColor(a.ns.cgColor)
            g.setLineWidth(a.grosor); g.setLineCap(.round); g.setLineJoin(.round)
            let r = a.rect
            switch a.tipo {
            case .mover, .recortar: break
            case .flecha: g.addPath(flecha(a.a, a.b, a.grosor)); g.setLineWidth(a.grosor * 0.25); g.drawPath(using: .fillStroke)
            case .linea: g.move(to: a.a); g.addLine(to: a.b); g.strokePath()
            case .rectangulo:
                let e = min(a.grosor * 1.2, r.width / 2, r.height / 2)
                g.addPath(CGPath(roundedRect: r, cornerWidth: e, cornerHeight: e, transform: nil)); g.drawPath(using: a.relleno ? .fillStroke : .stroke)
            case .elipse: g.addEllipse(in: r); g.drawPath(using: a.relleno ? .fillStroke : .stroke)
            case .lapiz: g.addPath(curva(a.trazo)); g.strokePath()
            case .resaltador:
                g.setBlendMode(.multiply); g.setAlpha(0.55); g.setLineCap(.butt); g.setLineWidth(a.grosor * 4)
                g.addPath(curva(a.trazo)); g.strokePath()
            case .texto:
                let m = a.marco
                if a.relleno { g.addPath(CGPath(roundedRect: m, cornerWidth: a.letra * 0.28, cornerHeight: a.letra * 0.28, transform: nil)); g.fillPath() }
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true)
                a.cadena.draw(at: CGPoint(x: m.minX + a.margenTexto, y: m.minY + a.margenTexto / 2))
                NSGraphicsContext.restoreGraphicsState()
            case .paso:
                g.setShadow(offset: .zero, blur: a.letra * 0.2, color: CGColor(gray: 0, alpha: 0.35))
                g.fillEllipse(in: a.marco); g.setShadow(offset: .zero, blur: 0, color: nil)
                g.setStrokeColor(CGColor(gray: 1, alpha: 0.95)); g.setLineWidth(max(1, a.letra * 0.08)); g.strokeEllipse(in: a.marco.insetBy(dx: a.letra * 0.04, dy: a.letra * 0.04))
                let s = NSAttributedString(string: "\(a.numero)", attributes: [.font: a.fuente, .foregroundColor: a.sobre]), t = s.size()
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true)
                s.draw(at: CGPoint(x: a.a.x - t.width / 2, y: a.a.y - t.height / 2))
                NSGraphicsContext.restoreGraphicsState()
            case .desenfocar, .pixelar, .tapar: tapar(a, d, g, memoria)
            case .foco:
                if focoHecho { break }
                focoHecho = true
                // Todos los focos comparten una sola sombra.
                g.addRect(d.completa); g.clip()
                g.beginTransparencyLayer(auxiliaryInfo: nil)
                g.setFillColor(CGColor(gray: 0, alpha: 0.58)); g.fill(d.completa)
                g.setBlendMode(.clear)
                for f in focos { let e = min(12 * d.unidad, f.rect.width / 2, f.rect.height / 2); g.addPath(CGPath(roundedRect: f.rect, cornerWidth: e, cornerHeight: e, transform: nil)); g.fillPath() }
                g.endTransparencyLayer()
            case .lupa:
                guard r.width > 2, r.height > 2 else { break }
                g.saveGState()
                g.setShadow(offset: .zero, blur: 14 * d.unidad, color: CGColor(gray: 0, alpha: 0.45)); g.setFillColor(CGColor(gray: 1, alpha: 1)); g.fillEllipse(in: r)
                g.restoreGState()
                g.saveGState()
                g.addEllipse(in: r); g.clip()
                g.translateBy(x: r.midX, y: r.midY); g.scaleBy(x: a.aumento, y: a.aumento); g.translateBy(x: -r.midX, y: -r.midY)
                base(d, g)
                // La lupa amplía la captura ya tapada, nunca el original.
                for t in d.anotaciones where t.tipo.destruye { tapar(t, d, g, memoria) }
                g.restoreGState()
                g.setStrokeColor(CGColor(gray: 1, alpha: 1)); g.setLineWidth(max(2, a.grosor * 0.7)); g.strokeEllipse(in: r)
            case .imagen: if let f = a.foto { g.interpolationQuality = .high; Imagen.dibujar(f.cg, r, en: g) }
            }
        }
    }

    // MARK: Composición

    public struct Composicion: Equatable {
        public let total: CGSize, contenido: CGRect, radio: CGFloat
        public init(total: CGSize, contenido: CGRect, radio: CGFloat) { self.total = total; self.contenido = contenido; self.radio = radio }
    }

    /// Tamaño final y lugar de la captura dentro del fondo, en píxeles enteros.
    public static func componer(_ d: Documento) -> Composicion {
        let r = d.recorte.integral, f = d.fondo
        guard f.degradado != nil else { return Composicion(total: r.size, contenido: CGRect(origin: .zero, size: r.size), radio: 0) }
        let m = (max(r.width, min(r.height, r.width * 2)) * f.margen).rounded()
        var w = r.width + 2 * m, h = r.height + 2 * m
        if let k = f.proporcion { if w / h < k { w = (h * k).rounded() } else { h = (w / k).rounded() } }
        return Composicion(total: CGSize(width: w, height: h), contenido: CGRect(x: ((w - r.width) / 2).rounded(.down), y: ((h - r.height) / 2).rounded(.down), width: r.width, height: r.height),
                           radio: (min(r.width, r.height) * 0.1 * f.esquinas).rounded())
    }

    public static func fondo(_ d: Documento, _ c: Composicion, en g: CGContext) {
        guard let k = d.fondo.degradado else { return }
        let cs = k.colores.map { CGColor(srgbRed: CGFloat(($0 >> 16) & 255) / 255, green: CGFloat(($0 >> 8) & 255) / 255, blue: CGFloat($0 & 255) / 255, alpha: 1) }
        if let q = CGGradient(colorsSpace: Imagen.srgb, colors: cs as CFArray, locations: nil) {
            g.saveGState(); g.clip(to: CGRect(origin: .zero, size: c.total))
            g.drawLinearGradient(q, start: .zero, end: CGPoint(x: c.total.width, y: c.total.height), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            g.restoreGState()
        }
    }

    /// Dibuja la captura con sus esquinas y su sombra. La sombra sigue la forma real: las esquinas transparentes de una ventana se respetan.
    public static func enmarcar(_ d: Documento, _ c: Composicion, en g: CGContext, _ dibujo: () -> Void) {
        g.saveGState(); defer { g.restoreGState() }
        let conSombra = d.fondo.degradado != nil && d.fondo.sombra > 0
        if conSombra {
            let l = min(c.contenido.width, c.contenido.height), esc = abs(g.ctm.a)
            // Las sombras se miden en píxeles del contexto y hacia arriba.
            g.setShadow(offset: CGSize(width: 0, height: -l * 0.02 * esc), blur: l * 0.07 * d.fondo.sombra * esc, color: CGColor(gray: 0, alpha: 0.6 * d.fondo.sombra))
            g.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        if c.radio > 0 { g.addPath(CGPath(roundedRect: c.contenido, cornerWidth: c.radio, cornerHeight: c.radio, transform: nil)); g.clip() } else { g.clip(to: c.contenido) }
        dibujo()
        if conSombra { g.endTransparencyLayer() }
    }

    /// Imagen final, en una sola capa de píxeles: lo tapado y lo recortado no están en ella.
    public static func aplanar(_ d: Documento) -> CGImage? {
        let r = d.recorte.integral.intersection(d.completa), e = Imagen.espacio(d.base.cg)
        guard !r.isNull, let g = Imagen.contexto(Int(r.width), Int(r.height), espacio: e) else { return nil }
        g.translateBy(x: -r.minX, y: -r.minY)
        g.saveGState(); g.interpolationQuality = .none; g.setBlendMode(.copy); base(d, g); g.restoreGState()
        elementos(d, en: g)
        guard let i = g.makeImage() else { return nil }
        guard d.fondo.degradado != nil else { return i }
        let c = componer(d)
        guard let f = Imagen.contexto(Int(c.total.width), Int(c.total.height), espacio: e) else { return nil }
        fondo(d, c, en: f)
        enmarcar(d, c, en: f) { Imagen.dibujar(i, c.contenido, en: f) }
        return f.makeImage()
    }
}
