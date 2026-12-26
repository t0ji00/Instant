import AppKit
import Nucleo
import SwiftUI

final class ModeloEditor: ObservableObject {
    @Published private(set) var pila: Pila<Documento>
    /// Cambio a medias mientras se arrastra; al soltar pasa a la pila.
    var vivo: Documento?
    @Published var herramienta: Herramienta = .mover { didSet { if herramienta != oldValue { alCambiarHerramienta(oldValue) } } }
    @Published var elegida: UUID? { didSet { if elegida != oldValue { tomarEstilo(); lienzo?.pintarTodo() } } }
    @Published var color: UInt32 = 0xEB4D3D
    @Published var grosor: CGFloat
    @Published var letra: CGFloat
    @Published var relleno = false
    @Published var aumento: CGFloat = 2
    @Published var verFondo = false
    @Published var buscando = false
    @Published var nota: Nota?
    @Published var zoom: CGFloat = 1
    @Published var proporcionRecorte: Proporcion = .libre { didSet { ajustarRecorte() } }
    /// Recorte que se está eligiendo.
    @Published var recorte: CGRect?
    weak var lienzo: Lienzo?
    let captura: Captura
    var exportado: Documento
    /// Copia del historial que aún muestra lo tapado.
    private(set) var origen: Ficha?

    struct Nota: Equatable { var texto: String; var boton: String?; static func == (a: Nota, b: Nota) -> Bool { a.texto == b.texto && a.boton == b.boton }; var accion: () -> Void = {} }

    init(_ c: Captura) {
        captura = c
        let d = Documento(c.imagen)
        pila = Pila(d); exportado = d; grosor = (7 * d.unidad).rounded(); letra = (34 * d.unidad).rounded()
    }

    var doc: Documento { vivo ?? pila.actual }
    var actual: Anotacion? { doc[elegida] }
    var pendiente: Bool { pila.actual != exportado }

    func cambiar(_ f: (inout Documento) -> Void) { var d = pila.actual; f(&d); vivo = nil; pila.cambiar(d); lienzo?.pintarTodo() }
    func probar(_ f: (inout Documento) -> Void) { var d = doc; f(&d); vivo = d }
    func fijar() { if let v = vivo { vivo = nil; pila.cambiar(v) } }
    func deshacer() { vivo = nil; pila.deshacer(); if doc[elegida] == nil { elegida = nil }; lienzo?.pintarTodo() }
    func rehacer() { vivo = nil; pila.rehacer(); if doc[elegida] == nil { elegida = nil }; lienzo?.pintarTodo() }
    func borrar() { guard let e = elegida else { return }; elegida = nil; cambiar { $0.borrar(e) } }
    func duplicar() {
        guard var a = actual else { return }
        a.id = UUID(); a.desplazar(24 * doc.unidad, 24 * doc.unidad); if a.tipo == .paso { a.numero = doc.siguientePaso }
        cambiar { $0.anotaciones.append(a) }; elegida = a.id
    }

    private func tomarEstilo() {
        guard let a = actual else { return }
        if !a.tipo.destruye || a.tipo == .tapar, a.tipo != .foco, a.tipo != .imagen, a.tipo != .lupa { color = a.color }
        if a.tipo == .texto || a.tipo == .paso { letra = a.letra } else if !a.tipo.destruye, a.tipo != .foco, a.tipo != .imagen { grosor = a.grosor }
        if [.rectangulo, .elipse, .texto].contains(a.tipo) { relleno = a.relleno }
        if a.tipo == .lupa { aumento = a.aumento }
    }
    /// Aplica los controles al elemento elegido. Con `vivo`, sin anotarlo todavía para deshacer.
    func aplicarEstilo(vivo: Bool = false) {
        guard var a = actual else { return }
        a.color = color; a.relleno = relleno; a.aumento = aumento
        if a.tipo == .texto || a.tipo == .paso { a.letra = letra } else { a.grosor = grosor }
        if vivo { probar { $0[a.id] = a }; lienzo?.pintarTodo() } else { cambiar { $0[a.id] = a } }
    }

