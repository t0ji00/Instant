import AppKit
import Nucleo
import SwiftUI

/// Una grabación en marcha: su fuente, su archivo, y la barra y el marco que la indican.
@MainActor
final class SesionVideo {
    final class Modelo: ObservableObject {
        @Published var segundos = 0
        @Published var pausada = false
        @Published var guardando = false
        @Published var dudando = false
        var tiempo: String { segundos >= 3600 ? String(format: "%d:%02d:%02d", segundos / 3600, segundos / 60 % 60, segundos % 60) : String(format: "%d:%02d", segundos / 60, segundos % 60) }
    }
    let m = Modelo(), objetivo: ObjetivoVideo, op: OpcionesVideo
    private let p: PantallaInfo, fuente: FuenteVideo, tamano: CGSize
    private(set) var grabador: Grabador?
    private(set) var escena: Escena?
    private var archivo: URL?, camara: FuenteCamara?, entradas: Entradas?
    private var marco: PanelFlotante?, mando: PanelFlotante?, burbuja: PanelFlotante?
    private var reloj: Timer?, actividad: NSObjectProtocol?, vueltas = 0
    /// Recibe el vídeo ya guardado, o nada si se descartó o falló.
    var alAcabar: (Captura?) -> Void = { _ in }
    var alCambiar: () -> Void = {}

    init(_ o: ObjetivoVideo, en p: PantallaInfo, _ op: OpcionesVideo) {
        objetivo = o; self.p = p; self.op = op; tamano = op.codec.ajustar(o.pixeles.width, o.pixeles.height); fuente = Entorno.fuenteVideo()
    }

