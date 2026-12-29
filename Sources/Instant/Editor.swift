import AppKit
import Nucleo
import SwiftUI
import UniformTypeIdentifiers

struct VistaEditor: View {
    @ObservedObject var m: ModeloEditor
    @ObservedObject private var aj = Ajustes.yo
    var acciones = AccionesEditor()
    private static let grupos: [[Herramienta]] = [[.mover, .recortar], [.flecha, .linea, .rectangulo, .elipse], [.lapiz, .resaltador, .texto, .paso], [.desenfocar, .pixelar, .tapar], [.foco, .lupa, .imagen]]

    var body: some View {
        VStack(spacing: 10) {
            cabecera
            HStack(spacing: 10) {
                herramientas
                VistaLienzo(m: m).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(nsColor: Tema.tarjeta)))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color(nsColor: Tema.linea)).allowsHitTesting(false))
                    .overlay(alignment: .bottom) { if let n = m.nota { nota(n) } }
                if m.verFondo { PanelFondo(m: m).transition(Movimiento.reducido ? .opacity : .move(edge: .trailing).combined(with: .opacity)) }
            }
            pie
        }
        .padding(12).background(FondoVentana()).animation(Movimiento.suave, value: m.verFondo).animation(Movimiento.resorte, value: m.nota)
        .ignoresSafeArea()
    }

    private var cabecera: some View {
        HStack(spacing: 8) {
            HuecoBotones()
            HStack(spacing: 1) {
                Icono(simbolo: "arrow.uturn.backward", ayuda: "Deshacer (⌘Z)", accion: m.deshacer).disabled(!m.pila.puedeDeshacer)
                Icono(simbolo: "arrow.uturn.forward", ayuda: "Rehacer (⇧⌘Z)", accion: m.rehacer).disabled(!m.pila.puedeRehacer)
            }.padding(2).background(Capsule().fill(Color.relleno))
            Pildora(titulo: m.buscando ? "Buscando…" : "Tapar datos personales", simbolo: "eye.slash", accion: m.taparDatos).disabled(m.buscando)
            Spacer(minLength: 8)
            Pildora(titulo: "Fondo", simbolo: "paintpalette", principal: m.verFondo) { m.verFondo.toggle(); if m.verFondo, m.doc.fondo.degradado == nil { m.cambiar { $0.fondo.degradado = Degradado.todos[0] } } }
            Pildora(titulo: "Copiar", simbolo: "doc.on.doc", accion: acciones.copiar)
            Pildora(titulo: "Compartir", simbolo: "square.and.arrow.up", accion: acciones.compartir)
            Opciones(opciones: Formato.allCases.map { ($0, $0.titulo) }, valor: $aj.formato)
            Pildora(titulo: "Guardar", simbolo: "arrow.down.to.line", principal: true, accion: acciones.guardar)
        }.frame(height: 34)
    }

    private var herramientas: some View {
        VStack(spacing: 7) {
            ForEach(Self.grupos.indices, id: \.self) { i in
                if i > 0 { Rectangle().fill(Color(nsColor: Tema.linea)).frame(width: 24, height: 1) }
                VStack(spacing: 2) {
                    ForEach(Self.grupos[i]) { h in
                        Icono(simbolo: h.simbolo, ayuda: h.titulo + (h.tecla.map { " (\(String($0).uppercased()))" } ?? ""), activo: m.herramienta == h, tam: 15) { if h == .imagen { acciones.insertar() } else { m.herramienta = h } }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 9).frame(width: 46)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(nsColor: Tema.tarjeta)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color(nsColor: Tema.linea)))
    }

    private func nota(_ n: ModeloEditor.Nota) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle.fill").foregroundStyle(Color.acento)
            Text(n.texto).letra(12.5).foregroundStyle(Color.tinta).fixedSize(horizontal: false, vertical: true)
            if let b = n.boton { Pildora(titulo: b, principal: true, accion: n.accion) }
            Icono(simbolo: "xmark", ayuda: "Cerrar aviso", tam: 10) { m.nota = nil }
        }.padding(.leading, 14).padding(.trailing, 7).padding(.vertical, 7).cristal(Capsule(), dentro: true).padding(14).transition(.opacity)
    }

    /// Qué se está ajustando: el elemento elegido o la herramienta.
    private var tipo: Herramienta { m.herramienta == .mover ? m.actual?.tipo ?? .mover : m.herramienta }

    private var pie: some View {
        HStack(spacing: 14) {
            if tipo == .recortar {
                Opciones(opciones: Proporcion.todas.map { ($0, $0.nombre) }, valor: $m.proporcionRecorte)
                Pildora(titulo: "Aplicar recorte", simbolo: "checkmark", principal: true) { m.herramienta = .mover }
                if let r = m.recorte?.integral { Text(verbatim: "\(Int(r.width)) × \(Int(r.height)) px").font(.system(size: 12).monospacedDigit()).foregroundStyle(Color.suave) }
            } else {
                if [.flecha, .linea, .rectangulo, .elipse, .lapiz, .resaltador, .texto, .paso, .tapar].contains(tipo) {
                    HStack(spacing: 6) {
                        ForEach(Tema.pinturas, id: \.1) { n, c in
                            Button { m.color = c; m.aplicarEstilo() } label: {
                                Circle().fill(Color(nsColor: NSColor(hex: c))).frame(width: 20, height: 20).overlay(Circle().strokeBorder(Color(nsColor: Tema.linea)))
                                    .padding(3).overlay { if m.color == c { Circle().strokeBorder(Color.acento, lineWidth: 2) } }
                            }.buttonStyle(Hundir()).help(n).accessibilityLabel(n).accessibilityAddTraits(m.color == c ? .isSelected : [])
                        }
                    }
                }
                if [.flecha, .linea, .rectangulo, .elipse, .lapiz, .resaltador].contains(tipo) { control("Grosor") { Barra(nombre: "Grosor", valor: vivo(\.grosor), rango: 2...(30 * m.doc.unidad)) { m.fijar() } } }
                if [.texto, .paso].contains(tipo) { control("Tamaño") { Barra(nombre: "Tamaño", valor: vivo(\.letra), rango: 12...(140 * m.doc.unidad)) { m.fijar() } } }
                if tipo == .lupa { control("Aumento") { Barra(nombre: "Aumento", valor: vivo(\.aumento), rango: 1.25...5) { m.fijar() } } }
                if [.rectangulo, .elipse, .texto].contains(tipo) {
                    Toggle("Relleno", isOn: Binding { m.relleno } set: { m.relleno = $0; m.aplicarEstilo() }).toggleStyle(Interruptor())
                    Text("Relleno").letra(12).foregroundStyle(Color.suave).padding(.leading, -8)
                }
                if tipo.destruye { Text("Al exportar, lo tapado se borra de la imagen.").font(.system(size: 12)).foregroundStyle(Color.suave) }
                if m.elegida != nil {
                    Icono(simbolo: "plus.square.on.square", ayuda: "Duplicar (⌘D)", tam: 13, accion: m.duplicar)
                    Icono(simbolo: "trash", ayuda: "Quitar (⌫)", tam: 13, accion: m.borrar)
                }
            }
            Spacer(minLength: 4)
            let r = Pintor.componer(m.doc).total
            Text(verbatim: "\(Int(r.width)) × \(Int(r.height)) px").font(.system(size: 12).monospacedDigit()).foregroundStyle(Color.suave)
            HStack(spacing: 1) {
                Icono(simbolo: "minus", ayuda: "Alejar (⌘−)", tam: 13) { m.lienzo?.ampliar(0.8) }
                Button { m.lienzo?.abrirMenuZoom() } label: {
                    HStack(spacing: 4) { Text("\(Int((m.zoom * 100).rounded())) %").font(.system(size: 12, weight: .semibold).monospacedDigit()); Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold)) }
                        .foregroundStyle(Color.tinta).frame(width: 66, height: 28).contentShape(Rectangle())
                }.buttonStyle(Plano()).help("Tamaño a la vista").accessibilityLabel("Zoom, \(Int((m.zoom * 100).rounded())) %")
                Icono(simbolo: "plus", ayuda: "Acercar (⌘+)", tam: 13) { m.lienzo?.ampliar(1.25) }
            }.padding(2).background(Capsule().fill(Color.relleno))
        }.frame(height: 32).padding(.horizontal, 4)
    }
    private func control(_ s: String, @ViewBuilder _ v: () -> some View) -> some View { HStack(spacing: 8) { Text(s).letra(12).foregroundStyle(Color.suave); v().frame(width: 130) } }
    /// Cambia el elemento elegido mientras se arrastra la barra, sin llenar el historial de deshacer.
    private func vivo(_ k: ReferenceWritableKeyPath<ModeloEditor, CGFloat>) -> Binding<CGFloat> { Binding { m[keyPath: k] } set: { m[keyPath: k] = $0; m.aplicarEstilo(vivo: true) } }
}