    private func alCambiarHerramienta(_ antes: Herramienta) {
        lienzo?.terminarTexto()
        if antes == .recortar { aplicarRecorte() }
        if herramienta == .recortar { recorte = doc.recorte }
        if herramienta != .mover { elegida = nil }
        lienzo?.recolocar()
    }
    func aplicarRecorte() {
        guard let r = recorte?.integral else { return }
        recorte = nil; proporcionRecorte = .libre
        if r.width >= 2, r.height >= 2 { cambiar { $0.recorte = r } }
    }
    private func ajustarRecorte() {
        guard let r = recorte, let k = proporcionRecorte.valor else { return }
        var w = r.width, h = w / k
        if h > r.height { h = r.height; w = h * k }
        recorte = CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h); lienzo?.pintarTodo()
    }

    func taparDatos() {
        guard !buscando else { return }
        buscando = true
        let i = doc.base.cg
        Task { @MainActor in
            let h = await Task.detached(priority: .userInitiated) { try? Lector.datosPersonales(i) }.value
            buscando = false
            guard let h else { nota = Nota(texto: "No se pudo leer la captura. Tapa los datos a mano."); return }
            let nuevos = h.filter { x in !doc.tapados.contains { $0.contains(x.marco) } }
            cambiar { d in d.anotaciones += nuevos.map { Anotacion(.pixelar, a: $0.marco.origin, b: CGPoint(x: $0.marco.maxX, y: $0.marco.maxY)) } }
            let cuentas = DatoPersonal.allCases.compactMap { t -> String? in let n = nuevos.filter { $0.tipo == t }.count; return n == 0 ? nil : "\(n) \(n == 1 ? t.singular : t.plural)" }
            nota = Nota(texto: cuentas.isEmpty ? "No he encontrado correos, teléfonos ni tarjetas nuevos. Repásala por si acaso." : "Tapado: \(cuentas.joined(separator: ", ")). Repasa el resto: puede quedar alguno.")
        }
    }

    /// Imagen final. Si hay algo tapado y el original sigue en el historial, lo avisa.
    func exportar() -> CGImage? {
        lienzo?.terminarTexto()
        if herramienta == .recortar { herramienta = .mover }
        fijar()
        let d = pila.actual
        guard let i = Pintor.aplanar(d) else { return nil }
        if d != exportado, Ajustes.yo.historial, !captura.privada { Archivador.guardar(Captura(i, modo: captura.modo, escala: captura.escala)) }
        exportado = d
        if !d.tapados.isEmpty, let f = captura.ficha {
            nota = Nota(texto: "El original sin tapar sigue en tu historial.", boton: "Llevar a la Papelera") { [weak self] in
                do { try Entorno.historial.borrar(f); self?.captura.ficha = nil; self?.nota = Nota(texto: "El original está en la Papelera. Vacíala para borrarlo del todo.") } catch { self?.nota = Nota(texto: "No se pudo mover: \(error.localizedDescription)") }
            }
        }
        return i
    }
}
extension DatoPersonal { var singular: String { switch self { case .correo: "correo"; case .telefono: "teléfono"; case .tarjeta: "tarjeta" } } }

/// Donde se dibuja. La captura con su fondo se guarda ya escalada, así cada fotograma solo repinta la parte que cambia.
final class Lienzo: NSView, NSTextViewDelegate {
    let m: ModeloEditor
    private let memoria = Pintor.Memoria()
    private var capa: (CGImage, Documento, CGFloat)?
    private var fija: (CGImage, Documento, CGFloat)?
    private(set) var k: CGFloat = 1            // puntos de vista por píxel de imagen
    private var origen = CGPoint.zero          // esquina de la imagen completa en la vista
    private var zonaVisible = CGRect.zero      // recorte, en la vista
    private var comp = Pintor.Composicion(total: .zero, contenido: .zero, radio: 0)
    private var esquina = CGPoint.zero
    private var ajustado = true

    private enum Gesto { case nada, crear(CGPoint), mover(CGPoint, Anotacion), punta(Bool, Anotacion), tirador(Tirador, Anotacion), recorte(Tirador, CGRect), moverRecorte(CGPoint, CGRect), crearRecorte(CGPoint) }
    private var gesto = Gesto.nada
    private var editor: NSTextView?
    private(set) var editando: UUID?

