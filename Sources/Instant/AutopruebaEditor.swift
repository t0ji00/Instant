import AppKit
import Nucleo
import QuartzCore
import SwiftUI

/// Gesto del trackpad: macOS no deja crearlos, así que se entrega a la ventana un evento con esos valores.
final class EventoGesto: NSEvent {
    var t = NSEvent.EventType.magnify, p = CGPoint.zero, m = CGFloat(0), dy = CGFloat(0), mods = NSEvent.ModifierFlags(), fino = true, fase = NSEvent.Phase.changed
    weak var v: NSWindow?
    override var type: NSEvent.EventType { t }
    override var locationInWindow: NSPoint { p }
    override var window: NSWindow? { v }
    override var windowNumber: Int { v?.windowNumber ?? 0 }
    override var magnification: CGFloat { m }
    override var phase: NSEvent.Phase { fase }
    override var momentumPhase: NSEvent.Phase { [] }
    override var modifierFlags: NSEvent.ModifierFlags { mods }
    override var timestamp: TimeInterval { ProcessInfo.processInfo.systemUptime }
    override var scrollingDeltaX: CGFloat { 0 }
    override var scrollingDeltaY: CGFloat { dy }
    override var deltaY: CGFloat { dy }
    override var hasPreciseScrollingDeltas: Bool { fino }
}

