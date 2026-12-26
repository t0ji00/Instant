import AppKit
import Nucleo
import SwiftUI

final class ModeloHistorial: ObservableObject {
    @Published var busca = "" { didSet { if busca != oldValue { recargar() } } }
    @Published private(set) var fichas: [Ficha] = []
    /// Las últimas, busque lo que busque.
    @Published private(set) var recientes: [Ficha] = []
    @Published private(set) var total = 0
    @Published private(set) var ocupado = 0
    @Published private(set) var videos = 0
    @Published var elegida: String?
    private let cola = DispatchQueue(label: "historial.vista", qos: .userInitiated)
    private var vez = 0
    init() { Entorno.historial.alCambiar = { [weak self] in DispatchQueue.main.async { self?.recargar() } }; recargar() }
    func recargar() {
        vez += 1; let v = vez, b = busca, h = Entorno.historial
        cola.async { [weak self] in
            let f = h.buscar(b), todas = b.isEmpty ? f : h.buscar(), t = todas.count, u = Array(todas.prefix(5)), o = h.ocupado, q = h.ocupado(videos: true)
            DispatchQueue.main.async { guard let self, self.vez == v else { return }; withAnimation(Movimiento.suave) { self.fichas = f; self.recientes = u; self.total = t; self.ocupado = o; self.videos = q } }
        }
    }
    static let minis: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.totalCostLimit = 40_000_000; return c }()
}