struct AccionesEditor {
    var copiar: () -> Void = {}, guardar: () -> Void = {}, compartir: () -> Void = {}, insertar: () -> Void = {}
}

struct PanelFondo: View {
    @ObservedObject var m: ModeloEditor
    private func b(_ k: WritableKeyPath<FondoCaptura, CGFloat>) -> Binding<CGFloat> {
        Binding { m.doc.fondo[keyPath: k] } set: { v in m.objectWillChange.send(); m.probar { $0.fondo[keyPath: k] = v }; m.lienzo?.pintarTodo() }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Fondo").letra(14, .bold).foregroundStyle(Color.tinta)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                boton(nil)
                ForEach(Degradado.todos) { boton($0) }
            }
            fila("Margen", \.margen, 0...0.25); fila("Esquinas", \.esquinas, 0...1); fila("Sombra", \.sombra, 0...1)
            Text("Proporción").letra(12).foregroundStyle(Color.suave)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(Proporcion.todas, id: \.self) { p in
                    let s = m.doc.fondo.proporcion == p.valor
                    Button { m.cambiar { $0.fondo.proporcion = p.valor } } label: {
                        Text(p.nombre).letra(11.5).foregroundStyle(s ? Color.sobreAcento : .tinta).frame(maxWidth: .infinity).frame(height: 26).background(Capsule().fill(s ? Color.acento : .relleno)).contentShape(Capsule())
                    }.buttonStyle(Hundir()).accessibilityAddTraits(s ? .isSelected : [])
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14).frame(width: 214)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(nsColor: Tema.tarjeta))).overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color(nsColor: Tema.linea)))
    }
    private func boton(_ d: Degradado?) -> some View {
        let s = m.doc.fondo.degradado == d, f = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button { m.cambiar { $0.fondo.degradado = d } } label: {
            ZStack {
                if let d { f.fill(LinearGradient(colors: d.colores.map { Color(nsColor: NSColor(hex: $0)) }, startPoint: .topLeading, endPoint: .bottomTrailing)) }
                else { f.fill(Color.relleno); Image(systemName: "nosign").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.suave) }
            }.frame(height: 36).overlay(f.strokeBorder(Color(nsColor: Tema.linea))).padding(2).overlay { if s { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.acento, lineWidth: 2) } }
        }.buttonStyle(Hundir()).help(d?.nombre ?? "Sin fondo").accessibilityLabel(d?.nombre ?? "Sin fondo").accessibilityAddTraits(s ? .isSelected : [])
    }
    private func fila(_ s: String, _ k: WritableKeyPath<FondoCaptura, CGFloat>, _ r: ClosedRange<CGFloat>) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(s).letra(12).foregroundStyle(Color.suave); Barra(nombre: s, valor: b(k), rango: r) { m.fijar() } }
            .disabled(m.doc.fondo.degradado == nil).opacity(m.doc.fondo.degradado == nil ? 0.4 : 1)
    }
}

