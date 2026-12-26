import AppKit
import Nucleo
import SwiftUI

extension NSColor {
    convenience init(hex: UInt32, _ a: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
    }
    static func par(_ claro: NSColor, _ oscuro: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? oscuro : claro }
    }
    var luminancia: Double {
        guard let c = usingColorSpace(.sRGB) else { return 0 }
        func f(_ x: CGFloat) -> Double { x <= 0.03928 ? Double(x) / 12.92 : pow((Double(x) + 0.055) / 1.055, 2.4) }
        return 0.2126 * f(c.redComponent) + 0.7152 * f(c.greenComponent) + 0.0722 * f(c.blueComponent)
    }
}

/// Colores comunes: cristal translúcido, esquinas redondeadas y borde fino de luz.
enum Tema {
    static let texto = NSColor.par(NSColor(hex: 0x15161C), NSColor(hex: 0xF5F5F8))
    static let secundario = NSColor.par(NSColor(hex: 0x50525E), NSColor(hex: 0xB4B5C0))
    static let velo = NSColor.par(NSColor(hex: 0xEDEEF4, 0.80), NSColor(hex: 0x101016, 0.74))
    static let tarjeta = NSColor.par(NSColor(hex: 0xFFFFFF, 0.62), NSColor(hex: 0xFFFFFF, 0.05))
    static let bordeAlto = NSColor.par(NSColor(hex: 0xFFFFFF, 0.95), NSColor(hex: 0xFFFFFF, 0.20))
    static let bordeBajo = NSColor.par(NSColor(hex: 0x000000, 0.10), NSColor(hex: 0xFFFFFF, 0.05))
    static let relleno = NSColor.par(NSColor(hex: 0x000000, 0.06), NSColor(hex: 0xFFFFFF, 0.08))
    static let linea = NSColor.par(NSColor(hex: 0x000000, 0.08), NSColor(hex: 0xFFFFFF, 0.07))
    static let hoja = NSColor.par(NSColor(hex: 0xF3F4F8), NSColor(hex: 0x1B1B22))
    static let acentos: [(String, UInt32)] = [("Violeta", 0x8B5CF0), ("Azul", 0x5B67F8), ("Rosa", 0xEE4699), ("Rojo", 0xEB5545), ("Naranja", 0xF0904C), ("Verde", 0x45B871), ("Turquesa", 0x3FB3AC), ("Grafito", 0x7C7D88)]
    /// Colores para dibujar.
    static let pinturas: [(String, UInt32)] = [("Violeta", 0x8B5CF0), ("Rojo", 0xEB4D3D), ("Naranja", 0xF58A3C), ("Amarillo", 0xFFD43B), ("Verde", 0x35B36B), ("Azul", 0x3D8BFF), ("Blanco", 0xFFFFFF), ("Negro", 0x15161C)]
    static var acento: NSColor { NSColor(hex: Ajustes.yo.acento) }
    static var sobreAcento: NSColor {
        let l = acento.luminancia
        return 1.05 / (l + 0.05) >= (l + 0.05) / 0.056 * 0.6 ? .white : NSColor(hex: 0x15161C)
    }
    static func redonda(_ t: CGFloat, _ w: NSFont.Weight = .medium) -> NSFont {
        let f = NSFont.systemFont(ofSize: t, weight: w)
        return f.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: t) } ?? f
    }
}

enum Movimiento {
    static var reducido: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var resorte: Animation { reducido ? .linear(duration: 0.12) : .spring(response: 0.32, dampingFraction: 0.78) }
    static var suave: Animation { reducido ? .linear(duration: 0.12) : .spring(response: 0.42, dampingFraction: 0.9) }
}

extension Color {
    static var acento: Color { Color(nsColor: Tema.acento) }
    static var sobreAcento: Color { Color(nsColor: Tema.sobreAcento) }
    static let tinta = Color(nsColor: Tema.texto)
    static let suave = Color(nsColor: Tema.secundario)
    static let relleno = Color(nsColor: Tema.relleno)
}

struct Desenfoque: NSViewRepresentable {
    var dentro = false
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = dentro ? .hudWindow : .underWindowBackground; v.blendingMode = dentro ? .withinWindow : .behindWindow; v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// Cristal: desenfoque, velo y borde de luz. En las capturas de demostración el desenfoque lo pone quien compone la imagen.
struct Cristal<S: InsettableShape>: ViewModifier {
    let forma: S
    var dentro = false
    @Environment(\.accessibilityReduceTransparency) private var opaco
    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    if opaco { Color(nsColor: Tema.hoja) } else {
                        if !Entorno.captura { Desenfoque(dentro: dentro) }
                        Color(nsColor: Tema.velo)
                    }
                }.clipShape(forma)
            }
            .overlay { forma.strokeBorder(LinearGradient(colors: [Color(nsColor: Tema.bordeAlto), Color(nsColor: Tema.bordeBajo)], startPoint: .top, endPoint: .bottom), lineWidth: 1).allowsHitTesting(false) }
    }
}
extension View {
    func cristal<S: InsettableShape>(_ s: S, dentro: Bool = false) -> some View { modifier(Cristal(forma: s, dentro: dentro)) }
    func letra(_ t: CGFloat, _ w: Font.Weight = .semibold) -> some View { font(.system(size: t, weight: w, design: .rounded)) }
}