struct BuscarHistorial: View {
    @ObservedObject var m: ModeloHistorial
    @FocusState private var foco: Bool
    var body: some View {
        HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.suave)
                    TextField("Buscar por el texto de la captura", text: $m.busca).textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(Color.tinta).focused($foco)
                    if !m.busca.isEmpty { Button { m.busca = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.suave) }.buttonStyle(Plano()).accessibilityLabel("Borrar búsqueda") }
                }.padding(.horizontal, 12).frame(width: 290, height: 32).background(Capsule().fill(Color.relleno)).overlay(Capsule().strokeBorder(Color(nsColor: Tema.linea)))
    }
}
struct VistaHistorial: View {
    @ObservedObject var m: ModeloHistorial
    @ObservedObject private var aj = Ajustes.yo
    var body: some View {
        VStack(spacing: 10) {
            if m.fichas.isEmpty { vacio } else {
                Desplazable {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200, maximum: 280), spacing: 14)], spacing: 14) {
                        ForEach(m.fichas) { f in Tarjeta(f: f, elegida: m.elegida == f.id, busca: m.busca) { m.elegida = f.id } }
                    }.padding(2)
                }
            }
            HStack {
                Text(m.busca.isEmpty ? "\(m.total) \(m.total == 1 ? "captura" : "capturas")" : "\(m.fichas.count) de \(m.total)")
                Spacer()
                Text(aj.historial ? "\(bytes(m.ocupado)) de \(bytes(aj.limite * 1_000_000)) \(m.videos > 0 ? " · Vídeos: \(bytes(m.videos)) de \(bytes(aj.limite * 10_000_000))" : "") · Solo en este Mac" : "El historial está apagado: las capturas nuevas no se guardan aquí")
            }.font(.system(size: 11.5)).foregroundStyle(Color.suave).padding(.horizontal, 4)
        }.padding([.horizontal, .bottom], 14)
    }
    private var vacio: some View {
        VStack(spacing: 8) {
            Image(systemName: m.busca.isEmpty ? "photo.on.rectangle.angled" : "text.magnifyingglass").font(.system(size: 34, weight: .medium)).foregroundStyle(Color.acento)
            Text(m.busca.isEmpty ? "Aquí aparecerán tus capturas" : "Ninguna captura contiene «\(m.busca)»").letra(14).foregroundStyle(Color.tinta)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
func bytes(_ n: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file) }

extension Ficha {
    func captura() -> Captura? {
        if esVideo {
            let u = Entorno.historial.url(self)
            guard FileManager.default.fileExists(atPath: u.path), let i = Exportar.leer(Entorno.historial.miniatura(self)) ?? Video.cartel(u, lado: 480) else { Aviso.mostrar("No se encuentra ese vídeo", "exclamationmark.circle.fill"); return nil }
            return Captura(i, modo: .grabar, escala: 2, ficha: self, video: u, duracion: duracion ?? 0)
        }
        guard let i = Exportar.leer(Entorno.historial.url(self)) else { Aviso.mostrar("No se encuentra esa captura", "exclamationmark.circle.fill"); return nil }
        return Captura(i, modo: Modo(rawValue: modo) ?? .area, escala: 2, ficha: self)
    }
    @MainActor func abrir() { guard let c = captura() else { return }; if esVideo { VentanaVideo.abrir(c) } else { VentanaEditor.abrir(c) } }
    @MainActor func mini() async -> NSImage? {
        if let i = ModeloHistorial.minis.object(forKey: id as NSString) { return i }
        let u = Entorno.historial.miniatura(self), o = Entorno.historial.url(self), v = esVideo
        guard let c = await Task.detached(priority: .utility, operation: { Exportar.leer(u) ?? (v ? Video.cartel(o, lado: 480) : Exportar.leer(o)).map { Imagen.reducir($0, lado: 480) } }).value else { return nil }
        let n = NSImage(cgImage: c, size: CGSize(width: c.width / 2, height: c.height / 2)); ModeloHistorial.minis.setObject(n, forKey: id as NSString, cost: c.width * c.height * 4); return n
    }
}

private struct Tarjeta: View {
    let f: Ficha, elegida: Bool, busca: String
    let elegir: () -> Void
    @Local private var img: NSImage? = nil
    @Local private var encima = false
    private static let fecha: DateFormatter = { let d = DateFormatter(); d.locale = Locale(identifier: "es"); d.dateFormat = "d MMM, H:mm"; return d }()
    private var modo: Modo { Modo(rawValue: f.modo) ?? .area }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // La imagen va superpuesta: así no ensancha la tarjeta.
            Color.relleno.frame(height: 130).frame(maxWidth: .infinity)
            .overlay(alignment: .top) { if let img { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) } }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .bottomLeading) { if let d = f.duracion { Duracion(s: d) } }
            .overlay(alignment: .bottomTrailing) {
                if encima || Vigia.activo { HStack(spacing: 4) { boton("doc.on.doc", "Copiar", copiar); boton(f.esVideo ? "scissors" : "pencil", f.esVideo ? "Recortar" : "Editar", editar)  }.padding(7).transition(.opacity) }
            }
            // Lejos de las demás: así no se pulsa sin querer.
            .overlay(alignment: .topTrailing) { if encima || Vigia.activo { BotonPapelera { borrarConAviso(f) }.padding(7).transition(.opacity) } }
            HStack(spacing: 6) {
                Image(systemName: modo.simbolo).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.acento)
                Text(Self.fecha.string(from: f.fecha)).letra(12).foregroundStyle(Color.tinta)
                Spacer(minLength: 2)
                Text(verbatim: "\(f.ancho) × \(f.alto)").font(.system(size: 11).monospacedDigit()).foregroundStyle(Color.suave)
            }
            Text(trozo).font(.system(size: 11)).foregroundStyle(Color.suave).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(nsColor: Tema.tarjeta)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(elegida ? Color.acento : Color(nsColor: Tema.linea), lineWidth: elegida ? 2 : 1))
        .scaleEffect(encima && !Movimiento.reducido ? 1.015 : 1)
        .contentShape(Rectangle()).onHover { h in withAnimation(Movimiento.resorte) { encima = h } }
        .onTapGesture(count: 2, perform: editar).simultaneousGesture(TapGesture().onEnded(elegir))
        .onDrag { NSItemProvider(contentsOf: Entorno.historial.url(f)) ?? NSItemProvider() }
        .contextMenu {
            Button(f.esVideo ? "Recortar" : "Editar", action: editar); Button("Copiar", action: copiar); Button("Copiar texto") { Entorno.portapapeles.poner(f.texto); Aviso.mostrar("Texto copiado") }.disabled(f.texto.isEmpty)
            if !f.esVideo { Button("Fijar encima") { if let c = f.captura() { Fijadas.fijar(c) } } }
            Button("Mostrar en el Finder") { if !Entorno.demo { NSWorkspace.shared.activateFileViewerSelecting([Entorno.historial.url(f)]) } }
            Divider(); Button("Llevar a la Papelera") { borrarConAviso(f) }
        }
        .task(id: f.id) { img = await f.mini() }
        .accessibilityElement(children: .combine).accessibilityLabel("\(f.esVideo ? "Vídeo" : "Captura") del \(Self.fecha.string(from: f.fecha))").accessibilityAction(named: "Editar", editar)
    }
    /// El trozo de texto donde está lo buscado.
    private var trozo: String {
        let t = f.texto.replacingOccurrences(of: "\n", with: " ")
        if t.isEmpty { return f.esVideo ? bytes(f.bytes) : "Sin texto" }
        guard let p = busca.split(separator: " ").first, let r = t.range(of: p, options: [.caseInsensitive, .diacriticInsensitive]) else { return String(t.prefix(90)) }
        let a = t.index(r.lowerBound, offsetBy: -12, limitedBy: t.startIndex) ?? t.startIndex
        return (a == t.startIndex ? "" : "…") + String(t[a...].prefix(90))
    }
    private func editar() { f.abrir() }
    private func copiar() { if f.esVideo { Entorno.portapapeles.poner(archivo: Entorno.historial.url(f)); Aviso.mostrar("Vídeo copiado"); return }; if let c = f.captura() { Entorno.portapapeles.poner(c.imagen, escala: 2); Aviso.mostrar("Imagen copiada") } }
    private func boton(_ s: String, _ a: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: s).font(.system(size: 11.5, weight: .bold)).foregroundStyle(.white).frame(width: 27, height: 27).background(Circle().fill(.black.opacity(0.6))) }.buttonStyle(Hundir()).help(a).accessibilityLabel(a)
    }
}

