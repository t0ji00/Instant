import AppKit
import Nucleo
import SwiftUI

/// Miniaturas en la esquina tras capturar. Se apartan solas salvo que el ratón esté encima.
@MainActor
final class Miniaturas {
    static let yo = Miniaturas()
    static let tamano = CGSize(width: 292, height: 224)
    private(set) var lista: [(Captura, PanelFlotante)] = []
    private var cierres: [UUID: DispatchWorkItem] = [:]

    func anadir(_ c: Captura) {
        if lista.count >= 4, let v = lista.first(where: { $0.0.ficha != nil || $0.0.video != nil }) { quitar(v.0) }
        let p = PanelFlotante(CGRect(origin: .zero, size: Self.tamano), nivel: .statusBar)
        p.contentView = NSHostingView(rootView: VistaMiniatura(c: c, acciones: acciones(c), encima: { [weak self] e in e ? self?.cierres[c.id]?.cancel() : self?.programar(c) }))
        lista.append((c, p)); colocar(); p.mostrar(); programar(c)
    }
    func acciones(_ c: Captura) -> AccionesMiniatura {
        AccionesMiniatura(
            copiar: { [weak self] in if let v = c.video { Entorno.portapapeles.poner(archivo: v); Aviso.mostrar("Copiado") } else { Entorno.portapapeles.poner(c.imagen, escala: c.escala, oculto: c.privada); Aviso.mostrar("Copiada") }; self?.quitar(c) },
            guardar: { [weak self] in Coordinador.guardar(c) { Aviso.mostrar("Guardada como «\($0.lastPathComponent)»"); self?.quitar(c) } },
            editar: { [weak self] in self?.quitar(c); if c.video == nil { VentanaEditor.abrir(c) } else { VentanaVideo.abrir(c) } },
            fijar: { [weak self] in self?.quitar(c); Fijadas.fijar(c) },
            compartir: { [weak self] v in guard let u = c.paraArrastrar(), !Entorno.demo else { return }; self?.cierres[c.id]?.cancel(); NSSharingServicePicker(items: [u]).show(relativeTo: v.bounds, of: v, preferredEdge: .maxY) },
            borrar: { [weak self] in
                self?.quitar(c)
                if let f = c.ficha { borrarConAviso(f); return }
                // Un vídeo sin historial ya está en la carpeta: se lleva a la Papelera, no se borra.
                if let v = c.video {
                    do {
                        let u = try Entorno.papelera.tirar(v)
                        Aviso.mostrar("Vídeo en la Papelera", "trash", accion: u.map { u in ("Deshacer", { do { try FileManager.default.moveItem(at: u, to: v); Aviso.mostrar("Vídeo recuperado") } catch { Aviso.mostrar("No se pudo recuperar. Sigue en la Papelera.", "exclamationmark.circle.fill") } }) })
                    } catch { Aviso.mostrar("No se pudo borrar: \(error.localizedDescription)", "exclamationmark.circle.fill") }
                    return
                }
                // Todavía se está guardando: se borra en cuanto acabe. Si no, volvería a salir en el historial.
                if c.archivando { c.alArchivar = { borrarConAviso($0) }; return }
                Aviso.mostrar("Captura descartada", "trash", accion: ("Deshacer", { Miniaturas.yo.anadir(c) }))
            },
            cerrar: { [weak self] in self?.quitar(c) })
    }
    private func programar(_ c: Captura) {
        cierres[c.id]?.cancel()
        // Sin historial es la única copia: espera a que se decida.
        guard Ajustes.yo.historial || c.video != nil, !Entorno.captura else { return }
        let w = DispatchWorkItem { [weak self] in if c.ficha != nil || c.video != nil { self?.quitar(c) } }
        cierres[c.id] = w; DispatchQueue.main.asyncAfter(deadline: .now() + 7, execute: w)
    }
    func quitar(_ c: Captura) {
        cierres.removeValue(forKey: c.id)?.cancel()
        guard let i = lista.firstIndex(where: { $0.0.id == c.id }) else { return }
        let p = lista.remove(at: i).1
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; $0.timingFunction = .init(name: .easeIn); p.animator().alphaValue = 0; if !Movimiento.reducido { p.animator().setFrameOrigin(CGPoint(x: p.frame.minX - 40, y: p.frame.minY)) } }) { p.orderOut(nil); p.contentView = nil }
        colocar()
    }
    private func colocar() {
        let z = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        for (i, x) in lista.reversed().enumerated() {
            let o = CGPoint(x: z.minX, y: z.minY + CGFloat(i) * (Self.tamano.height - 38))
            if x.1.isVisible, !Movimiento.reducido { NSAnimationContext.runAnimationGroup { $0.duration = 0.3; $0.timingFunction = .init(controlPoints: 0.2, 1.2, 0.4, 1); x.1.animator().setFrameOrigin(o) } } else { x.1.setFrameOrigin(o) }
        }
    }
}