/// Fondo de las ventanas normales.
struct FondoVentana: View {
    @Environment(\.colorScheme) private var c
    var body: some View {
        ZStack {
            if Entorno.captura {
                LinearGradient(colors: (c == .dark ? [0x3A48C8, 0x8A3FA8, 0xD9744F] : [0x8FB8FF, 0xD9B6F5, 0xFFD2B0]).map { Color(nsColor: NSColor(hex: $0)) }, startPoint: .topLeading, endPoint: .bottomTrailing)
            } else { Desenfoque() }
            Color(nsColor: Tema.velo)
        }.ignoresSafeArea()
    }
}

struct Icono: View {
    let simbolo: String, ayuda: String
    var activo = false
    var tam: CGFloat = 14
    let accion: () -> Void
    @Local private var encima = false
    @Environment(\.isEnabled) private var puede
    var body: some View {
        Button(action: accion) {
            Image(systemName: simbolo).font(.system(size: tam, weight: .semibold))
                .foregroundStyle(activo ? Color.sobreAcento : .tinta)
                .frame(width: tam + 17, height: tam + 15)
                .background { Capsule().fill(activo ? Color.acento : encima ? Color.relleno : .clear) }
                .contentShape(Capsule())
        }
        .buttonStyle(Hundir()).opacity(puede ? 1 : 0.35).onHover { encima = $0 }.help(ayuda).accessibilityLabel(ayuda)
        .accessibilityAddTraits(activo ? .isSelected : [])
    }
}

/// Se encoge un poco al pulsar y vuelve con un resorte.
struct Hundir: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.scaleEffect(c.isPressed && !Movimiento.reducido ? 0.92 : 1).opacity(c.isPressed ? 0.8 : 1).animation(Movimiento.resorte, value: c.isPressed).vigilado(c.isPressed)
    }
}

struct Pildora: View {
    let titulo: String
    var simbolo: String?
    var principal = false
    let accion: () -> Void
    var body: some View {
        Button(action: accion) {
            HStack(spacing: 6) {
                if let simbolo { Image(systemName: simbolo).font(.system(size: 11.5, weight: .semibold)) }
                Text(titulo).letra(12.5).lineLimit(1).fixedSize()
            }
            .foregroundStyle(principal ? Color.sobreAcento : .tinta).padding(.horizontal, 13).frame(height: 30)
            .background(Capsule().fill(principal ? AnyShapeStyle(LinearGradient(colors: [.acento, .acento.opacity(0.86)], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(Color.relleno)))
            .overlay(Capsule().strokeBorder(Color(nsColor: Tema.bordeAlto).opacity(0.6), lineWidth: 0.75))
            .contentShape(Capsule())
        }.buttonStyle(Hundir())
    }
}

struct Opciones<T: Hashable>: View {
    let opciones: [(T, String)]
    @Binding var valor: T
    @Namespace private var n
    var body: some View {
        HStack(spacing: 2) {
            ForEach(opciones, id: \.0) { v, t in
                Button { withAnimation(Movimiento.resorte) { valor = v } } label: {
                    Text(t).letra(12).foregroundStyle(v == valor ? Color.sobreAcento : .suave).padding(.horizontal, 12).frame(height: 25)
                        .background { if v == valor { Capsule().fill(Color.acento).matchedGeometryEffect(id: "p", in: n) } }.contentShape(Capsule())
                }.buttonStyle(Plano()).accessibilityAddTraits(v == valor ? .isSelected : [])
            }
        }.padding(2).background(Capsule().fill(Color.relleno))
    }
}

struct Interruptor: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View {
        Button { withAnimation(Movimiento.resorte) { c.isOn.toggle() } } label: {
            Capsule().fill(c.isOn ? Color.acento : Color(nsColor: .par(NSColor(hex: 0xC9CAD3), NSColor(hex: 0x4A4B57)))).frame(width: 38, height: 22)
                .overlay(alignment: c.isOn ? .trailing : .leading) { Circle().fill(.white).padding(2).shadow(color: .black.opacity(0.2), radius: 1, y: 0.5) }
        }.buttonStyle(Plano()).accessibilityRepresentation { Toggle(isOn: c.$isOn) { c.label } }
    }
}

/// Barra deslizante ligera; la del sistema no sigue el color de la app.
struct Barra: View {
    let nombre: String
    @Binding var valor: CGFloat
    var rango: ClosedRange<CGFloat> = 0...1
    var alSoltar: () -> Void = {}
    var body: some View {
        GeometryReader { g in
            let k = (valor - rango.lowerBound) / (rango.upperBound - rango.lowerBound), w = g.size.width - 16
            ZStack(alignment: .leading) {
                Capsule().fill(Color.relleno).frame(height: 5)
                Capsule().fill(Color.acento).frame(width: 8 + w * k, height: 5)
                Circle().fill(.white).shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5).frame(width: 16, height: 16).offset(x: w * k)
            }
            .frame(maxHeight: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { valor = rango.lowerBound + min(max(($0.location.x - 8) / max(w, 1), 0), 1) * (rango.upperBound - rango.lowerBound) }.onEnded { _ in alSoltar() })
        }.frame(height: 20)
        .accessibilityRepresentation { Slider(value: $valor, in: rango) { Text(nombre) } }
    }
}
