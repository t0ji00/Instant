import AppKit
import Carbon.HIToolbox
import Nucleo
import QuartzCore

/// Maneja la interfaz de verdad, fuera de pantalla, con ratón y teclas simulados sobre el escritorio inventado.
@MainActor
enum Autoprueba {
    static var bien = 0, mal = 0
    static func comprobar(_ c: Bool, _ s: String, _ mas: @autoclosure () -> String = "") { if c { bien += 1 } else { mal += 1; print("  ✗ \(s) \(mas())") } }
    static func caso(_ n: String, _ f: () async -> Void) async { let m = mal; await f(); print("\(m == mal ? "✓" : "✗") \(n)") }
    static func hasta(_ s: Double = 20, _ f: () -> Bool) async -> Bool { let t = Date(); while !f() { if Date().timeIntervalSince(t) > s { return false }; await Muestrario.esperar(0.02) }; return true }

    static func raton(_ v: NSView, _ t: NSEvent.EventType, _ p: CGPoint, clics: Int = 1, _ m: NSEvent.ModifierFlags = []) {
        let e = NSEvent.mouseEvent(with: t, location: v.convert(p, to: nil), modifierFlags: m, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: clics, pressure: 1)!
        switch t { case .leftMouseDown: v.mouseDown(with: e); case .leftMouseDragged: v.mouseDragged(with: e); case .leftMouseUp: v.mouseUp(with: e); default: v.mouseMoved(with: e) }
    }
    static func arrastrar(_ v: NSView, _ a: CGPoint, _ b: CGPoint, _ m: NSEvent.ModifierFlags = []) {
        raton(v, .leftMouseDown, a, m)
        for i in 1...6 { let k = CGFloat(i) / 6; raton(v, .leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k), m) }
        raton(v, .leftMouseUp, b, m)
    }
    private static func raton(_ v: NSView, _ t: NSEvent.EventType, _ p: CGPoint, _ m: NSEvent.ModifierFlags) { raton(v, t, p, clics: 1, m) }
    static func tecla(_ v: NSView, _ k: UInt16, _ c: String = "", _ m: NSEvent.ModifierFlags = []) {
        v.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: m, timestamp: 0, windowNumber: v.window?.windowNumber ?? 0, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: k)!)
    }
    private static func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    private static func iguales(_ a: CGImage?, _ b: CGImage?) -> Bool { guard let a, let b else { return false }; return a.width == b.width && a.height == b.height && Imagen.bytes(a) == Imagen.bytes(b) }

    static func abrir(_ m: Modo = .area) async -> VistaSeleccion? {
        let c = Coordinador.yo; c.empezar(m); _ = await hasta { !c.ventanas.isEmpty }
        c.ventanas.first?.contentView?.layoutSubtreeIfNeeded(); return c.ventanas.first?.vista
    }

    static func hacer() async -> Int32 {
        let c = Coordinador.yo, fuente = Entorno.fuente as! FuenteDemo, foto = fuente.escritorio, pp = Entorno.portapapeles as! PortapapelesFalso, h = Entorno.historial, aj = Ajustes.yo
        let portapapelesReal = NSPasteboard.general.changeCount
        var ultima: Captura?
        c.alRecibir = { ultima = $0 }
        func recibida() async -> Captura? { _ = await hasta { ultima != nil }; defer { ultima = nil }; return ultima }
        func trozo(_ r: CGRect) -> CGImage? { Imagen.recortar(foto, CGRect(x: r.minX * 2, y: r.minY * 2, width: r.width * 2, height: r.height * 2)) }

        await caso("Área: marcar, ajustar con tirador, mover, flechas y capturar") {
            guard let v = await abrir() else { comprobar(false, "abre"); return }
            comprobar(v.imagen === foto, "usa la imagen de demostración")
            arrastrar(v, P(200, 200), P(500, 400)); comprobar(v.zona == CGRect(x: 200, y: 200, width: 300, height: 200), "zona", "\(String(describing: v.zona))")
            comprobar(!v.acciones.isHidden && v.bounds.contains(v.acciones.frame), "botón de capturar a la vista")
            arrastrar(v, P(500, 400), P(600, 450)); comprobar(v.zona == CGRect(x: 200, y: 200, width: 400, height: 250), "tirador", "\(String(describing: v.zona))")
            arrastrar(v, P(300, 300), P(280, 290)); comprobar(v.zona == CGRect(x: 180, y: 190, width: 400, height: 250), "mover", "\(String(describing: v.zona))")
            tecla(v, 124); tecla(v, 125, "", .shift); comprobar(v.zona == CGRect(x: 180.5, y: 195, width: 400, height: 250), "flechas de píxel en píxel", "\(String(describing: v.zona))")
            tecla(v, 36, "\r"); let r = await recibida()
            comprobar(iguales(r?.imagen, trozo(CGRect(x: 180.5, y: 195, width: 400, height: 250))), "la captura es exactamente esa zona"); comprobar(c.ventanas.isEmpty, "se cierra")
            comprobar(Miniaturas.yo.lista.count == 1, "miniatura"); comprobar(await hasta { r?.ficha != nil }, "en el historial")
        }
        await caso("Área: proporción, mayúsculas, clic suelto, Escape y doble clic") {
            guard let v = await abrir() else { return }
            c.estado.proporcion = Proporcion.todas[4]; arrastrar(v, P(300, 100), P(620, 700)); let z = v.zona ?? .zero
            comprobar(abs(z.width / z.height - 16 / 9) < 0.01 && v.bounds.contains(z), "16:9", "\(z)"); c.estado.proporcion = .libre
            tecla(v, 53); comprobar(c.ventanas.isEmpty && ultima == nil, "Escape no captura")
            guard let w = await abrir() else { return }
            arrastrar(w, P(100, 100), P(300, 180), .shift); comprobar(w.zona?.width == w.zona?.height, "cuadrado con mayúsculas")
            arrastrar(w, P(900, 100), P(901, 101)); comprobar(w.zona == nil && w.acciones.isHidden, "un clic suelto la quita")
            arrastrar(w, P(100, 100), P(300, 180)); raton(w, .leftMouseDown, P(200, 140), clics: 2); comprobar(await recibida()?.imagen.width == 400, "doble clic captura")
        }
        await caso("Repetir la última zona, desde el menú y desde una dirección") {
            c.repetir(); comprobar(iguales(await recibida()?.imagen, trozo(CGRect(x: 100, y: 100, width: 200, height: 80))), "misma zona")
            App.cumplir(.repetir); _ = await hasta { !c.ventanas.isEmpty }; comprobar(c.ventanas.first?.vista.zona == CGRect(x: 100, y: 100, width: 200, height: 80) && ultima == nil, "una dirección solo la propone"); c.cerrar()
        }
        await caso("Ventana, pantalla y cambio de modo con números") {
            guard let v = await abrir() else { return }
            tecla(v, 19, "2"); comprobar(c.estado.modo == .ventana, "tecla 2")
            raton(v, .mouseMoved, P(720, 400)); comprobar(v.ventana?.id == 11, "elige la de delante"); raton(v, .mouseMoved, P(1200, 400)); comprobar(v.ventana?.id == 12, "y la otra")
            raton(v, .leftMouseDown, P(1200, 400)); raton(v, .leftMouseUp, P(1200, 400)); let r = await recibida(); comprobar(r?.imagen.width == 1200 && r?.modo == .ventana, "ventana")
            guard let w = await abrir(.pantalla) else { return }
            tecla(w, 36, "\r"); comprobar(iguales(await recibida()?.imagen, foto), "pantalla entera")
        }
        await caso("Color y medir") {
            guard let v = await abrir(.color) else { return }
            raton(v, .mouseMoved, P(1128, 500)); comprobar(v.muestra?.hex == "#8B5CF0", "color bajo el cursor", v.muestra?.hex ?? "")
            raton(v, .leftMouseDown, P(1128, 500)); raton(v, .leftMouseUp, P(1128, 500)); comprobar(pp.texto == "#8B5CF0" && ultima == nil, "copiado")
            guard let w = await abrir(.medir) else { return }
            arrastrar(w, P(100, 100), P(300, 250)); comprobar(w.zona == CGRect(x: 100, y: 100, width: 200, height: 150) && ultima == nil, "medir no captura"); tecla(w, 36, "\r"); comprobar(!c.ventanas.isEmpty, "Intro tampoco"); c.cerrar()
        }
        await caso("La lupa enseña los píxeles que hay bajo el cursor (compositor del sistema)") {
            guard let v = await abrir(.color) else { return }
            // Junto al botón violeta de la nota: arriba blanco, abajo violeta.
            let p = P(230, 530.5); raton(v, .mouseMoved, p)
            if let i = Compositor.dibujar(v.lupaParaPruebas) {
                // Con margen: la rejilla de la lupa matiza un poco el color.
                func cerca(_ x: Int, _ y: Int, _ r: Int, _ g: Int, _ b: Int) -> Bool { guard let m = Imagen.color(i, x, y) else { return false }; return abs(Int(m.r) - r) < 30 && abs(Int(m.g) - g) < 30 && abs(Int(m.b) - b) < 30 }
                comprobar(cerca(120, 60, 255, 255, 255), "arriba, blanco"); comprobar(cerca(120, 200, 0x8B, 0x5C, 0xF0), "abajo, violeta")
            } else { print("    sin Metal: no comprobado") }
            c.cerrar()
        }
        await caso("Texto y QR") {
            guard let v = await abrir(.texto) else { return }
            arrastrar(v, P(140, 160), P(750, 460)); _ = await hasta(100) { c.textoLeido != nil }
            comprobar(c.textoLeido?.0.contains("lucia.ejemplo@example.com") == true, "texto"); comprobar(c.textoLeido?.1.first?.valor == "https://example.com/taller/entrada-2048", "QR"); comprobar(ultima == nil, "no crea captura")
        }
        await caso("Texto: si la lectura precisa tarda, primero la rápida") {
            let antes = (c.lecturaPrecisa, c.paciencia); defer { c.lecturaPrecisa = antes.0; c.paciencia = antes.1 }
            c.paciencia = 0.2; c.lecturaPrecisa = { Thread.sleep(forTimeInterval: 8); return try Lector.lineas($0) }
            @MainActor func leer() async -> Bool { guard let v = await abrir(.texto) else { return false }; arrastrar(v, P(140, 160), P(750, 460)); let t = Date(), r = await hasta(7) { c.modeloTexto?.provisional == true }; print(String(format: "    lectura rápida a los %.2f s", Date().timeIntervalSince(t))); return r }
            let pronto = await leer(); comprobar(pronto && c.modeloTexto?.texto.contains("Taller") == true && c.modeloTexto?.nota != nil, "la rápida, antes que la precisa")
            let mejor = await hasta(90) { c.modeloTexto?.provisional == false }; comprobar(mejor && c.modeloTexto?.texto.contains("cerámica") == true && c.textoLeido?.0 == c.modeloTexto?.texto, "se cambia por la precisa")
            let otra = await leer(); comprobar(otra, "otra vez"); c.modeloTexto?.texto = "Lo mío"; let fin = await hasta(90) { c.modeloTexto?.provisional == false }; comprobar(fin && c.modeloTexto?.texto == "Lo mío", "no pisa lo que la persona ha cambiado")
        }
        await caso("Captura larga de principio a fin") {
            guard let v = await abrir(.larga) else { return }
            arrastrar(v, P(200, 100), P(700, 700)); tecla(v, 36, "\r"); let r = await recibida(), p = Demo.pagina()
            comprobar((r?.imagen.height ?? 0) > 5000 && r?.modo == .larga, "une todo", "\(r?.imagen.height ?? 0)")
            if let i = r?.imagen, i.height > 5000 { comprobar(iguales(Imagen.recortar(i, CGRect(x: 0, y: 90, width: 1000, height: i.height - 160)), Imagen.recortar(p, CGRect(x: 0, y: 0, width: 1000, height: i.height - 160))), "sin costuras") }
        }
        await caso("Temporizador") {
            guard let v = await abrir() else { return }
            c.estado.espera = 1; arrastrar(v, P(10, 40), P(60, 90)); let t = Date(); tecla(v, 36, "\r"); let r = await recibida(); c.estado.espera = 0
            comprobar(r?.imagen.width == 100 && Date().timeIntervalSince(t) >= 0.95, "espera y captura")
        }
        await caso("Programar: cancelar, avisar y orden según el tipo") {
            App.abrirInicio(.capturar); c.empezar(.area, espera: 2); comprobar(!App.inicioVisible, "la ventana de inicio se aparta")
            _ = await hasta { !c.ventanas.isEmpty }; guard let v = c.ventanas.first?.vista else { comprobar(false, "primero la zona"); return }
            comprobar(!c.cuenta.activa && c.estado.espera == 2, "primero se elige la zona"); arrastrar(v, P(10, 40), P(60, 90)); tecla(v, 36, "\r")
            comprobar(c.cuenta.activa && c.ventanas.isEmpty && c.cuenta.modelo.n == 2, "después corre la cuenta, con la pantalla libre")
            c.empezar(.area); comprobar(Aviso.ultimo.contains("programada") && c.ventanas.isEmpty, "otra captura avisa, no calla")
            c.cuenta.cancelar(); await Muestrario.esperar(0.1); comprobar(!c.cuenta.activa && App.inicioVisible && ultima == nil, "cancelar no captura y vuelve la ventana")
            c.empezar(.color, espera: 1); comprobar(c.cuenta.activa && c.ventanas.isEmpty, "Color: primero la cuenta"); comprobar(await hasta { !c.ventanas.isEmpty && c.estado.modo == .color }, "y después se congela"); c.cerrar()
            c.empezar(.area); _ = await hasta { !c.ventanas.isEmpty }; comprobar(c.estado.espera == 0, "Capturar no hereda la espera"); if let v = c.ventanas.first?.vista { tecla(v, 53) }
            comprobar(c.ventanas.isEmpty && App.inicioVisible, "Esc en la selección: vuelve la ventana"); c.empezar(.area); _ = await hasta { !c.ventanas.isEmpty }
            if let v = c.ventanas.first?.vista { arrastrar(v, P(10, 40), P(60, 90)); tecla(v, 36, "\r"); _ = await recibida() }; comprobar(!App.inicioVisible, "si captura, no vuelve"); App.inicio?.0.close()
        }
        await caso("Atajo, permiso y ventana de inicio") {
            aj.tipo = .ventana; comprobar((Ajustes.almacen.object(forKey: "tipo") as? String) == "ventana", "el último tipo se recuerda"); App.pulsado(); _ = await hasta { !c.ventanas.isEmpty }; comprobar(c.estado.modo == .ventana, "el atajo usa el último tipo"); c.cerrar(); aj.tipo = .area
            App.cumplir(.inicio); let m = App.inicio!.1; m.prueba.empezar(0.3); App.pulsado(); await Muestrario.esperar(0.1); comprobar(m.prueba.paso == .llega && c.ventanas.isEmpty, "probar: dice que llega y no captura")
            m.prueba.empezar(0.3); func pulsa(_ k: UInt16, _ f: NSEvent.ModifierFlags) { m.prueba.tecla(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: 0, context: nil, characters: "s", charactersIgnoringModifiers: "s", isARepeat: false, keyCode: k)!) }
            pulsa(1, [.command]); comprobar(m.prueba.paso == .otra("Comando + S"), "probar: otra tecla"); await Muestrario.esperar(0.4); m.prueba.empezar(0.2); await Muestrario.esperar(0.4); comprobar(m.prueba.paso == .ninguna, "probar: no llega nada")
            m.prueba.empezar(2); pulsa(1, [.command, .control, .shift]); await Muestrario.esperar(0.6); comprobar(m.prueba.paso == .soloVentana, "probar: llega la tecla y no el atajo")
            let f = Entorno.fuente as! FuenteDemo, q = Entorno.permisos as! PermisosFalsos; f.permitida = false; q.pantalla = []; m.refrescar(); comprobar(!m.permitida, "la ventana dice que falta el permiso")
            App.pulsado(); comprobar(c.permisoAbierto && c.ventanas.isEmpty, "sin permiso, el atajo lo explica"); c.darParaPruebas(); comprobar(q.pantalla == ["pedir"] && aj.pantallaPedida, "la primera vez lo pide macOS")
            c.repetir(); comprobar(c.permisoAbierto, "repetir también lo explica"); c.darParaPruebas(); comprobar(q.pantalla == ["pedir", "ajustes"], "después abre Ajustes del Sistema"); f.permitida = true; m.refrescar();
            _ = delegado.applicationShouldHandleReopen(app, hasVisibleWindows: true); comprobar(App.inicioVisible, "abrir otra vez la app enseña el inicio"); App.inicio?.0.close(); _ = delegado.applicationShouldHandleReopen(app, hasVisibleWindows: true); comprobar(App.inicioVisible && App.inicio?.1.seccion == .capturar, "aunque haya otras ventanas"); App.inicio?.0.close()
        }
        await caso("Menús: las mismas opciones en la app, el icono y el Dock") {
            for (n, x) in [("app", App.menuPrincipal().items.first { $0.submenu?.title == "Capturar" }?.submenu), ("icono", delegado.menuIcono()), ("Dock", delegado.applicationDockMenu(app))] {
                let t = x?.items.map(\.title) ?? []; comprobar((["Capturar", "Programar", "Repetir la última zona"] + Modo.allCases.map(\.titulo)).allSatisfy(t.contains), n, "\(t)")
                comprobar(x?.items.first { $0.title == "Programar" }?.submenu?.items.filter { $0.tag > 0 }.map(\.tag) == [3, 5, 8, 10], "\(n): tiempos")
            }
        }
        await caso("Ventanas: nada pasa por debajo de los botones") {
            App.abrirAjustes(); App.abrirInicio(.capturar)
            for w in [App.ajustes!, App.inicio!.0] { w.setContentSize(CGSize(width: w.frame.width, height: 440)); await Muestrario.bajar(w, 0.5); let s = Muestrario.busca(w.contentView!); comprobar(s != nil, "se desplaza")
                // La franja de los botones sale igual, píxel a píxel, arriba que a mitad y al final.
                @MainActor func franja() -> CGImage? { let v = w.contentView!; return Imagen.recortar(Muestrario.foto(v), CGRect(x: 0, y: 0, width: v.bounds.width * 2, height: 92)) }
                let b = franja(); await Muestrario.bajar(w, 1); let d = franja(); await Muestrario.bajar(w, 0); let a = franja(); comprobar(a != nil && iguales(a, b) && iguales(a, d), "la cabecera no cambia al bajar") }
            App.ajustes?.close(); App.inicio?.0.close()
        }
        await caso("Miniatura: copiar, guardar, fijar, borrar y deshacer, archivo para arrastrar") {
            let k = Captura(trozo(CGRect(x: 120, y: 110, width: 300, height: 200))!, modo: .area, escala: 2), a = Miniaturas.yo.acciones(k)
            var listo = false; Archivador.guardar(k) { listo = true }; _ = await hasta(100) { listo && k.ficha != nil }
            a.copiar(); comprobar(pp.imagen === k.imagen, "copiar")
            let g = aj.carpeta; func guardadas() -> Int { (try? FileManager.default.contentsOfDirectory(atPath: g.path).count) ?? 0 }
            let habia = guardadas(); a.guardar(); a.guardar()
            comprobar(await hasta { guardadas() == habia + 2 }, "guardar dos veces crea dos archivos")
            a.fijar(); comprobar(Fijadas.abiertas.count == 1 && Fijadas.abiertas[0].level == .floating, "fijada encima"); let f = Fijadas.abiertas[0], w0 = f.frame.width
            (f.contentView as? Fijadas.VistaFijada)?.escalar(1.5); comprobar(abs(f.frame.width - w0 * 1.5) < 1, "cambia de tamaño"); Fijadas.cerrar(f); comprobar(Fijadas.abiertas.isEmpty, "se cierra")
            comprobar(iguales(k.paraArrastrar().flatMap(Exportar.leer), k.imagen), "archivo para arrastrar")
            let f0 = k.ficha!; a.borrar(); comprobar(!h.buscar().contains { $0.archivo == f0.archivo }, "borrada"); comprobar(Aviso.ultimo == "En la Papelera", "aviso")
        }
        await caso("Editor: dibujar con cada herramienta usando el ratón") {
            let e = VentanaEditor.abrir(Captura(await Muestrario.nota(), modo: .ventana, escala: 2)); e.ventana.contentView?.layoutSubtreeIfNeeded(); await Muestrario.esperar(0.2)
            guard let l = e.m.lienzo, l.k > 0.1 else { comprobar(false, "lienzo"); return }
            let m = e.m
            @MainActor func V(_ x: CGFloat, _ y: CGFloat) -> CGPoint { l.aVista(P(x, y)) }
            var n = 0
            for t in [Herramienta.flecha, .linea, .rectangulo, .elipse, .lapiz, .resaltador, .desenfocar, .pixelar, .tapar, .foco, .lupa, .paso] {
                m.herramienta = t; arrastrar(l, V(200, 300), V(500, 500)); n += 1
                comprobar(m.pila.actual.anotaciones.count == n && m.pila.actual.anotaciones.last?.tipo == t, "\(t.titulo)", "\(m.pila.actual.anotaciones.count)")
                if let r = m.pila.actual.anotaciones.last?.marco, t != .paso { comprobar(abs(r.minX - 200) < 3 && abs(r.minY - 300) < 3, "\(t.titulo) donde toca", "\(r)") }
            }
            m.herramienta = .rectangulo; raton(l, .leftMouseDown, V(700, 100)); raton(l, .leftMouseUp, V(700, 100)); comprobar(m.pila.actual.anotaciones.count == n, "un clic no deja restos")
            m.herramienta = .texto; raton(l, .leftMouseDown, V(700, 800)); raton(l, .leftMouseUp, V(700, 800))
            if let t = l.subviews.compactMap({ $0 as? NSTextView }).first { t.insertText("Hola, ñandú", replacementRange: NSRange(location: 0, length: 0)); m.herramienta = .mover; comprobar(m.pila.actual.anotaciones.last?.texto == "Hola, ñandú", "texto escrito", m.pila.actual.anotaciones.last?.texto ?? "") } else { comprobar(false, "campo de texto") }
            comprobar(l.subviews.isEmpty, "el campo se retira")
            m.herramienta = .texto; raton(l, .leftMouseDown, V(100, 900)); raton(l, .leftMouseUp, V(100, 900)); m.herramienta = .mover; comprobar(m.pila.actual.anotaciones.count == n + 1, "texto vacío no deja nada", "\(m.pila.actual.anotaciones.count)")
            for _ in 0...n { m.deshacer() }; comprobar(m.doc.anotaciones.isEmpty && !m.pila.puedeDeshacer, "deshacer hasta el principio", "\(m.doc.anotaciones.count)"); m.rehacer(); comprobar(m.doc.anotaciones.count == 1, "rehacer")
            e.ventana.close(); comprobar(!VentanaEditor.abiertas.contains { $0 === e }, "se cierra")
        }
        await caso("Editor: elegir, mover, estirar, teclas y estilo") {
            let e = VentanaEditor.abrir(Captura(await Muestrario.nota(), modo: .ventana, escala: 2)); e.ventana.contentView?.layoutSubtreeIfNeeded(); await Muestrario.esperar(0.2)
            guard let l = e.m.lienzo else { return }; let m = e.m
            @MainActor func V(_ x: CGFloat, _ y: CGFloat) -> CGPoint { l.aVista(P(x, y)) }
            tecla(l, 15, "r"); comprobar(m.herramienta == .rectangulo, "tecla R"); arrastrar(l, V(200, 200), V(400, 300)); tecla(l, 9, "v")
            raton(l, .leftMouseDown, V(900, 900)); raton(l, .leftMouseUp, V(900, 900)); comprobar(m.elegida == nil, "clic fuera suelta")
            arrastrar(l, V(200, 250), V(250, 280)); var r = m.pila.actual.anotaciones[0].rect; comprobar(m.elegida != nil && abs(r.minX - 250) < 1.5 && abs(r.minY - 230) < 1.5, "mover", "\(r)")
            let q = l.aVista(m.actual!.marco); arrastrar(l, P(q.maxX + 4, q.maxY + 4), P(q.maxX + 54, q.maxY + 34)); r = m.pila.actual.anotaciones[0].rect; comprobar(r.width > 260 && r.height > 140, "estirar", "\(r)")
            m.color = 0x35B36B; m.aplicarEstilo(); comprobar(m.actual?.color == 0x35B36B, "color"); let pasos = m.pila
            for g in [10, 12, 14] as [CGFloat] { m.grosor = g; m.aplicarEstilo(vivo: true) }; m.fijar(); comprobar(m.actual?.grosor == 14, "grosor"); m.deshacer(); comprobar(m.pila.actual == pasos.actual, "arrastrar la barra es un solo paso")
            m.duplicar(); comprobar(m.doc.anotaciones.count == 2, "duplicar"); tecla(l, 51); comprobar(m.doc.anotaciones.count == 1, "borrar")
            e.ventana.close(); m.exportado = m.pila.actual
        }
        await caso("Editor: recortar, tapar datos, exportar y retirar el original") {
            let k = Captura(await Muestrario.nota(), modo: .ventana, escala: 2); var listo = false; Archivador.guardar(k) { listo = true }; _ = await hasta(100) { listo && k.ficha != nil }
            let original = k.ficha!, e = VentanaEditor.abrir(k); e.ventana.contentView?.layoutSubtreeIfNeeded(); await Muestrario.esperar(0.2)
            guard let l = e.m.lienzo else { return }; let m = e.m
            m.taparDatos(); _ = await hasta(100) { !m.buscando }; comprobar(m.doc.tapados.count == 3 && m.nota?.texto.hasPrefix("Tapado: 1 correo, 1 teléfono, 1 tarjeta") == true, "tres datos", m.nota?.texto ?? "")
            m.taparDatos(); _ = await hasta { !m.buscando }; comprobar(m.doc.tapados.count == 3, "repetir no duplica")
            m.herramienta = .recortar; await Muestrario.esperar(0.05); let v = l.aVista(m.recorte!); arrastrar(l, P(v.maxX, v.maxY), P(v.maxX - 100 * l.k, v.maxY - 200 * l.k)); tecla(l, 36, "\r")
            comprobar(abs(m.pila.actual.recorte.width - 1180) < 3 && abs(m.pila.actual.recorte.height - 840) < 3, "recorte", "\(m.pila.actual.recorte)")
            let antes = h.buscar().count; comprobar(m.pendiente, "cambios sin guardar"); e.copiar(nil)
            comprobar(pp.imagen?.width == Int(m.pila.actual.recorte.width) && !m.pendiente, "copia editada"); comprobar(await hasta { h.buscar().count == antes + 1 }, "la editada, en el historial")
            comprobar(m.nota?.boton != nil, "avisa de que el original sigue"); m.nota?.accion(); comprobar(!h.buscar().contains { $0.archivo == original.archivo } && k.ficha == nil, "original a la Papelera")
            if let i = pp.imagen { let t = await Task.detached { Lector.texto((try? Lector.lineas(i)) ?? []) }.value; comprobar(!t.contains("lucia") && !t.contains("4111") && !t.contains("600 123") && t.contains("48,50"), "tapado de verdad", t) }
            e.ventana.close()
        }
        await caso("Historial apagado: no se guarda nada") {
            aj.historial = false; let n = h.buscar().count; c.repetir(); let r = await recibida(); await Muestrario.esperar(0.4)
            comprobar(h.buscar().count == n && r?.ficha == nil, "sin rastro"); comprobar(Miniaturas.yo.lista.contains { $0.0 === r }, "queda la miniatura"); aj.historial = true
        }
        await caso("Direcciones, ventanas y cierre") {
            App.cumplir(.historial(busqueda: "ceramica")); comprobar(await hasta { !(App.historial?.1.fichas.isEmpty ?? true) }, "historial filtrado"); App.historial?.0.close(); comprobar(App.inicio == nil && App.historial == nil, "se libera")
            App.cumplir(.ajustes); comprobar(App.ajustes != nil, "ajustes"); App.ajustes?.close()
            App.cumplir(.modo(.pantalla, espera: nil)); _ = await hasta { !c.ventanas.isEmpty }; comprobar(ultima == nil && c.estado.modo == .pantalla, "pantalla espera a la persona"); c.cerrar()
        }
        await caso("Atajo: el de fábrica vale y los de Apple se rechazan") {
            comprobar(Combinacion.inicial.pega == nil && Combinacion.primera.pega == nil, "⌃⌘X y ⌃⇧⌘S"); comprobar(Combinacion.inicial.texto == "⌃⌘X" && Combinacion.inicial.palabras == "Control + Comando + X" && Combinacion.primera.palabras == "Control + Mayúsculas + Comando + S", "con palabras", Combinacion.primera.palabras)
            let g = Ajustes.almacen; for (v, x, y) in [("", Combinacion.inicial as Combinacion?, Combinacion.primera as Combinacion?), (Combinacion.primera.guardada, .inicial, .primera), ("8|4352|C", Combinacion(guardada: "8|4352|C"), nil)] { let t = AlmacenEnMemoria(); if !v.isEmpty { t.set(v, forKey: "atajo") }; Ajustes.almacen = t; comprobar(Ajustes.atajoGuardado(0) == x && Ajustes.atajoGuardado(1) == y, "al actualizar desde «\(v)»") }; Ajustes.almacen = g
            comprobar(GrabadorAtajo.probar(1, .inicial) != nil && aj.atajo2 == .primera, "no se repite el mismo"); GrabadorAtajo.poner(1, nil); comprobar(Ajustes.atajoGuardado(1) == nil && Ajustes.atajoGuardado(0) == .inicial, "se puede quitar"); aj.atajo2 = .primera
            comprobar(Combinacion(guardada: Combinacion.inicial.guardada) == .inicial, "se recuerda")
            for (t, m) in [(20, 768), (21, 768), (23, 768), (22, 768), (1, 256), (1, 0), (1, 6144)] as [(UInt32, UInt32)] { comprobar(Combinacion(tecla: t, mods: m, nombre: "x").pega != nil, "rechaza \(t)/\(m)") }
        }
        comprobar(NSPasteboard.general.changeCount == portapapelesReal, "el portapapeles real no ha cambiado (salvo que lo usara otra app)")
        print("\n\(bien) comprobaciones bien, \(mal) mal"); return mal == 0 ? 0 : 1
    }
}