    init(_ m: ModeloEditor) {
        self.m = m
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        m.lienzo = self
        registerForDraggedTypes([.fileURL, .png, .tiff])
        setAccessibilityLabel("Captura"); setAccessibilityRole(.image)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { false }

    // MARK: Colocación

    private var visto: Documento {
        var d = m.doc
        if m.herramienta == .recortar { d.recorte = d.completa; d.fondo.degradado = nil }
        return d
    }
    func recolocar() {
        guard let s = enclosingScrollView else { return }
        let d = visto, c = Pintor.componer(d), v = s.contentView.bounds.size, margen: CGFloat = 28
        if ajustado {
            // Las capturas largas se ajustan al ancho y se desplazan.
            let porAncho = (v.width - 2 * margen) / c.total.width, porAlto = (v.height - 2 * margen) / c.total.height
            k = min(c.total.height > c.total.width * 2.5 ? porAncho : min(porAncho, porAlto), 1 / m.captura.escala)
            k = max(k, 0.02)
        }
        let t = CGSize(width: c.total.width * k, height: c.total.height * k)
        let f = CGSize(width: max(v.width, t.width + 2 * margen), height: max(v.height, t.height + 2 * margen))
        if frame.size != f { setFrameSize(f) }
        comp = c
        esquina = CGPoint(x: ((f.width - t.width) / 2).rounded(), y: ((f.height - t.height) / 2).rounded())
        let r = d.recorte.integral
        origen = CGPoint(x: esquina.x + (c.contenido.minX - r.minX) * k, y: esquina.y + (c.contenido.minY - r.minY) * k)
        zonaVisible = CGRect(x: esquina.x + c.contenido.minX * k, y: esquina.y + c.contenido.minY * k, width: c.contenido.width * k, height: c.contenido.height * k)
        let z = k * m.captura.escala; if m.zoom != z { DispatchQueue.main.async { [m] in m.zoom = z } }
        colocarEditor(); needsDisplay = true
    }
    func ampliar(_ f: CGFloat?) {
        ajustado = f == nil
        if let f { k = min(max(k * f, 0.03), 8 / m.captura.escala) }
        recolocar()
    }
    override func magnify(with e: NSEvent) { ampliar(1 + e.magnification) }
    func pintarTodo() { if Pintor.componer(visto) != comp { recolocar() } else { recolocarOrigen() }; needsDisplay = true }
    private func recolocarOrigen() { let r = visto.recorte.integral; origen = CGPoint(x: esquina.x + (comp.contenido.minX - r.minX) * k, y: esquina.y + (comp.contenido.minY - r.minY) * k) }
    func aImagen(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - origen.x) / k, y: (p.y - origen.y) / k) }
    func aVista(_ p: CGPoint) -> CGPoint { CGPoint(x: origen.x + p.x * k, y: origen.y + p.y * k) }
    func aVista(_ r: CGRect) -> CGRect { CGRect(origin: aVista(r.origin), size: CGSize(width: r.width * k, height: r.height * k)) }

    // MARK: Pintar

    /// Borde alrededor de la captura donde cabe su sombra, en puntos.
    private static let orla: CGFloat = 28
    /// Fondo, sombra y captura, a la escala de la pantalla.
    private func base(_ d: Documento, _ esc: CGFloat) -> CGImage? {
        var q = d; q.anotaciones = []
        if let c = capa, c.1 == q, c.2 == k * esc { return c.0 }
        let o = Self.orla, w = Int(((comp.total.width * k + 2 * o) * esc).rounded(.up)), h = Int(((comp.total.height * k + 2 * o) * esc).rounded(.up))
        guard w * h < 40_000_000, let g = Imagen.contexto(w, h, espacio: Imagen.espacio(d.base.cg)) else { return nil }
        if d.fondo.degradado == nil { g.setShadow(offset: CGSize(width: 0, height: -5 * esc), blur: 20 * esc, color: CGColor(gray: 0, alpha: 0.35)) }
        g.translateBy(x: o * esc, y: o * esc); g.scaleBy(x: k * esc, y: k * esc)
        pintarBase(q, g)
        guard let i = g.makeImage() else { return nil }
        capa = (i, q, k * esc); return i
    }
    /// Mientras se dibuja un elemento nuevo, lo demás se guarda ya pintado. `nil` si el nuevo cambia el aspecto de otros.
    private func quieto(_ d: Documento, _ esc: CGFloat) -> CGImage? {
        guard let id = enCurso, let a = d.anotaciones.last, a.id == id, !d.anotaciones.contains(where: { $0.tipo == .foco }),
              !(a.tipo.destruye && d.anotaciones.dropLast().contains { $0.tipo.destruye || $0.tipo == .lupa }) else { fija = nil; return nil }
        var q = d; q.anotaciones.removeLast()
        if let f = fija, f.1 == q, f.2 == k * esc { return f.0 }
        guard let b = base(d, esc), let g = Imagen.contexto(b.width, b.height, espacio: Imagen.espacio(d.base.cg)) else { return nil }
        Imagen.dibujar(b, CGRect(x: 0, y: 0, width: b.width, height: b.height), en: g)
        g.translateBy(x: Self.orla * esc, y: Self.orla * esc); g.scaleBy(x: k * esc, y: k * esc); g.addPath(CGPath(roundedRect: comp.contenido, cornerWidth: comp.radio, cornerHeight: comp.radio, transform: nil)); g.clip()
        let r = q.recorte.integral; g.translateBy(x: comp.contenido.minX - r.minX, y: comp.contenido.minY - r.minY)
        Pintor.elementos(q, en: g, memoria: memoria)
        guard let i = g.makeImage() else { return nil }
        fija = (i, q, k * esc); return i
    }
    private func pintarBase(_ d: Documento, _ g: CGContext) {
        Pintor.fondo(d, comp, en: g)
        g.interpolationQuality = .high
        let r = d.recorte.integral
        Pintor.enmarcar(d, comp, en: g) { Imagen.dibujar(d.base.cg, CGRect(x: comp.contenido.minX - r.minX, y: comp.contenido.minY - r.minY, width: d.completa.width, height: d.completa.height), en: g) }
    }

    override func draw(_ sucio: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        pintar(en: g, esc: window?.backingScaleFactor ?? 2)
    }
    func pintar(en g: CGContext, esc: CGFloat) {
        let d = visto, total = CGRect(origin: esquina, size: CGSize(width: comp.total.width * k, height: comp.total.height * k))
        g.saveGState()
        let ya = quieto(d, esc)
        if let i = ya ?? base(d, esc) {
            g.interpolationQuality = .none
            Imagen.dibujar(i, CGRect(x: esquina.x - Self.orla, y: esquina.y - Self.orla, width: CGFloat(i.width) / esc, height: CGFloat(i.height) / esc), en: g)
        } else {
            g.translateBy(x: esquina.x, y: esquina.y); g.scaleBy(x: k, y: k); g.interpolationQuality = .medium; pintarBase(d, g)
        }
        g.restoreGState()

        g.saveGState()
        g.addPath(CGPath(roundedRect: zonaVisible, cornerWidth: comp.radio * k, cornerHeight: comp.radio * k, transform: nil)); g.clip()
        g.translateBy(x: origen.x, y: origen.y); g.scaleBy(x: k, y: k)
        Pintor.elementos(d, en: g, salvo: editando, solo: ya == nil ? nil : enCurso, memoria: memoria)
        g.restoreGState()

        if m.herramienta == .recortar, let r = m.recorte {
            let v = aVista(r)
            g.setFillColor(CGColor(gray: 0, alpha: 0.5)); g.addRect(total); g.addRect(v); g.fillPath(using: .evenOdd)
            g.setStrokeColor(.white); g.setLineWidth(1.5); g.stroke(v)
            g.setStrokeColor(CGColor(gray: 1, alpha: 0.35)); g.setLineWidth(0.5)
            for i in 1...2 { let q = CGFloat(i) / 3; g.strokeLineSegments(between: [CGPoint(x: v.minX + v.width * q, y: v.minY), CGPoint(x: v.minX + v.width * q, y: v.maxY), CGPoint(x: v.minX, y: v.minY + v.height * q), CGPoint(x: v.maxX, y: v.minY + v.height * q)]) }
            Tirador.allCases.forEach { bolita(Geometria.punto($0, v), g) }
        } else if let a = m.actual, editando == nil {
            if a.tipo == .flecha || a.tipo == .linea { bolita(aVista(a.a), g); bolita(aVista(a.b), g) }
            else {
                let v = aVista(a.marco).insetBy(dx: -4, dy: -4)
                g.setStrokeColor(Tema.acento.cgColor); g.setLineWidth(1.5); g.setLineDash(phase: 0, lengths: [5, 4]); g.stroke(v); g.setLineDash(phase: 0, lengths: [])
                tiradoresDe(a).forEach { bolita(Geometria.punto($0, v), g) }
            }
        }
    }
    private func bolita(_ p: CGPoint, _ g: CGContext) {
        let r = CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)
        g.setFillColor(.white); g.fillEllipse(in: r); g.setStrokeColor(Tema.acento.cgColor); g.setLineWidth(2); g.strokeEllipse(in: r)
    }
    private func tiradoresDe(_ a: Anotacion) -> [Tirador] { a.guardaProporcion || a.tipo.esTrazo ? [.no, .ne, .se, .so] : Tirador.allCases }

    /// Repinta solo donde estaba y donde está el elemento.
    private func ensuciar(_ antes: Anotacion?, _ ahora: Anotacion?) {
        if [antes, ahora].contains(where: { $0?.tipo == .foco }) || m.doc.anotaciones.contains(where: { $0.tipo == .lupa }) && ahora?.tipo.destruye == true { needsDisplay = true; return }
        for a in [antes, ahora] { if let a { setNeedsDisplay(aVista(a.alcance).insetBy(dx: -16, dy: -16)) } }
    }

    // MARK: Ratón

    override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self); bajar(convert(e.locationInWindow, from: nil), clics: e.clickCount) }
    override func mouseDragged(with e: NSEvent) { arrastrar(convert(e.locationInWindow, from: nil), e.modifierFlags); autoscroll(with: e) }
    override func mouseUp(with e: NSEvent) { soltar() }
    override func resetCursorRects() { addCursorRect(visibleRect, cursor: m.herramienta == .mover ? .arrow : m.herramienta == .texto ? .iBeam : .crosshair) }

    func bajar(_ v: CGPoint, clics: Int = 1) {
        if editor != nil { terminarTexto(); if m.herramienta == .texto { m.herramienta = .mover; return } }
        let p = aImagen(v), h = 7 / k
        gesto = .nada
        if m.herramienta == .recortar {
            guard let r = m.recorte else { return }
            let rv = aVista(r)
            if let t = Geometria.tirador(en: v, rv, radio: 10) { gesto = .recorte(t, r) }
            else if rv.contains(v), r.size != m.doc.completa.size { gesto = .moverRecorte(p, r) }
            else { gesto = .crearRecorte(p) }
            return
        }
        // Los tiradores del elemento elegido, siempre primero.
        if let a = m.actual {
            if a.tipo == .flecha || a.tipo == .linea {
                for (es, q) in [(true, a.a), (false, a.b)] where hypot(aVista(q).x - v.x, aVista(q).y - v.y) < 11 { gesto = .punta(es, a); return }
            } else if let t = Geometria.tirador(en: v, aVista(a.marco).insetBy(dx: -4, dy: -4), radio: 9), tiradoresDe(a).contains(t) { gesto = .tirador(t, a); return }
        }
        let tocada = m.doc.tocada(p, holgura: h)
        if clics == 2, let a = m.doc[tocada], a.tipo == .texto { editar(a.id); return }
        switch m.herramienta {
        case .mover:
            m.elegida = tocada
            if let a = m.actual { gesto = .mover(p, a) }
        case .texto:
            var a = Anotacion(.texto, a: p, b: p, color: m.color, letra: m.letra); a.relleno = m.relleno; a.a.y -= a.letra * 0.7
            m.probar { $0.anotaciones.append(a) }; m.elegida = a.id; editar(a.id)
        case .paso:
            var a = Anotacion(.paso, a: p, b: p, color: m.color, letra: m.letra); a.numero = m.doc.siguientePaso
            m.probar { $0.anotaciones.append(a) }; m.elegida = a.id; gesto = .mover(p, a); ensuciar(nil, a)
        case .imagen: break
        default:
            var a = Anotacion(m.herramienta, a: p, b: p, color: m.color, grosor: m.grosor, letra: m.letra)
            a.relleno = m.relleno; a.aumento = m.aumento; if a.tipo.esTrazo { a.trazo = [p] }
            m.elegida = nil
            m.probar { $0.anotaciones.append(a) }; gesto = .crear(p); enCurso = a.id
        }
    }
    private var enCurso: UUID?

    func arrastrar(_ v: CGPoint, _ f: NSEvent.ModifierFlags = []) {
        let p = aImagen(v), recto = f.contains(.shift)
        func poner(_ antes: Anotacion?, _ n: Anotacion) { m.probar { $0[n.id] = n }; ensuciar(antes, n) }
        func enderezar(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            let l = hypot(b.x - a.x, b.y - a.y), g = (atan2(b.y - a.y, b.x - a.x) / (.pi / 4)).rounded() * .pi / 4
            return CGPoint(x: a.x + l * cos(g), y: a.y + l * sin(g))
        }
        switch gesto {
        case .nada: return
        case .crear(let o):
            guard var a = m.doc[enCurso] else { return }
            let antes = a
            if a.tipo.esTrazo {
                if recto { a.trazo = [o, enderezar(o, p)] }
                else if let u = a.trazo.last, hypot(u.x - p.x, u.y - p.y) > 1.5 / k { a.trazo.append(p) }
            } else if a.tipo == .flecha || a.tipo == .linea { a.b = recto ? enderezar(o, p) : p }
            else {
                let r = Geometria.crear(o, p, limites: CGRect(x: -1e6, y: -1e6, width: 2e6, height: 2e6), proporcion: recto || a.tipo == .lupa ? 1 : nil, desdeCentro: f.contains(.option))
                a.a = r.origin; a.b = CGPoint(x: r.maxX, y: r.maxY)
            }
            poner(antes, a)
        case .mover(let o, let a): var n = a; n.desplazar(p.x - o.x, p.y - o.y); poner(m.doc[a.id], n)
        case .punta(let primera, let a):
            var n = a
            if primera { n.a = recto ? enderezar(a.b, p) : p } else { n.b = recto ? enderezar(a.a, p) : p }
            poner(m.doc[a.id], n)
        case .tirador(let t, let a):
            var n = a; let r = a.marco
            let q = Geometria.arrastrar(r, t, a: p, limites: CGRect(x: -1e6, y: -1e6, width: 2e6, height: 2e6), proporcion: (a.guardaProporcion || recto) && r.height > 0 ? r.width / r.height : nil)
            guard q.width > 3, q.height > 3 else { return }
            n.encajar(q); poner(m.doc[a.id], n)
        case .recorte(let t, let r): m.recorte = Geometria.arrastrar(r, t, a: p, limites: m.doc.completa, proporcion: m.proporcionRecorte.valor); needsDisplay = true
        case .moverRecorte(let o, let r): m.recorte = Geometria.mover(r, p.x - o.x, p.y - o.y, limites: m.doc.completa); needsDisplay = true
        case .crearRecorte(let o):
            let r = Geometria.crear(o, p, limites: m.doc.completa, proporcion: m.proporcionRecorte.valor)
            if r.width > 4, r.height > 4 { m.recorte = r; needsDisplay = true }
        }
    }
    func soltar() {
        defer { gesto = .nada; enCurso = nil; fija = nil }
        if case .crear = gesto, let a = m.doc[enCurso] {
            // Un clic sin arrastrar no crea nada.
            if !a.tipo.esTrazo, hypot(a.a.x - a.b.x, a.a.y - a.b.y) * k < 4 { m.vivo = nil; needsDisplay = true; return }
            m.fijar()
            if !a.tipo.esTrazo { m.elegida = a.id }
            return
        }
        if m.vivo != nil, editando == nil { m.fijar() }
        if m.herramienta == .paso { needsDisplay = true }
    }

    // MARK: Teclado

    override func keyDown(with e: NSEvent) { if !tecla(e) { super.keyDown(with: e) } }
    func tecla(_ e: NSEvent) -> Bool {
        let paso: CGFloat = e.modifierFlags.contains(.shift) ? 10 : 1
        func mover(_ x: CGFloat, _ y: CGFloat) -> Bool {
            if m.herramienta == .recortar, let r = m.recorte { m.recorte = Geometria.mover(r, x * paso, y * paso, limites: m.doc.completa); needsDisplay = true; return true }
            guard var a = m.actual else { return false }
            a.desplazar(x * paso, y * paso); m.cambiar { $0[a.id] = a }; return true
        }
        switch e.keyCode {
        case 51, 117: m.borrar(); return true
        case 53:
            if m.herramienta == .recortar { m.recorte = nil; m.herramienta = .mover } else if m.elegida != nil { m.elegida = nil } else { m.herramienta = .mover }
            return true
        case 36, 76: if m.herramienta == .recortar { m.herramienta = .mover; return true }; return false
        case 123: return mover(-1, 0)
        case 124: return mover(1, 0)
        case 125: return mover(0, 1)
        case 126: return mover(0, -1)
        default:
            guard e.modifierFlags.intersection([.command, .control, .option]).isEmpty, let c = e.charactersIgnoringModifiers?.lowercased().first, let h = Herramienta.allCases.first(where: { $0.tecla == c }) else { return false }
            m.herramienta = h; return true
        }
    }

    // MARK: Texto

    func editar(_ id: UUID) {
        guard let a = m.doc[id] else { return }
        let t = NSTextView(); t.isRichText = false; t.drawsBackground = false; t.textContainerInset = .zero; t.textContainer?.lineFragmentPadding = 0
        t.isHorizontallyResizable = true; t.textContainer?.widthTracksTextView = false; t.textContainer?.size = CGSize(width: 1e6, height: 1e6); t.maxSize = CGSize(width: 1e6, height: 1e6)
        t.isAutomaticQuoteSubstitutionEnabled = false; t.isAutomaticSpellingCorrectionEnabled = false; t.allowsUndo = true
        t.string = a.texto; t.delegate = self
        editor = t; editando = id; m.elegida = id
        addSubview(t); colocarEditor(); window?.makeFirstResponder(t); t.selectAll(nil); needsDisplay = true
    }
    private func colocarEditor() {
        guard let t = editor, let a = m.doc[editando] else { return }
        t.font = NSFont(descriptor: a.fuente.fontDescriptor, size: a.letra * k); t.textColor = a.relleno ? a.sobre : a.ns; t.insertionPointColor = t.textColor
        t.wantsLayer = true; t.layer?.backgroundColor = a.relleno ? a.ns.cgColor : nil; t.layer?.cornerRadius = 4
        let v = aVista(a.marco); t.frame = CGRect(x: v.minX + a.margenTexto * k, y: v.minY + a.margenTexto * k / 2, width: max(v.width, 20), height: v.height - a.margenTexto * k)
    }
    func textDidChange(_ n: Notification) {
        guard let t = editor, var a = m.doc[editando] else { return }
        a.texto = t.string; m.probar { $0[a.id] = a }; colocarEditor()
    }
    func textView(_ t: NSTextView, doCommandBy s: Selector) -> Bool {
        if s == #selector(cancelOperation(_:)) || (s == #selector(insertNewline(_:)) && NSEvent.modifierFlags.contains(.command)) { terminarTexto(); m.herramienta = .mover; return true }
        return false
    }
    func terminarTexto() {
        guard let t = editor, let id = editando else { return }
        let s = t.string.trimmingCharacters(in: .whitespacesAndNewlines)
        editor = nil; editando = nil; t.delegate = nil; t.removeFromSuperview()
        m.probar { d in if s.isEmpty { d.borrar(id) } else if var a = d[id] { a.texto = t.string; d[id] = a } }
        m.fijar(); if s.isEmpty { m.elegida = nil }
        window?.makeFirstResponder(self); needsDisplay = true
    }

    // MARK: Insertar imágenes

    func insertar(_ i: CGImage, en p: CGPoint? = nil) {
        let r = m.doc.recorte, q = min(1, r.width * 0.5 / CGFloat(i.width), r.height * 0.5 / CGFloat(i.height)), w = CGFloat(i.width) * q, h = CGFloat(i.height) * q, c = p ?? CGPoint(x: r.midX, y: r.midY)
        var a = Anotacion(.imagen, a: CGPoint(x: c.x - w / 2, y: c.y - h / 2), b: CGPoint(x: c.x + w / 2, y: c.y + h / 2)); a.foto = Foto(i)
        m.cambiar { $0.anotaciones.append(a) }; m.herramienta = .mover; m.elegida = a.id
    }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        let p = aImagen(convert(s.draggingLocation, from: nil)), b = s.draggingPasteboard
        if let u = b.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])?.first as? URL, let i = Exportar.leer(u) { insertar(i, en: p); return true }
        if let d = b.data(forType: .png) ?? b.data(forType: .tiff), let i = Exportar.leer(d) { insertar(i, en: p); return true }
        return false
    }
}

struct VistaLienzo: NSViewRepresentable {
    let m: ModeloEditor
    /// Con desplazamiento propio que recoloca la imagen al cambiar de tamaño.
    final class Marco: NSScrollView {
        override func layout() { super.layout(); (documentView as? Lienzo)?.recolocar() }
    }
    func makeNSView(context: Context) -> Marco {
        let s = Marco(); s.drawsBackground = false; s.hasVerticalScroller = true; s.hasHorizontalScroller = true; s.autohidesScrollers = true; s.scrollerStyle = .overlay
        s.documentView = Lienzo(m); return s
    }
    func updateNSView(_ s: Marco, context: Context) {}
}