    func empezar() async throws {
        let u = try Entorno.taller.nueva(escala: objetivo.escala); archivo = u
        do {
            let g = try Grabador(u, tamano: tamano, op); grabador = g
            g.alInterrumpir = { [weak self] _ in DispatchQueue.main.async { self?.terminar(aviso: "La grabación se cortó. He guardado lo que había.") } }
            if op.conCapas { let e = Escena(escala: objetivo.escala * tamano.width / max(1, objetivo.pixeles.width), acento: Tema.acento.cgColor); escena = e; g.escena = e; prepararCapas(e) }
            try await fuente.empezar(objetivo, op, tamano: tamano, g)
            g.latir()
        } catch {
            pararCapas(); await fuente.parar(); grabador?.descartar(); Entorno.taller.quitar(u); throw error
        }
        actividad = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Grabando la pantalla")
        poner()
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.contar() } }; t.tolerance = 0.05; RunLoop.main.add(t, forMode: .common); reloj = t
        alCambiar()
    }

    private func contar() {
        guard let g = grabador, let u = archivo else { return }
        let s = Int(g.duracion()); if s != m.segundos { m.segundos = s; alCambiar() }
        vueltas += 1
        // Hace falta sitio para el archivo final además del que se está escribiendo.
        if vueltas % 20 == 0, let v = try? u.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .fileSizeKey]), let libre = v.volumeAvailableCapacityForImportantUsage, libre < Int64(v.fileSize ?? 0) + 500_000_000 {
            terminar(aviso: "Queda poco espacio en el disco. He guardado la grabación hasta aquí.")
        }
    }

    // MARK: Mando

    func alternarPausa() {
        guard let g = grabador, !m.guardando else { return }
        if m.pausada { g.seguir() } else { g.pausar() }
        withAnimation(Movimiento.resorte) { m.pausada.toggle() }; alCambiar()
    }
    func terminar(aviso: String? = nil) { Task { await acabar(aviso: aviso) } }
    func descartar() { Task { await acabar(tirar: true) } }

    private func cerrarFuente() async {
        let t = Reloj.ahora
        reloj?.invalidate(); reloj = nil; pararCapas(); burbuja?.orderOut(nil); marco?.orderOut(nil)
        await fuente.parar(); fin = t
    }
    private var fin = 0.0
    private var acabando: Task<Void, Never>?
    /// Se puede llamar varias veces: todas esperan a la misma.
    func acabar(tirar: Bool = false, aviso: String? = nil) async {
        if let a = acabando { await a.value; return }
        let t = Task { @MainActor in
            m.guardando = true; alCambiar()
            await cerrarFuente()
            defer { mando?.orderOut(nil); mando?.contentView = nil; burbuja = nil; marco = nil; if let a = actividad { ProcessInfo.processInfo.endActivity(a) }; actividad = nil; grabador = nil; escena = nil }
            guard let g = grabador, let u = archivo else { alAcabar(nil); return }
            do { try await g.terminar(fin) }
            catch FalloVideo.vacio { Entorno.taller.quitar(u); if !tirar { Aviso.mostrar("No llegó ninguna imagen. No hay nada que guardar.", "exclamationmark.circle.fill") }; alAcabar(nil); return }
            catch { /* Lo escrito hasta el fallo se puede leer igual. */ }
            if tirar {
                do { try Entorno.taller.tirar(u, a: Entorno.papelera); Aviso.mostrar("Grabación en la Papelera", "trash") } catch { Entorno.taller.dejar(u); Aviso.mostrar("No se pudo descartar: \(error.localizedDescription)", "exclamationmark.circle.fill") }
                alAcabar(nil); return
            }
            do { let c = try await Archivador.guardarVideo(u); if let aviso { Aviso.mostrar(aviso, "exclamationmark.circle.fill") }; alAcabar(c) }
            catch { Entorno.taller.dejar(u); Aviso.mostrar("No se pudo terminar el vídeo, pero no se ha perdido: lo recuperaré al abrir \(Marca.nombre) otra vez.", "exclamationmark.circle.fill"); alAcabar(nil) }
        }
        acabando = t; await t.value
    }

    // MARK: Capas

    private func prepararCapas(_ e: Escena) {
        if op.camara {
            let c = Entorno.camara(); camara = c
            do { try c.empezar { [weak e] b in e?.ponerCamara(b) } } catch { camara = nil; Aviso.mostrar("No encuentro la cámara. Grabo sin ella.", "exclamationmark.circle.fill") }
        }
        if (op.clics || op.teclas), !Entorno.demo {
            let x = Entradas(); entradas = x
            x.alPulsar = { [weak self] p in MainActor.assumeIsolated { self?.pulsado(p) } }
            x.alTeclear = { [weak e] s in e?.teclear(s, Reloj.ahora) }
            x.empezar(clics: op.clics, teclas: op.teclas)
        }
    }
    private func pararCapas() { camara?.parar(); camara = nil; entradas?.parar(); entradas = nil }
    /// Clic en puntos globales, con el origen arriba.
    func pulsado(_ q: CGPoint) {
        var r = zonaGlobal
        // La ventana puede haberse movido: se mira dónde está ahora.
        if case .ventana(let v, _) = objetivo, !Entorno.demo, let i = (CGWindowListCopyWindowInfo(.optionIncludingWindow, v.id) as? [[CFString: Any]])?.first, let d = i[kCGWindowBounds] as? NSDictionary, let b = CGRect(dictionaryRepresentation: d) { r = b }
        guard op.clics, r.contains(q), r.width > 0 else { return }
        escena?.clic(CGPoint(x: (q.x - r.minX) / r.width * tamano.width, y: (q.y - r.minY) / r.height * tamano.height), Reloj.ahora)
    }
    /// Lo que se graba, en puntos globales con el origen arriba.
    var zonaGlobal: CGRect {
        switch objetivo { case .zona(let p, let z): z.offsetBy(dx: p.marco.minX, dy: p.marco.minY); case .pantalla(let p): p.marco; case .ventana(let v, _): v.marco }
    }

    // MARK: Paneles

    private func poner() {
        guard let s = NSScreen.screens.first(where: { $0.numero == p.id }) ?? (Entorno.captura ? NSScreen.main : nil) else { return }
        let alto = NSScreen.screens.first?.frame.maxY ?? 0, z = zonaGlobal, r = NSRect(x: z.minX, y: alto - z.maxY, width: z.width, height: z.height), v = s.visibleFrame
        if case .zona = objetivo {
            let a = PanelFlotante(r.insetBy(dx: -4, dy: -4), nivel: .statusBar); a.ignoresMouseEvents = true
            a.contentView = NSHostingView(rootView: RoundedRectangle(cornerRadius: 5).strokeBorder(Color.grabando, lineWidth: 3)); a.mostrar(); marco = a
        }
        let h = NSHostingView(rootView: MandoVideo(m: m, op: op, pausa: { [weak self] in self?.alternarPausa() }, terminar: { [weak self] in self?.terminar() }, descartar: { [weak self] in self?.descartar() })), t = CGSize(width: 370, height: 66)
        var y = r.minY - t.height - 4; if y < v.minY { y = max(r.minY, v.minY) + 12 }
        let b = PanelFlotante(NSRect(x: min(max(r.midX - t.width / 2, v.minX + 8), v.maxX - t.width - 8), y: y, width: t.width, height: t.height), nivel: .statusBar)
        b.contentView = h; b.isMovableByWindowBackground = true; b.mostrar(); mando = b
        if let c = camara, let e = escena {
            let l = (min(z.width, z.height) * Burbuja.parte).rounded(), q = PanelFlotante(NSRect(x: r.maxX - l - 16, y: r.minY + 16, width: l, height: l), nivel: .statusBar)
            q.isMovableByWindowBackground = true; q.hasShadow = true; q.contentView = Burbuja(c.capa(), lado: l); burbuja = q; colocarBurbuja(e, r)
            NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: q, queue: .main) { [weak self, weak e] _ in MainActor.assumeIsolated { if let e { self?.colocarBurbuja(e, r) } } }
            q.mostrar()
        }
    }
    private func colocarBurbuja(_ e: Escena, _ r: NSRect) {
        guard let f = burbuja?.frame, r.width > 0, r.height > 0 else { return }
        e.moverCamara(centro: CGPoint(x: (f.midX - r.minX) / r.width, y: 1 - (f.midY - r.minY) / r.height), lado: f.width / min(r.width, r.height))
    }
}

