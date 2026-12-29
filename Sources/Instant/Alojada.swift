import AppKit
import SwiftUI

/// Aloja las vistas de todas las ventanas.
/// La cabecera va en la franja de la barra de título. Sin zonas seguras, el contenido que se desplaza no se extiende hasta esa franja, donde se quedaba los clics de la cabecera.
final class Alojada<V: View>: NSHostingView<V> {
    required init(rootView: V) { super.init(rootView: rootView); safeAreaRegions = [] }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    /// El primer clic ya pulsa, aunque la ventana no sea la activa.
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
}

final class VentanaCristal: NSWindow {
    override var isKeyWindow: Bool { Vigia.clave ?? super.isKeyWindow }
    override var isMainWindow: Bool { Vigia.clave ?? super.isMainWindow }
    /// Atajos propios de la ventana. Van antes que el menú: en el editor, ⌘1 es 100 % y no «Área».
    var atajos: ((NSEvent) -> Bool)?
    /// En las pruebas se anota lo que pide el botón, sin mandar nada al Dock ni cambiar de pantalla.
    var pedido: [String] = []
    override func miniaturize(_ s: Any?) { if Vigia.activo { pedido.append("minimizar") } else { super.miniaturize(s) } }
    override func toggleFullScreen(_ s: Any?) { if Vigia.activo { pedido.append("agrandar") } else { super.toggleFullScreen(s) } }
    override func performKeyEquivalent(with e: NSEvent) -> Bool { atajos?(e) == true || super.performKeyEquivalent(with: e) }
}

/// Hueco de la cabecera para cerrar, minimizar y ampliar, con un disco debajo de cada uno.
/// Si la ventana no es la activa, macOS los pinta de un gris translúcido que sobre el cristal casi no se ve.
struct HuecoBotones: View {
    var body: some View { Discos().frame(width: 74, height: 30).accessibilityHidden(true) }
    struct Discos: NSViewRepresentable {
        func makeNSView(context: Context) -> Vista { Vista() }
        func updateNSView(_ v: Vista, context: Context) { v.needsDisplay = true }
    }
    final class Vista: NSView {
        private var avisos: [NSObjectProtocol] = []
        private var completa: Bool { Vigia.completa || window?.styleMask.contains(.fullScreen) == true }
        /// A pantalla completa macOS esconde los botones: ahí los pone la cabecera.
        var propios: [CGRect] { completa ? (0..<3).map { CGRect(x: 7 + CGFloat($0) * 23, y: bounds.midY - 7, width: 14, height: 14) } : [] }
        override func hitTest(_ p: NSPoint) -> NSView? { let q = convert(p, from: superview); return propios.contains { $0.insetBy(dx: -4, dy: -6).contains(q) } ? self : nil }
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func mouseDown(with e: NSEvent) {}
        override func mouseUp(with e: NSEvent) {
            let q = convert(e.locationInWindow, from: nil)
            switch propios.firstIndex(where: { $0.insetBy(dx: -4, dy: -6).contains(q) }) {
            case 0: window?.performClose(nil)
            case 2: window?.toggleFullScreen(nil)
            default: break   // a pantalla completa, macOS no deja minimizar
            }
        }
        override func viewDidMoveToWindow() {
            avisos.forEach(NotificationCenter.default.removeObserver); avisos = []
            guard let w = window else { return }
            for n in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification, NSWindow.didResizeNotification, NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
                avisos.append(NotificationCenter.default.addObserver(forName: n, object: w, queue: .main) { [weak self] _ in self?.needsDisplay = true })
            }
        }
        /// Dónde está cada botón, en esta vista.
        var marcos: [CGRect] {
            guard let w = window, !completa else { return [] }
            return [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { w.standardWindowButton($0) }.filter { !$0.isHidden }.map { convert($0.convert($0.bounds, to: nil), from: nil) }
        }
        static let gris = NSColor.par(NSColor(hex: 0x43444F), NSColor(hex: 0x9C9DAA))
        override func draw(_ r: NSRect) {
            for (m, c) in zip(propios, [NSColor.systemRed, Self.gris, .systemGreen]) { c.setFill(); NSBezierPath(ovalIn: m).fill() }
            Self.gris.setFill()
            for m in marcos { let l = min(m.width, m.height) + 1; NSBezierPath(ovalIn: CGRect(x: m.midX - l / 2, y: m.midY - l / 2, width: l, height: l)).fill() }
        }
    }
}

/// En las pruebas, cada botón deja un testigo que dice dónde está y si le llega la pulsación.
enum Vigia {
    static var activo = false
    /// Para probar una ventana como activa o inactiva sin quitarle el sitio a otra app.
    static var clave: Bool?
    /// Para probar la cabecera como si la ventana estuviera a pantalla completa.
    static var completa = false
    final class Testigo: NSView {
        private(set) var pulsaciones = 0
        var pulsado = false { didSet { if pulsado, !oldValue { pulsaciones += 1 } } }
        var puede = true
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
    }
    struct Puesto: NSViewRepresentable {
        let pulsado: Bool
        @Environment(\.isEnabled) private var puede
        func makeNSView(context: Context) -> Testigo { Testigo() }
        func updateNSView(_ v: Testigo, context: Context) { v.pulsado = pulsado; v.puede = puede }
    }
}
extension View {
    @ViewBuilder func vigilado(_ p: Bool) -> some View { if Vigia.activo { background(Vigia.Puesto(pulsado: p)) } else { self } }
}
/// Sin cambio al pulsar.
struct Plano: ButtonStyle { func makeBody(configuration c: Configuration) -> some View { c.label.opacity(c.isPressed ? 0.8 : 1).vigilado(c.isPressed) } }
