import AppKit
import AVFoundation
import Nucleo
import SwiftUI

func reloj(_ s: Double, decimas: Bool = false) -> String {
    let d = Int((s * 10).rounded(.down)), t = d / 10
    let b = t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    return decimas ? b + ",\(d % 10)" : b
}

enum FormatoVideo: String, CaseIterable { case mp4, gif
    var titulo: String { rawValue.uppercased() }
}

@MainActor
final class ModeloRecorte: ObservableObject {
    static let maximoGif = 60.0
    let c: Captura, url: URL, duracion: Double
    @Published private(set) var de = 0.0
    @Published private(set) var a: Double
    @Published private(set) var t = 0.0
    @Published private(set) var sonando = false
    @Published var tira: [CGImage] = []
    @Published var formato = FormatoVideo.mp4
    /// De 0 a 1 mientras se crea el archivo.
    @Published private(set) var progreso: Double?
    @Published var nota: String?
    /// En las imágenes de demostración no hay reproductor.
    @Published var cuadro: CGImage?
    let reproductor: AVPlayer
    private var vigia: Any?, trabajo: Task<Void, Never>?

    init?(_ c: Captura) {
        guard let u = c.video, c.duracion > 0 else { return nil }
        self.c = c; url = u; duracion = c.duracion; a = c.duracion; reproductor = AVPlayer(url: u); reproductor.actionAtItemEnd = .pause
        if Entorno.captura { reproductor.isMuted = true }
        vigia = reproductor.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] x in MainActor.assumeIsolated {
            guard let self, self.sonando else { return }
            self.t = min(x.seconds, self.a); if x.seconds >= self.a - 0.02 { self.pausar(); self.ir(self.de) }
        } }
        Task.detached(priority: .userInitiated) { [weak self, duracion = c.duracion] in
            for n in 0..<12 { guard let i = Video.cartel(u, en: (Double(n) + 0.5) / 12 * duracion, lado: 240) else { continue }; guard let self else { return }; await MainActor.run { self.tira.append(i) } }
        }
    }
    var recortado: Bool { de > 0.001 || a < duracion - 0.001 }
    var rango: ClosedRange<Double>? { recortado ? de...a : nil }
    var gifLargo: Bool { a - de > Self.maximoGif }
    private var minimo: Double { min(0.2, duracion) }

    func ponerInicio(_ x: Double) { pausar(); de = min(max(0, x), a - minimo); ir(de) }
    func ponerFin(_ x: Double) { pausar(); a = max(min(duracion, x), de + minimo); ir(max(de, a - 0.03)) }
    func ir(_ x: Double) { t = min(max(de, x), a); reproductor.seek(to: CMTime(seconds: t, preferredTimescale: 90_000), toleranceBefore: .zero, toleranceAfter: .zero) }
    func alternar() { if sonando { pausar() } else { if t >= a - 0.05 { ir(de) }; sonando = true; reproductor.play() } }
    func pausar() { if sonando { sonando = false; reproductor.pause() } }

    /// Crea el archivo pedido en `carpeta`. Entero y en MP4 es una copia; lo demás se hace de nuevo.
    func exportar(a carpeta: URL, _ fin: @escaping (URL) -> Void) {
        guard trabajo == nil else { return }
        if formato == .gif, gifLargo { nota = "Para un GIF, recorta a 1 minuto o menos."; return }
        pausar(); progreso = 0; nota = nil
        let u = url, r = rango, f = formato, codec = Ajustes.yo.vCodec, n = Exportar.nombreVideo(c.fecha) + (recortado ? " recortada" : "")
        trabajo = Task {
            defer { progreso = nil; trabajo = nil }
            let p = Entorno.paso.appendingPathComponent(UUID().uuidString).appendingPathExtension(f.rawValue)
            let avisar: (Double) -> Void = { x in DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { if let self, let y = self.progreso, x - y > 0.01 { self.progreso = x } } } }
            do {
                try FileManager.default.createDirectory(at: Entorno.paso, withIntermediateDirectories: true)
                if f == .mp4, r == nil { let d = try await Task.detached { try Exportar.copiar(u, a: carpeta, nombre: n, ext: "mp4") }.value; fin(d); return }
                if f == .mp4 { try await Video.mp4(u, rango: r, codec: codec, a: p, progreso: avisar) } else { try await Video.gif(u, rango: r, a: p, progreso: avisar) }
                // Se hace aparte y se lleva al final: nunca queda un archivo a medias en la carpeta.
                let d = try await Task.detached { () -> URL in let d = try Exportar.copiar(p, a: carpeta, nombre: n, ext: f.rawValue); try? FileManager.default.removeItem(at: p); return d }.value
                fin(d)
            } catch is CancellationError { try? FileManager.default.removeItem(at: p) }
            catch { try? FileManager.default.removeItem(at: p); nota = Task.isCancelled ? nil : "No se pudo crear el archivo. \(error.localizedDescription)" }
        }
    }
    func cancelar() { trabajo?.cancel() }
    func cerrar() { cancelar(); pausar(); if let v = vigia { reproductor.removeTimeObserver(v) }; vigia = nil; reproductor.replaceCurrentItem(with: nil) }
}

