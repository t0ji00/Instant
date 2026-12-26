import AppKit
import Nucleo
import SwiftUI

/// Una captura recién hecha y lo que se sabe de ella.
final class Captura: ObservableObject, Identifiable {
    let id = UUID(), imagen: CGImage, modo: Modo, escala: CGFloat, fecha = Date()
    @Published var ficha: Ficha? { didSet { protegerVisibles() } }
    /// Hecha con «No guardar esta captura»: ni historial, ni carpeta, ni lectura del texto.
    let privada: Bool
    /// Si es un vídeo, su archivo y sus segundos; `imagen` es entonces un fotograma.
    let video: URL?, duracion: Double
    /// Se está guardando en el historial, y qué hacer cuando acabe.
    var archivando = false, alArchivar: ((Ficha) -> Void)?
    private var archivo: URL?
    static var vidaPrivada = 120.0
    init(_ i: CGImage, modo m: Modo, escala e: CGFloat, ficha f: Ficha? = nil, video v: URL? = nil, duracion d: Double = 0, privada q: Bool = false) { privada = q; imagen = i; modo = m; escala = e; video = v; duracion = d; ficha = f }
    /// Archivo temporal para arrastrar o compartir.
    func paraArrastrar() -> URL? {
        if let v = video { return FileManager.default.fileExists(atPath: v.path) ? v : nil }
        if let a = archivo, FileManager.default.fileExists(atPath: a.path) { return a }
        let d = privada ? Entorno.paso.appendingPathComponent("privado") : Entorno.paso
        try? Privado.carpeta(Entorno.paso); try? Privado.carpeta(d)
        archivo = try? Exportar.escribir(Exportar.datos(imagen, .png, escala: escala), en: d, nombre: Exportar.nombre(fecha), ext: "png")
        // Quien la recibe hace su propia copia; la nuestra no se queda.
        if privada, let a = archivo { DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.vidaPrivada) { try? FileManager.default.removeItem(at: a) } }
        return archivo
    }
}

/// Lleva una captura desde que se pide hasta que está hecha.
@MainActor
final class Coordinador {
    static let yo = Coordinador()
    private(set) var ventanas: [VentanaSeleccion] = []
    let estado = EstadoSeleccion()
    let cuenta = CuentaAtras()
    private var larga: SesionLarga?
    private(set) var grabando: SesionVideo?
    /// Para el icono de la barra de menús.
    var alGrabar: (SesionVideo?) -> Void = { _ in }
    private var preparando = false
    private var permiso: PanelFlotante?
    /// Para las pruebas: recibe lo capturado además del recorrido normal.
    var alRecibir: ((Captura) -> Void)?

    /// Lo pide otra app o una web con instant://. Solo enseña la selección: no cambia una que ya esté abierta ni aprovecha un clic que iba a otro sitio.
    func empezarDesdeFuera(_ m: Modo, espera: Int? = nil, proponerUltima: Bool = false) {
        guard ventanas.isEmpty, !preparando else { return }
        estado.objetivo = .area; empezar(m, espera: espera, proponerUltima: proponerUltima, deFuera: true)
    }
    func empezar(_ m: Modo, espera: Int? = nil, proponerUltima: Bool = false, deFuera: Bool = false) {
        if !ventanas.isEmpty { ventanas.forEach { $0.vista.cambiar(m) }; return }
        // Nunca en silencio: si no se puede empezar, se dice por qué.
        if cuenta.activa { Aviso.mostrar("Ya hay una captura programada. Esc la cancela.", "timer"); return }
        if larga != nil { Aviso.mostrar("Termina antes la captura larga", "arrow.up.and.down.text.horizontal"); return }
        guard !preparando else { return }
        if m == .grabar, grabando != nil { Aviso.mostrar("Ya se está grabando", "record.circle"); return }
        guard Entorno.fuente.permitida else { pedirPermiso(); return }
        // Color y Medir miran una imagen congelada: primero la cuenta y después se congela.
        if let e = espera, e > 0, m == .color || m == .medir {
            apartar(); esperar(e, nil, m.titulo) { [weak self] in self?.empezar(m, deFuera: deFuera) }; return
        }
        preparando = true
        estado.modo = m; estado.ocupado = false; estado.espera = espera ?? 0; estado.verTiempos = false
        let hueco = apartar()
        Task {
            defer { preparando = false }
            do {
                if hueco { try? await Task.sleep(for: .milliseconds(220)) }
                let f = Entorno.fuente
                async let vs = f.ventanas()
                let ps = try await f.pantallas()
                var fotos: [(PantallaInfo, CGImage)] = []
                for p in ps { fotos.append((p, try await f.pantalla(p))) }
                abrir(fotos, (try? await vs) ?? [], proponerUltima: proponerUltima, deFuera: deFuera)
            } catch { fallo(error) }
        }
    }

