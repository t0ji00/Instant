import AppKit
import Nucleo
import SwiftUI

enum Eleccion {
    case zona(CGRect)
    case ventana(VentanaInfo)
    case pantalla
    case color(Muestra)
    case cancelar
}

/// Lo que comparten la barra y las pantallas mientras se elige.
final class EstadoSeleccion: ObservableObject {
    @Published var modo: Modo = .area
    /// Qué se graba en modo Grabar: área, ventana o pantalla.
    @Published var objetivo: Modo = .area
    /// Cómo se elige: grabar se comporta como su objetivo.
    /// Color y Medir ya trabajan sobre la imagen congelada.
    var conTiempo: Bool { modo != .color && modo != .medir }
    var forma: Modo { modo == .grabar ? objetivo : modo }
    @Published var espera = 0
    /// «No guardar esta captura»: solo para la siguiente imagen. No se recuerda entre sesiones.
    @Published var privada = false
    /// Color y Medir no guardan nada, y un vídeo se escribe en el disco mientras se graba.
    static func admite(_ m: Modo) -> Bool { ![.color, .medir, .grabar].contains(m) }
    func noGuardaCon(_ m: Modo) -> Bool { privada && Self.admite(m) }
    var noGuarda: Bool { privada && Self.admite(modo) }
    /// Fila de tiempos de la barra.
    @Published var verTiempos = false
    @Published var proporcion: Proporcion = .libre
    /// Se esconde la barra mientras se arrastra.
    @Published var ocupado = false
    @Published var hayUltima = false
}

struct Proporcion: Equatable, Hashable {
    let nombre: String, valor: CGFloat?
    static let libre = Proporcion(nombre: "Libre", valor: nil)
    static let todas = [libre, .init(nombre: "1:1", valor: 1), .init(nombre: "4:3", valor: 4.0 / 3), .init(nombre: "3:2", valor: 1.5), .init(nombre: "16:9", valor: 16.0 / 9), .init(nombre: "9:16", valor: 9.0 / 16)]
}

/// Cubre una pantalla con su imagen congelada. Todo lo que se mueve son capas: arrastrar no redibuja la imagen.
final class VistaSeleccion: NSView {
    let info: PantallaInfo, imagen: CGImage
    /// En puntos de esta pantalla, de delante hacia atrás.
    let ventanas: [VentanaInfo]
    let estado: EstadoSeleccion
    var alElegir: (Eleccion) -> Void = { _ in }
    var alRepetir: () -> Void = {}
    var alPedir: (Permiso) -> Void = { _ in }

    private(set) var zona: CGRect?
    private(set) var ventana: VentanaInfo?
    private(set) var cursor: CGPoint?
    private enum Gesto { case nada, crear(CGPoint), tirador(Tirador, CGRect), mover(CGPoint, CGRect) }
    private var gesto = Gesto.nada
    private var espacio = false
    /// Opción antes de empezar marca desde el centro; al soltar, deja la zona para ajustarla. Así pulsarla a mitad no mueve lo marcado.
    private var desdeCentro = false
    private lazy var pixeles = Imagen.pixeles(imagen)

    private let fondo = CALayer(), sombra = CAShapeLayer(), borde = CAShapeLayer(), tercios = CAShapeLayer(), tiradores = CAShapeLayer(), guias = CAShapeLayer()
    private let medida = Etiqueta(), medidaV = Etiqueta(), lupa = Lupa()
    let barra: NSHostingView<BarraModos>
    let acciones: NSHostingView<AccionesZona>
    private var observador: Any?

