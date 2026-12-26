import AppKit
import Carbon.HIToolbox
import Nucleo
import SwiftUI

/// Ventana sin marco para las piezas que flotan. No quita el foco a la app que se está usando.
class PanelFlotante: NSPanel {
    nonisolated static let titulo = "Instant·flotante"
    var conTeclado = false
    init(_ r: NSRect, nivel: NSWindow.Level = .floating) {
        super.init(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        title = Self.titulo; isOpaque = false; backgroundColor = .clear; hasShadow = false; level = nivel; isReleasedWhenClosed = false; hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]; animationBehavior = .none
    }
    override var canBecomeKey: Bool { conTeclado }
    /// En las pruebas las ventanas nunca se muestran.
    func mostrar() { if !Entorno.captura { orderFrontRegardless(); if conTeclado { makeKey() } } }
}

/// Aviso breve en la parte baja de la pantalla.
enum Aviso {
    private static var panel: PanelFlotante?
    private static var cierre: DispatchWorkItem?
    static var ultimo = ""
    static var ultimaAccion: (() -> Void)?

    static func mostrar(_ s: String, _ simbolo: String = "checkmark.circle.fill", muestra: NSColor? = nil, accion: (String, () -> Void)? = nil) {
        ultimo = s; ultimaAccion = accion?.1
        guard !Entorno.captura else { return }
        panel?.orderOut(nil); cierre?.cancel()
        let v = NSHostingView(rootView: VistaAviso(texto: s, simbolo: simbolo, muestra: muestra, accion: accion.map { a in (a.0, { quitar(); a.1() }) }))
        let t = v.fittingSize, z = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let p = PanelFlotante(NSRect(x: z.midX - t.width / 2, y: z.minY + 60, width: t.width, height: t.height), nivel: .statusBar)
        p.contentView = v; p.ignoresMouseEvents = accion == nil; panel = p; p.mostrar()
        let c = DispatchWorkItem { quitar() }; cierre = c
        DispatchQueue.main.asyncAfter(deadline: .now() + (accion == nil ? 2 : 8), execute: c)
    }
    private static func quitar() {
        guard let p = panel else { return }
        panel = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.18; p.animator().alphaValue = 0 }) { p.orderOut(nil) }
    }
}
struct VistaAviso: View {
    let texto: String, simbolo: String
    var muestra: NSColor?
    var accion: (String, () -> Void)?
    @Local private var dentro = Entorno.captura
    var body: some View {
        HStack(spacing: 9) {
            if let muestra { RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(nsColor: muestra)).frame(width: 20, height: 20).overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.5))) }
            else { Image(systemName: simbolo).font(.system(size: 16)).foregroundStyle(Color.acento) }
            Text(texto).letra(13).foregroundStyle(Color.tinta).lineLimit(2).frame(maxWidth: 420).fixedSize()
            if let accion { Pildora(titulo: accion.0, accion: accion.1) }
        }
        .padding(.horizontal, 16).frame(height: 46).cristal(Capsule())
        .scaleEffect(dentro || Movimiento.reducido ? 1 : 0.85).opacity(dentro ? 1 : 0).padding(8)
        .onAppear { withAnimation(Movimiento.resorte) { dentro = true } }
    }
}

/// Cuenta atrás antes de capturar. Se cancela con Esc, desde cualquier app, o con su botón. Como toda pieza flotante, no sale en la captura.
final class CuentaAtras {
    private var panel: PanelFlotante?, reloj: Timer?, esc: EventHotKeyRef?, fin: ((Bool) -> Void)?
    final class Modelo: ObservableObject { @Published var n = 0; var total = 1, que = "" }
    let modelo = Modelo()
    var activa: Bool { fin != nil }
    func empezar(_ s: Int, que: String, en pantalla: NSScreen?, _ f: @escaping (Bool) -> Void) {
        cancelar(); fin = f
        modelo.n = s; modelo.total = s; modelo.que = que
        let hasta = ProcessInfo.processInfo.systemUptime + Double(s)
        let h = NSHostingView(rootView: VistaCuenta(m: modelo) { [weak self] in self?.cancelar() }), t = h.fittingSize, z = (pantalla ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let p = PanelFlotante(NSRect(x: z.midX - t.width / 2, y: z.minY + 50, width: t.width, height: t.height), nivel: .statusBar)
        p.contentView = h; panel = p; p.mostrar()
        // En las pruebas no se toca la tecla Esc de la persona.
        if !Entorno.captura { esc = TeclasGlobales.registrar(9, 53, 0, exclusiva: false) { [weak self] in self?.cancelar() }.0 }
        let r = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let n = Espera.quedan(hasta, ProcessInfo.processInfo.systemUptime)
            if n == 0 { self.acabar(true) } else { withAnimation(Movimiento.resorte) { self.modelo.n = n } }
        }
        // También mientras hay un menú abierto en Instant.
        RunLoop.main.add(r, forMode: .common); reloj = r
    }
    func cancelar() { acabar(false) }
    private func acabar(_ si: Bool) {
        guard let f = fin else { return }
        fin = nil; reloj?.invalidate(); reloj = nil; TeclasGlobales.quitar(9, esc); esc = nil; panel?.orderOut(nil); panel = nil
        f(si)
    }
}
struct VistaCuenta: View {
    @ObservedObject var m: CuentaAtras.Modelo
    let cancelar: () -> Void
    var body: some View {
        HStack(spacing: 14) {
            Text(Espera.reloj(m.n)).font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(Color.acento).frame(minWidth: 46).contentTransition(Movimiento.reducido ? .identity : .numericText(countsDown: true))
            VStack(alignment: .leading, spacing: 2) {
                Text(m.que).letra(13.5, .bold).foregroundStyle(Color.tinta)
                Text("Prepara la pantalla. Esc para cancelar.").font(.system(size: 11.5)).foregroundStyle(Color.suave)
            }
            Pildora(titulo: "Cancelar", simbolo: "xmark", accion: cancelar)
        }.padding(.horizontal, 20).frame(height: 68).fixedSize().cristal(Capsule()).padding(8)
        .accessibilityElement(children: .contain)
    }
}