func borrarConAviso(_ f: Ficha) {
    let h = Entorno.historial, que = f.esVideo ? "Vídeo" : "Captura"
    do {
        let (f, u) = try h.borrar(f)
        Aviso.mostrar("\(que) en la Papelera", "trash", accion: u.map { u in ("Deshacer", {
            do { try h.recuperar(f, desde: u); Aviso.mostrar(f.esVideo ? "Vídeo recuperado" : "Captura recuperada") } catch { Aviso.mostrar("No se pudo recuperar. Sigue en la Papelera.", "exclamationmark.circle.fill") }
        }) })
    } catch { Aviso.mostrar("No se pudo borrar: \(error.localizedDescription)", "exclamationmark.circle.fill") }
}
/// Rojo y aparte, para no confundirlo con cerrar.
struct BotonPapelera: View {
    let accion: () -> Void
    var body: some View {
        Button(action: accion) { Image(systemName: "trash.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(.white).frame(width: 34, height: 28).background(Capsule().fill(Color(nsColor: NSColor(hex: 0xD93636)))).contentShape(Capsule()) }.buttonStyle(Hundir()).help("Llevar a la Papelera").accessibilityLabel("Llevar a la Papelera")
    }
}

struct AccionesMiniatura {
    var copiar: () -> Void = {}, guardar: () -> Void = {}, editar: () -> Void = {}, fijar: () -> Void = {}
    var compartir: (NSView) -> Void = { _ in }
    var borrar: () -> Void = {}, cerrar: () -> Void = {}
}

struct VistaMiniatura: View {
    let c: Captura
    let acciones: AccionesMiniatura
    var encima: (Bool) -> Void = { _ in }
    @Local var dentro = false
    @Local private var visible = Entorno.captura
    @Local private var ancla = NSView()
    private let forma = RoundedRectangle(cornerRadius: 20, style: .continuous)
    private let mini: CGImage
    init(c: Captura, acciones: AccionesMiniatura, encima: @escaping (Bool) -> Void = { _ in }, dentro: Bool = false) {
        self.c = c; self.acciones = acciones; self.encima = encima; _dentro = Local(wrappedValue: dentro)
        let i = c.imagen
        mini = Imagen.reducir(CGFloat(i.height) > CGFloat(i.width) * 1.5 ? i.cropping(to: CGRect(x: 0, y: 0, width: i.width, height: Int(CGFloat(i.width) * 0.75))) ?? i : i, lado: 560)
    }
    var body: some View {
        ZStack {
            Image(decorative: mini, scale: 2).resizable().aspectRatio(contentMode: .fill).frame(width: 232, height: 164, alignment: .top).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            if c.video != nil, !dentro { Duracion(s: c.duracion).frame(width: 232, height: 164, alignment: .bottomTrailing) }
            if c.privada, !dentro { SinGuardar().frame(width: 232, height: 164, alignment: .bottomLeading) }
            if dentro {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.black.opacity(0.5)).frame(width: 232, height: 164)
                VStack(spacing: 10) {
                    HStack { redondo("xmark", c.archivando || c.ficha != nil ? "Cerrar. La captura sigue en el historial" : "Cerrar. No queda ninguna copia", acciones.cerrar); Spacer(); redondo("square.and.arrow.up", "Compartir") { acciones.compartir(ancla) }.background(Ancla(v: ancla)) }
                    Spacer(minLength: 0)
                    HStack(spacing: 8) { grande("Copiar", acciones.copiar); grande("Guardar", acciones.guardar) }
                    Spacer(minLength: 0)
                    HStack { redondo(c.video == nil ? "pencil" : "scissors", c.video == nil ? "Editar" : "Recortar", acciones.editar); if c.video == nil { redondo("pin.fill", "Fijar encima de las ventanas", acciones.fijar) }; Spacer(); BotonPapelera(accion: acciones.borrar) }
                }.padding(10).frame(width: 232, height: 164).environment(\.colorScheme, .dark).transition(.opacity)
            }
        }
        .padding(6).cristal(forma).shadow(color: .black.opacity(0.3), radius: 9, y: 3)
        .frame(width: Miniaturas.tamano.width, height: Miniaturas.tamano.height)
        .offset(x: visible || Movimiento.reducido ? 0 : -260).opacity(visible ? 1 : 0)
        .contentShape(Rectangle())
        .onHover { h in withAnimation(Movimiento.resorte) { dentro = h }; encima(h) }
        .onTapGesture(count: 2, perform: acciones.editar)
        .onDrag { c.paraArrastrar().flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider() }
        .onAppear { withAnimation(Movimiento.suave) { visible = true } }
        .accessibilityElement(children: .contain).accessibilityLabel(c.video == nil ? "Captura nueva" : "Grabación nueva")
        .accessibilityAction(named: "Copiar", acciones.copiar).accessibilityAction(named: "Editar", acciones.editar).accessibilityAction(named: "Guardar", acciones.guardar)
    }
    private func redondo(_ s: String, _ a: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: s).font(.system(size: 12, weight: .bold)).foregroundStyle(.white).frame(width: 28, height: 28).background(Circle().fill(.white.opacity(0.22))).contentShape(Circle()) }.buttonStyle(Hundir()).help(a).accessibilityLabel(a)
    }
    private func grande(_ s: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Text(s).letra(12.5).foregroundStyle(Color(nsColor: NSColor(hex: 0x15161C))).frame(width: 78, height: 30).background(Capsule().fill(.white.opacity(0.94))).contentShape(Capsule()) }.buttonStyle(Hundir())
    }
}
struct SinGuardar: View {
    var body: some View {
        HStack(spacing: 4) { Image(systemName: "eye.slash.fill").font(.system(size: 9, weight: .bold)); Text("Sin guardar").font(.system(size: 11, weight: .semibold)) }
            .foregroundStyle(.white).padding(.horizontal, 8).frame(height: 20).background(Capsule().fill(.black.opacity(0.65))).padding(7).accessibilityElement(children: .combine)
    }
}
/// Las que están fijadas o abiertas no caducan.
func protegerVisibles() {
    guard Entorno.historialListo else { return }
    // Un vídeo terminado crea su captura en segundo plano.
    guard Thread.isMainThread else { DispatchQueue.main.async(execute: protegerVisibles); return }
    MainActor.assumeIsolated {
        var v: [Captura] = Fijadas.abiertas.compactMap { ($0.contentView as? Fijadas.VistaFijada)?.c }
        v += VentanaEditor.abiertas.map(\.m.captura)
        Entorno.historial.proteger(Set(v.compactMap { $0.ficha?.archivo } + VentanaVideo.abiertas.map(\.m.url.lastPathComponent)))
    }
}
/// Etiqueta con lo que dura un vídeo.
struct Duracion: View {
    let s: Double
    var body: some View {
        HStack(spacing: 4) { Image(systemName: "play.fill").font(.system(size: 8, weight: .bold)); Text(verbatim: reloj(s)).font(.system(size: 11, weight: .semibold).monospacedDigit()) }
            .foregroundStyle(.white).padding(.horizontal, 8).frame(height: 20).background(Capsule().fill(.black.opacity(0.65))).padding(7).accessibilityElement(children: .combine).accessibilityLabel("Vídeo de \(reloj(s))")
    }
}
private struct Ancla: NSViewRepresentable { let v: NSView; func makeNSView(context: Context) -> NSView { v }; func updateNSView(_ v: NSView, context: Context) {} }

