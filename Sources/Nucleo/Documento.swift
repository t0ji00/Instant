import AppKit

public enum Herramienta: String, CaseIterable, Identifiable {
    case mover, recortar, flecha, rectangulo, elipse, linea, lapiz, resaltador, texto, paso, desenfocar, pixelar, tapar, foco, lupa, imagen
    public var id: String { rawValue }
    public var titulo: String {
        switch self {
        case .mover: "Mover"; case .recortar: "Recortar"; case .flecha: "Flecha"; case .rectangulo: "Rectángulo"; case .elipse: "Elipse"; case .linea: "Línea"
        case .lapiz: "Lápiz"; case .resaltador: "Resaltador"; case .texto: "Texto"; case .paso: "Paso numerado"; case .desenfocar: "Desenfocar"
        case .pixelar: "Pixelar"; case .tapar: "Tapar con color"; case .foco: "Foco"; case .lupa: "Lupa"; case .imagen: "Insertar imagen"
        }
    }
    public var simbolo: String {
        switch self {
        case .mover: "cursorarrow"; case .recortar: "crop"; case .flecha: "arrow.up.right"; case .rectangulo: "rectangle"; case .elipse: "circle"; case .linea: "line.diagonal"
        case .lapiz: "pencil.tip"; case .resaltador: "highlighter"; case .texto: "textformat"; case .paso: "1.circle"; case .desenfocar: "drop"
        case .pixelar: "squareshape.split.3x3"; case .tapar: "rectangle.fill"; case .foco: "circle.dashed.inset.filled"; case .lupa: "magnifyingglass"; case .imagen: "photo.badge.plus"
        }
    }
    /// Tecla para elegirla en el editor.
    public var tecla: Character? {
        switch self {
        case .mover: "v"; case .recortar: "c"; case .flecha: "a"; case .rectangulo: "r"; case .elipse: "o"; case .linea: "l"; case .lapiz: "p"; case .resaltador: "h"
        case .texto: "t"; case .paso: "n"; case .desenfocar: "b"; case .pixelar: "x"; case .tapar: "k"; case .foco: "f"; case .lupa: "g"; case .imagen: nil
        }
    }
    public var destruye: Bool { [.desenfocar, .pixelar, .tapar].contains(self) }
    public var esTrazo: Bool { self == .lapiz || self == .resaltador }
}

/// Imagen compartida por las copias del documento.
public struct Foto: Equatable {
    public let cg: CGImage
    public init(_ c: CGImage) { cg = c }
    public static func == (a: Foto, b: Foto) -> Bool { a.cg === b.cg }
}

/// Un elemento dibujado sobre la captura, en píxeles de la imagen con el origen arriba.
public struct Anotacion: Identifiable, Equatable {
    public var id = UUID()
    public var tipo: Herramienta
    public var a: CGPoint
    public var b: CGPoint
    public var trazo: [CGPoint] = []
    public var color: UInt32
    public var grosor: CGFloat
    public var relleno = false
    public var letra: CGFloat
    public var texto = ""
    public var numero = 1
    public var aumento: CGFloat = 2
    /// Azar del desenfoque y el pixelado. No depende de lo que hay debajo.
    public var semilla = UInt64.random(in: 1...UInt64.max)
    public var foto: Foto?

    public init(_ t: Herramienta, a: CGPoint, b: CGPoint, color: UInt32 = 0x8B5CF0, grosor: CGFloat = 8, letra: CGFloat = 40) {
        tipo = t; self.a = a; self.b = b; self.color = color; self.grosor = grosor; self.letra = letra
    }