/// Vista previa redonda de la cámara. Se arrastra a donde se quiera y el vídeo la sigue.
final class Burbuja: NSView {
    static let parte: CGFloat = 0.26
    init(_ c: CALayer, lado: CGFloat) {
        super.init(frame: CGRect(x: 0, y: 0, width: lado, height: lado)); wantsLayer = true
        layer?.cornerRadius = lado / 2; layer?.masksToBounds = true; layer?.borderWidth = 3; layer?.borderColor = CGColor(gray: 1, alpha: 0.95)
        c.frame = bounds; layer?.addSublayer(c); setAccessibilityLabel("Cámara. Arrastra para moverla."); setAccessibilityRole(.image)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var mouseDownCanMoveWindow: Bool { true }
}

extension Color { static let grabando = Color(nsColor: NSColor(hex: 0xF0453A)) }

struct MandoVideo: View {
    @ObservedObject var m: SesionVideo.Modelo
    let op: OpcionesVideo
    var pausa: () -> Void = {}, terminar: () -> Void = {}, descartar: () -> Void = {}
    var body: some View {
        HStack(spacing: 8) {
            if m.guardando {
                Image(systemName: "square.and.arrow.down").font(.system(size: 14, weight: .bold)).foregroundStyle(Color.acento).frame(width: 18)
                Text("Guardando el vídeo…").letra(13).foregroundStyle(Color.tinta).frame(maxWidth: .infinity, alignment: .leading)
            } else if m.dudando {
                Text("¿Descartar la grabación?").letra(12.5).foregroundStyle(Color.tinta).frame(maxWidth: .infinity, alignment: .leading)
                Pildora(titulo: "No") { m.dudando = false }; Pildora(titulo: "Descartar", simbolo: "trash", accion: descartar)
            } else {
                Image(systemName: m.pausada ? "pause.fill" : "circle.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(m.pausada ? Color.orange : .grabando).frame(width: 18)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: m.tiempo).font(.system(size: 16, weight: .semibold, design: .rounded).monospacedDigit()).foregroundStyle(Color.tinta)
                    Text(m.pausada ? "En pausa" : "Grabando").font(.system(size: 10.5)).foregroundStyle(Color.suave)
                }.accessibilityElement(children: .combine)
                HStack(spacing: 5) {
                    if op.sonido { senal("speaker.wave.2.fill", "Con el sonido del Mac") }; if op.microfono { senal("mic.fill", "Con micrófono") }; if op.camara { senal("web.camera.fill", "Con cámara") }; if op.teclas { senal("keyboard.fill", "Enseña los atajos") }
                }.frame(maxWidth: .infinity, alignment: .leading)
                Icono(simbolo: "trash", ayuda: "Descartar", tam: 12) { m.dudando = true }
                Icono(simbolo: m.pausada ? "play.fill" : "pause.fill", ayuda: m.pausada ? "Seguir" : "Pausar", tam: 13, accion: pausa)
                Pildora(titulo: "Terminar", simbolo: "stop.fill", principal: true, accion: terminar)
            }
        }.padding(.horizontal, 12).frame(height: 50).cristal(Capsule()).padding(8).animation(Movimiento.resorte, value: m.dudando)
    }
    private func senal(_ s: String, _ a: String) -> some View { Image(systemName: s).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Color.suave).help(a).accessibilityLabel(a) }
}
