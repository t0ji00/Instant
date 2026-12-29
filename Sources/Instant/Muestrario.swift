import AppKit
import CoreImage
import Nucleo
import SwiftUI

/// Dibuja la interfaz en imágenes con el escritorio inventado. No muestra ventanas ni lee la pantalla.
@MainActor
enum Muestrario {
    static func esperar(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

    static func lienzo(_ t: CGSize) -> CGContext { let g = Imagen.contexto(Int(t.width * 2), Int(t.height * 2))!; g.scaleBy(x: 2, y: 2); return g }

    /// Imagen de una vista, con su transparencia.
    static func foto(_ v: NSView) -> CGImage {
        v.layoutSubtreeIfNeeded()
        let t = v.bounds.size, r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(t.width * 2), pixelsHigh: Int(t.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        r.size = t; v.cacheDisplay(in: v.bounds, to: r); return r.cgImage!
    }
    /// Coloca una pieza de cristal sobre el fondo, desenfocando lo que tiene detrás como haría el sistema.
    static func pegar(_ v: NSView, en r: CGRect, forma: CGRect, radio: CGFloat, _ g: CGContext) {
        if let f = g.makeImage() {
            let c = CIImage(cgImage: f), b = c.clampedToExtent().applyingGaussianBlur(sigma: 36).cropped(to: c.extent)
            if let d = CIContext().createCGImage(b, from: c.extent) {
                g.saveGState(); g.addPath(CGPath(roundedRect: forma, cornerWidth: min(radio, forma.height / 2), cornerHeight: min(radio, forma.height / 2), transform: nil)); g.clip()
                Imagen.dibujar(d, CGRect(x: 0, y: 0, width: CGFloat(f.width) / 2, height: CGFloat(f.height) / 2), en: g); g.restoreGState()
            }
        }
        Imagen.dibujar(foto(v), r, en: g)
    }
    static func alojar<V: View>(_ v: V, _ t: CGSize? = nil) -> Alojada<V> {
        let h = Alojada(rootView: v), w = PanelFlotante(CGRect(x: -9000, y: -9000, width: 10, height: 10))
        w.contentView = h; w.setContentSize(t ?? h.fittingSize); h.layoutSubtreeIfNeeded(); sueltas.append(w); return h
    }
    private static var privada = false
    private static var sueltas: [NSWindow] = []

    static func seleccion(_ m: Modo, _ zona: CGRect?, cursor: CGPoint, arrastrando: Bool = false, tiempos: Bool = false) async -> CGContext {
        let f = Entorno.fuente as! FuenteDemo, e = EstadoSeleccion(); e.modo = m; e.hayUltima = true; e.privada = privada; if tiempos { e.verTiempos = true; e.espera = 8 }
        let v = VistaSeleccion(f.info, f.escritorio, ventanas: Demo.ventanas, estado: e)
        let w = VentanaSeleccion(v, en: CGRect(x: -9000, y: -9000, width: FuenteDemo.tamano.width, height: FuenteDemo.tamano.height)); sueltas.append(w)
        v.layoutSubtreeIfNeeded()
        if let z = zona { v.bajar(z.origin); v.arrastrar(CGPoint(x: z.maxX, y: z.maxY)); if !arrastrando { v.soltar(CGPoint(x: z.maxX, y: z.maxY), .option) } }
        else { v.mouseMoved(with: NSEvent.mouseEvent(with: .mouseMoved, location: CGPoint(x: cursor.x, y: FuenteDemo.tamano.height - cursor.y), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!) }
        await esperar(0.5)
        let g = lienzo(FuenteDemo.tamano)
        v.dibujar(g)
        if !arrastrando { pegar(v.barra, en: v.barra.frame, forma: v.barra.frame.insetBy(dx: 34, dy: 34), radio: 23, g) }
        if !v.acciones.isHidden { pegar(v.acciones, en: v.acciones.frame, forma: v.acciones.frame.insetBy(dx: 8, dy: 8), radio: 40, g) }
        return g
    }

    static func ventana(_ w: NSWindow) async -> CGContext {
        w.setFrameOrigin(CGPoint(x: -9000, y: -9000)); await esperar(1.2)
        let v = w.contentView!.superview!, i = foto(v), t = v.bounds.size, g = lienzo(t)
        g.addPath(CGPath(roundedRect: CGRect(origin: .zero, size: t), cornerWidth: 24, cornerHeight: 24, transform: nil)); g.clip()
        Imagen.dibujar(i, CGRect(origin: .zero, size: t), en: g); return g
    }

    static func busca(_ v: NSView) -> NSScrollView? { if let s = v as? NSScrollView, (s.documentView?.frame.height ?? 0) > s.contentSize.height + 1 { return s }; for x in v.subviews { if let s = busca(x) { return s } }; return nil }
    /// Desplaza el contenido de una ventana: 0 arriba, 1 al final.
    static func bajar(_ w: NSWindow, _ k: CGFloat) async {
        w.contentView!.layoutSubtreeIfNeeded(); await esperar(0.5)
        guard let s = busca(w.contentView!), let d = s.documentView else { print("sin desplazamiento"); return }
        s.contentView.scroll(to: CGPoint(x: 0, y: (d.frame.height - s.contentSize.height) * k)); s.reflectScrolledClipView(s.contentView); await esperar(0.4)
    }

    static func nota() async -> CGImage { try! await Entorno.fuente.ventana(Demo.ventanas[0], escala: 2) }

    static func hacer(_ modo: String, _ salida: URL) async {
        let claro = modo.hasSuffix("-claro"), n = modo.replacingOccurrences(of: "-claro", with: "")
        Ajustes.yo.apariencia = claro ? .claro : .oscuro
        app.mainMenu = App.menuPrincipal()
        let g: CGContext
        switch n {
        case "seleccion-privada": privada = true; g = await seleccion(.area, CGRect(x: 120, y: 110, width: 640, height: 520), cursor: .zero)
        case "seleccion": g = await seleccion(.area, CGRect(x: 120, y: 110, width: 640, height: 520), cursor: .zero)
        case "arrastre": g = await seleccion(.area, CGRect(x: 690, y: 240, width: 470, height: 330), cursor: .zero, arrastrando: true)
        case "ventana": g = await seleccion(.ventana, nil, cursor: CGPoint(x: 1000, y: 400))
        case "color": g = await seleccion(.color, nil, cursor: CGPoint(x: 617.5, y: 346))
        case "medir": g = await seleccion(.medir, nil, cursor: CGPoint(x: 560, y: 545))
        case "editor", "editor-fondo", "editor-recortar", "editor-datos", "editor-acercado":
            let e = VentanaEditor.abrir(Captura(await nota(), modo: .ventana, escala: 2)); await esperar(0.6)
            let m = e.m
            if n == "editor-recortar" { m.herramienta = .recortar; m.recorte = CGRect(x: 40, y: 330, width: 860, height: 440); m.lienzo?.pintarTodo() }
            else {
                m.taparDatos(); while m.buscando { await esperar(0.1) }
                if n != "editor-datos" {
                    m.cambiar { d in
                        var r = Anotacion(.rectangulo, a: CGPoint(x: 914, y: 362), b: CGPoint(x: 1212, y: 700), color: 0x8B5CF0, grosor: 8); r.relleno = false
                        let f = Anotacion(.flecha, a: CGPoint(x: 760, y: 910), b: CGPoint(x: 965, y: 725), color: 0xEB4D3D, grosor: 14)
                        var t = Anotacion(.texto, a: CGPoint(x: 470, y: 880), b: .zero, color: 0xEB4D3D, letra: 40); t.texto = "Enséñalo aquí"; t.relleno = true
                        var h = Anotacion(.resaltador, a: .zero, b: .zero, color: 0xFFD43B, grosor: 9); h.trazo = [CGPoint(x: 72, y: 242), CGPoint(x: 470, y: 242)]
                        var p = Anotacion(.paso, a: CGPoint(x: 40, y: 172), b: .zero, color: 0x8B5CF0, letra: 34); p.numero = 1
                        var q = Anotacion(.paso, a: CGPoint(x: 1212, y: 362), b: .zero, color: 0x8B5CF0, letra: 34); q.numero = 2
                        d.anotaciones += [h, r, f, t, p, q]
                    }
                    m.elegida = m.doc.anotaciones.first { $0.tipo == .rectangulo }?.id; m.nota = nil
                }
                if n == "editor-fondo" { m.elegida = nil; m.verFondo = true; m.cambiar { $0.fondo.degradado = Degradado.todos[1]; $0.fondo.proporcion = 4.0 / 3 } }
            }
            // El tamaño de siempre, el de un portátil, para que no dependa de la pantalla de quien haga las imágenes.
            Vigia.clave = true; e.ventana.setFrame(CGRect(x: -9000, y: -9000, width: 1412, height: 866), display: false); e.ventana.contentView?.layoutSubtreeIfNeeded(); await esperar(0.3)
            if n == "editor-acercado" { m.elegida = nil; m.lienzo?.poner(zoom: 3); m.lienzo?.poner(zoom: 3, en: m.lienzo?.aVista(CGPoint(x: 1000, y: 560))) }
            g = await ventana(e.ventana)
        case "miniatura", "miniatura-privada":
            privada = n != "miniatura"
            let f = Entorno.fuente as! FuenteDemo, t = CGSize(width: 720, height: 320); g = lienzo(t)
            Imagen.dibujar(f.escritorio, CGRect(x: -300, y: -560, width: 1440, height: 900), en: g)
            let c = Captura(await nota(), modo: .ventana, escala: 2, privada: privada)
            for (i, d) in [false, true].enumerated() {
                let v = alojar(VistaMiniatura(c: c, acciones: .init(), dentro: d), Miniaturas.tamano); await esperar(0.5)
                let r = CGRect(x: 50 + CGFloat(i) * 325, y: 48, width: 292, height: 224); pegar(v, en: r, forma: CGRect(x: r.midX - 122, y: r.midY - 88, width: 244, height: 176), radio: 20, g)
            }
        case "historial", "historial-buscar":
            await llenarHistorial(); App.abrirHistorial(n == "historial" ? nil : "ceramica"); await esperar(1); g = await ventana(App.historial!.0)
        case "grabar":
            Ajustes.yo.vCamara = true; Ajustes.yo.vClics = true
            g = await seleccion(.grabar, CGRect(x: 120, y: 110, width: 640, height: 520), cursor: .zero)
        case "grabando":
            // Se graba de verdad la demostración y se enseña un fotograma del vídeo en su sitio.
            let f = Entorno.fuente as! FuenteDemo, z = CGRect(x: 120, y: 110, width: 1100, height: 620); var op = OpcionesVideo(); op.microfono = true; op.camara = true; op.clics = true; op.teclas = true; op.fps = 30
            let s = SesionVideo(.zona(f.info, z), en: f.info, op); var c: Captura?; s.alAcabar = { c = $0 }; try! await s.empezar(); await esperar(1); s.escena?.teclear("⇧⌘C", Reloj.ahora); s.pulsado(CGPoint(x: 231, y: 550)); await esperar(0.5); await s.acabar()
            g = lienzo(FuenteDemo.tamano); Imagen.dibujar(f.escritorio, CGRect(origin: .zero, size: FuenteDemo.tamano), en: g)
            if let v = c?.video, let i = Video.cartel(v, en: 1.12) { Imagen.dibujar(i, z, en: g) }
            g.setStrokeColor(NSColor(hex: 0xF0453A).cgColor); g.setLineWidth(3); g.addPath(CGPath(roundedRect: z.insetBy(dx: -2.5, dy: -2.5), cornerWidth: 5, cornerHeight: 5, transform: nil)); g.strokePath()
            let q = SesionVideo.Modelo(); q.segundos = 72; let v = alojar(MandoVideo(m: q, op: op), CGSize(width: 370, height: 66)); await esperar(0.5)
            let r = CGRect(x: z.midX - 185, y: z.maxY + 8, width: 370, height: 66); pegar(v, en: r, forma: r.insetBy(dx: 8, dy: 8), radio: 40, g)
        case "recortar":
            let v = VentanaVideo.abrir(await video(4))!; let m = v.m; m.ponerInicio(0.8); m.ponerFin(3.1); m.ir(1.7); let u = m.url; m.cuadro = await Task.detached { Video.cartel(u, en: 1.7) }.value
            _ = await Autoprueba.hasta { m.tira.count == 12 }; g = await ventana(v.ventana)
        case "historial-videos":
            await llenarHistorial(); _ = await video(3); App.abrirHistorial(); await esperar(1); g = await ventana(App.historial!.0)
        case "inicio", "inicio-grabar", "inicio-permiso", "inicio-mitad", "inicio-tiempo", "inicio-privada":
            await llenarHistorial(); Ajustes.yo.ultima = (1, CGRect(x: 100, y: 100, width: 400, height: 300))
            if n == "inicio-permiso" { (Entorno.fuente as! FuenteDemo).permitida = false }
            if n == "inicio-grabar" { Ajustes.yo.tipo = .grabar; Ajustes.yo.vMicrofono = true }
            if n == "inicio-tiempo" { Ajustes.yo.esperaPropia = 25; Ajustes.yo.espera = 25; Ajustes.yo.tipo = .ventana }
            Coordinador.yo.estado.privada = n == "inicio-privada"
            App.abrirInicio(.capturar); let w = App.inicio!.0
            if n == "inicio-mitad" { w.setContentSize(CGSize(width: 740, height: 440)); await bajar(w, 0.5) }
            g = await ventana(w)
        case "bienvenida-corta":
            App.abrirInicio(.capturar); App.inicio!.0.setContentSize(CGSize(width: 740, height: 440)); g = await ventana(App.inicio!.0)
        case "programar":
            Coordinador.yo.estado.espera = 8; g = await seleccion(.area, CGRect(x: 120, y: 110, width: 640, height: 470), cursor: .zero, tiempos: true)
        case "cuenta-atras":
            let f = Entorno.fuente as! FuenteDemo, q = CuentaAtras.Modelo(); q.n = 5; q.total = 8; q.que = Modo.area.titulo; g = lienzo(FuenteDemo.tamano); Imagen.dibujar(f.escritorio, CGRect(origin: .zero, size: FuenteDemo.tamano), en: g)
            let v = alojar(VistaCuenta(m: q) {}); await esperar(0.5); let t = v.bounds.size, r = CGRect(x: (FuenteDemo.tamano.width - t.width) / 2, y: FuenteDemo.tamano.height - t.height - 110, width: t.width, height: t.height); pegar(v, en: r, forma: r.insetBy(dx: 8, dy: 8), radio: 40, g)
        case "permiso-otra":
            let f = Entorno.fuente as! FuenteDemo; Ajustes.yo.pantallaPedida = true; let v = alojar(VistaPermiso(otra: .init(ajustes: {}, reabrir: {}), texto: "En Ajustes del Sistema, abre Privacidad y seguridad, entra en «Grabación de pantalla y audio del sistema» y activa Instant. Si ya está activada, vuelve a abrir Instant para que haga efecto.") {}); await esperar(0.5)
            let t = v.bounds.size, r = CGRect(x: 60, y: 60, width: t.width, height: t.height); g = lienzo(CGSize(width: t.width + 120, height: t.height + 120)); Imagen.dibujar(f.escritorio, CGRect(x: -700, y: -80, width: 1440, height: 900), en: g); pegar(v, en: r, forma: r, radio: 26, g)
        case "ajustes": App.abrirAjustes(); g = await ventana(App.ajustes!)
        case "ajustes-mitad", "ajustes-final", "ajustes-plazo": if n == "ajustes-plazo" { await llenarHistorial(); _ = try? Entorno.historial.anadir(await nota(), modo: .area, fecha: Date().addingTimeInterval(-9 * 86400)); Ajustes.yo.pedirCaducidad(7); await esperar(0.5) }; App.abrirAjustes(); await bajar(App.ajustes!, n == "ajustes-mitad" ? 0.5 : 1); g = await ventana(App.ajustes!)
        case "historial-mitad": await llenarHistorial(); App.abrirHistorial(); await esperar(1); App.historial!.0.setContentSize(CGSize(width: 740, height: 440)); await bajar(App.historial!.0, 0.5); g = await ventana(App.historial!.0)
        case "texto", "permiso", "larga":
            let f = Entorno.fuente as! FuenteDemo, v: NSView, radio: CGFloat, m: CGFloat
            switch n {
            case "texto": let i = await nota(); v = alojar(VistaTexto(m: ModeloTexto(Lector.texto((try? Lector.lineas(i)) ?? [])), codigos: (try? Lector.codigos(i)) ?? []) {}); radio = 24; m = 0
            case "permiso": v = alojar(VistaPermiso {}); radio = 26; m = 0
            default: let q = SesionLarga.Modelo(); q.alto = 3480; v = alojar(MandoLarga(m: q, terminar: {}, cancelar: {}), CGSize(width: 380, height: 66)); radio = 40; m = 8
            }
            await esperar(0.6)
            let t = v.bounds.size, r = CGRect(x: 60, y: 60, width: t.width, height: t.height); g = lienzo(CGSize(width: t.width + 120, height: t.height + 120))
            Imagen.dibujar(f.escritorio, CGRect(x: -700, y: -80, width: 1440, height: 900), en: g); pegar(v, en: r, forma: r.insetBy(dx: m, dy: m), radio: radio, g)
        default: print("modo desconocido: \(modo)"); exit(2)
        }
        try? FileManager.default.createDirectory(at: salida.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Exportar.datos(g.makeImage()!, .png).write(to: salida); print("guardada \(salida.lastPathComponent)")
    }

    /// Graba la demostración unos segundos y la deja en el historial.
    static func video(_ s: Double) async -> Captura {
        let f = Entorno.fuente as! FuenteDemo; var op = OpcionesVideo(); op.fps = 30; op.camara = true
        let v = SesionVideo(.pantalla(f.info), en: f.info, op); var c: Captura?; v.alAcabar = { c = $0 }; try! await v.empezar(); await esperar(s); await v.acabar(); return c!
    }

    static func llenarHistorial() async {
        let h = Entorno.historial, e = (Entorno.fuente as! FuenteDemo).escritorio, p = Demo.pagina(), t0 = Date(timeIntervalSince1970: 1_798_200_000)
        guard h.buscar().isEmpty else { return }
        var xs: [(CGImage, Modo)] = [(e, .pantalla), (await nota(), .ventana), (try! await Entorno.fuente.ventana(Demo.ventanas[1], escala: 2), .ventana), (p, .larga)]
        for (i, r) in [CGRect(x: 0, y: 420, width: 1000, height: 640), CGRect(x: 0, y: 2520, width: 1000, height: 420), CGRect(x: 0, y: 3360, width: 1000, height: 560)].enumerated() { xs.insert((Imagen.recortar(p, r)!, .area), at: i * 2) }
        var d = Documento(await nota()); d.fondo.degradado = Degradado.todos[2]; xs.append((Pintor.aplanar(d)!, .area))
        for (i, x) in xs.enumerated() { let f = try! h.anadir(x.0, modo: x.1, fecha: t0.addingTimeInterval(Double(i) * -5400)); h.ponerTexto(f.archivo, Lector.texto((try? Lector.lineas(x.0)) ?? [])) }
    }
}
