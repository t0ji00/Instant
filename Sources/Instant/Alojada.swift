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
}

/// En las pruebas, cada botón deja un testigo que dice dónde está y si le llega la pulsación.
enum Vigia {
    static var activo = false
    /// Para probar una ventana como activa o inactiva sin quitarle el sitio a otra app.
    static var clave: Bool?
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