private struct Reproductor: NSViewRepresentable {
    let r: AVPlayer
    final class Vista: NSView {
        let capa = AVPlayerLayer()
        override init(frame f: NSRect) { super.init(frame: f); wantsLayer = true; capa.videoGravity = .resizeAspect; capa.actions = Etiqueta.quietas; layer?.addSublayer(capa) }
        required init?(coder: NSCoder) { fatalError() }
        override func layout() { super.layout(); CATransaction.begin(); CATransaction.setDisableActions(true); capa.frame = bounds; CATransaction.commit() }
    }
    func makeNSView(context: Context) -> Vista { let v = Vista(); v.capa.player = r; return v }
    func updateNSView(_ v: Vista, context: Context) {}
}

struct VistaRecorte: View {
    @ObservedObject var m: ModeloRecorte
    var guardar: () -> Void = {}, copiar: () -> Void = {}, compartir: () -> Void = {}
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                HuecoBotones()
                Text("Grabación").letra(17, .bold).foregroundStyle(Color.tinta); Spacer(minLength: 8)
                Pildora(titulo: "Copiar", simbolo: "doc.on.doc", accion: copiar)
                Pildora(titulo: "Compartir", simbolo: "square.and.arrow.up", accion: compartir)
                Opciones(opciones: FormatoVideo.allCases.map { ($0, $0.titulo) }, valor: $m.formato)
                Pildora(titulo: "Guardar", simbolo: "arrow.down.to.line", principal: true, accion: guardar)
            }.frame(height: 34).disabled(m.progreso != nil).opacity(m.progreso == nil ? 1 : 0.5)
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(nsColor: Tema.tarjeta))
                Group { if let i = m.cuadro { Image(decorative: i, scale: 2).resizable().aspectRatio(contentMode: .fit) } else { Reproductor(r: m.reproductor) } }.padding(10)
            }
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color(nsColor: Tema.linea)).allowsHitTesting(false))
            .contentShape(Rectangle()).onTapGesture { m.alternar() }
            HStack(spacing: 12) {
                Icono(simbolo: m.sonando ? "pause.fill" : "play.fill", ayuda: m.sonando ? "Pausar (Espacio)" : "Reproducir (Espacio)", activo: true, tam: 15, accion: m.alternar).keyboardShortcut(.space, modifiers: [])
                TiraTiempo(m: m).frame(height: 54)
            }
            HStack(spacing: 10) {
                if let p = m.progreso {
                    Text(m.formato == .gif ? "Creando el GIF…" : "Creando el vídeo…").letra(12).foregroundStyle(Color.tinta)
                    Capsule().fill(Color.relleno).frame(height: 5).overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(Color.acento).frame(width: max(5, g.size.width * p)) } }.accessibilityLabel("Progreso").accessibilityValue("\(Int(p * 100)) %")
                    Pildora(titulo: "Cancelar", accion: m.cancelar)
                } else {
                    Text(verbatim: "\(reloj(m.t, decimas: true)) / \(reloj(m.a - m.de, decimas: true))").font(.system(size: 12).monospacedDigit()).foregroundStyle(Color.suave)
                    if let n = m.nota ?? (m.formato == .gif && m.gifLargo ? "Para un GIF, recorta a 1 minuto o menos." : m.recortado ? "Lo recortado no queda en el archivo nuevo. El original sigue en el historial." : nil) { Text(n).font(.system(size: 12)).foregroundStyle(m.nota == nil ? Color.suave : .orange).lineLimit(1) }
                    Spacer(minLength: 4)
                    if m.recortado { Pildora(titulo: "Quitar el recorte") { m.ponerInicio(0); m.ponerFin(m.duracion); m.ir(0) } }
                    Text(verbatim: "\(m.c.imagen.width) × \(m.c.imagen.height) px").font(.system(size: 12).monospacedDigit()).foregroundStyle(Color.suave)
                }
            }.frame(height: 32).padding(.horizontal, 4)
        }.padding(12).background(FondoVentana()).ignoresSafeArea()
    }
}