extension Autoprueba {
    /// El camino real: registro en macOS, aviso por la cola de eventos y manejador. Con dos copias a la vez, la segunda tiene que avisar.
    static func atajo(_ s: Double) async -> Int32 {
        let c = Combinacion(tecla: 80, mods: 0x1B00, nombre: "F19"); var n = 0
        // Al terminar de arrancar, la app pone su propia acción: se cambia después.
        await Muestrario.esperar(0.5); Atajo.yo.alPulsar = { n += 1 }; Atajo.yo.registrar([Combinacion(tecla: 79, mods: 0x1B00, nombre: "F18"), c]); print("registro:", Atajo.yo.activos, Atajo.yo.aviso ?? "sin avisos")
        func mandar() {
            var e: EventRef?; CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), GetCurrentEventTime(), EventAttributes(kEventAttributeUserEvent), &e)
            var k = EventHotKeyID(signature: OSType(0x494E_5354), id: 2); SetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &k); PostEventToQueue(GetMainEventQueue(), e, EventPriority(kEventPriorityHigh))
        }
        mandar(); _ = await hasta(3) { n == 1 }; print("llegadas:", n); await Muestrario.esperar(s)
        Atajo.yo.registrar([nil, nil]); mandar(); await Muestrario.esperar(0.3); print("al quitarlo no llega:", n <= 1); return n == 1 ? 0 : 1
    }
}