    init(_ p: PantallaInfo, _ i: CGImage, ventanas v: [VentanaInfo], estado e: EstadoSeleccion) {
        info = p; imagen = i; estado = e
        ventanas = v.map { VentanaInfo(id: $0.id, titulo: $0.titulo, app: $0.app, marco: $0.marco.offsetBy(dx: -p.marco.minX, dy: -p.marco.minY)) }
        barra = NSHostingView(rootView: BarraModos(e: e)); acciones = NSHostingView(rootView: AccionesZona(modo: .area))
        super.init(frame: CGRect(origin: .zero, size: p.marco.size))
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        let l = layer!
        fondo.contents = i; fondo.contentsGravity = .resize; fondo.frame = bounds
        sombra.fillColor = CGColor(gray: 0, alpha: 0.45); sombra.fillRule = .evenOdd
        borde.fillColor = nil; borde.strokeColor = .white; borde.lineWidth = 1.5
        tercios.fillColor = nil; tercios.strokeColor = CGColor(gray: 1, alpha: 0.35); tercios.lineWidth = 0.5
        tiradores.fillColor = .white; tiradores.strokeColor = Tema.acento.cgColor; tiradores.lineWidth = 2
        guias.fillColor = nil; guias.strokeColor = Tema.acento.cgColor; guias.lineWidth = 1
        for c in [fondo, sombra, tercios, borde, tiradores, guias, medida, medidaV, lupa] as [CALayer] { c.contentsScale = p.escala; l.addSublayer(c); c.actions = Etiqueta.quietas }
        lupa.preparar(i, escala: p.escala)
        addSubview(barra); addSubview(acciones)
        barra.rootView = BarraModos(e: e, repetir: { [weak self] in self?.alRepetir() }, cerrar: { [weak self] in self?.alElegir(.cancelar) }, cambiar: { [weak self] m in self?.cambiar(m) }, objetivo: { [weak self] m in self?.cambiarObjetivo(m) }, permiso: { [weak self] p in self?.alPedir(p) }, tiempos: { [weak self] in guard let self else { return }; withAnimation(Movimiento.resorte) { self.estado.verTiempos.toggle() }; self.needsLayout = true }, foco: { [weak self] in guard let self else { return }; self.window?.makeFirstResponder(self) })
        acciones.isHidden = true
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        pintar()
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func layout() {
        super.layout()
        let t = barra.fittingSize
        barra.frame = CGRect(x: ((bounds.width - t.width) / 2).rounded(), y: bounds.height - t.height - 34, width: t.width, height: t.height)
        colocarAcciones()
    }

    var arrastra: Bool { [.area, .larga, .texto, .medir].contains(estado.forma) }

    func cambiar(_ m: Modo) {
        withAnimation(Movimiento.resorte) { estado.modo = m }; Ajustes.yo.tipo = m
        rehacer()
    }
    func cambiarObjetivo(_ m: Modo) { withAnimation(Movimiento.resorte) { estado.objetivo = m }; rehacer() }
    private func rehacer() {
        needsLayout = true; let m = estado.forma
        gesto = .nada; estado.ocupado = false
        if !arrastra { zona = nil }
        if m != .ventana { ventana = nil }
        if let c = cursor { apuntar(c) }
        pintar()
    }
    func proponer(_ r: CGRect) { zona = r.intersection(bounds); pintar() }
    func limpiar() { zona = nil; ventana = nil; cursor = nil; pintar() }

    // MARK: Ratón

    private func punto(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }

    override func mouseMoved(with e: NSEvent) { let p = punto(e); apuntar(p); pintar(); cursorRaton(p) }
    override func mouseExited(with e: NSEvent) { cursor = nil; if estado.forma == .ventana { ventana = nil }; pintar() }
    private func apuntar(_ p: CGPoint) {
        cursor = p
        if estado.forma == .ventana { ventana = ventanas.first { $0.marco.contains(p) } }
    }
    private func cursorRaton(_ p: CGPoint) {
        if barra.frame.contains(p) || (!acciones.isHidden && acciones.frame.contains(p)) { NSCursor.arrow.set(); return }
        if arrastra, let z = zona {
            switch Geometria.tirador(en: p, z, radio: 9) {
            case .n, .s: NSCursor.resizeUpDown.set(); return
            case .e, .o: NSCursor.resizeLeftRight.set(); return
            case .some: NSCursor.crosshair.set(); return
            case nil: if z.contains(p) { NSCursor.openHand.set(); return }
            }
        }
        (estado.forma == .ventana || estado.forma == .pantalla ? NSCursor.pointingHand : .crosshair).set()
    }

    /// Recién abierta desde otra app, no hace caso a un clic o un Intro que iban a otro sitio.
    var sordaHasta = 0.0
    private var sorda: Bool { ProcessInfo.processInfo.systemUptime < sordaHasta }
    private var abajo = false
    override func mouseDown(with e: NSEvent) { if sorda { return }; abajo = true; bajar(punto(e), clics: e.clickCount, e.modifierFlags) }
    override func mouseDragged(with e: NSEvent) { guard abajo else { return }; arrastrar(punto(e), e.modifierFlags) }
    override func mouseUp(with e: NSEvent) { guard abajo else { return }; abajo = false; soltar(punto(e), e.modifierFlags) }
    override func rightMouseDown(with e: NSEvent) { alElegir(.cancelar) }

    func bajar(_ p: CGPoint, clics: Int = 1, _ f: NSEvent.ModifierFlags = []) {
        apuntar(p); desdeCentro = f.contains(.option)
        guard arrastra else { return }
        if clics == 2, let z = zona, z.contains(p) { confirmar(); return }
        if let z = zona, let t = Geometria.tirador(en: p, z, radio: 9) { gesto = .tirador(t, z) }
        else if let z = zona, z.contains(p) { gesto = .mover(p, z); NSCursor.closedHand.set() }
        else { gesto = .crear(p); zona = nil }
        pintar()
    }
    func arrastrar(_ p: CGPoint, _ f: NSEvent.ModifierFlags = []) {
        let antes = cursor
        cursor = p
        let k = estado.forma == .area ? estado.proporcion.valor ?? (f.contains(.shift) ? 1 : nil) : nil
        switch gesto {
        case .nada: return
        case .crear(let a):
            if espacio, let c = antes, let z = zona {
                // Con la barra espaciadora pulsada se mueve lo ya marcado.
                let n = Geometria.mover(z, p.x - c.x, p.y - c.y, limites: bounds)
                gesto = .crear(CGPoint(x: a.x + n.minX - z.minX, y: a.y + n.minY - z.minY)); zona = n
            } else { zona = Geometria.crear(a, p, limites: bounds, proporcion: k, desdeCentro: desdeCentro) }
        case .tirador(let t, let r): zona = Geometria.arrastrar(r, t, a: p, limites: bounds, proporcion: k)
        case .mover(let a, let r): zona = Geometria.mover(r, p.x - a.x, p.y - a.y, limites: bounds)
        }
        if !estado.ocupado { estado.ocupado = true }
        pintar()
    }
    func soltar(_ p: CGPoint, _ f: NSEvent.ModifierFlags = []) {
        cursor = p
        defer { gesto = .nada; if estado.ocupado { estado.ocupado = false }; pintar() }
        switch estado.forma {
        case .ventana: if let v = ventana ?? ventanas.first(where: { $0.marco.contains(p) }) { alElegir(.ventana(v)) }
        case .pantalla: alElegir(.pantalla)
        case .color: if let m = muestra { alElegir(.color(m)) }
        case .area, .larga, .texto, .medir, .grabar:
            if let z = zona, z.width < 4 || z.height < 4 { zona = nil }
            guard case .crear = gesto, let z = zona else { return }
            if estado.forma == .texto { gesto = .nada; confirmar() }
            else if estado.modo == .area, Ajustes.yo.alSoltar, !f.contains(.option) {
                // Un temblor de la mano al hacer clic no es una captura.
                if max(z.width, z.height) < 8 { zona = nil } else { gesto = .nada; confirmar() }
            }
        }
    }
    func confirmar() {
        switch estado.forma {
        case .pantalla: alElegir(.pantalla)
        case .ventana: if let v = ventana { alElegir(.ventana(v)) }
        case .color: if let m = muestra { alElegir(.color(m)) }
        case .medir: break
        default: if let z = zona { alElegir(.zona(z)) }
        }
    }

    /// Color del píxel bajo el cursor.
    var muestra: Muestra? { cursor.flatMap { Imagen.color(imagen, Int($0.x * info.escala), Int($0.y * info.escala)) } }

    // MARK: Teclado

    override func keyDown(with e: NSEvent) {
        if sorda, e.keyCode != 53 { return }
        let paso: CGFloat = (e.modifierFlags.contains(.shift) ? 10 : 1) / info.escala, estirar = e.modifierFlags.contains(.option)
        func mover(_ x: CGFloat, _ y: CGFloat) {
            guard let z = zona else { return }
            zona = estirar ? CGRect(x: z.minX, y: z.minY, width: min(max(z.width + x * paso, 4), bounds.maxX - z.minX), height: min(max(z.height + y * paso, 4), bounds.maxY - z.minY)) : Geometria.mover(z, x * paso, y * paso, limites: bounds)
            pintar()
        }
        switch e.keyCode {
        case 53: alElegir(.cancelar)
        case 36, 76: confirmar()
        case 123: mover(-1, 0)
        case 124: mover(1, 0)
        case 125: mover(0, 1)
        case 126: mover(0, -1)
        case 49: espacio = true
        default:
            let s = e.charactersIgnoringModifiers?.lowercased() ?? ""
            if let n = Int(s), n >= 1, n <= Modo.allCases.count { cambiar(Modo.allCases[n - 1]) }
            else if s == "r", estado.hayUltima { alRepetir() }
            else if s == "c", let m = muestra { Entorno.portapapeles.poner(m.hex); Aviso.mostrar("\(m.hex) copiado", muestra: m.nsColor) }
        }
    }
    override func keyUp(with e: NSEvent) { if e.keyCode == 49 { espacio = false } }

    var lupaParaPruebas: CALayer { lupa }

    // MARK: Capas

    private func colocarAcciones() {
        guard let z = zona, !estado.ocupado, estado.forma == .area || estado.forma == .larga else { acciones.isHidden = true; return }
        if acciones.rootView.modo != estado.modo || acciones.isHidden {
            acciones.rootView = AccionesZona(modo: estado.modo, confirmar: { [weak self] in self?.confirmar() }, quitar: { [weak self] in self?.limpiar() })
        }
        let t = acciones.fittingSize
        var y = z.maxY + 10
        if y + t.height > bounds.maxY - 8 { y = z.maxY - t.height - 10 }
        var r = CGRect(x: min(max(z.midX - t.width / 2, 8), bounds.maxX - t.width - 8), y: y, width: t.width, height: t.height)
        // Sin taparse con la barra de modos.
        if r.intersects(barra.frame) { r.origin.y = max(8, min(z.maxY, barra.frame.minY) - t.height - 10) }
        acciones.frame = r; acciones.isHidden = false
    }

    func pintar() {
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        let m = estado.forma
        let foco: CGRect? = m == .ventana ? ventana?.marco.intersection(bounds) : m == .pantalla ? bounds : arrastra ? zona : nil
        // Medir y color necesitan ver la pantalla sin oscurecer.
        let oscurecer = !(m == .color || (m == .medir))
        let s = CGMutablePath()
        if oscurecer { s.addRect(bounds); if let f = foco { s.addPath(CGPath(roundedRect: f, cornerWidth: m == .ventana ? min(12, f.width / 2, f.height / 2) : 0, cornerHeight: m == .ventana ? min(12, f.width / 2, f.height / 2) : 0, transform: nil)) } }
        sombra.path = s
        borde.strokeColor = m == .ventana || m == .pantalla || m == .medir ? Tema.acento.cgColor : .white
        borde.lineWidth = m == .ventana || m == .pantalla ? 3 : 1.5
        borde.fillColor = m == .medir ? Tema.acento.withAlphaComponent(0.14).cgColor : nil
        borde.path = foco.map { m == .ventana ? CGPath(roundedRect: $0, cornerWidth: min(12, $0.width / 2), cornerHeight: min(12, $0.height / 2), transform: nil) : CGPath(rect: m == .pantalla ? $0.insetBy(dx: 1.5, dy: 1.5) : $0, transform: nil) }

        let t = CGMutablePath(), g3 = CGMutablePath()
        if arrastra, let z = zona, z.width > 30, z.height > 30 {
            for q in Tirador.allCases { let p = Geometria.punto(q, z), r: CGFloat = q.lugar.x == 0.5 || q.lugar.y == 0.5 ? 3.5 : 5; t.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)) }
            if estado.ocupado, m == .area { for i in 1...2 { let k = CGFloat(i) / 3
                g3.move(to: CGPoint(x: z.minX + z.width * k, y: z.minY)); g3.addLine(to: CGPoint(x: z.minX + z.width * k, y: z.maxY))
                g3.move(to: CGPoint(x: z.minX, y: z.minY + z.height * k)); g3.addLine(to: CGPoint(x: z.maxX, y: z.minY + z.height * k)) } }
        }
        tiradores.path = t; tercios.path = g3