// MARK: Ajustes

struct VistaAjustes: View {
    @ObservedObject var a = Ajustes.yo
    @ObservedObject var registro = Atajo.yo
    @Local private var oyendo = false
    @Local private var pega: String? = nil
    @Local private var pega2: String? = nil
    private func atajo(_ i: Int, _ t: String) -> some View {
        let c = i == 0 ? a.atajo : a.atajo2
        return fila(t, (i == 0 ? pega : pega2) ?? registro.avisos[i] ?? c?.palabras ?? "Ninguno") {
            HStack(spacing: 6) {
                GrabadorAtajo(cual: i, oyendo: $oyendo, pega: i == 0 ? $pega : $pega2).frame(width: 130, height: 28)
                Icono(simbolo: "xmark", ayuda: "Quitar el atajo") { GrabadorAtajo.poner(i, nil) }.opacity(c == nil ? 0 : 1).disabled(c == nil)
            }
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            Cabecera { Text("Ajustes").letra(19, .bold).foregroundStyle(Color.tinta); Spacer() }
            Desplazable { VStack(alignment: .leading, spacing: 14) {
                grupo("Capturar") {
                    atajo(0, "Atajo principal"); atajo(1, "Segundo atajo")
                    fila("Capturar al soltar el ratón", a.alSoltar ? "Con Opción al soltar, la zona se queda para ajustarla" : "Se captura con el botón Capturar o Intro") { Toggle("Capturar al soltar", isOn: $a.alSoltar).toggleStyle(Interruptor()) }
                    fila("Mostrar la miniatura") { Toggle("Mostrar la miniatura", isOn: $a.miniatura).toggleStyle(Interruptor()) }
                }
                grupo("Grabar") {
                    fila("Fotogramas por segundo", "30 ocupa menos y gasta menos batería") { Opciones(opciones: [(30, "30"), (60, "60")], valor: $a.vFps) }
                    fila("Códec", a.vCodec == .hevc ? "Archivos más pequeños" : "Se abre en más aparatos. Máximo 4096 px") { Opciones(opciones: CodecVideo.allCases.map { ($0, $0.titulo) }, valor: $a.vCodec) }
                }
                grupo("Guardar") {
                    fila("Carpeta", Entorno.demo ? "~/Pictures/Instant" : (a.carpeta.path as NSString).abbreviatingWithTildeInPath) { Pildora(titulo: "Cambiar…", accion: elegirCarpeta) }
                    fila("Formato") { Opciones(opciones: Formato.allCases.map { ($0, $0.titulo) }, valor: $a.formato) }
                    fila("Guardar cada captura en la carpeta") { Toggle("Guardar cada captura", isOn: $a.guardarSolo).toggleStyle(Interruptor()) }
                }
                grupo("Historial") {
                    fila("Guardar historial", "Solo en este Mac. Incluye el texto de cada captura") { Toggle("Guardar historial", isOn: $a.historial).toggleStyle(Interruptor()) }
                    fila("Tamaño máximo", "Lo más antiguo va a la Papelera. Vídeos: 10 veces más") { Opciones(opciones: [(500, "500 MB"), (1000, "1 GB"), (5000, "5 GB")], valor: $a.limite) }
                    fila("Días que se conservan", (a.plazo?.dias ?? a.caducidad) == 0 ? "Hasta llegar al tamaño máximo" : "Después van a la Papelera") { Opciones(opciones: Ajustes.plazos.map { ($0, $0 == 0 ? "Siempre" : "\($0)") }, valor: Binding(get: { a.plazo?.dias ?? a.caducidad }, set: { a.pedirCaducidad($0) })) }
                    if let p = a.plazo {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.orange)
                            Text((p.capturas == 1 ? "1 captura tiene" : "\(p.capturas) capturas tienen") + " más de \(p.dias) \(p.dias == 1 ? "día" : "días"). Irá\(p.capturas == 1 ? "" : "n") a la Papelera.").font(.system(size: 12.5)).foregroundStyle(Color.tinta).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 6); Pildora(titulo: "Cancelar") { a.rechazarPlazo() }; Pildora(titulo: "Aplicar", principal: true) { a.aceptarPlazo() }
                        }.frame(minHeight: 46)
                    }
                }
                grupo("Aspecto") {
                    fila("Tema") { Opciones(opciones: Apariencia.allCases.map { ($0, $0.titulo) }, valor: $a.apariencia) }
                    fila("Color") { HStack(spacing: 6) { ForEach(Tema.acentos, id: \.1) { n, c in
                        Button { a.acento = c } label: { Circle().fill(Color(nsColor: NSColor(hex: c))).frame(width: 19, height: 19).padding(3).overlay { if a.acento == c { Circle().strokeBorder(Color.tinta, lineWidth: 2) } } }.buttonStyle(Hundir()).accessibilityLabel(n)
                    } } }
                }
            }.padding([.horizontal, .bottom], 18) }
        }.background(FondoVentana()).ignoresSafeArea()
    }
    private func grupo(_ s: String, @ViewBuilder _ v: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(s).letra(12).foregroundStyle(Color.suave).padding(.leading, 6)
            VStack(spacing: 0) { v() }.padding(.horizontal, 14).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(nsColor: Tema.tarjeta))).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color(nsColor: Tema.linea)))
        }
    }
    private func fila(_ s: String, _ nota: String? = nil, @ViewBuilder _ v: () -> some View) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) { Text(s).letra(13, .medium).foregroundStyle(Color.tinta); if let nota { Text(nota).font(.system(size: 11)).foregroundStyle(Color.suave).lineLimit(1).truncationMode(.middle) } }
            Spacer(minLength: 8); v()
        }.frame(minHeight: 46)
    }
    private func elegirCarpeta() {
        guard !Entorno.demo else { return }
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.prompt = "Usar esta carpeta"; p.directoryURL = a.carpeta
        if p.runModal() == .OK { a.carpetaElegida = p.url?.path; a.objectWillChange.send() }
    }
}