    func abrir(_ fotos: [(PantallaInfo, CGImage)], _ vs: [VentanaInfo], proponerUltima: Bool = false, deFuera: Bool = false) {
        let u = Ajustes.yo.ultima
        estado.hayUltima = u.map { u in fotos.contains { $0.0.id == u.0 } } ?? false
        for (p, i) in fotos {
            let v = VistaSeleccion(p, i, ventanas: vs, estado: estado)
            v.alElegir = { [weak self, weak v] e in guard let self, let v else { return }; self.elegido(e, v) }
            v.alRepetir = { [weak self] in self?.repetir() }
            if deFuera { v.sordaHasta = ProcessInfo.processInfo.systemUptime + 0.7 }
            v.alPedir = { [weak self] p in self?.pedir(p) }
            if proponerUltima, let u, u.0 == p.id { v.proponer(u.1) }
            let marco = NSScreen.screens.first { $0.numero == p.id }?.frame ?? NSRect(x: -9000, y: -9000, width: p.marco.width, height: p.marco.height)
            let w = VentanaSeleccion(v, en: marco)
            ventanas.append(w); w.mostrar(); w.makeFirstResponder(v)
        }
        // El teclado, para la pantalla donde está el ratón.
        if !Entorno.captura { (ventanas.first { $0.frame.contains(NSEvent.mouseLocation) } ?? ventanas.first)?.makeKey() }
    }

    func cerrar() { ventanas.forEach { $0.orderOut(nil); $0.contentView = nil }; ventanas = []; NSCursor.arrow.set() }

    /// Captura otra vez la última zona sin preguntar.
    func repetir() {
        guard let (id, z) = Ajustes.yo.ultima else { empezar(.area); return }
        guard Entorno.fuente.permitida else { pedirPermiso(); return }
        if cuenta.activa { Aviso.mostrar("Ya hay una captura programada. Esc la cancela.", "timer"); return }
        cerrar(); let hueco = apartar()
        Task {
            do {
                if hueco { try? await Task.sleep(for: .milliseconds(220)) }
                guard let p = try await Entorno.fuente.pantallas().first(where: { $0.id == id }) else { empezar(.area); return }
                let i = try await Entorno.fuente.pantalla(p)
                guard let c = Imagen.recortar(i, Geometria.aPixeles(z, escala: p.escala)) else { throw FalloCaptura.noDisponible }
                recibir(c, .area, p.escala)
            } catch { fallo(error) }
        }
    }

