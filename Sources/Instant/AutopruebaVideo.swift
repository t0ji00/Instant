import AppKit
import AVFoundation
import Nucleo

/// Graba, recorta y exporta con la interfaz de verdad, sobre imagen y sonido inventados.
@MainActor
enum AutopruebaVideo {
    private typealias A = Autoprueba
    private static func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    private static func datos(_ u: URL?) async -> (duracion: Double, tamano: CGSize)? { guard let u else { return nil }; return await Task.detached { Video.datos(u) }.value }
    private static func color(_ u: URL?, _ t: Double, _ x: Int, _ y: Int) async -> Muestra? { guard let u else { return nil }; return await Task.detached { Video.cartel(u, en: t).flatMap { Imagen.color($0, x, y) } }.value }
    private static func archivos(_ u: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: u.path)) ?? []).filter { !$0.hasPrefix(".") } }

    static func hacer() async -> Int32 {
        let c = Coordinador.yo, h = Entorno.historial, aj = Ajustes.yo, permisos = Entorno.permisos as! PermisosFalsos, pp = Entorno.portapapeles as! PortapapelesFalso
        let real = NSPasteboard.general.changeCount
        var ultima: Captura?; c.alRecibir = { ultima = $0 }
        func recibida() async -> Captura? { _ = await A.hasta(30) { ultima != nil }; defer { ultima = nil }; return ultima }
        func taller() -> [String] { archivos(Entorno.taller.carpeta) }
        func empezada() async -> SesionVideo? { _ = await A.hasta { c.grabando?.grabador != nil && (c.grabando?.grabador?.duracion() ?? 0) > 0 }; return c.grabando }

        aj.alSoltar = false
        await A.caso("Opciones de fábrica: solo el sonido del Mac") {
            let o = aj.opcionesVideo; A.comprobar(o.sonido && !o.microfono && !o.camara && !o.clics && !o.teclas, "opciones", "\(o)")
        }
        await A.caso("Grabar un área: marcar, grabar, pausar, seguir y terminar") {
            App.cumplir(.modo(.grabar, espera: nil)); _ = await A.hasta { !c.ventanas.isEmpty }; guard let v = c.ventanas.first?.vista else { A.comprobar(false, "abre"); return }
            A.comprobar(c.grabando == nil, "una dirección no graba"); v.layoutSubtreeIfNeeded(); await Muestrario.esperar(0.8)
            A.arrastrar(v, P(200, 150), P(600, 450)); A.comprobar(v.zona == CGRect(x: 200, y: 150, width: 400, height: 300) && !v.acciones.isHidden, "zona y botón"); A.comprobar(c.grabando == nil, "marcar no graba")
            A.tecla(v, 36, "\r"); guard let s = await empezada() else { A.comprobar(false, "graba"); return }
            A.comprobar(c.ventanas.isEmpty, "se quita la selección"); c.empezar(.grabar); await Muestrario.esperar(0.3); A.comprobar(c.ventanas.isEmpty && Aviso.ultimo == "Ya se está grabando", "no se puede grabar dos veces")
            await Muestrario.esperar(1.2); s.alternarPausa(); let d0 = s.grabador!.duracion(); await Muestrario.esperar(1); A.comprobar(s.m.pausada && abs(s.grabador!.duracion() - d0) < 0.01, "en pausa el tiempo no corre")
            // Una captura normal mientras se graba.
            c.empezar(.area); _ = await A.hasta { !c.ventanas.isEmpty }; if let w = c.ventanas.first?.vista { A.arrastrar(w, P(10, 10), P(60, 60)); A.tecla(w, 36, "\r") }; A.comprobar(await recibida()?.video == nil, "se puede capturar mientras se graba")
            s.alternarPausa(); await Muestrario.esperar(1); let d = s.grabador!.duracion(); s.terminar(); let r = await recibida(), x = await datos(r?.video)
            A.comprobar(abs((x?.duracion ?? 0) - d) < 0.12, "duración sin la pausa", "\(x?.duracion ?? 0) y no \(d)"); A.comprobar(x?.tamano == CGSize(width: 800, height: 600), "tamaño", "\(String(describing: x?.tamano))")
            A.comprobar(r?.ficha?.esVideo == true && h.buscar().contains { $0.archivo == r?.ficha?.archivo }, "en el historial"); A.comprobar(zip(h.buscar(), h.buscar().dropFirst()).allSatisfy { $0.fecha >= $1.fecha }, "ordenado por fecha: la captura hecha durante la grabación es posterior a su inicio"); A.comprobar(taller().isEmpty && c.grabando == nil, "sin restos", "\(taller())"); A.comprobar(Miniaturas.yo.lista.contains { $0.0 === r }, "miniatura"); A.comprobar(permisos.pedidos.isEmpty, "no ha pedido ningún permiso")
        }
        await A.caso("Permisos: solo al encender la opción, y negar no enciende nada") {
            c.empezar(.grabar); _ = await A.hasta { !c.ventanas.isEmpty }; c.ventanas.first?.vista.alPedir(.microfono); A.comprobar(c.ventanas.isEmpty && c.permisoAbierto && permisos.pedidos.isEmpty, "primero lo explica")
            permisos.respuesta = false; c.darParaPruebas(); A.comprobar(permisos.pedidos == [.microfono] && !aj.vMicrofono && !c.permisoAbierto, "negado: sigue apagado")
            permisos.respuesta = true; for p in [Permiso.microfono, .camara, .teclas] { c.empezar(.grabar); _ = await A.hasta { !c.ventanas.isEmpty }; c.ventanas.first?.vista.alPedir(p); c.darParaPruebas(); _ = await A.hasta { !c.ventanas.isEmpty }; A.comprobar(c.estado.modo == .grabar && !c.ventanas.isEmpty, "vuelve a la barra"); c.cerrar() }
            A.comprobar(aj.vMicrofono && aj.vCamara && aj.vTeclas, "encendidas")
        }
        await A.caso("Ventana con micrófono, cámara, clics y atajos") {
            aj.vClics = true; c.empezar(.grabar); _ = await A.hasta { !c.ventanas.isEmpty }; guard let v = c.ventanas.first?.vista else { return }
            v.cambiarObjetivo(.ventana); A.raton(v, .mouseMoved, P(1200, 400)); A.raton(v, .leftMouseDown, P(1200, 400)); A.raton(v, .leftMouseUp, P(1200, 400))
            guard let s = await empezada() else { A.comprobar(false, "graba"); return }
            await Muestrario.esperar(0.8); let t = s.grabador!.duracion(); s.pulsado(P(800, 300)); s.pulsado(P(10, 10)); await Muestrario.esperar(0.8); s.terminar()
            let r = await recibida(), x = await datos(r?.video); A.comprobar(x?.tamano == CGSize(width: 1200, height: 880), "tamaño de la ventana", "\(String(describing: x?.tamano))")
            // El anillo nace en el instante del clic y se apaga en menos de medio segundo.
            var azul: [(Double, Int)] = []; for n in -6..<21 { let q = t + Double(n) / 30; if let m = await color(r?.video, q, 200, 100) { azul.append((q - t, Int(m.b))) } }
            let base = azul.prefix(4).map(\.1).max() ?? 0, nace = azul.first { $0.1 > base + 25 }?.0
            A.comprobar(nace.map { abs($0) < 0.08 } == true && (azul.last?.1 ?? 999) <= base + 6, "clic marcado en su sitio y a su tiempo", "nace \(String(describing: nace)) \(azul.map(\.1))")
            // Fondo turquesa del retrato, en la esquina de abajo a la derecha.
            let q = await color(r?.video, 0.8, 1200 - 32 - 40, 880 - 32 - 114); A.comprobar(q.map { $0.g > 170 && $0.b > 160 && $0.r < 200 } == true, "cámara", "\(String(describing: q))")
            let pistas = (try? await AVURLAsset(url: r!.video!).loadTracks(withMediaType: .audio).count) ?? 0; A.comprobar(pistas == 1, "sonido y micrófono en una pista", "\(pistas)")
            permisos.dados = []; c.grabar(.pantalla((Entorno.fuente as! FuenteDemo).info), en: (Entorno.fuente as! FuenteDemo).info); let w = await empezada(); let n = permisos.pedidos.count
            A.comprobar(w?.op.microfono == false && w?.op.camara == false && w?.op.teclas == false && !aj.vMicrofono, "permiso retirado: se apaga"); A.comprobar(permisos.pedidos.count == n, "y no vuelve a preguntar"); w?.descartar(); _ = await A.hasta { c.grabando == nil }; aj.vClics = false
        }
        await A.caso("Descartar: a la Papelera, no al historial") {
            let i = (Entorno.fuente as! FuenteDemo).info, n = h.buscar().count, p = Entorno.raiz!.appendingPathComponent("Papelera"), antes = archivos(p).count
            c.grabar(.pantalla(i), en: i); let s = await empezada(); await Muestrario.esperar(0.6); s?.descartar(); _ = await A.hasta { c.grabando == nil }
            A.comprobar(h.buscar().count == n && ultima == nil && archivos(p).count == antes + 1, "descartada"); A.comprobar(taller().isEmpty, "sin restos", "\(taller())")
        }
        await A.caso("Cortes: la pantalla desaparece, y salir de la app grabando") {
            let i = (Entorno.fuente as! FuenteDemo).info
            c.grabar(.pantalla(i), en: i); var s = await empezada(); await Muestrario.esperar(0.8); s?.grabador?.interrumpida(FalloCaptura.noDisponible); let r = await recibida(); A.comprobar((await datos(r?.video)?.duracion ?? 0) > 0.6 && Aviso.ultimo.hasPrefix("La grabación se cortó"), "guarda lo que había", Aviso.ultimo)
            c.grabar(.pantalla(i), en: i); s = await empezada(); await Muestrario.esperar(0.6); async let a: Void = s!.acabar(); async let b: Void = s!.acabar(); _ = await (a, b); A.comprobar(await recibida()?.ficha != nil && c.grabando == nil, "se guarda antes de salir")
        }
        await A.caso("Recuperar al abrir lo que quedó a medias") {
            // Otra «app» que graba y se va sin terminar; y un archivo que no se puede leer.
            let otra = Taller(Entorno.taller.carpeta), u = try! otra.nueva(escala: 2), g = try! Grabador(u, tamano: CGSize(width: 320, height: 200), OpcionesVideo(), tiempoReal: false), b = Demo.bufer(Demo.retrato(), CGSize(width: 320, height: 200))!
            for n in 0..<60 { g.fotograma(b, Double(n) / 30) }; _ = try! await g.terminar(2)
            A.comprobar(await Archivador.recuperar() == 0, "no toca la que está en uso"); otra.dejar(u); let m = try! otra.nueva(escala: 2); try! Data("roto".utf8).write(to: m); otra.dejar(m)
            let n = h.buscar().count; A.comprobar(await Archivador.recuperar() == 1 && h.buscar().count == n + 1, "recupera la buena"); A.comprobar(taller().isEmpty, "la rota, a la Papelera", "\(taller())"); A.comprobar(await Archivador.recuperar() == 0, "una sola vez")
        }
        await A.caso("Historial apagado: el vídeo va a la carpeta") {
            aj.historial = false; let i = (Entorno.fuente as! FuenteDemo).info, n = h.buscar().count; c.grabar(.pantalla(i), en: i); let s = await empezada(); await Muestrario.esperar(0.5); s?.terminar(); let r = await recibida()
            A.comprobar(r?.ficha == nil && h.buscar().count == n && r?.video?.deletingLastPathComponent().path == aj.carpeta.path && FileManager.default.fileExists(atPath: r?.video?.path ?? ""), "en la carpeta", "\(String(describing: r?.video))"); aj.historial = true
        }
        await A.caso("Recortar y exportar desde la ventana") {
            guard let f = h.buscar().first(where: { ($0.duracion ?? 0) > 1.5 }), let v = VentanaVideo.abrir(Captura(Exportar.leer(h.miniatura(f))!, modo: .grabar, escala: 2, ficha: f, video: h.url(f), duracion: f.duracion!)) else { A.comprobar(false, "abre"); return }
            let m = v.m; A.comprobar(await A.hasta { m.tira.count == 12 }, "tira"); v.copiar(nil); A.comprobar(pp.archivo == m.url, "entero: copia el original")
            m.ponerInicio(0.4); m.ponerFin(1.3); m.ponerInicio(5); A.comprobar(m.de < m.a && m.a - m.de >= 0.19, "los tiradores no se cruzan", "\(m.de) \(m.a)"); m.ponerInicio(0.4); pp.archivo = nil; v.copiar(nil)
            A.comprobar(await A.hasta { pp.archivo != nil }, "copia recortada", m.nota ?? ""); let d9 = await datos(pp.archivo)?.duracion ?? 0; A.comprobar(abs(d9 - 0.9) < 0.05, "0,9 s", "\(d9)")
            let antes = Set(archivos(aj.carpeta)); m.formato = .gif; v.guardar(nil); A.comprobar(await A.hasta { m.progreso == nil && archivos(aj.carpeta).count == antes.count + 1 }, "GIF guardado", m.nota ?? ""); A.comprobar(Set(archivos(aj.carpeta)).subtracting(antes).first?.hasSuffix(" recortada.gif") == true, "nombre")
            m.formato = .mp4; v.guardar(nil); m.cancelar(); _ = await A.hasta { m.progreso == nil }; A.comprobar(archivos(aj.carpeta).count == antes.count + 1, "cancelar no deja nada"); v.ventana.close(); A.comprobar(VentanaVideo.abiertas.isEmpty, "se cierra")
        }
        A.comprobar(NSPasteboard.general.changeCount == real, "el portapapeles real no ha cambiado (salvo que lo usara otra app)")
        print("\n\(A.bien) comprobaciones bien, \(A.mal) mal"); return A.mal == 0 ? 0 : 1
    }

    // MARK: Medidas

    private static func cpu() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
    private final class Nadie: ReceptorVideo { func fotograma(_ b: CVPixelBuffer, _ t: Double) {}; func sonido(_ b: AVAudioPCMBuffer, _ t: Double, _ p: PistaAudio) {}; func interrumpida(_ e: Error) {} }

    /// Pantalla de demostración entera, 2880 × 1800 a 60 por segundo, durante 6 segundos.
    static func medir(_ caso: String) async {
        let i = (Entorno.fuente as! FuenteDemo).info; var op = OpcionesVideo()
        if caso == "h264" { op.codec = .h264 }; if caso == "todo" { op.microfono = true; op.camara = true; op.clics = true }; if caso == "30" { op.fps = 30 }
        let f = FuenteVideoDemo((Entorno.fuente as! FuenteDemo).escritorio, fps: op.fps); f.quieta = caso == "quieta"; Entorno.fuenteVideo = { f }
        func medida(_ s: Double) async -> Double { let a = cpu(), t = Reloj.ahora; await Muestrario.esperar(s); return (cpu() - a) / (Reloj.ahora - t) * 100 }
        let m0 = Medidor.memoria
        if caso == "fuente" { let n = Nadie(); try! await f.empezar(.pantalla(i), op, tamano: CGSize(width: 2880, height: 1800), n); await Muestrario.esperar(1.5); print(String(format: "%@: %.1f %% de un núcleo, %.0f MB", caso, await medida(6), Medidor.memoria)); await f.parar(); return }
        let s = SesionVideo(.pantalla(i), en: i, op); var c: Captura?; s.alAcabar = { c = $0 }; try! await s.empezar(); await Muestrario.esperar(1.5)
        let p = await medida(6), m = Medidor.memoria, g = s.grabador!, perdidos = g.perdidos, escritos = g.escritos, t = Reloj.ahora; await s.acabar(); let cierre = Reloj.ahora - t
        let peso = (try? c?.video?.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0; await Muestrario.esperar(1.5); let q = await medida(4)
        print(String(format: "%@: %.1f %% de un núcleo, %.0f MB (antes %.0f, después %.0f), %d fotogramas y %d perdidos, %.1f MB para %.1f s, cerrar %.2f s, quieto después %.2f %%", caso, p, m, m0, Medidor.memoria, escritos, perdidos, Double(peso) / 1e6, c?.duracion ?? 0, cierre, q))
    }
}