/// Campo que escucha una combinación de teclas solo mientras tiene el foco.
struct GrabadorAtajo: NSViewRepresentable {
    /// 0 el principal, 1 el segundo.
    var cual = 0
    @Binding var oyendo: Bool
    @Binding var pega: String?
    static func valor(_ i: Int) -> Combinacion? { i == 0 ? Ajustes.yo.atajo : Ajustes.yo.atajo2 }
    static func poner(_ i: Int, _ c: Combinacion?) { if i == 0 { Ajustes.yo.atajo = c } else { Ajustes.yo.atajo2 = c } }
    /// Guarda el atajo, o dice por qué no.
    static func probar(_ i: Int, _ n: Combinacion) -> String? {
        if let p = n.pega { return "\(n.palabras): \(p)" }
        if let o = valor(1 - i), o.tecla == n.tecla, o.mods == n.mods { return "\(n.palabras) ya es tu otro atajo." }
        poner(i, n); return nil
    }
    final class Campo: NSView {
        var cual = 0
        var oyendo = false { didSet { needsDisplay = true; if oyendo != oldValue { if oyendo { Atajo.yo.pausar() } else { Atajo.yo.aplicar() } } } }
        var alGrabar: (Combinacion) -> Void = { _ in }
        override var acceptsFirstResponder: Bool { true }
        override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self); oyendo = true }
        override func resignFirstResponder() -> Bool { oyendo = false; return true }
        override func viewDidMoveToWindow() { if window == nil { oyendo = false } }
        override func accessibilityPerformPress() -> Bool { window?.makeFirstResponder(self); oyendo = true; return true }
        override func performKeyEquivalent(with e: NSEvent) -> Bool { guard oyendo, e.type == .keyDown else { return false }; keyDown(with: e); return true }
        override func keyDown(with e: NSEvent) {
            guard oyendo else { if e.keyCode == 49 { oyendo = true } else { super.keyDown(with: e) }; return }
            if e.keyCode != 53, let c = Combinacion(e) { alGrabar(c) }
            oyendo = false
        }
        override func draw(_ r: NSRect) {
            let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: bounds.height / 2 - 1, yRadius: bounds.height / 2 - 1)
            Tema.relleno.setFill(); p.fill(); (oyendo ? Tema.acento : Tema.linea).setStroke(); p.lineWidth = oyendo ? 2 : 1; p.stroke()
            let s = NSAttributedString(string: oyendo ? "Pulsa las teclas" : GrabadorAtajo.valor(cual)?.texto ?? "Elegir…", attributes: [.font: Tema.redonda(12.5, .semibold), .foregroundColor: Tema.texto]), t = s.size()
            s.draw(at: CGPoint(x: (bounds.width - t.width) / 2, y: (bounds.height - t.height) / 2))
        }
    }
    func makeNSView(context: Context) -> Campo {
        let c = Campo(), i = cual; c.cual = i; c.setAccessibilityRole(.button)
        c.alGrabar = { n in pega = Self.probar(i, n) }
        return c
    }
    func updateNSView(_ c: Campo, context: Context) { c.needsDisplay = true; c.setAccessibilityLabel(cual == 0 ? "Cambiar el atajo principal" : "Cambiar el segundo atajo"); c.setAccessibilityValue(Self.valor(cual)?.palabras ?? "Ninguno") }
}
