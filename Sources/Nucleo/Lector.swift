import CoreGraphics
import CoreText
import Foundation
import Vision

public struct Linea: Equatable {
    public let texto: String
    /// En píxeles, con el origen arriba.
    public let marco: CGRect
}
public struct Codigo: Equatable, Hashable { public let valor: String; public let marco: CGRect }

public enum DatoPersonal: String, CaseIterable {
    case correo, telefono, tarjeta
    public var plural: String { switch self { case .correo: "correos"; case .telefono: "teléfonos"; case .tarjeta: "tarjetas" } }
}
public struct Hallazgo: Equatable { public let tipo: DatoPersonal; public let marco: CGRect }

/// Lectura de texto y códigos con Vision, en el dispositivo.
public enum Lector {
    private static let tramo: CGFloat = 3200, solape: CGFloat = 240

    /// Las capturas largas se leen por tramos: Vision reduce las imágenes muy altas y perdería el texto pequeño.
    private static func tramos(_ i: CGImage) -> [CGRect] {
        let w = CGFloat(i.width), h = CGFloat(i.height)
        guard h > tramo * 1.25 else { return [CGRect(x: 0, y: 0, width: w, height: h)] }
        var r: [CGRect] = [], y: CGFloat = 0
        while y < h { r.append(CGRect(x: 0, y: y, width: w, height: min(tramo, h - y))); if y + tramo >= h { break }; y += tramo - solape }
        return r
    }

    private static func observar(_ i: CGImage, corregir: Bool, rapido: Bool = false) throws -> [(VNRecognizedText, CGRect, (CGRect) -> CGRect)] {
        var todo: [(VNRecognizedText, CGRect, (CGRect) -> CGRect)] = []
        for t in tramos(i) {
            guard let c = i.cropping(to: t) else { continue }
            let p = VNRecognizeTextRequest()
            p.recognitionLevel = rapido ? .fast : .accurate; p.usesLanguageCorrection = corregir; p.recognitionLanguages = ["es-ES", "en-US"]
            try VNImageRequestHandler(cgImage: c).perform([p])
            let conv = { (b: CGRect) in CGRect(x: t.minX + b.minX * t.width, y: t.minY + (1 - b.maxY) * t.height, width: b.width * t.width, height: b.height * t.height) }
            for o in p.results ?? [] {
                guard let m = o.topCandidates(1).first else { continue }
                let r = conv(o.boundingBox)
                // Lo leído dos veces en el solape se queda una.
                if t.minY > 0, r.midY < t.minY + solape, todo.contains(where: { let q = $0.1.intersection(r); return !q.isNull && q.width * q.height > 0.5 * r.width * r.height }) { continue }
                todo.append((m, r, conv))
            }
        }
        return todo
    }

    /// La lectura rápida confunde más letras, pero no necesita que macOS prepare nada.
    public static func lineas(_ i: CGImage, rapido: Bool = false) throws -> [Linea] {
        let l = try observar(i, corregir: true, rapido: rapido).map { Linea(texto: $0.0.string, marco: $0.1) }
        return l.sorted { abs($0.marco.midY - $1.marco.midY) > min($0.marco.height, $1.marco.height) * 0.5 ? $0.marco.midY < $1.marco.midY : $0.marco.minX < $1.marco.minX }
    }