    func elegido(_ e: Eleccion, _ v: VistaSeleccion) {
        let p = v.info, m = estado.modo, espera = estado.espera
        cerrar()
        if m == .grabar {
            let o: ObjetivoVideo
            switch e {
            case .zona(let z): anotar(p, z); o = .zona(p, z)
            // La lista de la vista va en puntos de su pantalla; aquí, en globales.
            case .ventana(let w): o = .ventana(VentanaInfo(id: w.id, titulo: w.titulo, app: w.app, marco: w.marco.offsetBy(dx: p.marco.minX, dy: p.marco.minY)), escala: p.escala)
            case .pantalla: o = .pantalla(p)
            default: return
            }
            esperar(espera, p, m.titulo) { [weak self] in self?.grabar(o, en: p) }; return
        }
        switch e {
        case .cancelar: volver(); return
        case .color(let c): Entorno.portapapeles.poner(c.hex); Aviso.mostrar("\(c.hex) copiado", muestra: c.nsColor); hecho()
        case .zona(let z) where m == .larga:
            anotar(p, z)
            esperar(espera, p, m.titulo) { [weak self] in
                let s = SesionLarga(p, z); self?.larga = s
                s.empezar { [weak self] i, aviso in self?.larga = nil; if let i { self?.recibir(i, .larga, p.escala) } else { self?.volver() }; if let aviso { Aviso.mostrar(aviso, "exclamationmark.circle.fill") } }
            }
        case .zona(let z):
            if m == .area { anotar(p, z) }
            conEspera(espera, p, v.imagen) { [weak self] i in
                guard let c = Imagen.recortar(i, Geometria.aPixeles(z, escala: p.escala)) else { self?.fallo(FalloCaptura.noDisponible); return }
                if m == .texto { self?.leer(c) } else { self?.recibir(c, m, p.escala) }
            }
        case .pantalla: conEspera(espera, p, v.imagen) { [weak self] i in self?.recibir(i, .pantalla, p.escala) }
        case .ventana(let w):
            esperar(espera, p, m.titulo) { [weak self] in Task {
                do { self?.recibir(try await Entorno.fuente.ventana(w, escala: p.escala), .ventana, p.escala) } catch { self?.fallo(error) }
            } }
        }
    }

    // MARK: Vídeo

    func grabar(_ o: ObjetivoVideo, en p: PantallaInfo) {
        guard grabando == nil else { return }
        var op = Ajustes.yo.opcionesVideo
        // Un permiso retirado apaga la opción en vez de volver a preguntar.
        for (k, c, a) in [(Permiso.microfono, \OpcionesVideo.microfono, \Ajustes.vMicrofono), (.camara, \.camara, \.vCamara), (.teclas, \.teclas, \.vTeclas)] as [(Permiso, WritableKeyPath<OpcionesVideo, Bool>, ReferenceWritableKeyPath<Ajustes, Bool>)] where op[keyPath: c] && !Entorno.permisos.tiene(k) {
            op[keyPath: c] = false; Ajustes.yo[keyPath: a] = false; Aviso.mostrar("\(k.titulo). Grabo sin ello.", "exclamationmark.circle.fill")
        }
        hecho()
        let s = SesionVideo(o, en: p, op); grabando = s
        s.alCambiar = { [weak self, weak s] in self?.alGrabar(s) }
        s.alAcabar = { [weak self] c in guard let self else { return }; self.grabando = nil; self.alGrabar(nil); if let c { self.recibirVideo(c) } }
        Task { do { try await s.empezar() } catch { grabando = nil; alGrabar(nil); fallo(error) } }
    }
    func recibirVideo(_ c: Captura) {
        if Ajustes.yo.guardarSolo, c.ficha != nil { Self.guardar(c) { _ in } }
        if Ajustes.yo.miniatura { Miniaturas.yo.anadir(c) }
        Aviso.mostrar(c.ficha == nil ? "Vídeo guardado en «\(Ajustes.yo.carpeta.lastPathComponent)»" : "Vídeo guardado en el historial")
        alRecibir?(c)
    }
    /// Copia un vídeo a la carpeta elegida.
    nonisolated static func guardar(_ c: Captura, _ fin: @escaping (URL) -> Void) {
        guard let v = c.video else { guardar(c.imagen, escala: c.escala, fin); return }
        let d = Ajustes.yo.carpeta, n = Exportar.nombreVideo(c.fecha)
        DispatchQueue.global(qos: .userInitiated).async {
            do { let u = try Exportar.copiar(v, a: d, nombre: n, ext: "mp4"); DispatchQueue.main.async { fin(u) } }
            catch { DispatchQueue.main.async { Aviso.mostrar("No se pudo guardar: \(error.localizedDescription)", "exclamationmark.circle.fill") } }
        }
    }
    /// Explica el permiso y, si la persona quiere, lo pide y vuelve a la barra. Antes se quita la pantalla congelada, que taparía el aviso de macOS.
    func pedir(_ q: Permiso, alVolver: (() -> Void)? = nil) {
        let o = estado.objetivo, s = estado.espera
        cerrar(); permiso?.orderOut(nil)
        let quitar = { [weak self] in self?.permiso?.orderOut(nil); self?.permiso = nil }, seguir = alVolver ?? { [weak self] in self?.estado.objetivo = o; self?.empezar(.grabar, espera: s) }
        let dar = {
            Entorno.permisos.pedir(q) { si in
                if si { switch q { case .microfono: Ajustes.yo.vMicrofono = true; case .camara: Ajustes.yo.vCamara = true; case .teclas: Ajustes.yo.vTeclas = true } ; seguir() }
                else { Aviso.mostrar("Cuando des el permiso en Ajustes del Sistema, vuelve a encender la opción.", "info.circle.fill") }
            }
        }
        darParaPruebas = { quitar(); dar() }
        permiso = centrar(VistaPermiso(simbolo: q.simbolo, titulo: q.titulo, texto: q.texto, dar: dar) { quitar() })
    }
    private(set) var darParaPruebas: () -> Void = {}
    var permisoAbierto: Bool { permiso != nil }