/// Ventana normal con el estilo de cristal.
func ventanaDeCristal(_ titulo: String, _ t: CGSize, minimo: CGSize) -> NSWindow {
    let w = VentanaCristal(contentRect: CGRect(origin: .zero, size: t), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
    w.title = titulo; w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.isReleasedWhenClosed = false; w.isOpaque = false; w.backgroundColor = .clear; w.contentMinSize = minimo; w.collectionBehavior.insert(.fullScreenPrimary)
    w.tabbingMode = .disallowed
    // Que macOS no guarde en disco una imagen de la ventana para reabrirla: podría verse una captura.
    w.isRestorable = false
    // Una barra vacía baja los botones de la ventana a la altura de la cabecera.
    let b = NSToolbar(); w.toolbar = b; w.toolbarStyle = .unified
    if Entorno.captura { w.setFrameOrigin(CGPoint(x: -9000, y: -9000)) } else { w.center() }
    return w
}

/// Casi toda la zona visible de la pantalla donde está el ratón, que es donde se acaba de pulsar. Si ya hay otras abiertas, un poco más abajo para que se vean.
func marcoGrande(_ abiertas: Int) -> CGRect {
    let p = NSEvent.mouseLocation, z = NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main
    return marcoGrande(abiertas, en: z?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 860))
}
func marcoGrande(_ abiertas: Int, en z: CGRect) -> CGRect {
    let r = z.insetBy(dx: 14, dy: 12), d = CGFloat(abiertas % 4) * 24
    return CGRect(x: r.minX + d, y: r.minY, width: r.width - d, height: r.height - d)
}
/// A pantalla completa, la barra vacía del sistema se aparta y no tapa la cabecera.
let completaSinBarra: NSApplication.PresentationOptions = [.fullScreen, .autoHideMenuBar, .autoHideDock, .autoHideToolbar]

final class VentanaEditor: NSObject, NSWindowDelegate, NSMenuItemValidation {
    static var abiertas: [VentanaEditor] = []
    let m: ModeloEditor, ventana: NSWindow
    private var cerrarYa = false