        medida.isHidden = true; medidaV.isHidden = true; guias.path = nil
        if let f = foco, m != .pantalla {
            let px = Geometria.aPixeles(f, escala: info.escala)
            let n = m == .ventana ? (ventana.map { $0.app + "  " } ?? "") : ""
            medida.poner("\(n)\(Int(px.width)) × \(Int(px.height)) px")
            var y = f.minY - medida.bounds.height - 8
            if y < 6 { y = f.minY + 8 }
            medida.origen(CGPoint(x: min(max(f.minX, 6), bounds.maxX - medida.bounds.width - 6), y: y)); medida.isHidden = false
        }
        if m == .medir, zona == nil, let c = cursor, let p = pixeles, let b = Geometria.bordes(p, Int(c.x * info.escala), Int(c.y * info.escala)) {
            let e = info.escala, r = CGRect(x: b.minX / e, y: b.minY / e, width: b.width / e, height: b.height / e), l = CGMutablePath()
            l.move(to: CGPoint(x: r.minX, y: c.y)); l.addLine(to: CGPoint(x: r.maxX, y: c.y)); l.move(to: CGPoint(x: c.x, y: r.minY)); l.addLine(to: CGPoint(x: c.x, y: r.maxY))
            for x in [r.minX, r.maxX] { l.move(to: CGPoint(x: x, y: c.y - 5)); l.addLine(to: CGPoint(x: x, y: c.y + 5)) }
            for y in [r.minY, r.maxY] { l.move(to: CGPoint(x: c.x - 5, y: y)); l.addLine(to: CGPoint(x: c.x + 5, y: y)) }
            guias.path = l
            medida.poner("↔ \(Int(b.width)) px"); medida.origen(CGPoint(x: min(c.x + 14, bounds.maxX - medida.bounds.width - 6), y: min(c.y + 12, bounds.maxY - 60))); medida.isHidden = false
            medidaV.poner("↕ \(Int(b.height)) px"); medidaV.origen(CGPoint(x: medida.frame.minX, y: medida.frame.maxY + 4)); medidaV.isHidden = false
        }

