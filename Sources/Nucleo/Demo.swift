import AppKit
import CoreImage

/// Escritorio inventado que hace de pantalla en las pruebas y demostraciones. Nada sale de la pantalla real.
public final class FuenteDemo: FuenteCaptura {
    public static let tamano = CGSize(width: 1440, height: 900)
    public let info = PantallaInfo(id: 1, marco: CGRect(origin: .zero, size: FuenteDemo.tamano), escala: 2)
    public var permitida = true
    public lazy var escritorio: CGImage = Demo.escritorio()
    public init() {}
    public func pantallas() async throws -> [PantallaInfo] { [info] }
    public func ventanas() async throws -> [VentanaInfo] { Demo.ventanas }
    public func pantalla(_ p: PantallaInfo) async throws -> CGImage { escritorio }
    public func ventana(_ v: VentanaInfo, escala: CGFloat) async throws -> CGImage {
        let m = v.marco
        guard let i = Imagen.recortar(escritorio, CGRect(x: m.minX * 2, y: m.minY * 2, width: m.width * 2, height: m.height * 2)),
              let g = Imagen.contexto(i.width, i.height) else { throw FalloCaptura.noDisponible }
        g.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: i.width, height: i.height), cornerWidth: 28, cornerHeight: 28, transform: nil)); g.clip()
        Imagen.dibujar(i, CGRect(x: 0, y: 0, width: i.width, height: i.height), en: g)
        return g.makeImage()!
    }
    public func secuencia(_ p: PantallaInfo, zona: CGRect) -> AsyncThrowingStream<CGImage, Error> {
        AsyncThrowingStream { c in
            let t = Task {
                let pag = Demo.pagina(), h = 1200
                for y in stride(from: 0, through: pag.height - h, by: 260) {
                    if Task.isCancelled { break }
                    if let f = Demo.fotograma(pag, y: y, alto: h) { c.yield(f) }
                    try? await Task.sleep(nanoseconds: 60_000_000)
                }
                c.finish()
            }
            c.onTermination = { _ in t.cancel() }
        }
    }
}

public enum Demo {
    static func color(_ h: UInt32, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
    static func fuente(_ t: CGFloat, _ w: NSFont.Weight = .regular) -> NSFont { .systemFont(ofSize: t, weight: w) }

    static func escribir(_ s: String, _ x: CGFloat, _ y: CGFloat, _ t: CGFloat, _ w: NSFont.Weight = .regular, _ c: UInt32 = 0x1B1C24, ancho: CGFloat = 0, en g: CGContext) {
        NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true)
        let p = NSMutableParagraphStyle(); p.lineSpacing = t * 0.28
        let a = NSAttributedString(string: s, attributes: [.font: fuente(t, w), .foregroundColor: NSColor(cgColor: color(c))!, .paragraphStyle: p])
        if ancho > 0 { a.draw(with: CGRect(x: x, y: y, width: ancho, height: 2000), options: .usesLineFragmentOrigin) } else { a.draw(at: CGPoint(x: x, y: y)) }
    }
    static func caja(_ r: CGRect, _ radio: CGFloat, _ c: CGColor, en g: CGContext) {
        g.setFillColor(c); g.addPath(CGPath(roundedRect: r, cornerWidth: min(radio, r.width / 2), cornerHeight: min(radio, r.height / 2), transform: nil)); g.fillPath()
    }

    public static func qr(_ s: String, lado: Int) -> CGImage? {
        guard let f = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        f.setValue(Data(s.utf8), forKey: "inputMessage"); f.setValue("M", forKey: "inputCorrectionLevel")
        guard let o = f.outputImage else { return nil }
        let k = CGFloat(lado) / o.extent.width
        return CIContext().createCGImage(o.samplingNearest().transformed(by: CGAffineTransform(scaleX: k, y: k)), from: CGRect(x: 0, y: 0, width: lado, height: lado))
    }

    public static let ventanas = [
        VentanaInfo(id: 11, titulo: "Reserva del taller", app: "Notas", marco: CGRect(x: 120, y: 110, width: 640, height: 520)),
        VentanaInfo(id: 12, titulo: "Visitas de la semana", app: "Panel", marco: CGRect(x: 700, y: 250, width: 600, height: 440)),
    ]