    @discardableResult
    static func abrir(_ c: Captura) -> VentanaEditor {
        let e = VentanaEditor(c); abiertas.append(e); protegerVisibles()
        if !Entorno.captura { App.traer(e.ventana) }
        return e
    }
    init(_ c: Captura) {
        m = ModeloEditor(c)
        ventana = ventanaDeCristal("Editor", CGSize(width: 1180, height: 780), minimo: CGSize(width: 980, height: 620))
        ventana.setFrame(marcoGrande(Self.abiertas.count), display: false)
        super.init()
        (ventana as? VentanaCristal)?.atajos = { [weak self] in self?.m.lienzo?.atajo($0) ?? false }
        let h = Alojada(rootView: VistaEditor(m: m, acciones: AccionesEditor(copiar: { [weak self] in self?.copiar(nil) }, guardar: { [weak self] in self?.guardar(nil) }, compartir: { [weak self] in self?.compartir() }, insertar: { [weak self] in self?.insertar() })))
        h.sizingOptions = []
        ventana.contentView = h; ventana.delegate = self
        ventana.initialFirstResponder = m.lienzo
    }
    @objc func deshacer(_ s: Any?) { m.lienzo?.terminarTexto(); m.deshacer() }
    @objc func rehacer(_ s: Any?) { m.lienzo?.terminarTexto(); m.rehacer() }
    @objc func duplicar(_ s: Any?) { m.duplicar() }
    @objc func acercar(_ s: Any?) { m.lienzo?.ampliar(1.25) }
    @objc func alejar(_ s: Any?) { m.lienzo?.ampliar(0.8) }
    @objc func ajustar(_ s: Any?) { m.lienzo?.ampliar(nil) }
    @objc func real(_ s: Any?) { m.lienzo?.poner(zoom: 1) }
    @objc func copiar(_ s: Any?) { guard let i = m.exportar() else { return }; Entorno.portapapeles.poner(i, escala: m.captura.escala, oculto: m.captura.privada); Aviso.mostrar("Imagen copiada") }
    @objc func guardar(_ s: Any?) { guardarY {} }
    func guardarY(_ luego: @escaping () -> Void) {
        guard let i = m.exportar() else { return }
        Coordinador.guardar(i, escala: m.captura.escala) { u in Aviso.mostrar("Guardada como «\(u.lastPathComponent)»", accion: Entorno.demo ? nil : ("Ver", { NSWorkspace.shared.activateFileViewerSelecting([u]) })); luego() }
    }
    func compartir() {
        guard let i = m.exportar(), let u = Captura(i, modo: m.captura.modo, escala: m.captura.escala, privada: m.captura.privada).paraArrastrar(), !Entorno.demo, let v = ventana.contentView else { return }
        NSSharingServicePicker(items: [u]).show(relativeTo: CGRect(x: v.bounds.maxX - 330, y: v.isFlipped ? 44 : v.bounds.maxY - 44, width: 1, height: 1), of: v, preferredEdge: .minY)
    }
    func insertar() {
        guard !Entorno.demo else { return }
        let p = NSOpenPanel(); p.allowedContentTypes = [.image]; p.prompt = "Insertar"
        p.beginSheetModal(for: ventana) { [weak self] r in if r == .OK, let u = p.url { if let i = Exportar.leer(u) { self?.m.lienzo?.insertar(i) } else { self?.m.nota = .init(texto: "No se pudo abrir esa imagen.") } } }
    }
    func validateMenuItem(_ i: NSMenuItem) -> Bool {
        switch i.action {
        case #selector(deshacer(_:)): m.pila.puedeDeshacer
        case #selector(rehacer(_:)): m.pila.puedeRehacer
        case #selector(duplicar(_:)): m.elegida != nil
        default: true
        }
    }
    func windowDidBecomeKey(_ n: Notification) { if ventana.firstResponder === ventana { ventana.makeFirstResponder(m.lienzo) } }
    func windowDidResignKey(_ n: Notification) { m.lienzo?.soltarMano() }
    func window(_ w: NSWindow, willUseFullScreenPresentationOptions o: NSApplication.PresentationOptions) -> NSApplication.PresentationOptions { completaSinBarra }
    func windowShouldClose(_ w: NSWindow) -> Bool {
        m.lienzo?.terminarTexto()
        if cerrarYa || !m.pendiente { return true }
        let a = NSAlert(); a.messageText = "¿Guardar los cambios?"; a.informativeText = "Si no los guardas, se pierde lo que has dibujado. La captura original no cambia."
        a.addButton(withTitle: "Guardar"); a.addButton(withTitle: "Cancelar"); a.addButton(withTitle: "No guardar")
        a.beginSheetModal(for: w) { [weak self] r in
            guard let self else { return }
            if r == .alertFirstButtonReturn { self.guardarY { self.cerrarYa = true; w.close() } } else if r == .alertThirdButtonReturn { self.cerrarYa = true; w.close() }
        }
        return false
    }
    func windowWillClose(_ n: Notification) { ventana.contentView = nil; Self.abiertas.removeAll { $0 === self }; protegerVisibles(); App.revisarDock() }
}