/// Dibuja un árbol de capas con el compositor de Core Animation sobre una textura, sin ventana.
enum Compositor {
    static func dibujar(_ l: CALayer) -> CGImage? {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { return nil }
        let raiz = CALayer(), e: CGFloat = 2, w = Int(l.bounds.width * e), h = Int(l.bounds.height * e), padre = l.superlayer, pos = l.position, oculta = l.isHidden
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false); t.usage = [.renderTarget, .shaderRead]; t.storageMode = .shared
        guard let x = d.makeTexture(descriptor: t) else { return nil }
        // Mismo sentido vertical que la vista de selección.
        raiz.bounds = CGRect(x: 0, y: 0, width: w, height: h); raiz.position = CGPoint(x: w / 2, y: h / 2); raiz.backgroundColor = CGColor(gray: 0, alpha: 1)
        let caja = CALayer(); caja.isGeometryFlipped = true; caja.bounds = l.bounds; caja.anchorPoint = .zero; caja.position = .zero; caja.transform = CATransform3DMakeScale(e, e, 1)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        l.removeFromSuperlayer(); l.position = .zero; l.isHidden = false; caja.addSublayer(l); raiz.addSublayer(caja); CATransaction.commit()
        let r = CARenderer(mtlTexture: x, options: [kCARendererMetalCommandQueue: q, kCARendererColorSpace: Imagen.srgb])
        r.layer = raiz; r.bounds = raiz.bounds; CATransaction.flush()
        r.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil); r.addUpdate(r.bounds); r.render(); r.endFrame()
        if let b = q.makeCommandBuffer() { b.commit(); b.waitUntilCompleted() }
        var bytes = [UInt8](repeating: 0, count: w * h * 4); x.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        for i in stride(from: 0, to: bytes.count, by: 4) { bytes.swapAt(i, i + 2); bytes[i + 3] = 255 }
        CATransaction.begin(); CATransaction.setDisableActions(true); l.removeFromSuperlayer(); l.position = pos; l.isHidden = oculta; padre?.addSublayer(l); CATransaction.commit()
        // La textura sale con la primera fila abajo.
        var alReves = Data(capacity: bytes.count); for y in (0..<h).reversed() { alReves.append(contentsOf: bytes[(y * w * 4)..<((y + 1) * w * 4)]) }
        return Imagen.desdeBytes(alReves, w, h)
    }
}