/// El editor como lo usa una persona: se abre desde la miniatura, y los clics y gestos entran por `NSWindow.sendEvent`.
@MainActor
enum AutopruebaEditor {
    typealias A = AutopruebaClics
    static func ok(_ b: Bool, _ s: String, _ x: @autoclosure () -> String = "") { Autoprueba.comprobar(b, s, x()) }
    static func esperar(_ s: Double) async { await Muestrario.esperar(s) }
    static func gesto(_ w: NSWindow, _ t: NSEvent.EventType, _ l: Lienzo, _ p: CGPoint, m: CGFloat = 0, dy: CGFloat = 0, _ f: NSEvent.ModifierFlags = []) {
        // Un pellizco es una serie: empieza, cambia y termina.
        for x in t == .magnify ? [NSEvent.Phase.began, .changed, .ended] : [.changed] {
            let e = EventoGesto(); e.t = t; e.p = l.convert(p, to: nil); e.m = x == .changed ? m : 0; e.dy = dy; e.mods = f; e.v = w; e.fase = x; w.sendEvent(e)
        }
    }
    static func tecla(_ w: NSWindow, _ k: UInt16, _ c: String, _ f: NSEvent.ModifierFlags = [], arriba: Bool = false) {
        let e = NSEvent.keyEvent(with: arriba ? .keyUp : .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: k)!
        // Lo que hace NSApplication con una tecla: con ⌘ pregunta primero a la ventana.
        if f.contains(.command), w.performKeyEquivalent(with: e) { return }
        w.sendEvent(e)
    }
    static func arrastrar(_ w: NSWindow, _ l: Lienzo, _ a: CGPoint, _ b: CGPoint) {
        let p = l.convert(a, to: nil), q = l.convert(b, to: nil)
        A.evento(w, .leftMouseDown, p); for i in 1...6 { let k = CGFloat(i) / 6; A.evento(w, .leftMouseDragged, CGPoint(x: p.x + (q.x - p.x) * k, y: p.y + (q.y - p.y) * k)) }; A.evento(w, .leftMouseUp, q)
    }
    /// Los botones de macOS esperan a que se suelte el ratón: esa pulsación se deja en la cola antes.
    static func pulsar(_ w: NSWindow, _ t: NSWindow.ButtonType) async {
        let p = A.centro(w.standardWindowButton(t)!)
        NSApp.postEvent(NSEvent.mouseEvent(with: .leftMouseUp, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!, atStart: false)
        A.evento(w, .leftMouseDown, p); await esperar(0.35)
    }
    static func imagenes() async -> [(String, CGImage)] {
        let f = (Entorno.fuente as! FuenteDemo).escritorio
        return [("pequeña", Imagen.recortar(f, CGRect(x: 300, y: 300, width: 420, height: 260))!), ("pantalla", f), ("larga", Demo.pagina())]
    }
    static func desdeMiniatura(_ i: CGImage, activa: Bool = true) async -> VentanaEditor? {
        Vigia.clave = nil; let c = Captura(i, modo: .pantalla, escala: 2); Miniaturas.yo.anadir(c)
        let p = Miniaturas.yo.lista.last!.1; p.contentView = Alojada(rootView: VistaMiniatura(c: c, acciones: Miniaturas.yo.acciones(c), dentro: true))
        await A.preparar(p); let n = VentanaEditor.abiertas.count, ts = A.testigos(p.contentView!)
        guard ts.count == 7 else { ok(false, "botones de la miniatura", "\(ts.count)"); return nil }
        await A.clic(p, A.centro(ts[4])); _ = await Autoprueba.hasta(3) { VentanaEditor.abiertas.count == n + 1 }; guard VentanaEditor.abiertas.count == n + 1, let e = VentanaEditor.abiertas.last else { ok(false, "Editar abre el editor"); return nil }
        await A.preparar(e.ventana); if activa { Vigia.clave = true }; return e
    }
    static func medir(_ w: NSWindow, _ t: CGSize) async { w.setFrame(CGRect(origin: w.frame.origin, size: t), display: true); await esperar(0.15); w.contentView?.layoutSubtreeIfNeeded() }
    static let tamanos = [("1440 × 900", CGSize(width: 1440, height: 900)), ("pantalla externa", CGSize(width: 1892, height: 1026))]

    static func hacer(_ parte: String) async -> Int32 {
        await esperar(0.3)
        switch parte {
        case "ventana": await ventana()
        case "zoom-portatil": await zoom(0)
        case "zoom-externa": await zoom(1)
        case "herramientas": await herramientas(); await aMitad()
        case "fluidez": await fluidez()
        default: print("partes: ventana, zoom-portatil, zoom-externa, herramientas, fluidez"); return 2
        }
        print("\(parte): \(Autoprueba.bien) comprobaciones bien, \(Autoprueba.mal) mal"); return Autoprueba.mal == 0 ? 0 : 1
    }

    // MARK: Ventana

    static func contraste(_ w: NSWindow) -> Double {
        let v = w.contentView!.superview!, r = NSBitmapImageRep(cgImage: Muestrario.foto(v)); var peor = 99.0
        for t in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            let c = A.centro(w.standardWindowButton(t)!), y = v.bounds.height - c.y
            func lum(_ x: CGFloat, _ y: CGFloat) -> Double { r.colorAt(x: Int(x * 2), y: Int(y * 2))!.luminancia }
            let a = lum(c.x, y), b = lum(c.x, y + 13); peor = min(peor, (max(a, b) + 0.05) / (min(a, b) + 0.05))
        }
        return peor
    }
    static func revisar(_ n: String, _ w: NSWindow) async {
        defer { try? Exportar.datos(Muestrario.foto(w.contentView!.superview!), .png).write(to: Entorno.raiz!.appendingPathComponent("\(n).png")) }
        for t in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            guard let b = w.standardWindowButton(t) else { ok(false, "\(n): falta un botón"); continue }
            let p = A.centro(b), g = A.golpe(w, p); ok(!b.isHidden && b.isEnabled && b.alphaValue == 1 && g === b, "\(n): botón \(t.rawValue) a la vista y recibe el clic", g?.className ?? "nadie")
            ok(NSScreen.screens.contains { $0.visibleFrame.contains(w.convertPoint(toScreen: p)) }, "\(n): dentro de la pantalla", "\(w.frame)")
        }
        for claro in [false, true] {
            Ajustes.yo.apariencia = claro ? .claro : .oscuro; await esperar(0.3); let c = contraste(w)
            print("    \(n), inactiva, \(claro ? "claro" : "oscuro"): contraste \(String(format: "%.1f", c))"); ok(c >= 2.5, "\(n): se distinguen sin ser la activa")
        }
        let v = w as! VentanaCristal; v.pedido = []; await pulsar(w, .miniaturizeButton); await pulsar(w, .zoomButton); ok(v.pedido == ["minimizar", "agrandar"], "\(n): minimizar y agrandar responden", "\(v.pedido)")
    }
    static func ventana() async {
        let foto = await Muestrario.nota()
        for z in [CGRect(x: 0, y: 0, width: 1440, height: 866), CGRect(x: 1470, y: -124, width: 1920, height: 1050)] { for n in 0..<5 { let r = marcoGrande(n, en: z); ok(z.contains(r) && r.width >= z.width * 0.9 && r.height >= z.height * 0.88, "ventana grande y dentro", "\(r)") } }
        await Autoprueba.caso("Botones desde la miniatura, Historial y Recientes") {
            if let e = await desdeMiniatura(foto, activa: false) { await revisar("miniatura", e.ventana); await pulsar(e.ventana, .closeButton); ok(VentanaEditor.abiertas.isEmpty, "cerrar cierra") }
            await Muestrario.llenarHistorial(); App.abrirInicio(.historial); let (w, m) = App.inicio!; await A.preparar(w); await A.quieto(w)
            await A.clic(w, A.centro(A.testigos(w.contentView!)[4])); _ = await Autoprueba.hasta(3) { !VentanaEditor.abiertas.isEmpty }; if let e = VentanaEditor.abiertas.last { await A.preparar(e.ventana); await revisar("historial", e.ventana); await pulsar(e.ventana, .closeButton) } else { ok(false, "abre desde Historial") }
            m.seccion = .capturar; await esperar(0.5); await A.quieto(w); let t = A.testigos(w.contentView!)[21]; t.scrollToVisible(t.bounds); await esperar(0.1)
            await A.clic(w, A.centro(t)); _ = await Autoprueba.hasta(3) { !VentanaEditor.abiertas.isEmpty }; if let e = VentanaEditor.abiertas.last { await A.preparar(e.ventana); await revisar("recientes", e.ventana); await pulsar(e.ventana, .closeButton) } else { ok(false, "abre desde Recientes") }
            ok(VentanaEditor.abiertas.isEmpty, "todos cerrados")
        }
        await Autoprueba.caso("Cerrar con cambios sin guardar pregunta") {
            guard let e = await desdeMiniatura(foto) else { return }; let w = e.ventana
            e.m.cambiar { $0.anotaciones.append(Anotacion(.rectangulo, a: CGPoint(x: 50, y: 50), b: CGPoint(x: 300, y: 200))) }
            await pulsar(w, .closeButton); ok(w.attachedSheet != nil && !VentanaEditor.abiertas.isEmpty, "pregunta y no se cierra")
            if let s = w.attachedSheet { w.endSheet(s, returnCode: .alertSecondButtonReturn); await esperar(0.3); ok(!VentanaEditor.abiertas.isEmpty && e.m.pendiente, "Cancelar la deja") }
            await pulsar(w, .closeButton); if let s = w.attachedSheet { w.endSheet(s, returnCode: .alertThirdButtonReturn); await esperar(0.3) }; ok(VentanaEditor.abiertas.isEmpty, "No guardar cierra")
        }
        await Autoprueba.caso("A pantalla completa, los botones de la cabecera") {
            guard let e = await desdeMiniatura(foto) else { return }; let w = e.ventana as! VentanaCristal
            func busca(_ v: NSView) -> HuecoBotones.Vista? { (v as? HuecoBotones.Vista) ?? v.subviews.lazy.compactMap(busca).first }
            guard let h = busca(w.contentView!) else { ok(false, "hueco"); return }
            // Las medidas del sistema quedan encima en esta prueba: se apartan, como hace macOS a pantalla completa.
            for t in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { w.standardWindowButton(t)?.isHidden = true }
            Vigia.completa = true; defer { Vigia.completa = false }; h.needsDisplay = true
            ok(h.propios.count == 3, "tres botones"); func punto(_ i: Int) -> CGPoint { h.convert(CGPoint(x: h.propios[i].midX, y: h.propios[i].midY), to: nil) }
            w.pedido = []; await A.clic(w, punto(2)); ok(w.pedido == ["agrandar"], "el verde vuelve al tamaño de antes", "\(w.pedido) \(A.golpe(w, punto(2))?.className ?? "nadie")")
            await A.clic(w, punto(0)); ok(VentanaEditor.abiertas.isEmpty, "el rojo cierra")
        }
        await Autoprueba.caso("Editor de vídeo") {
            guard let v = VentanaVideo.abrir(await Muestrario.video(1)) else { ok(false, "abre"); return }
            await A.preparar(v.ventana); await revisar("vídeo", v.ventana); await pulsar(v.ventana, .closeButton); ok(VentanaVideo.abiertas.isEmpty, "cerrar cierra")
        }
    }

    // MARK: Zoom

    static func zoom(_ cual: Int) async {
        let fotos = await imagenes()
        for (nt, t) in [tamanos[cual]] { for (n, i) in fotos { await Autoprueba.caso("Zoom, \(nt), captura \(n)") {
            guard let e = await desdeMiniatura(i), let l = e.m.lienzo, let s = l.enclosingScrollView else { return }; let w = e.ventana, m = e.m
            defer { w.close() }
            await medir(w, t); let v = s.contentView.bounds.size, k0 = l.k, ancho = CGFloat(i.width) * l.k, alto = CGFloat(i.height) * l.k
            print("    \(n): lienzo \(Int(v.width)) × \(Int(v.height)), imagen \(Int(ancho)) × \(Int(alto)), \(Int((l.k * 200).rounded())) %")
            switch n {
            case "pequeña": ok(l.k * 2 >= 1.25 && l.k * 2 <= 1.5, "algo mayor que su tamaño real")
            case "pantalla": ok(ancho >= v.width - 34 || alto >= v.height - 34 || l.k * 2 >= 1.25, "llena el lienzo", "\(ancho) \(alto)")
            default: ok(alto > v.height && s.documentVisibleRect.minY <= 0 && l.frame.height > v.height, "larga: al ancho y con desplazamiento")
            }
            @MainActor func bs() -> [Vigia.Testigo] { A.testigos(w.contentView!) }
            func z() -> CGFloat { l.k * 2 }
            await A.clic(w, A.centro(bs().last!)); ok(abs(l.k / k0 - 1.25) < 0.001, "botón +"); ok(abs(m.zoom - z()) < 0.001, "el porcentaje lo dice")
            await A.clic(w, A.centro(bs()[bs().count - 3])); ok(abs(l.k / k0 - 1) < 0.001, "botón −")
            await A.clic(w, A.centro(bs()[bs().count - 2])); ok(l.menusAbiertos == 1, "botón del porcentaje")
            let me = l.menuZoom(); ok(me.items.map(\.title) == ["Ajustar", "100 %", "200 %"], "menú")
            for (j, x) in [(1, 1.0), (2, 2.0)] { me.performActionForItem(at: j); ok(abs(z() - x) < 0.001 && l.menuZoom().items[j].state == .on, me.items[j].title) }
            me.performActionForItem(at: 0); ok(l.ajustado && abs(l.k - k0) < 1e-6, "Ajustar")
            // Pellizco: lo que hay bajo el puntero no se mueve, salvo que se llegue al borde.
            let c = s.documentVisibleRect, q = CGPoint(x: c.minX + c.width * 0.4, y: c.minY + c.height * 0.55), enW = l.convert(q, to: nil), im = l.aImagen(q)
            for _ in 0..<30 { gesto(w, .magnify, l, l.convert(enW, from: nil), m: 0.05) }
            let d = l.convert(l.aVista(im), to: nil); ok(l.k > k0 * 3 && (n == "pequeña" || hypot(d.x - enW.x, d.y - enW.y) < 1.5), "pellizco centrado en el puntero", "\(l.k / k0) \(d) \(enW)")
            for _ in 0..<120 { gesto(w, .magnify, l, l.convert(enW, from: nil), m: 0.08) }; ok(abs(z() - 8) < 0.001, "tope de 800 %", "\(z())")
            for _ in 0..<120 { gesto(w, .magnify, l, l.convert(enW, from: nil), m: -0.08) }; ok(z() <= 0.1001, "hasta el 10 %", "\(z())")
            tecla(w, 29, "0", .command); ok(l.ajustado && abs(l.k - k0) < 1e-6, "⌘0")
            tecla(w, 18, "1", .command); ok(abs(z() - 1) < 0.001 && Coordinador.yo.ventanas.isEmpty, "⌘1 es 100 % y no captura")
            tecla(w, 30, "+", .command); ok(abs(z() - 1.25) < 0.001, "⌘+"); tecla(w, 44, "-", .command); ok(abs(z() - 1) < 0.001, "⌘−"); tecla(w, 24, "=", .command); ok(abs(z() - 1.25) < 0.001, "⌘ = también acerca")
            let a = l.k; gesto(w, .scrollWheel, l, l.convert(enW, from: nil), dy: 20, .command); ok(l.k > a * 1.1, "⌘ + rueda acerca"); gesto(w, .scrollWheel, l, l.convert(enW, from: nil), dy: -20, .command); ok(abs(l.k / a - 1) < 0.001, "⌘ + rueda aleja")
            tecla(w, 29, "0", .command); gesto(w, .smartMagnify, l, l.convert(enW, from: nil)); ok(l.k > k0 * 1.01, "doble toque acerca"); gesto(w, .smartMagnify, l, l.convert(enW, from: nil)); ok(l.ajustado, "y vuelve")
            // Desplazar con dos dedos, con un evento de rueda corriente entregado a la ventana.
            l.poner(zoom: 8); await esperar(0.3); let o = s.documentVisibleRect.origin
            if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: -60, wheel2: -40, wheel3: 0), let ev = NSEvent(cgEvent: cg) { s.scrollWheel(with: ev); await esperar(0.4) }
            ok(s.documentVisibleRect.origin.y > o.y, "desplazar con dos dedos", "\(o) \(s.documentVisibleRect.origin)")
            let u = s.documentVisibleRect.origin, cen = CGPoint(x: s.documentVisibleRect.midX, y: s.documentVisibleRect.midY); w.makeFirstResponder(l); m.herramienta = .rectangulo
            tecla(w, 49, " "); arrastrar(w, l, cen, CGPoint(x: cen.x + 60, y: cen.y + 40)); tecla(w, 49, " ", arriba: true)
            let f = s.documentVisibleRect.origin; ok((n == "pequeña" || abs(u.x - f.x - 60) < 1.5) && abs(u.y - f.y - 40) < 1.5 && m.doc.anotaciones.isEmpty, "espacio y arrastrar mueve la vista sin dibujar", "\(u) \(f)")
            arrastrar(w, l, CGPoint(x: f.x + 300, y: f.y + 300), CGPoint(x: f.x + 400, y: f.y + 380)); ok(m.doc.anotaciones.count == 1, "al soltar espacio se vuelve a dibujar"); m.deshacer(); m.herramienta = .mover
            // Agrandar la ventana y volver.
            let mitad = CGSize(width: t.width - 260, height: t.height - 160)
            tecla(w, 29, "0", .command); await medir(w, mitad); let k1 = l.k; await medir(w, t); ok(l.ajustado && abs(l.k - k0) < 1e-6 && k1 <= k0, "ajustada: se reajusta al agrandar y al volver", "\(k1) \(l.k) \(k0)"); if n == "pantalla" { ok(k1 < k0, "y cambia de tamaño") }
            l.poner(zoom: 3); let vis = s.documentVisibleRect, ci = l.aImagen(CGPoint(x: vis.midX, y: vis.midY)); await medir(w, mitad); let vi = s.documentVisibleRect, cj = l.aImagen(CGPoint(x: vi.midX, y: vi.midY)); await medir(w, t)
            ok(abs(z() - 3) < 0.001 && (n == "pequeña" || hypot(ci.x - cj.x, ci.y - cj.y) < 3), "con zoom propio: lo conserva, y el centro", "\(z()) \(ci) \(cj)")
        } } }
    }

    // MARK: Herramientas

    static func herramientas() async {
        let foto = (Entorno.fuente as! FuenteDemo).escritorio; var salidas: [Data] = []
        for z in [0.1, 0.5, 1, 3, 8] as [CGFloat] { await Autoprueba.caso("Dibujar, tirar y recortar al \(Int(z * 100)) %") {
            guard let e = await desdeMiniatura(foto), let l = e.m.lienzo, let s = l.enclosingScrollView else { return }; let w = e.ventana, m = e.m
            await medir(w, tamanos[0].1); l.poner(zoom: z); await esperar(0.25)
            let r = s.documentVisibleRect, c = l.aImagen(CGPoint(x: r.midX, y: r.midY)), q = 60 / l.k, tol = 1.01 / l.k + 0.01
            let a = CGPoint(x: c.x - q, y: c.y - q), b = CGPoint(x: c.x + q, y: c.y + q / 2)
            m.herramienta = .rectangulo; arrastrar(w, l, l.aVista(a), l.aVista(b))
            var x = m.pila.actual.anotaciones.last?.rect ?? .zero; ok(abs(x.minX - a.x) < tol && abs(x.minY - a.y) < tol && abs(x.maxX - b.x) < tol && abs(x.maxY - b.y) < tol, "rectángulo exacto", "\(x) \(a) \(b)")
            m.herramienta = .mover; m.elegida = m.pila.actual.anotaciones.last?.id; guard let antes = m.actual?.marco else { return }; let k = l.aVista(antes)
            arrastrar(w, l, CGPoint(x: k.maxX + 4, y: k.maxY + 4), CGPoint(x: k.maxX + 34, y: k.maxY + 24)); x = m.pila.actual.anotaciones.last?.marco ?? .zero
            ok(abs(x.minX - antes.minX) < tol && x.width > antes.width + 20 / l.k && x.height > antes.height + 12 / l.k, "tirador", "\(antes) \(x)")
            m.deshacer(); m.deshacer(); ok(m.doc.anotaciones.isEmpty, "deshacer")
            m.herramienta = .recortar; await esperar(0.05); let h = min(q, 800), o = CGPoint(x: c.x - h, y: c.y - h); m.recorte = CGRect(x: o.x, y: o.y, width: 2 * h, height: h); l.needsDisplay = true
            let rv = l.aVista(m.recorte!); arrastrar(w, l, CGPoint(x: rv.maxX, y: rv.maxY), CGPoint(x: rv.maxX - 20, y: rv.maxY - 10)); let y = m.recorte ?? .zero
            ok(abs(y.minX - o.x) < tol && abs(y.width - (2 * h - 20 / l.k)) < 2 * tol && abs(y.height - (h - 10 / l.k)) < 2 * tol, "tirador del recorte", "\(y)")
            m.recorte = CGRect(x: 200, y: 200, width: 1500, height: 900); m.herramienta = .mover
            m.cambiar { d in var f = Anotacion(.flecha, a: CGPoint(x: 300, y: 300), b: CGPoint(x: 900, y: 700), color: 0xEB4D3D, grosor: 14); f.id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!; d.anotaciones.append(f) }
            e.copiar(nil); if let i = (Entorno.portapapeles as! PortapapelesFalso).imagen { ok(i.width == 1500 && i.height == 900, "exporta a su tamaño", "\(i.width) × \(i.height)"); salidas.append(Imagen.bytes(i).map { Data($0) } ?? Data()) }
            e.ventana.close()
        } }
        ok(salidas.count == 5, "cinco exportaciones"); ok(salidas.first != nil && Set(salidas).count == 1 && !salidas[0].isEmpty, "la exportación es idéntica con cualquier zoom", "\(Set(salidas).count)")
    }

    /// Lo que se ve a mitad de un pellizco tiene que estar donde se verá al parar.
    static func aMitad() async {
        guard let e = await desdeMiniatura((Entorno.fuente as! FuenteDemo).escritorio), let l = e.m.lienzo, let s = l.enclosingScrollView else { return }
        await medir(e.ventana, tamanos[0].1); e.m.cambiar { $0.anotaciones.append(Anotacion(.flecha, a: CGPoint(x: 700, y: 900), b: CGPoint(x: 1300, y: 600), color: 0xEB4D3D, grosor: 14)) }; await esperar(0.3)
        func foto(_ n: String) -> NSBitmapImageRep {
            let v = s.superview!, g = Muestrario.lienzo(v.bounds.size), r = s.layer!; g.saveGState()
            if !r.contentsAreFlipped() { g.translateBy(x: 0, y: v.bounds.height); g.scaleBy(x: 1, y: -1) }
            CATransaction.flush(); r.render(in: g); g.restoreGState(); let i = g.makeImage()!
            try? Exportar.datos(i, .png).write(to: Entorno.raiz!.appendingPathComponent("\(n).png")); return NSBitmapImageRep(cgImage: i)
        }
        let c = s.documentVisibleRect, p = l.convert(CGPoint(x: c.midX - 150, y: c.midY - 60), to: nil)
        for _ in 0..<12 { gesto(e.ventana, .magnify, l, l.convert(p, from: nil), m: 0.05) }
        e.ventana.displayIfNeeded(); let a = foto("a-mitad"); await esperar(0.5); e.ventana.displayIfNeeded(); let b = foto("parado"); var d = 0.0, n = 0.0
        for y in stride(from: 40, to: a.pixelsHigh - 40, by: 23) { for x in stride(from: 40, to: a.pixelsWide - 40, by: 23) { d += abs(a.colorAt(x: x, y: y)!.luminancia - b.colorAt(x: x, y: y)!.luminancia); n += 1 } }
        print(String(format: "    diferencia entre el gesto y lo nítido: %.4f", d / n)); ok(d / n < 0.02, "el gesto enseña lo mismo que al parar"); e.m.exportado = e.m.pila.actual; e.ventana.close()
    }

    // MARK: Fluidez

    static func fluidez() async {
        guard let e = await desdeMiniatura((Entorno.fuente as! FuenteDemo).escritorio), let l = e.m.lienzo, let s = l.enclosingScrollView else { return }; let w = e.ventana
        await medir(w, tamanos[1].1)
        let v = s.contentView.bounds.size, g = Imagen.contexto(Int(v.width * 2), Int(v.height * 2))!
        // Lo que cuesta pintar lo que se ve, a densidad Retina.
        func pintar() { let o = s.documentVisibleRect; g.saveGState(); g.scaleBy(x: 2, y: 2); g.translateBy(x: -o.minX, y: -o.minY); g.clip(to: o); l.pintar(en: g, esc: 2); g.restoreGState() }
        pintar(); print(String(format: "    memoria antes: %.0f MB", Medidor.memoria))
        for (n, paso) in [("acercar", CGFloat(0.03)), ("alejar", -0.03)] {
            var t: [Double] = []
            for _ in 0..<110 { t.append(Medidor.ms { gesto(w, .magnify, l, CGPoint(x: s.documentVisibleRect.midX, y: s.documentVisibleRect.midY), m: paso); w.displayIfNeeded(); CATransaction.flush() }); await esperar(0.004) }
            let o = t.sorted(); print(String(format: "    %@: media %.1f ms, p95 %.1f, máximo %.1f; al %.0f %%", n, t.reduce(0, +) / Double(t.count), o[Int(Double(o.count) * 0.95)], o.last!, l.k * 200)); ok(o[Int(Double(o.count) * 0.95)] < 16.7, "\(n) por debajo de un fotograma")
            await esperar(0.3); print(String(format: "    nítida al parar: %.0f ms; memoria %.0f MB", Medidor.ms(pintar), Medidor.memoria)); ok(Medidor.memoria < 900, "memoria contenida")
        }
        l.poner(zoom: 8); await esperar(1); func cpu() -> Double { Double(clock()) / Double(CLOCKS_PER_SEC) }
        let a = cpu(); await esperar(5); let u = (cpu() - a) / 5 * 100; print(String(format: "    en reposo, al 800 %%: %.2f %% de procesador", u)); ok(u < 0.5, "quieto no gasta"); w.close()
    }
}