/// Capturas fijadas encima de las demás ventanas. Se mueven arrastrando, cambian de tamaño con la rueda y se cierran con doble clic.
final class Fijadas {
    private(set) static var abiertas: [PanelFlotante] = []
    static func fijar(_ c: Captura) {
        let z = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        var t = CGSize(width: CGFloat(c.imagen.width) / c.escala, height: CGFloat(c.imagen.height) / c.escala)
        let q = min(1, z.width * 0.5 / t.width, z.height * 0.6 / t.height); t = CGSize(width: t.width * q, height: t.height * q)
        let p = PanelFlotante(CGRect(x: z.midX - t.width / 2, y: z.midY - t.height / 2, width: t.width, height: t.height))
        p.title = "Captura fijada"; p.hasShadow = true; p.isMovableByWindowBackground = true
        let v = VistaFijada(c, p); p.contentView = v; abiertas.append(p); p.mostrar(); protegerVisibles()
    }
    static func cerrar(_ p: PanelFlotante) { p.orderOut(nil); p.contentView = nil; abiertas.removeAll { $0 === p }; protegerVisibles() }

    final class VistaFijada: NSView {
        let c: Captura; weak var panel: PanelFlotante?
        init(_ c: Captura, _ p: PanelFlotante) {
            self.c = c; panel = p; super.init(frame: CGRect(origin: .zero, size: p.frame.size))
            wantsLayer = true; layer?.contents = c.imagen; layer?.contentsGravity = .resize; layer?.cornerRadius = 10; layer?.masksToBounds = true; layer?.borderWidth = 1; layer?.borderColor = CGColor(gray: 1, alpha: 0.35)
            setAccessibilityLabel("Captura fijada"); setAccessibilityRole(.image)
            let m = NSMenu()
            for (t, s) in [("Copiar", #selector(copiar)), ("Editar", #selector(editar)), ("Tamaño real", #selector(real)), ("Más transparente", #selector(transparente)), ("Opaca", #selector(opaca)), ("Cerrar", #selector(cerrar))] { m.addItem(withTitle: t, action: s, keyEquivalent: "").target = self }
            menu = m
        }
        required init?(coder: NSCoder) { fatalError() }
        override var mouseDownCanMoveWindow: Bool { true }
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
        override func mouseUp(with e: NSEvent) { if e.clickCount == 2 { cerrar() } }
        override func scrollWheel(with e: NSEvent) { escalar(1 + e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.004 : 0.05)) }
        override func magnify(with e: NSEvent) { escalar(1 + e.magnification) }
        func escalar(_ k: CGFloat) {
            guard let p = panel else { return }
            let w = min(max(p.frame.width * k, 60), 4000), h = w * CGFloat(c.imagen.height) / CGFloat(c.imagen.width)
            p.setFrame(CGRect(x: p.frame.midX - w / 2, y: p.frame.midY - h / 2, width: w, height: h), display: true)
        }
        @objc func copiar() { Entorno.portapapeles.poner(c.imagen, escala: c.escala, oculto: c.privada); Aviso.mostrar("Imagen copiada") }
        @objc func editar() { cerrar(); VentanaEditor.abrir(c) }
        @objc func real() { if let p = panel { escalar(CGFloat(c.imagen.width) / c.escala / p.frame.width) } }
        @objc func transparente() { panel?.alphaValue = max(0.3, (panel?.alphaValue ?? 1) - 0.2) }
        @objc func opaca() { panel?.alphaValue = 1 }
        @objc func cerrar() { panel.map(Fijadas.cerrar) }
    }
}