    private func anotar(_ p: PantallaInfo, _ z: CGRect) { Ajustes.yo.ultima = (p.id, z) }
    private func esperar(_ s: Int, _ p: PantallaInfo?, _ que: String, _ f: @escaping () -> Void) {
        if s == 0 { f(); return }
        cuenta.empezar(s, que: que + (estado.noGuarda ? " · sin guardar" : ""), en: NSScreen.screens.first { $0.numero == p?.id }) { [weak self] si in
            if si { App.apartarInicio(); f() } else { Aviso.mostrar("Captura cancelada", "xmark.circle.fill"); self?.volver() }
        }
    }
    /// Quita la ventana de inicio antes de capturar. Vuelve si al final no se captura nada.
    private var apartada = false
    @discardableResult private func apartar() -> Bool { let si = App.apartarInicio(); if si { apartada = true }; return si }
    private func volver() { if apartada { apartada = false; App.abrirInicio() } else { App.revisarDock() } }
    private func hecho() { apartada = false; App.revisarDock() }
    /// Sin temporizador vale la imagen congelada; con él, se vuelve a capturar al terminar la cuenta.
    private func conEspera(_ s: Int, _ p: PantallaInfo, _ i: CGImage, _ f: @escaping (CGImage) -> Void) {
        if s == 0 { f(i); return }
        esperar(s, p, estado.modo.titulo) { [weak self] in Task { do { f(try await Entorno.fuente.pantalla(p)) } catch { self?.fallo(error) } } }
    }