/// Tira con fotogramas y dos tiradores para elegir el inicio y el final.
private struct TiraTiempo: View {
    @ObservedObject var m: ModeloRecorte
    private static let asa: CGFloat = 14
    var body: some View {
        GeometryReader { g in
            let w = g.size.width - 2 * Self.asa, x = { (s: Double) in Self.asa + w * s / m.duracion }, s = { (p: CGFloat) in Double((p - Self.asa) / max(w, 1)) * m.duracion }
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) { ForEach(m.tira.indices, id: \.self) { i in Color.clear.overlay { Image(decorative: m.tira[i], scale: 2).resizable().aspectRatio(contentMode: .fill) }.clipped() } }
                    .frame(width: w, height: g.size.height).background(Color.relleno).clipShape(RoundedRectangle(cornerRadius: 6)).offset(x: Self.asa)
                Color.black.opacity(0.55).frame(width: max(0, x(m.de) - Self.asa)).offset(x: Self.asa); Color.black.opacity(0.55).frame(width: max(0, x(m.duracion) - x(m.a))).offset(x: x(m.a))
                RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.acento, lineWidth: 3).frame(width: x(m.a) - x(m.de) + 2 * Self.asa).offset(x: x(m.de) - Self.asa)
                Capsule().fill(.white).frame(width: 3, height: g.size.height + 6).shadow(color: .black.opacity(0.5), radius: 2).offset(x: x(m.t) - 1.5, y: -3).allowsHitTesting(false)
                asa("Inicio", m.de, g) { m.ponerInicio($0) }.offset(x: x(m.de) - Self.asa)
                asa("Final", m.a, g) { m.ponerFin($0) }.offset(x: x(m.a))
            }
            .contentShape(Rectangle()).coordinateSpace(name: "tira")
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("tira")).onChanged { m.pausar(); m.ir(s($0.location.x)) })
        }
    }
    private func asa(_ n: String, _ v: Double, _ g: GeometryProxy, _ f: @escaping (Double) -> Void) -> some View {
        let w = g.size.width - 2 * Self.asa
        return UnevenRoundedRectangle(topLeadingRadius: n == "Inicio" ? 9 : 0, bottomLeadingRadius: n == "Inicio" ? 9 : 0, bottomTrailingRadius: n == "Inicio" ? 0 : 9, topTrailingRadius: n == "Inicio" ? 0 : 9).fill(Color.acento).frame(width: Self.asa, height: g.size.height)
            .overlay { Capsule().fill(Color.sobreAcento).frame(width: 3, height: 18) }.contentShape(Rectangle().inset(by: -5))
            .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("tira")).onChanged { f(Double(($0.location.x - (n == "Inicio" ? Self.asa / 2 : Self.asa * 1.5)) / max(w, 1)) * m.duracion) })
            .accessibilityElement().accessibilityLabel(n).accessibilityValue(reloj(v, decimas: true)).accessibilityAdjustableAction { f(v + ($0 == .increment ? 0.1 : -0.1)) }
    }
}

@MainActor
final class VentanaVideo: NSObject, NSWindowDelegate {
    private(set) static var abiertas: [VentanaVideo] = []
    let m: ModeloRecorte, ventana: NSWindow

    @discardableResult
    static func abrir(_ c: Captura) -> VentanaVideo? {
        if let v = abiertas.first(where: { $0.m.url == c.video }) { v.ventana.makeKeyAndOrderFront(nil); return v }
        guard let u = c.video, FileManager.default.fileExists(atPath: u.path), let m = ModeloRecorte(c) else { Aviso.mostrar("No se encuentra ese vídeo", "exclamationmark.circle.fill"); return nil }
        let v = VentanaVideo(m); abiertas.append(v); protegerVisibles()
        if !Entorno.captura { App.traer(v.ventana) }
        return v
    }
    private init(_ m: ModeloRecorte) {
        self.m = m; ventana = ventanaDeCristal("Grabación", CGSize(width: 960, height: 720), minimo: CGSize(width: 700, height: 460)); ventana.setFrame(marcoGrande(Self.abiertas.count), display: false); super.init()
        let h = Alojada(rootView: VistaRecorte(m: m, guardar: { [weak self] in self?.guardar(nil) }, copiar: { [weak self] in self?.copiar(nil) }, compartir: { [weak self] in self?.compartir() })); h.sizingOptions = []
        ventana.contentView = h; ventana.delegate = self
    }
    // Mismos nombres que en el editor: el menú Archivo sirve para los dos.
    @objc func guardar(_ s: Any?) { m.exportar(a: Ajustes.yo.carpeta) { Aviso.mostrar("Guardada como «\($0.lastPathComponent)»") } }
    @objc func copiar(_ s: Any?) { paso { Entorno.portapapeles.poner(archivo: $0); Aviso.mostrar("Vídeo copiado") } }
    private func compartir() { paso { [weak self] u in guard !Entorno.demo, let v = self?.ventana.contentView else { return }; NSSharingServicePicker(items: [u]).show(relativeTo: CGRect(x: v.bounds.maxX - 330, y: v.isFlipped ? 46 : v.bounds.maxY - 46, width: 1, height: 1), of: v, preferredEdge: .minY) } }
    private func paso(_ f: @escaping (URL) -> Void) { if m.formato == .mp4, !m.recortado { f(m.url) } else { m.exportar(a: Entorno.paso.appendingPathComponent("vídeos"), f) } }
    func window(_ w: NSWindow, willUseFullScreenPresentationOptions o: NSApplication.PresentationOptions) -> NSApplication.PresentationOptions { completaSinBarra }
    func windowWillClose(_ n: Notification) { m.cerrar(); ventana.contentView = nil; Self.abiertas.removeAll { $0 === self }; protegerVisibles(); App.revisarDock() }
}