        let sobrePieza = cursor.map { c in !estado.ocupado && (barra.frame.contains(c) || (!acciones.isHidden && acciones.frame.contains(c))) } ?? true
        var verLupa = false
        if let c = cursor, !sobrePieza {
            switch gesto {
            case .crear, .tirador: verLupa = m != .medir
            case .mover: verLupa = false
            case .nada: verLupa = m == .color || ((m == .area || m == .texto || m == .larga) && zona == nil)
            }
            if verLupa { lupa.mover(c, color: muestra, limites: bounds) }
        }
        lupa.isHidden = !verLupa
        colocarAcciones()
    }

    /// Dibuja la vista en una imagen, para las pruebas y demostraciones.
    func dibujar(_ g: CGContext) { layoutSubtreeIfNeeded(); pintar(); for c in layer!.sublayers ?? [] where !(c === barra.layer || c === acciones.layer) && !c.isHidden { g.saveGState(); g.translateBy(x: c.frame.minX, y: c.frame.minY); g.translateBy(x: -c.bounds.minX, y: -c.bounds.minY); c.render(in: g); g.restoreGState() } }
}

/// Píldora con texto dibujada una vez por cambio.
final class Etiqueta: CALayer {
    static let quietas: [String: CAAction] = Dictionary(uniqueKeysWithValues: ["position", "bounds", "contents", "hidden", "path", "contentsRect", "opacity", "strokeColor", "fillColor", "lineWidth", "sublayers"].map { ($0, NSNull()) })
    private var texto = ""
    override init() { super.init(); actions = Self.quietas; anchorPoint = .zero }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }
    static func imagen(_ s: String, escala: CGFloat, muestra: NSColor? = nil) -> (CGImage, CGSize)? {
        let a = NSAttributedString(string: s, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold), .foregroundColor: NSColor.white])
        let t = a.size(), extra: CGFloat = muestra == nil ? 0 : 17, w = ceil(t.width) + 18 + extra, h: CGFloat = 23
        guard let g = Imagen.contexto(Int(w * escala), Int(h * escala)) else { return nil }
        g.scaleBy(x: escala, y: escala)
        g.setFillColor(CGColor(srgbRed: 0.07, green: 0.07, blue: 0.1, alpha: 0.86)); g.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerWidth: h / 2, cornerHeight: h / 2, transform: nil)); g.fillPath()
        if let c = muestra { g.setFillColor(c.cgColor); g.fillEllipse(in: CGRect(x: 7, y: 5.5, width: 12, height: 12)); g.setStrokeColor(CGColor(gray: 1, alpha: 0.6)); g.strokeEllipse(in: CGRect(x: 7, y: 5.5, width: 12, height: 12)) }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true)
        a.draw(at: CGPoint(x: 9 + extra, y: (h - t.height) / 2)); NSGraphicsContext.restoreGraphicsState()
        return g.makeImage().map { ($0, CGSize(width: w, height: h)) }
    }
    func poner(_ s: String, muestra: NSColor? = nil) {
        guard s != texto, let (i, t) = Self.imagen(s, escala: contentsScale, muestra: muestra) else { return }
        texto = s; contents = i; bounds = CGRect(origin: .zero, size: t)
    }
    func origen(_ p: CGPoint) { position = CGPoint(x: p.x.rounded(), y: p.y.rounded()) }
}