    func recibir(_ i: CGImage, _ m: Modo, _ escala: CGFloat) {
        hecho()
        let privada = estado.privada; estado.privada = false
        let c = Captura(i, modo: m, escala: escala, privada: privada)
        if privada {
            Aviso.mostrar("Sin guardar. Cópiala o guárdala desde la miniatura.", "eye.slash.fill")
            Miniaturas.yo.anadir(c); alRecibir?(c); return
        }
        let enHistorial = Ajustes.yo.historial, enCarpeta = Ajustes.yo.guardarSolo, carpeta = Ajustes.yo.carpeta.lastPathComponent
        // Se dice lo que ha pasado de verdad, cuando ya ha pasado.
        var a: Bool?, b: Bool?
        func contar() {
            guard enHistorial == (a != nil), enCarpeta == (b != nil), c.alArchivar == nil else { return }
            let t = Self.resumen(historial: a, carpeta: b, carpeta); Aviso.mostrar(t.0, t.1 ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
        }
        if enHistorial { Archivador.guardar(c, guardada: { a = $0; contar() }) }
        if enCarpeta { Self.guardar(i, escala: escala, mal: { _ in b = false; contar() }) { _ in b = true; contar() } }
        if !enHistorial, !enCarpeta { contar() }
        // Sin historial la miniatura es la única copia: se muestra siempre.
        if Ajustes.yo.miniatura || !enHistorial { Miniaturas.yo.anadir(c) }
        alRecibir?(c)
    }

    /// Qué decir tras capturar, y si todo fue bien. nil: no tocaba guardar ahí.
    nonisolated static func resumen(historial a: Bool?, carpeta b: Bool?, _ n: String) -> (String, Bool) {
        switch (a, b) {
        case (nil, nil): ("Capturada, sin guardar. Elige qué hacer en la miniatura.", true)
        case (true, nil): ("Guardada en el historial", true)
        case (nil, true): ("Guardada en «\(n)»", true)
        case (true, true): ("Guardada en el historial y en «\(n)»", true)
        case (true, false): ("Guardada en el historial, pero no en «\(n)»", false)
        case (false, true): ("Guardada en «\(n)», pero no en el historial", false)
        default: ("No se pudo guardar. Guárdala desde la miniatura.", false)
        }
    }
    nonisolated static func guardar(_ i: CGImage, escala: CGFloat, formato: Formato = Ajustes.yo.formato, mal: ((Error) -> Void)? = nil, _ fin: @escaping (URL) -> Void) {
        let c = Ajustes.yo.carpeta
        DispatchQueue.global(qos: .userInitiated).async {
            do { let u = try Exportar.escribir(Exportar.datos(i, formato, escala: escala), en: c, nombre: Exportar.nombre(), ext: formato.rawValue); DispatchQueue.main.async { fin(u) } }
            catch { DispatchQueue.main.async { if let mal { mal(error) } else { Aviso.mostrar("No se pudo guardar: \(error.localizedDescription)", "exclamationmark.circle.fill") } } }
        }
    }

    private var panelTexto: PanelFlotante?
    /// Se cambian en las pruebas.
    var lecturaPrecisa: @Sendable (CGImage) throws -> [Linea] = { try Lector.lineas($0) }
    var paciencia = 1.5
    private var lectura = 0, textoPrivado = false
    func leer(_ i: CGImage) {
        hecho(); textoPrivado = estado.privada; estado.privada = false
        Aviso.mostrar("Leyendo el texto…", "text.viewfinder")
        lectura += 1; let n = lectura, precisa = lecturaPrecisa, espera = paciencia
        let fina = Task.detached(priority: .userInitiated) { ((try? precisa(i)) ?? [], (try? Lector.codigos(i)) ?? []) }
        // Si la lectura precisa se hace esperar, se enseña la rápida y se mejora después.
        let rapida = Task {
            try? await Task.sleep(for: .seconds(espera)); if Task.isCancelled { return }
            let r = await Task.detached(priority: .userInitiated) { ((try? Lector.lineas(i, rapido: true)) ?? [], (try? Lector.codigos(i)) ?? []) }.value
            if !Task.isCancelled, n == lectura, !r.0.isEmpty { mostrarTexto(Lector.texto(r.0), r.1, provisional: true) }
        }
        Task {
            let r = await fina.value; rapida.cancel()
            guard n == lectura else { return }
            let t = Lector.texto(r.0)
            if let m = modeloTexto, m.provisional { if panelTexto != nil { m.mejorar(t); textoLeido = (m.texto, r.1) } } else { mostrarTexto(t, r.1) }
        }
    }
    private(set) var textoLeido: (String, [Codigo])?
    private(set) var modeloTexto: ModeloTexto?
    func mostrarTexto(_ t: String, _ c: [Codigo], provisional: Bool = false) {
        textoLeido = (t, c)
        panelTexto?.orderOut(nil)
        let m = ModeloTexto(t, provisional: provisional, privado: textoPrivado); modeloTexto = m
        panelTexto = centrar(VistaTexto(m: m, codigos: c) { [weak self] in self?.panelTexto?.orderOut(nil); self?.panelTexto = nil })
    }
    /// Falta el permiso de pantalla. La primera vez lo pide macOS; después ya no pregunta, y se guía a la persona.
    func pedirPermiso() {
        permiso?.orderOut(nil)
        let quitar = { [weak self] in self?.permiso?.orderOut(nil); self?.permiso = nil }, q = Entorno.permisos
        if Ajustes.yo.pantallaPedida {
            permiso = centrar(VistaPermiso(otra: .init(ajustes: { q.ajustesPantalla() }, reabrir: { q.reabrir() }), texto: "En Ajustes del Sistema, abre Privacidad y seguridad, entra en «Grabación de pantalla y audio del sistema» y activa \(Marca.nombre). Si ya está activada, vuelve a abrir \(Marca.nombre) para que haga efecto.") { quitar() })
            darParaPruebas = { q.ajustesPantalla() }
        } else {
            let dar = {
                Ajustes.yo.pantallaPedida = true; q.pedirPantalla()
                // Si macOS ya preguntó otra vez, no enseña nada: que no parezca que el botón falla.
                Aviso.mostrar("Activa \(Marca.nombre) en Ajustes del Sistema y vuelve a abrirla", "info.circle.fill", accion: ("Abrir Ajustes", { q.ajustesPantalla() }))
            }
            permiso = centrar(VistaPermiso(dar: dar) { quitar() }); darParaPruebas = { quitar(); dar() }
        }
    }
    private func centrar<V: View>(_ v: V) -> PanelFlotante {
        let h = NSHostingView(rootView: v), t = h.fittingSize, z = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let p = PanelFlotante(NSRect(x: z.midX - t.width / 2, y: z.midY - t.height / 2, width: t.width, height: t.height))
        p.contentView = h; p.conTeclado = true; p.hasShadow = true; p.isMovableByWindowBackground = true; p.mostrar()
        return p
    }
    private func fallo(_ e: Error) {
        volver()
        if e as? FalloCaptura == .sinPermiso || (e as NSError).code == -3801 { pedirPermiso() } else { Aviso.mostrar("No se pudo capturar. \(e as? FalloCaptura == nil ? e.localizedDescription : "Esa ventana o pantalla ya no está.")", "exclamationmark.circle.fill") }
    }
}

/// Guarda en el historial y lee el texto en segundo plano.
enum Archivador {
    /// Termina una grabación y la guarda: en el historial o, si está apagado, en la carpeta. El original solo se quita cuando ya está a salvo.
    static func guardarVideo(_ u: URL) async throws -> Captura {
        let t = Entorno.taller, v = try await t.acabar(u), historial = Ajustes.yo.historial, carpeta = Ajustes.yo.carpeta
        return try await Task.detached(priority: .userInitiated) {
            let c: Captura
            if historial {
                let f = try Entorno.historial.anadirVideo(v.archivo, cartel: v.cartel, duracion: v.duracion, fecha: v.fecha)
                c = Captura(v.cartel, modo: .grabar, escala: v.escala, ficha: f, video: Entorno.historial.url(f), duracion: v.duracion)
            } else { c = Captura(v.cartel, modo: .grabar, escala: v.escala, video: try Exportar.mover(v.archivo, a: carpeta, nombre: Exportar.nombreVideo(v.fecha), ext: "mp4"), duracion: v.duracion) }
            t.quitar(u); return c
        }.value
    }
    /// Al abrir la app: termina lo que quedó a medias.
    static func recuperar() async -> Int {
        let t = Entorno.taller; var n = 0
        for u in t.descartadas() { _ = try? Entorno.papelera.tirar(u) }
        for u in await Task.detached(operation: { t.huerfanas() }).value {
            do { _ = try await guardarVideo(u); n += 1 }
            catch { if await Task.detached(operation: { t.legible(u) }).value { t.dejar(u) } else { do { try t.tirar(u, a: Entorno.papelera) } catch { t.dejar(u) } } }
        }
        return n
    }
    private static let cola = DispatchQueue(label: "archivador", qos: .utility)
    static func guardar(_ c: Captura, guardada: ((Bool) -> Void)? = nil, _ fin: (() -> Void)? = nil) {
        let h = Entorno.historial; c.archivando = true
        cola.async {
            do {
                let f = try h.anadir(c.imagen, modo: c.modo, fecha: c.fecha, escala: c.escala)
                DispatchQueue.main.async { c.ficha = f; c.archivando = false; guardada?(true); c.alArchivar?(f); c.alArchivar = nil }
                let t = Lector.texto((try? Lector.lineas(c.imagen)) ?? []), q = ((try? Lector.codigos(c.imagen)) ?? []).map(\.valor)
                h.ponerTexto(f.archivo, ([t] + q).filter { !$0.isEmpty }.joined(separator: "\n"))
            } catch { DispatchQueue.main.async { c.archivando = false; c.alArchivar = nil; if let guardada { guardada(false) } else { Aviso.mostrar("No se pudo guardar en el historial: \(error.localizedDescription)", "exclamationmark.circle.fill") } } }
            if let fin { DispatchQueue.main.async(execute: fin) }
        }
    }
}

/// Captura larga: marco alrededor de la zona, contador y unión según se desplaza.
@MainActor
final class SesionLarga {
    final class Modelo: ObservableObject { @Published var alto = 0; @Published var perdida = false }
    let m = Modelo()
    private let p: PantallaInfo, zona: CGRect
    private var tarea: Task<Void, Never>?, marco: PanelFlotante?, mando: PanelFlotante?
    private var cancelada = false
    init(_ p: PantallaInfo, _ z: CGRect) { self.p = p; zona = z }