    /// La primera lectura precisa de cada app en cada versión de macOS tarda cerca de un minuto: el sistema prepara el modelo y lo deja en la caché de la app.
    /// Se hace una vez, en segundo plano, antes de que haga falta.
    public static func preparar(_ d: UserDefaults) {
        let k = "textoPreparado", v = ProcessInfo.processInfo.operatingSystemVersionString
        guard d.string(forKey: k) != v, let g = Imagen.contexto(320, 80, volteado: false) else { return }
        g.setFillColor(CGColor(gray: 1, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: 320, height: 80))
        let t = NSAttributedString(string: "Hola, Instant", attributes: [NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 36, nil)])
        g.textPosition = CGPoint(x: 20, y: 28); CTLineDraw(CTLineCreateWithAttributedString(t), g)
        if let i = g.makeImage(), let l = try? lineas(i), !l.isEmpty { d.set(v, forKey: k) }
    }

    public static func texto(_ l: [Linea]) -> String {
        var s = "", antes: CGRect?
        for x in l {
            if let a = antes { s += abs(a.midY - x.marco.midY) < min(a.height, x.marco.height) * 0.5 ? "  " : x.marco.minY - a.maxY > a.height * 1.1 ? "\n\n" : "\n" }
            s += x.texto; antes = x.marco
        }
        return s
    }

    public static func codigos(_ i: CGImage) throws -> [Codigo] {
        var r: [Codigo] = []
        for t in tramos(i) {
            guard let c = i.cropping(to: t) else { continue }
            let p = VNDetectBarcodesRequest()
            try VNImageRequestHandler(cgImage: c).perform([p])
            for o in p.results ?? [] {
                guard let v = o.payloadStringValue, !r.contains(where: { $0.valor == v }) else { continue }
                let b = o.boundingBox
                r.append(Codigo(valor: v, marco: CGRect(x: b.minX * t.width, y: t.minY + (1 - b.maxY) * t.height, width: b.width * t.width, height: b.height * t.height)))
            }
        }
        return r
    }

    // MARK: Datos personales

    static func luhn(_ d: [Int]) -> Bool {
        var s = 0
        for (i, x) in d.reversed().enumerated() { let y = i % 2 == 1 ? x * 2 : x; s += y > 9 ? y - 9 : y }
        return s % 10 == 0
    }

    private static let correo = try! NSRegularExpression(pattern: #"[\p{L}0-9._%+\-]+\s?[@©]\s?[\p{L}0-9\-]+(?:\s?\.\s?[\p{L}0-9\-]+)*\s?\.\s?\p{L}{2,}"#)
    private static let tarjeta = try! NSRegularExpression(pattern: #"(?<!\d)(?:\d[ \-·.]{0,2}){12,18}\d(?!\d)"#)
    private static let telefono = try! NSRegularExpression(pattern: #"(?<![\d.,\-/:])(?:\+\s?\d{1,3}[ .\-]?)?(?:\(\d{1,4}\)[ .\-]?)?\d{2,4}(?:[ .\-]?\d{2,4}){1,4}(?![\d,/:]|[.\-]\d)"#)

    public static func buscarDatos(_ s: String) -> [(DatoPersonal, NSRange)] {
        let todo = NSRange(location: 0, length: (s as NSString).length)
        var r = correo.matches(in: s, range: todo).map { (DatoPersonal.correo, $0.range) }
        func libre(_ q: NSRange) -> Bool { !r.contains { NSIntersectionRange($0.1, q).length > 0 } }
        for m in tarjeta.matches(in: s, range: todo) where libre(m.range) {
            let t = (s as NSString).substring(with: m.range), d = t.compactMap(\.wholeNumberValue)
            // Una cifra mal leída rompe la comprobación: los grupos 4-4-4-4 se tapan igual.
            if luhn(d) || t.range(of: #"^\d{4}\D+\d{4}\D+\d{4}\D+\d{4}$"#, options: .regularExpression) != nil { r.append((.tarjeta, m.range)) }
        }
        for m in telefono.matches(in: s, range: todo) where libre(m.range) {
            let t = (s as NSString).substring(with: m.range), n = t.filter(\.isNumber).count
            let fecha = t.range(of: #"^(19|20)\d{2}[.\- ]\d{1,2}[.\- ]\d{1,2}$|^\d{1,2}[.\- ]\d{1,2}[.\- ](19|20)\d{2}$"#, options: .regularExpression) != nil
            // Miles con puntos («1.250.000») no son teléfonos.
            let miles = t.range(of: #"^\d{1,3}(\.\d{3})+$"#, options: .regularExpression) != nil
            if n >= 7, n <= 15, !fecha, !miles { r.append((.telefono, m.range)) }
        }
        return r
    }

    public static func datosPersonales(_ i: CGImage) throws -> [Hallazgo] {
        var r: [Hallazgo] = []
        let limite = CGRect(x: 0, y: 0, width: i.width, height: i.height)
        for (t, linea, conv) in try observar(i, corregir: false) {
            for (k, q) in buscarDatos(t.string) {
                guard let rango = Range(q, in: t.string) else { continue }
                let caja = (try? t.boundingBox(for: rango)).map { conv($0.boundingBox) } ?? linea
                let m = caja.insetBy(dx: -caja.height * 0.3, dy: -caja.height * 0.18).integral.intersection(limite)
                if !m.isNull { r.append(Hallazgo(tipo: k, marco: m)) }
            }
        }
        return r
    }
}