/// Lupa de píxeles: la misma imagen ampliada por la tarjeta gráfica, sin copiarla.
final class Lupa: CALayer {
    private static let lado: CGFloat = 126, celdas = 21
    private let vista = CALayer(), rejilla = CAShapeLayer(), centro = CAShapeLayer(), aro = CAShapeLayer(), nombre = Etiqueta()
    private var tamano = CGSize.zero, escala: CGFloat = 2
    override init() { super.init() }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }

    func preparar(_ i: CGImage, escala e: CGFloat) {
        escala = e; tamano = CGSize(width: i.width, height: i.height)
        let l = Self.lado, r = CGRect(x: 0, y: 0, width: l, height: l), paso = l / CGFloat(Self.celdas)
        bounds = CGRect(x: 0, y: 0, width: l, height: l + 32); anchorPoint = .zero
        vista.contents = i; vista.frame = r; vista.magnificationFilter = .nearest; vista.cornerRadius = l / 2; vista.masksToBounds = true; vista.backgroundColor = CGColor(gray: 0.1, alpha: 1)
        let q = CGMutablePath()
        for k in 1..<Self.celdas { let v = CGFloat(k) * paso; q.move(to: CGPoint(x: v, y: 0)); q.addLine(to: CGPoint(x: v, y: l)); q.move(to: CGPoint(x: 0, y: v)); q.addLine(to: CGPoint(x: l, y: v)) }
        rejilla.path = q; rejilla.strokeColor = CGColor(gray: 0.5, alpha: 0.22); rejilla.lineWidth = 0.5; rejilla.frame = r
        let m = CAShapeLayer(); m.path = CGPath(ellipseIn: r, transform: nil); rejilla.mask = m
        let c = CGFloat(Self.celdas / 2) * paso
        centro.path = CGPath(rect: CGRect(x: c, y: c, width: paso, height: paso).insetBy(dx: -0.5, dy: -0.5), transform: nil); centro.fillColor = nil; centro.strokeColor = .white; centro.lineWidth = 1.5; centro.shadowOpacity = 1; centro.shadowRadius = 1; centro.shadowOffset = .zero
        aro.path = CGPath(ellipseIn: r.insetBy(dx: 1, dy: 1), transform: nil); aro.fillColor = nil; aro.strokeColor = .white; aro.lineWidth = 2.5
        shadowOpacity = 0.35; shadowRadius = 10; shadowOffset = .zero; shadowPath = CGPath(ellipseIn: r, transform: nil)
        for x in [vista, rejilla, centro, aro, nombre] as [CALayer] { x.contentsScale = e; x.actions = Etiqueta.quietas; addSublayer(x) }
    }
    func mover(_ p: CGPoint, color: Muestra?, limites: CGRect) {
        let n = CGFloat(Self.celdas), x = (p.x * escala).rounded(.down) - n / 2 + 0.5, y = (p.y * escala).rounded(.down) - n / 2 + 0.5
        vista.contentsRect = CGRect(x: x / tamano.width, y: y / tamano.height, width: n / tamano.width, height: n / tamano.height)
        if let c = color { nombre.poner(c.hex, muestra: c.nsColor); nombre.origen(CGPoint(x: (bounds.width - nombre.bounds.width) / 2, y: Self.lado + 7)) }
        var o = CGPoint(x: p.x + 22, y: p.y + 22)
        if o.x + bounds.width > limites.maxX - 6 { o.x = p.x - 22 - bounds.width }
        if o.y + bounds.height > limites.maxY - 6 { o.y = p.y - 22 - bounds.height }
        position = o
    }
}