    public var rect: CGRect { CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)) }
    /// Zona tapada, en píxeles enteros hacia fuera: ningún píxel del borde queda a medias.
    public var zonaTapada: CGRect { rect.integral }
    public var ns: NSColor { NSColor(srgbRed: CGFloat((color >> 16) & 255) / 255, green: CGFloat((color >> 8) & 255) / 255, blue: CGFloat(color & 255) / 255, alpha: 1) }
    /// Blanco o casi negro, lo que mejor se lea encima del color.
    public var sobre: NSColor {
        func f(_ s: UInt32) -> Double { let x = Double((color >> s) & 255) / 255; return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        let l = 0.2126 * f(16) + 0.7152 * f(8) + 0.0722 * f(0)
        return l > 0.4 ? NSColor(srgbRed: 0.08, green: 0.08, blue: 0.11, alpha: 1) : .white
    }
    public var fuente: NSFont {
        let f = NSFont.systemFont(ofSize: letra, weight: .bold)
        return f.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: letra) } ?? f
    }
    var cadena: NSAttributedString {
        let s = NSMutableParagraphStyle(); s.lineBreakMode = .byWordWrapping
        return NSAttributedString(string: texto.isEmpty ? " " : texto, attributes: [.font: fuente, .foregroundColor: relleno ? sobre : ns, .paragraphStyle: s])
    }
    /// Margen de la placa del texto con fondo.
    public var margenTexto: CGFloat { (letra * 0.3).rounded() }
    public var radioPaso: CGFloat { letra * 0.85 }

    public var marco: CGRect {
        switch tipo {
        case .texto:
            let t = cadena.size()
            return CGRect(x: a.x, y: a.y, width: ceil(t.width) + 2 * margenTexto, height: ceil(t.height) + margenTexto)
        case .paso: return CGRect(x: a.x - radioPaso, y: a.y - radioPaso, width: 2 * radioPaso, height: 2 * radioPaso)
        case .lapiz, .resaltador:
            guard let p = trazo.first else { return rect }
            var x0 = p.x, x1 = p.x, y0 = p.y, y1 = p.y
            for q in trazo { x0 = min(x0, q.x); x1 = max(x1, q.x); y0 = min(y0, q.y); y1 = max(y1, q.y) }
            return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        default: return rect
        }
    }
    /// Todo lo que pinta, con el grosor y la punta de la flecha.
    public var alcance: CGRect {
        switch tipo {
        case .flecha: marco.insetBy(dx: -grosor * 3.2, dy: -grosor * 3.2)
        case .resaltador: marco.insetBy(dx: -grosor * 2.5, dy: -grosor * 2.5)
        default: marco.insetBy(dx: -grosor - 2, dy: -grosor - 2)
        }
    }

    public func contiene(_ p: CGPoint, holgura h: CGFloat) -> Bool {
        let r = marco
        switch tipo {
        case .flecha, .linea: return Self.distancia(p, a, b) <= grosor / 2 + h
        case .lapiz, .resaltador:
            let g = (tipo == .resaltador ? grosor * 2 : grosor / 2) + h
            if trazo.count == 1 { return hypot(p.x - trazo[0].x, p.y - trazo[0].y) <= g }
            return r.insetBy(dx: -g, dy: -g).contains(p) && zip(trazo, trazo.dropFirst()).contains { Self.distancia(p, $0, $1) <= g }
        case .rectangulo where !relleno:
            let g = grosor / 2 + h
            return r.insetBy(dx: -g, dy: -g).contains(p) && !(r.width > 2 * g && r.height > 2 * g && r.insetBy(dx: g, dy: g).contains(p))
        case .elipse, .lupa:
            guard r.width > 0, r.height > 0 else { return false }
            let g = grosor / 2 + h
            func dentro(_ k: CGFloat) -> Bool {
                let w = r.width / 2 + k, e = r.height / 2 + k
                return w > 0 && e > 0 && pow((p.x - r.midX) / w, 2) + pow((p.y - r.midY) / e, 2) <= 1
            }
            return dentro(g) && (relleno || tipo == .lupa || !dentro(-g))
        default: return r.insetBy(dx: -h, dy: -h).contains(p)
        }
    }

    static func distancia(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y, l = dx * dx + dy * dy
        let t = l == 0 ? 0 : min(1, max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l))
        return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
    }

    public mutating func desplazar(_ dx: CGFloat, _ dy: CGFloat) {
        a.x += dx; a.y += dy; b.x += dx; b.y += dy
        for i in trazo.indices { trazo[i].x += dx; trazo[i].y += dy }
    }

    /// Lleva el elemento de su marco actual a otro.
    public mutating func encajar(_ n: CGRect) {
        let v = marco
        func t(_ p: CGPoint) -> CGPoint {
            CGPoint(x: n.minX + (v.width > 0 ? (p.x - v.minX) / v.width * n.width : 0), y: n.minY + (v.height > 0 ? (p.y - v.minY) / v.height * n.height : 0))
        }
        switch tipo {
        case .texto:
            letra = min(max(8, letra * (v.height > 0 ? n.height / v.height : 1)), 800); a = n.origin
        case .paso:
            letra = min(max(8, letra * (v.height > 0 ? n.height / v.height : 1)), 800); a = CGPoint(x: n.midX, y: n.midY)
        case .lapiz, .resaltador: trazo = trazo.map(t)
        default: a = n.origin; b = CGPoint(x: n.maxX, y: n.maxY)
        }
    }
    public var guardaProporcion: Bool { [.texto, .paso, .imagen].contains(tipo) }
}

