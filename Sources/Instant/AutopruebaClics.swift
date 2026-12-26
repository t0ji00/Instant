import AppKit
import Nucleo
import SwiftUI

/// Hace clic en cada botón de cada ventana, por el mismo camino que un clic de verdad: `NSWindow.sendEvent`, que decide qué vista lo recibe.
/// Las ventanas son las de la app, pero transparentes y sin recibir el ratón de quien esté usando el Mac.
@MainActor
enum AutopruebaClics {
    private static var n = 0
    static func evento(_ w: NSWindow, _ t: NSEvent.EventType, _ p: CGPoint) {
        n += 1
        w.sendEvent(NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: n, clickCount: 1, pressure: t == .leftMouseUp ? 0 : 1)!)
    }
    static func clic(_ w: NSWindow, _ p: CGPoint) async { evento(w, .leftMouseDown, p); await Muestrario.esperar(0.03); evento(w, .leftMouseUp, p); await Muestrario.esperar(0.25) }
    static func preparar(_ w: NSWindow) async { w.alphaValue = 0; w.ignoresMouseEvents = true; w.orderFrontRegardless(); await Muestrario.esperar(0.5); w.contentView?.layoutSubtreeIfNeeded() }
    static func testigos(_ v: NSView) -> [Vigia.Testigo] { v.isHidden ? [] : ((v as? Vigia.Testigo).map { [$0] } ?? []) + v.subviews.flatMap(testigos) }
    static func centro(_ v: NSView) -> CGPoint { v.convert(CGPoint(x: v.bounds.midX, y: v.bounds.midY), to: nil) }
    static func golpe(_ w: NSWindow, _ p: CGPoint) -> NSView? { w.contentView?.superview?.hitTest(p) ?? w.contentView?.hitTest(p) }

    /// Pulsa cada botón y suelta fuera, para comprobar que le llega sin que haga su trabajo. Con la ventana activa y sin estarlo.
    static func todos(_ nombre: String, _ w: NSWindow, menos: Int = 0, minimo: Int = 1) async {
        await preparar(w); await Muestrario.esperar(0.4); var n = 0
        for clave in [true, false] {
            Vigia.clave = clave; NotificationCenter.default.post(name: clave ? NSWindow.didBecomeKeyNotification : NSWindow.didResignKeyNotification, object: w); await Muestrario.esperar(0.05)
            let ts = testigos(w.contentView!).dropLast(menos).filter { $0.puede && $0.window === w }; var fallos: [String] = []; n = ts.count
            for t in ts {
                if t.enclosingScrollView != nil { t.scrollToVisible(t.bounds.insetBy(dx: 0, dy: -24)); await Muestrario.esperar(0.02) }
                let p = centro(t), a = t.pulsaciones
                evento(w, .leftMouseDown, p); for _ in 0..<15 where t.pulsaciones == a { await Muestrario.esperar(0.02) }
                evento(w, .leftMouseDragged, CGPoint(x: p.x, y: -400)); evento(w, .leftMouseUp, CGPoint(x: p.x, y: -400)); await Muestrario.esperar(0.02)
                if t.pulsaciones == a { fallos.append("(\(Int(p.x)), \(Int(w.frame.height - p.y))) lo recibe \(golpe(w, p)?.className ?? "nadie")") }
            }
            Autoprueba.comprobar(n >= minimo && fallos.isEmpty, "\(nombre), ventana \(clave ? "activa" : "inactiva"): \(n) botones, fallan \(fallos.count)", fallos.prefix(3).joined(separator: "; "))
        }
        Vigia.clave = nil; total += n; print("    \(nombre): \(n) botones")
    }
    private static var total = 0
    /// Espera a que la sección anterior termine de retirarse.
    static func quieto(_ w: NSWindow) async { var n = -1, veces = 0; for _ in 0..<40 where veces < 4 { let k = testigos(w.contentView!).count; veces = k == n ? veces + 1 : 0; n = k; await Muestrario.esperar(0.06) } }
    static func panel<V: View>(_ v: V, _ t: CGSize? = nil) async -> NSWindow { let h = Muestrario.alojar(v, t); h.window!.isMovableByWindowBackground = true; await Muestrario.esperar(0.2); return h.window! }

    static func hacer(_ parte: Int?) async -> Int32 {
        func toca(_ i: Int) -> Bool { parte == nil || parte == i }
        let c = Coordinador.yo, pp = Entorno.portapapeles as! PortapapelesFalso, h = Entorno.historial, aj = Ajustes.yo, foto = await Muestrario.nota()
        func ok(_ b: Bool, _ s: String, _ x: @autoclosure () -> String = "") { Autoprueba.comprobar(b, s, x()) }
        await Muestrario.llenarHistorial(); aj.ultima = (1, CGRect(x: 100, y: 100, width: 400, height: 300)); aj.alSoltar = false
        App.abrirInicio(.capturar); let (w, m) = App.inicio!; await preparar(w); await Muestrario.esperar(0.5)
        func pulsar(_ i: Int) async { await quieto(w); let t = testigos(w.contentView!); guard i < t.count else { ok(false, "falta el botón \(i)"); return }; t[i].scrollToVisible(t[i].bounds); await Muestrario.esperar(0.03); let a = t[i].pulsaciones, q = centro(t[i]); await clic(w, q); await Muestrario.esperar(0.3); if t[i].pulsaciones == a { print("    clic \(i) en \(q) sin pulsación; ventana \(t[i].window != nil), lo recibe \(golpe(w, q)?.className ?? "nadie"), hay \(t.count)") } }

        if toca(0) {
        await Autoprueba.caso("Inicio: cada botón hace lo suyo con un clic") {
            ok(testigos(w.contentView!).count == 26, "están todos", "\(testigos(w.contentView!).count)")
            for _ in 0..<2 { await pulsar(1); ok(m.seccion == .historial, "pestaña Historial"); await pulsar(0); ok(m.seccion == .capturar, "pestaña Capturar") }
            await pulsar(2); ok(App.ajustes != nil, "engranaje"); App.ajustes?.close()
            for (i, k) in Modo.allCases.enumerated() where k != .grabar { await pulsar(3 + i); ok(aj.tipo == k, "tipo \(k.titulo)") }
            await pulsar(3); for (i, s) in Espera.fijas.enumerated() { await pulsar(13 + i); ok(aj.espera == s, "\(s) segundos") }
            await pulsar(12); ok(c.estado.privada, "no guardar"); await pulsar(12); ok(!c.estado.privada, "volver a guardar")
            await pulsar(18); ok(m.prueba.paso == .esperando, "probar atajo"); m.prueba.parar()
            await pulsar(20); ok(m.seccion == .historial, "Ver historial"); m.seccion = .capturar; await Muestrario.esperar(0.4)
            await pulsar(21); ok(VentanaEditor.abiertas.count == 1, "una reciente abre el editor"); VentanaEditor.abiertas.first?.ventana.close()
            for (i, n) in [(11, "Capturar"), (17, "Programar")] {
                App.abrirInicio(.capturar); await preparar(w); await pulsar(i); let abre = await Autoprueba.hasta(3) { !c.ventanas.isEmpty }; ok(abre, "\(n) abre la selección"); c.ventanas.first?.vista.alElegir(.cancelar); await Muestrario.esperar(0.1)
            }
            App.abrirInicio(.capturar); await preparar(w); var r: Captura?; c.alRecibir = { r = $0 }; await pulsar(19); let va = await Autoprueba.hasta(3) { r != nil }; ok(va, "Repetir captura la última zona"); c.alRecibir = { _ in }
            App.abrirInicio(.capturar); await preparar(w)
        }
        }
        if toca(1) {
        await Autoprueba.caso("Cabecera: el hueco mueve la ventana, y los botones no") {
            for x in [84.0, 420, 600] { let v = golpe(w, CGPoint(x: x, y: w.frame.height - 26)); ok(v?.mouseDownCanMoveWindow == true && !(v is NSScrollView), "se puede arrastrar desde \(Int(x))", v?.className ?? "nada") }
            let marco = w.frame, t = testigos(w.contentView!)[1]; evento(w, .leftMouseDown, centro(t)); evento(w, .leftMouseUp, centro(t)); ok(w.frame == marco, "pulsar no la mueve"); m.seccion = .historial; await Muestrario.esperar(0.6)
            await clic(w, CGPoint(x: w.frame.width - 200, y: w.frame.height - 26)); ok(w.firstResponder is NSTextView, "el buscador recibe el cursor", w.firstResponder.map { "\($0)" } ?? "")
        }
        }
        if toca(1) {
        await Autoprueba.caso("Historial: botones de las tarjetas") {
            m.seccion = .historial; await Muestrario.esperar(0.6)
            let k = h.buscar().count
            for i in 0..<k { pp.imagen = nil; await pulsar(3 + i * 3); ok(pp.imagen != nil, "copiar la \(i + 1)") }
            await pulsar(4); ok(VentanaEditor.abiertas.count == 1, "editar"); VentanaEditor.abiertas.first?.ventana.close()
            await pulsar(5); let menos = await Autoprueba.hasta(3) { h.buscar().count == k - 1 }; ok(menos, "llevar a la Papelera")
            m.seccion = .capturar; await Muestrario.esperar(0.4)
        }
        }
        if toca(2) {
        await Autoprueba.caso("Todos los botones reciben el clic, con la ventana activa y sin estarlo") {
            await todos("inicio", w, minimo: 26); w.setContentSize(CGSize(width: 740, height: 440)); await todos("inicio pequeña", w, minimo: 26)
            aj.tipo = .grabar; await todos("inicio, grabar", w); aj.tipo = .area
            (Entorno.fuente as! FuenteDemo).permitida = false; m.refrescar(); await todos("inicio sin permiso", w, minimo: 27); (Entorno.fuente as! FuenteDemo).permitida = true; m.refrescar()
            m.seccion = .historial; m.historial.busca = "zzzz"; await Muestrario.esperar(0.6); await todos("historial, cabecera y borrar búsqueda", w, minimo: 4); m.historial.busca = ""; m.seccion = .capturar
            _ = try? h.anadir(foto, modo: .area, fecha: Date().addingTimeInterval(-9 * 86400)); aj.pedirCaducidad(7); await Muestrario.esperar(0.5)
            App.abrirAjustes(); await todos("ajustes", App.ajustes!, minimo: 36); aj.rechazarPlazo()
            let e = VentanaEditor.abrir(Captura(foto, modo: .ventana, escala: 2)); e.m.verFondo = true; e.m.nota = .init(texto: "Aviso"); await todos("editor con fondo", e.ventana, minimo: 40)
            e.m.verFondo = false; e.m.herramienta = .rectangulo; await todos("editor, dibujar", e.ventana); e.m.herramienta = .recortar; await todos("editor, recortar", e.ventana); e.ventana.close()
            let cv = await Muestrario.video(1.5); if let v = VentanaVideo.abrir(cv) { v.m.ponerInicio(0.4); await todos("editor de vídeo", v.ventana, minimo: 6); v.ventana.close() } else { ok(false, "abre el vídeo") }
            await todos("aviso con Deshacer", await panel(VistaAviso(texto: "Captura en la Papelera", simbolo: "trash", accion: ("Deshacer", {}))))
            await todos("cuenta atrás", await panel(VistaCuenta(m: CuentaAtras.Modelo()) {}))
            await todos("texto leído", await panel(VistaTexto(m: ModeloTexto("Hola"), codigos: (try? Lector.codigos(foto)) ?? []) {}), minimo: 4)
            await todos("permiso", await panel(VistaPermiso {}), minimo: 2); await todos("permiso, otra vez", await panel(VistaPermiso(otra: .init(ajustes: {}, reabrir: {})) {}), minimo: 3)
            await todos("captura larga", await panel(MandoLarga(m: .init(), terminar: {}, cancelar: {}), CGSize(width: 380, height: 66)), minimo: 2)
            let q = SesionVideo.Modelo(); let mv = await panel(MandoVideo(m: q, op: OpcionesVideo()), CGSize(width: 370, height: 66)); await todos("mando de grabar", mv, minimo: 3); q.dudando = true; await Muestrario.esperar(0.5); await todos("mando, descartar", mv, minimo: 2)
        }
        }
        if toca(3) { await Autoprueba.caso("Miniatura: cada botón hace lo suyo con un clic") {
            for (n, x) in [("captura", Captura(foto, modo: .ventana, escala: 2)), ("vídeo", await Muestrario.video(1))] {
                var hecho: [String] = []
                let a = AccionesMiniatura(copiar: { hecho.append("copiar") }, guardar: { hecho.append("guardar") }, editar: { hecho.append("editar") }, fijar: { hecho.append("fijar") }, compartir: { _ in hecho.append("compartir") }, borrar: { hecho.append("borrar") }, cerrar: { hecho.append("cerrar") })
                let v = await panel(VistaMiniatura(c: x, acciones: a, dentro: true), Miniaturas.tamano); await preparar(v)
                let ts = testigos(v.contentView!); for t in ts { await clic(v, centro(t)); await Muestrario.esperar(0.6) }
                total += ts.count; ok(hecho == ["cerrar", "compartir", "copiar", "guardar", "editar"] + (n == "captura" ? ["fijar"] : []) + ["borrar"], n, "\(hecho)")
            }
        } }
        if toca(3) {
        await Autoprueba.caso("Barra de captura: todos los botones") {
            for k in [Modo.area, .grabar] {
                guard let v = await Autoprueba.abrir(k), let b = v.window else { ok(false, "abre"); return }
                if k == .area { c.estado.verTiempos = true; v.proponer(CGRect(x: 120, y: 110, width: 400, height: 300)) }; v.needsLayout = true; await Muestrario.esperar(0.4); await todos("barra, \(k.titulo)", b, minimo: 12); v.alElegir(.cancelar); await Muestrario.esperar(0.1)
            }
        }
        }
        if toca(1) {
        await Autoprueba.caso("Tras abrir con instant://, la cabecera también responde") {
            App.cumplir(.historial(busqueda: nil)); await preparar(w); await Muestrario.esperar(0.3); ok(m.seccion == .historial, "abre el historial"); await pulsar(0); ok(m.seccion == .capturar, "y se vuelve con un clic")
        }
        }
        print("\n\(total) botones · \(Autoprueba.bien) comprobaciones bien, \(Autoprueba.mal) mal"); return Autoprueba.mal == 0 ? 0 : 1
    }
}