// MARK: Barra de modos

struct BarraModos: View {
    @ObservedObject var e: EstadoSeleccion
    var repetir: () -> Void = {}
    var cerrar: () -> Void = {}
    var cambiar: (Modo) -> Void = { _ in }
    var objetivo: (Modo) -> Void = { _ in }
    var permiso: (Permiso) -> Void = { _ in }
    @Local private var encima: Modo? = nil
    @Namespace private var n
    var tiempos: () -> Void = {}
    var foco: () -> Void = {}

    var body: some View {
        VStack(spacing: 6) {
            if e.verTiempos, e.conTiempo { ElegirTiempo(valor: e.espera, conYa: true, mal: .constant(false), elegir: { e.espera = $0 }, terminar: foco).transition(.opacity) }
            if e.modo == .grabar { OpcionesGrabar(e: e, objetivo: objetivo, permiso: permiso).transition(.opacity) }
            modos
            if let p = pista { Text(p).font(.system(size: 11.5)).foregroundStyle(Color.suave).multilineTextAlignment(.center).padding(.bottom, 3).transition(.opacity) }
        }
        .padding(7).cristal(RoundedRectangle(cornerRadius: 23, style: .continuous), dentro: true)
        .shadow(color: .black.opacity(0.28), radius: 14, y: 5).padding(34).fixedSize()
        .opacity(e.ocupado ? 0 : 1).offset(y: e.ocupado && !Movimiento.reducido ? 14 : 0).allowsHitTesting(!e.ocupado).animation(Movimiento.suave, value: e.ocupado)
    }
    /// Qué va a pasar al soltar el ratón.
    var pista: String? {
        let t = [comoSale, e.noGuarda ? "No se guarda en ningún sitio: cópiala o guárdala desde la miniatura." : e.privada && e.modo == .grabar ? "Los vídeos sí se guardan: «No guardar» es solo para imágenes." : nil].compactMap { $0 }
        return t.isEmpty ? nil : t.joined(separator: "\n")
    }
    private var comoSale: String? {
        guard e.modo == .area, Ajustes.yo.alSoltar else { return nil }
        return (e.espera > 0 ? "Al soltar empieza la cuenta de \(Espera.reloj(e.espera))\(e.espera < 60 ? " s" : "")" : "Se captura al soltar el ratón") + ". Suelta con Opción (⌥) para ajustar antes la zona."
    }
    private var modos: some View {
        HStack(spacing: 4) {
            ForEach(Array(Modo.allCases.enumerated()), id: \.element) { i, m in
                let s = e.modo == m
                Button { cambiar(m) } label: {
                    VStack(spacing: 4) {
                        Image(systemName: m.simbolo).font(.system(size: 17, weight: .semibold)).frame(height: 20)
                        Text(m.titulo).letra(10.5)
                    }
                    .foregroundStyle(s ? Color.sobreAcento : .tinta).frame(width: 62, height: 50)
                    .background {
                        if s { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LinearGradient(colors: [.acento, .acento.opacity(0.86)], startPoint: .top, endPoint: .bottom)).matchedGeometryEffect(id: "m", in: n) }
                        else if encima == m { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.relleno) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(Hundir()).onHover { encima = $0 ? m : encima == m ? nil : encima }
                .help("\(m.titulo) (\(i + 1))").accessibilityLabel(m.titulo).accessibilityAddTraits(s ? .isSelected : [])
            }
            Rectangle().fill(Color(nsColor: Tema.linea)).frame(width: 1, height: 34).padding(.horizontal, 4)
            Chapa(simbolo: "timer", texto: e.espera == 0 ? "Ya" : Espera.reloj(e.espera) + (e.espera < 60 ? " s" : ""), ayuda: "Programar la captura", activa: e.espera > 0, accion: tiempos).disabled(!e.conTiempo).opacity(e.conTiempo ? 1 : 0.35)
            Chapa(simbolo: e.noGuarda ? "eye.slash.fill" : "eye.slash", texto: "No guardar", ayuda: e.noGuarda ? "No guardar esta captura: activado" : "No guardar esta captura", activa: e.noGuarda, ancho: 66) { withAnimation(Movimiento.resorte) { e.privada.toggle() } }.disabled(!EstadoSeleccion.admite(e.modo)).opacity(EstadoSeleccion.admite(e.modo) ? 1 : 0.35)
            Chapa(simbolo: "aspectratio", texto: e.proporcion.nombre, ayuda: "Proporción de la zona", activa: e.proporcion != .libre) {
                let t = Proporcion.todas, i = t.firstIndex(of: e.proporcion) ?? 0; withAnimation(Movimiento.resorte) { e.proporcion = t[(i + 1) % t.count] }
            }.disabled(e.forma != .area).opacity(e.forma == .area ? 1 : 0.35)
            Chapa(simbolo: "arrow.counterclockwise", texto: "Repetir", ayuda: "Repetir la última zona (R)", activa: false, accion: repetir).disabled(!e.hayUltima).opacity(e.hayUltima ? 1 : 0.35)
            Icono(simbolo: "xmark", ayuda: "Cerrar (Esc)", tam: 12, accion: cerrar)
        }
    }
}

/// Qué se graba y con qué. Encender algo que necesita permiso lo pide en ese momento, no antes.
struct OpcionesGrabar: View {
    @ObservedObject var e: EstadoSeleccion
    @ObservedObject private var a = Ajustes.yo
    var objetivo: (Modo) -> Void = { _ in }
    var permiso: (Permiso) -> Void = { _ in }
    init(e: EstadoSeleccion, objetivo: @escaping (Modo) -> Void, permiso: @escaping (Permiso) -> Void) { self.e = e; self.objetivo = objetivo; self.permiso = permiso }
    var body: some View {
        HStack(spacing: 5) {
            Opciones(opciones: [Modo.area, .ventana, .pantalla].map { ($0, $0.titulo) }, valor: Binding { e.objetivo } set: { objetivo($0) })
            Rectangle().fill(Color(nsColor: Tema.linea)).frame(width: 1, height: 22).padding(.horizontal, 5)
            boton("Sonido", "speaker.wave.2.fill", "Sonido del Mac", $a.vSonido)
            boton("Micrófono", "mic.fill", "Micrófono", $a.vMicrofono, .microfono)
            boton("Cámara", "web.camera.fill", "Burbuja con la cámara", $a.vCamara, .camara)
            boton("Clics", "cursorarrow.click.2", "Marcar los clics", $a.vClics)
            boton("Atajos", "keyboard.fill", "Enseñar los atajos de teclado. Nunca lo que escribes.", $a.vTeclas, .teclas)
        }.padding(.horizontal, 4).padding(.top, 2)
    }
    private func boton(_ t: String, _ s: String, _ ayuda: String, _ v: Binding<Bool>, _ p: Permiso? = nil) -> some View {
        Button { if !v.wrappedValue, let p, !Entorno.permisos.tiene(p) { permiso(p) } else { withAnimation(Movimiento.resorte) { v.wrappedValue.toggle() } } } label: {
            HStack(spacing: 5) { Image(systemName: s).font(.system(size: 11.5, weight: .semibold)); Text(t).letra(11.5) }
                .foregroundStyle(v.wrappedValue ? Color.sobreAcento : .suave).padding(.horizontal, 10).frame(height: 27)
                .background(Capsule().fill(v.wrappedValue ? Color.acento : .relleno)).contentShape(Capsule())
        }.buttonStyle(Hundir()).help(ayuda).accessibilityLabel(ayuda).accessibilityAddTraits(v.wrappedValue ? .isSelected : [])
    }
}

private struct Chapa: View {
    let simbolo: String, texto: String, ayuda: String, activa: Bool
    var ancho: CGFloat = 52
    let accion: () -> Void
    @Local private var encima = false
    var body: some View {
        Button(action: accion) {
            VStack(spacing: 4) { Image(systemName: simbolo).font(.system(size: 15, weight: .semibold)).frame(height: 20); Text(texto).letra(10.5).contentTransition(.opacity) }
                .foregroundStyle(activa ? Color.acento : .tinta).frame(width: ancho, height: 50)
                .background { if encima { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.relleno) } }.contentShape(Rectangle())
        }.buttonStyle(Hundir()).onHover { encima = $0 }.help(ayuda).accessibilityLabel(ayuda).accessibilityValue(texto)
    }
}

struct AccionesZona: View {
    let modo: Modo
    var confirmar: () -> Void = {}
    var quitar: () -> Void = {}
    var body: some View {
        HStack(spacing: 4) {
            Pildora(titulo: modo == .larga ? "Empezar" : modo == .grabar ? "Grabar" : "Capturar", simbolo: modo == .larga ? "arrow.down.to.line" : modo == .grabar ? "record.circle" : "camera.fill", principal: true, accion: confirmar)
            Icono(simbolo: "xmark", ayuda: "Quitar la selección", tam: 12, accion: quitar)
        }.padding(5).cristal(Capsule(), dentro: true).shadow(color: .black.opacity(0.25), radius: 10, y: 4).padding(8).fixedSize()
    }
}

final class VentanaSeleccion: PanelFlotante {
    let vista: VistaSeleccion
    init(_ v: VistaSeleccion, en marco: NSRect) {
        vista = v
        // Por encima de la barra de menús y el Dock, por debajo de los menús.
        super.init(marco, nivel: NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1))
        conTeclado = true; contentView = v; acceptsMouseMovedEvents = true; isOpaque = true; backgroundColor = .black
        initialFirstResponder = v
    }
}