public struct Degradado: Equatable, Identifiable {
    public let nombre: String
    public let colores: [UInt32]
    public var id: String { nombre }
    public static let todos: [Degradado] = [
        .init(nombre: "Violeta", colores: [0x5B67F8, 0x8B5CF0, 0xD66BD0]), .init(nombre: "Atardecer", colores: [0x7A3FB5, 0xEE5D7A, 0xFFB36B]),
        .init(nombre: "Aurora", colores: [0x1FA2A6, 0x4F8DF5, 0x8B5CF0]), .init(nombre: "Menta", colores: [0xB8F0D2, 0x5CC8B8]),
        .init(nombre: "Melocotón", colores: [0xFFE0C7, 0xFFB199]), .init(nombre: "Cielo", colores: [0xD6E9FF, 0x8FB8FF]),
        .init(nombre: "Noche", colores: [0x14152B, 0x2C2A5A, 0x55408F]), .init(nombre: "Grafito", colores: [0x3A3B45, 0x15161C]),
        .init(nombre: "Papel", colores: [0xF7F5F0, 0xE6E1D6]), .init(nombre: "Blanco", colores: [0xFFFFFF, 0xFFFFFF]),
    ]
}

public struct FondoCaptura: Equatable {
    public var degradado: Degradado?
    /// Margen, como fracción del lado mayor de la captura.
    public var margen: CGFloat = 0.07
    public var esquinas: CGFloat = 0.3
    public var sombra: CGFloat = 0.6
    public var proporcion: CGFloat?
    public init() {}
}

public struct Documento: Equatable {
    public var base: Foto
    public var recorte: CGRect
    public var anotaciones: [Anotacion] = []
    public var fondo = FondoCaptura()
    public init(_ i: CGImage) { base = Foto(i); recorte = CGRect(x: 0, y: 0, width: i.width, height: i.height) }

    public var completa: CGRect { CGRect(x: 0, y: 0, width: base.cg.width, height: base.cg.height) }
    /// Tamaños de partida proporcionados a la imagen.
    public var unidad: CGFloat { min(max(sqrt(completa.width * min(completa.height, completa.width * 1.5)) / 1100, 0.5), 4) }
    public var siguientePaso: Int { (anotaciones.filter { $0.tipo == .paso }.map(\.numero).max() ?? 0) + 1 }
    public var tapados: [CGRect] { anotaciones.filter { $0.tipo.destruye }.map(\.zonaTapada) }

    public func tocada(_ p: CGPoint, holgura: CGFloat) -> UUID? { anotaciones.last { $0.tipo != .foco && $0.contiene(p, holgura: holgura) }?.id ?? anotaciones.last { $0.tipo == .foco && $0.contiene(p, holgura: holgura) }?.id }
    public subscript(id: UUID?) -> Anotacion? {
        get { anotaciones.first { $0.id == id } }
        set { guard let i = anotaciones.firstIndex(where: { $0.id == id }) else { return }; if let newValue { anotaciones[i] = newValue } else { anotaciones.remove(at: i) } }
    }
    /// Al borrar un paso, los siguientes se renumeran.
    public mutating func borrar(_ id: UUID) {
        guard let q = self[id] else { return }
        self[id] = nil
        if q.tipo == .paso { for i in anotaciones.indices where anotaciones[i].tipo == .paso && anotaciones[i].numero > q.numero { anotaciones[i].numero -= 1 } }
    }
}

/// Deshacer y rehacer por copias. Las imágenes se comparten, así que cada paso ocupa muy poco.
public struct Pila<T: Equatable> {
    public private(set) var actual: T
    private var atras: [T] = [], adelante: [T] = []
    public init(_ v: T) { actual = v }
    public var puedeDeshacer: Bool { !atras.isEmpty }
    public var puedeRehacer: Bool { !adelante.isEmpty }
    public mutating func cambiar(_ v: T) {
        guard v != actual else { return }
        atras.append(actual); if atras.count > 200 { atras.removeFirst() }
        adelante = []; actual = v
    }
    public mutating func deshacer() { if let v = atras.popLast() { adelante.append(actual); actual = v } }
    public mutating func rehacer() { if let v = adelante.popLast() { atras.append(actual); actual = v } }
}