/// Resultado de leer texto y códigos.
/// El texto leído. Si es una primera lectura rápida, se cambia por la precisa cuando llega, salvo que la persona ya lo haya tocado.
@MainActor
final class ModeloTexto: ObservableObject {
    @Published var texto: String
    @Published private(set) var nota: String?
    private(set) var provisional: Bool
    private let original: String
    let privado: Bool
    init(_ t: String, provisional: Bool = false, privado p: Bool = false) {
        privado = p; texto = t; original = t; self.provisional = provisional
        if provisional { nota = "Lectura rápida: puede tener alguna errata. Estoy preparando la precisa, solo pasa la primera vez." }
    }
    func mejorar(_ t: String) {
        provisional = false
        if texto != original { nota = "La lectura precisa ya está, pero dejo tus cambios como están." }
        else { if !t.isEmpty { texto = t }; nota = "Texto revisado con la lectura precisa." }
    }
}

struct VistaTexto: View {
    @ObservedObject var m: ModeloTexto
    let codigos: [Codigo]
    let cerrar: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("Texto de la captura").letra(15, .bold).foregroundStyle(Color.tinta); Spacer(); Icono(simbolo: "xmark", ayuda: "Cerrar", tam: 11, accion: cerrar).keyboardShortcut(.cancelAction) }
            if m.texto.isEmpty && codigos.isEmpty { Text("No he encontrado texto ni códigos en esa zona.").font(.system(size: 13)).foregroundStyle(Color.suave).frame(maxWidth: .infinity, minHeight: 80) }
            if !m.texto.isEmpty {
                TextEditor(text: $m.texto).font(.system(size: 13)).foregroundStyle(Color.tinta).scrollContentBackground(.hidden).padding(8)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.relleno)).frame(minHeight: 120, maxHeight: 240).accessibilityLabel("Texto reconocido")
            }
            if let n = m.nota { Text(n).font(.system(size: 12)).foregroundStyle(Color.suave).lineLimit(2, reservesSpace: true) }
            ForEach(codigos, id: \.self) { c in
                HStack(spacing: 10) {
                    Image(systemName: "qrcode").foregroundStyle(Color.acento)
                    Text(c.valor).font(.system(size: 12.5)).foregroundStyle(Color.tinta).lineLimit(2).textSelection(.enabled)
                    Spacer(minLength: 4)
                    if let u = URL(string: c.valor), ["http", "https"].contains(u.scheme?.lowercased() ?? "") { Pildora(titulo: "Abrir") { if !Entorno.demo { NSWorkspace.shared.open(u) } } }
                    Pildora(titulo: "Copiar") { Entorno.portapapeles.poner(c.valor, oculto: m.privado); Aviso.mostrar("Código copiado") }
                }.padding(10).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.relleno))
            }
            if !m.texto.isEmpty { HStack { Spacer(); Pildora(titulo: "Copiar texto", simbolo: "doc.on.doc", principal: true) { Entorno.portapapeles.poner(m.texto, oculto: m.privado); Aviso.mostrar("Texto copiado"); cerrar() } } }
        }
        .padding(18).frame(width: 420).cristal(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// Pide el permiso de grabación con palabras claras antes de que macOS lo pregunte.
struct VistaPermiso: View {
    /// Ya se pidió antes: macOS no vuelve a preguntar, así que se ofrece abrir su ajuste y volver a abrir la app.
    struct Otra { let ajustes: () -> Void, reabrir: () -> Void }
    var otra: Otra?
    var simbolo = "camera.viewfinder", titulo = "Falta un permiso para capturar"
    var texto = "macOS lo llama «Grabación de pantalla y audio del sistema». \(Marca.nombre) solo mira la pantalla cuando tú haces una captura, y nada sale de este Mac."
    var dar: () -> Void = {}
    let cerrar: () -> Void
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: simbolo).font(.system(size: 40, weight: .medium)).foregroundStyle(Color.acento)
            Text(titulo).letra(17, .bold).foregroundStyle(Color.tinta)
            Text(texto).font(.system(size: 13)).foregroundStyle(Color.suave).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if let o = otra {
                VStack(spacing: 8) {
                    HStack { Pildora(titulo: "Abrir Ajustes del Sistema", principal: true) { o.ajustes() }; Pildora(titulo: "Volver a abrir \(Marca.nombre)") { cerrar(); o.reabrir() } }
                    Pildora(titulo: "Ahora no", accion: cerrar).keyboardShortcut(.cancelAction)
                }
            } else { HStack { Pildora(titulo: "Ahora no", accion: cerrar).keyboardShortcut(.cancelAction); Pildora(titulo: "Dar permiso…", principal: true) { cerrar(); dar() } } }
        }.padding(26).frame(width: 380).cristal(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}