    func empezar(_ fin: @escaping (CGImage?, String?) -> Void) {
        poner()
        let f = Entorno.fuente, p = p, z = zona, m = m
        tarea = Task { [weak self] in
            let u = UnionLarga()
            var aviso: String?
            do {
                for try await i in f.secuencia(p, zona: z) {
                    let r = await Task.detached(priority: .userInitiated) { u.anadir(i) }.value
                    if m.alto != u.altoTotal { m.alto = u.altoTotal }
                    if r == .perdida, u.fotogramas > 0 { if !m.perdida { m.perdida = true } } else if m.perdida { m.perdida = false }
                    if r == .llena { aviso = "Se alcanzó el tamaño máximo. He guardado hasta ahí."; break }
                    if Task.isCancelled { break }
                }
            } catch { aviso = "La captura se interrumpió. He guardado lo que había." }
            guard let self else { return }
            self.marco?.orderOut(nil); self.mando?.orderOut(nil)
            fin(self.cancelada ? nil : u.imagen(), self.cancelada ? nil : aviso)
        }
    }
    func terminar(cancelar: Bool = false) { cancelada = cancelar; tarea?.cancel() }

    private func poner() {
        guard let s = NSScreen.screens.first(where: { $0.numero == p.id }) else { return }
        let r = NSRect(x: s.frame.minX + zona.minX, y: s.frame.maxY - zona.maxY, width: zona.width, height: zona.height).insetBy(dx: -4, dy: -4)
        let a = PanelFlotante(r, nivel: .statusBar); a.ignoresMouseEvents = true
        a.contentView = NSHostingView(rootView: RoundedRectangle(cornerRadius: 5).strokeBorder(Color.acento, lineWidth: 3)); a.mostrar(); marco = a
        let h = NSHostingView(rootView: MandoLarga(m: m, terminar: { [weak self] in self?.terminar() }, cancelar: { [weak self] in self?.terminar(cancelar: true) })), t = CGSize(width: 380, height: 66)
        var y = r.minY - t.height - 4
        if y < s.visibleFrame.minY { y = r.minY + 10 }
        let b = PanelFlotante(NSRect(x: min(max(r.midX - t.width / 2, s.frame.minX + 8), s.frame.maxX - t.width - 8), y: y, width: t.width, height: t.height), nivel: .statusBar)
        b.contentView = h; b.mostrar(); mando = b
    }
}

struct MandoLarga: View {
    @ObservedObject var m: SesionLarga.Modelo
    let terminar: () -> Void, cancelar: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: m.perdida ? "tortoise.fill" : "arrow.down").font(.system(size: 14, weight: .bold)).foregroundStyle(m.perdida ? Color.orange : .acento).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(m.perdida ? "Vuelve un poco atrás" : "Desplaza despacio").letra(12.5).foregroundStyle(Color.tinta)
                Text(verbatim: "\(m.alto) px de alto").font(.system(size: 11).monospacedDigit()).foregroundStyle(Color.suave)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Icono(simbolo: "xmark", ayuda: "Cancelar", tam: 12, accion: cancelar)
            Pildora(titulo: "Terminar", principal: true, accion: terminar)
        }.padding(.horizontal, 12).frame(height: 50).cristal(Capsule()).padding(8)
    }
}