    static func marcoVentana(_ v: VentanaInfo, _ fondo: UInt32, en g: CGContext) {
        g.saveGState()
        g.setShadow(offset: CGSize(width: 0, height: -36), blur: 80, color: color(0, 0.45))
        caja(v.marco, 14, color(fondo), en: g)
        g.restoreGState()
        for (i, c) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() { g.setFillColor(color(UInt32(c))); g.fillEllipse(in: CGRect(x: v.marco.minX + 16 + CGFloat(i) * 20, y: v.marco.minY + 15, width: 12, height: 12)) }
    }

    public static func escritorio() -> CGImage {
        let t = FuenteDemo.tamano, g = Imagen.contexto(Int(t.width * 2), Int(t.height * 2))!
        g.scaleBy(x: 2, y: 2)
        let q = CGGradient(colorsSpace: Imagen.srgb, colors: [color(0x2B2F77), color(0x7D4FB8), color(0xE98A7B), color(0xFFD0A0)] as CFArray, locations: [0, 0.45, 0.8, 1])!
        g.drawLinearGradient(q, start: .zero, end: CGPoint(x: t.width * 0.35, y: t.height), options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
        g.setFillColor(color(0xFFF1DC, 0.9)); g.fillEllipse(in: CGRect(x: 1080, y: 110, width: 96, height: 96))
        for (y, c, a) in [(690.0, 0x5B3C86, 60.0), (760.0, 0x3E2A66, 46.0), (825.0, 0x261B45, 30.0)] {
            let p = CGMutablePath(); p.move(to: CGPoint(x: 0, y: t.height))
            for x in stride(from: 0.0, through: Double(t.width), by: 8) { p.addLine(to: CGPoint(x: x, y: y + sin(x / 170 + y) * a + sin(x / 61) * a * 0.25)) }
            p.addLine(to: CGPoint(x: t.width, y: t.height)); p.closeSubpath()
            g.setFillColor(color(UInt32(c))); g.addPath(p); g.fillPath()
        }
        g.setFillColor(color(0x15162A, 0.35)); g.fill(CGRect(x: 0, y: 0, width: t.width, height: 28))
        escribir("Notas    Archivo    Edición    Visualización    Ventana", 22, 6, 13, .medium, 0xFFFFFF, en: g)
        escribir("vie 25 dic  10:24", 1310, 6, 13, .medium, 0xFFFFFF, en: g)

        let p = ventanas[1], m = p.marco
        marcoVentana(p, 0x1C1D2B, en: g)
        escribir(p.titulo, m.minX + 90, m.minY + 12, 14, .semibold, 0xF2F2F7, en: g)
        escribir("Visitas", m.minX + 28, m.minY + 60, 13, .medium, 0x9EA0B4, en: g)
        escribir("12.480", m.minX + 28, m.minY + 78, 38, .bold, 0xFFFFFF, en: g)
        escribir("+18 % frente a la semana pasada", m.minX + 178, m.minY + 100, 13, .medium, 0x6FD6A0, en: g)
        for (i, h) in [120.0, 165, 140, 210, 188, 236, 176].enumerated() {
            let x = m.minX + 34 + CGFloat(i) * 78
            caja(CGRect(x: x, y: m.maxY - 48 - h, width: 48, height: h), 9, color(i == 5 ? 0x8B5CF0 : 0x44466A), en: g)
            escribir(["Lun", "Mar", "Mié", "Jue", "Vie", "Sáb", "Dom"][i], x + 11, m.maxY - 38, 12, .medium, 0x9EA0B4, en: g)
        }

        let n = ventanas[0], z = n.marco
        marcoVentana(n, 0xFFFFFF, en: g)
        escribir(n.titulo, z.minX + 90, z.minY + 12, 14, .semibold, 0x3A3B45, en: g)
        g.setFillColor(color(0xE9E9EF)); g.fill(CGRect(x: z.minX, y: z.minY + 42, width: z.width, height: 1))
        escribir("Taller de cerámica", z.minX + 36, z.minY + 66, 28, .bold, en: g)
        escribir("Sábado 16 de enero, de 10:00 a 13:00. Plaza confirmada para dos personas. Traer delantal y ropa cómoda.", z.minX + 36, z.minY + 112, 15, .regular, 0x3A3B45, ancho: 560, en: g)
        for (i, f) in [("Nombre", "Lucía Ejemplo"), ("Correo", "lucia.ejemplo@example.com"), ("Teléfono", "+34 600 123 456"), ("Tarjeta", "4111 1111 1111 1111"), ("Importe", "48,50 €")].enumerated() {
            let y = z.minY + 186 + CGFloat(i) * 40
            caja(CGRect(x: z.minX + 28, y: y - 8, width: 400, height: 34), 8, color(i % 2 == 0 ? 0xF4F4F9 : 0xFFFFFF), en: g)
            escribir(f.0, z.minX + 40, y, 15, .medium, 0x7A7B88, en: g); escribir(f.1, z.minX + 150, y, 15, .medium, en: g)
        }
        if let c = qr("https://example.com/taller/entrada-2048", lado: 260) { Imagen.dibujar(c, CGRect(x: z.minX + 466, y: z.minY + 190, width: 130, height: 130), en: g) }
        escribir("Tu entrada", z.minX + 496, z.minY + 330, 13, .medium, 0x7A7B88, en: g)
        caja(CGRect(x: z.minX + 36, y: z.minY + 420, width: 150, height: 40), 20, color(0x8B5CF0), en: g)
        escribir("Ver detalles", z.minX + 66, z.minY + 431, 15, .semibold, 0xFFFFFF, en: g)
        return g.makeImage()!
    }

    /// Página alta con párrafos distintos, zonas en blanco e imágenes, para probar la captura larga.
    public static func pagina(ancho: Int = 1000, secciones: Int = 14) -> CGImage {
        let alto = secciones * 420
        let g = Imagen.contexto(ancho, alto)!
        g.setFillColor(color(0xFFFFFF)); g.fill(CGRect(x: 0, y: 0, width: ancho, height: alto))
        let temas = ["Preparar el barro", "Centrar la pieza", "Levantar paredes", "Dar forma", "Secado lento", "Primera cocción", "Esmaltes", "Segunda cocción", "Errores comunes", "Materiales", "Limpieza", "Colores", "Ideas", "Para terminar"]
        for s in 0..<secciones {
            let y = CGFloat(s * 420)
            escribir("\(s + 1). \(temas[s % temas.count])", 60, y + 40, 38, .bold, en: g)
            escribir("Paso \(s + 1) de \(secciones): deja reposar la pieza \(7 + s * 3) minutos y revisa el borde número \(s * 17 + 4). Si aparece una grieta, humedece la zona y alísala con el dedo antes de seguir.", 60, y + 100, 24, .regular, 0x3A3B45, ancho: CGFloat(ancho - 320), en: g)
            caja(CGRect(x: CGFloat(ancho) - 220, y: y + 60, width: 160, height: 160), 24, color([0x8B5CF0, 0xF0904C, 0x3FB3AC, 0xEE4699, 0x4FA9F5][s % 5]), en: g)
            caja(CGRect(x: 60, y: y + 300, width: CGFloat(200 + (s * 83) % 500), height: 14), 7, color(0xD9DAE4), en: g)
        }
        return g.makeImage()!
    }

    /// Lo que se vería de la página desplazada, con cabecera y pie fijos opcionales.
    public static func fotograma(_ p: CGImage, y: Int, alto: Int, cabecera: Int = 90, pie: Int = 70) -> CGImage? {
        guard let g = Imagen.contexto(p.width, alto), let t = p.cropping(to: CGRect(x: 0, y: y, width: p.width, height: alto - cabecera - pie)) else { return nil }
        g.interpolationQuality = .none
        Imagen.dibujar(t, CGRect(x: 0, y: cabecera, width: p.width, height: t.height), en: g)
        let w = CGFloat(p.width)
        if cabecera > 0 { g.setFillColor(color(0x1C1D2B)); g.fill(CGRect(x: 0, y: 0, width: Int(w), height: cabecera)); escribir("Guía de cerámica", 40, CGFloat(cabecera) / 2 - 20, 32, .bold, 0xFFFFFF, en: g) }
        if pie > 0 { g.setFillColor(color(0xEDEAFB)); g.fill(CGRect(x: 0, y: alto - pie, width: Int(w), height: pie)); escribir("Inicio      Buscar      Guardados", 40, CGFloat(alto - pie) + 18, 26, .medium, 0x55408F, en: g) }
        return g.makeImage()
    }
}
