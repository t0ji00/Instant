import AppKit
import Nucleo
import SwiftUI

/// Ventana de inicio: todo lo que se puede hacer, y el historial como sección.
final class ModeloInicio: ObservableObject {
    enum Seccion: Hashable { case capturar, historial }
    @Published var seccion = Seccion.capturar
    @Published var permitida = Entorno.fuente.permitida
    /// Sube cuando hay que llevar el cursor al campo de segundos.
    @Published var pedirTiempo = 0
    let historial = ModeloHistorial(), prueba = PruebaAtajo()
    func refrescar() { let p = Entorno.fuente.permitida; if p != permitida { permitida = p } }
}

/// Comprueba si la pulsación del atajo llega a la app, y si no llega, dónde se pierde.
final class PruebaAtajo: ObservableObject {
    enum Paso: Equatable { case nada, esperando, llega, soloVentana, otra(String), ninguna }
    @Published private(set) var paso = Paso.nada
    private var vigia: Any?, limite: Timer?
    private var deseados: [Combinacion] { [Ajustes.yo.atajo, Ajustes.yo.atajo2].compactMap { $0 } }
    var texto: String? {
        let t = deseados.map(\.palabras).joined(separator: " o ")
        switch paso {
        case .nada: return nil
        case .esperando: return "Pulsa a la vez \(t)"
        case .llega: return "Funciona: el atajo ha llegado a \(Marca.nombre)"
        case .soloVentana: return "Las teclas están bien, pero macOS no las entrega como atajo. Elige otro."
        case .otra(let o): return "Ha llegado \(o). El atajo es \(t)."
        case .ninguna: return "No ha llegado nada. Pulsa a la vez \(t)."
        }
    }
    func empezar(_ s: Double = 10) {
        parar(); paso = .esperando
        // Solo ve las teclas de las ventanas de Instant: no necesita permiso.
        vigia = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in guard let self, self.paso != .llega else { return e }; self.tecla(e); return nil }
        limite = Timer.scheduledTimer(withTimeInterval: s, repeats: false) { [weak self] _ in guard let self else { return }; if self.paso == .esperando { self.paso = .ninguna }; self.parar() }
    }
    func tecla(_ e: NSEvent) {
        if e.keyCode == 53 { paso = .nada; parar(); return }
        guard let c = Combinacion(e) else { return }
        if deseados.contains(where: { $0.tecla == c.tecla && $0.mods == c.mods }) {
            // El atajo global puede llegar un instante después que la tecla.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in guard let self, self.vigia != nil, self.paso != .llega else { return }; self.paso = .soloVentana; self.parar() }
        } else { paso = .otra(c.palabras) }
    }
    /// Devuelve si la pulsación era de la prueba: entonces no se captura.
    func recibido() -> Bool { guard vigia != nil else { return false }; paso = .llega; parar(); return true }
    func parar() { if let v = vigia { NSEvent.removeMonitor(v) }; vigia = nil; limite?.invalidate(); limite = nil }
    deinit { parar() }
}

/// Cabecera fija de las ventanas: deja sitio a los botones de macOS, y nada pasa por debajo.
struct Cabecera<C: View>: View {
    @ViewBuilder let contenido: C
    var body: some View { HStack(spacing: 10) { Color.clear.frame(width: 74, height: 30); contenido }.frame(height: 32).padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 4) }
}
/// Contenido que se desplaza debajo de la cabecera. Se difumina al llegar a ella.
struct Desplazable<C: View>: View {
    @ViewBuilder let contenido: C
    var body: some View {
        ScrollView { contenido.padding(.top, 14) }.clipped()
            .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14); Color.black } }
    }
}

extension View {
    func tarjeta(_ r: CGFloat = 18) -> some View {
        background(RoundedRectangle(cornerRadius: r, style: .continuous).fill(Color(nsColor: Tema.tarjeta))).overlay(RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(Color(nsColor: Tema.linea)))
    }
}

/// 3, 5, 8, 10 o los segundos que escriba la persona. Lo usan la ventana de inicio y la barra.
struct ElegirTiempo: View {
    let valor: Int
    var conYa = false
    @Binding var mal: Bool
    var pedir = 0
    let elegir: (Int) -> Void
    var terminar: () -> Void = {}
    @ObservedObject private var a = Ajustes.yo
    @Local private var escrito = "\(Ajustes.yo.esperaPropia)"
    @Local private var error = false
    @FocusState private var foco: Bool
    init(valor: Int, conYa: Bool = false, mal: Binding<Bool>, pedir: Int = 0, elegir: @escaping (Int) -> Void, terminar: @escaping () -> Void = {}) { self.valor = valor; self.conYa = conYa; _mal = mal; self.pedir = pedir; self.elegir = elegir; self.terminar = terminar }
    private var propia: Bool { valor > 0 && !Espera.fijas.contains(valor) }
    var body: some View {
        HStack(spacing: 5) {
            if conYa { chapa("Ya", 0) }
            ForEach(Espera.fijas, id: \.self) { chapa("\($0) s", $0) }
            HStack(spacing: 4) {
                Image(systemName: "pencil").font(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
                TextField("15", text: $escrito).textFieldStyle(.plain).multilineTextAlignment(.center).frame(width: 36).focused($foco)
                    .accessibilityLabel("Otro tiempo, en segundos").accessibilityHint("Entre 1 y 3600")
                    .onSubmit { foco = false; terminar() }.onExitCommand { foco = false; terminar() }
                Text("s")
            }
            .letra(12.5).foregroundStyle(error ? Color.red : propia ? Color.sobreAcento : .tinta).padding(.horizontal, 11).frame(height: 29)
            .background(Capsule().fill(propia && !error ? Color.acento : .relleno)).overlay(Capsule().strokeBorder(error ? Color.red : foco ? Color.acento : .clear, lineWidth: 1.5)).help("Escribe entre 1 y 3600 segundos")
            if error { Text("De 1 a 3600").font(.system(size: 11.5)).foregroundStyle(Color.red).fixedSize() }
        }
        .onChange(of: escrito) { if foco { leer() } }
        .onChange(of: foco) { if foco { leer() } else if error { escrito = "\(a.esperaPropia)"; error = false; mal = false } }
        .onChange(of: pedir) { foco = true }
    }
    private func leer() {
        let n = Espera.validar(escrito); error = n == nil; mal = error
        if let n { a.esperaPropia = n; elegir(n) }
    }
    private func chapa(_ t: String, _ n: Int) -> some View {
        Button { foco = false; withAnimation(Movimiento.resorte) { elegir(n) } } label: {
            Text(t).letra(12.5).foregroundStyle(valor == n ? Color.sobreAcento : .tinta).padding(.horizontal, 11).frame(height: 29).background(Capsule().fill(valor == n ? Color.acento : .relleno)).contentShape(Capsule())
        }.buttonStyle(Hundir()).accessibilityLabel(n == 0 ? "Sin espera" : "\(n) segundos").accessibilityAddTraits(valor == n ? .isSelected : [])
    }
}

struct VistaInicio: View {
    @ObservedObject var m: ModeloInicio
    var body: some View {
        VStack(spacing: 0) {
            Cabecera {
                Opciones(opciones: [(ModeloInicio.Seccion.capturar, "Capturar"), (.historial, "Historial")], valor: $m.seccion)
                Spacer(minLength: 8)
                if m.seccion == .historial { BuscarHistorial(m: m.historial) }
                Icono(simbolo: "gearshape", ayuda: "Ajustes (⌘,)") { App.abrirAjustes() }
            }
            if m.seccion == .capturar { SeccionCapturar(m: m, h: m.historial, prueba: m.prueba) } else { VistaHistorial(m: m.historial) }
        }.background(FondoVentana()).ignoresSafeArea()
    }
}

extension Modo {
    var explicacion: String {
        switch self {
        case .area: Ajustes.yo.alSoltar ? "Arrastra para marcar la zona. Se captura al soltar." : "Arrastra para marcar la zona y pulsa Capturar."
        case .ventana: "Haz clic en una ventana. Sale entera, aunque haya algo delante."
        case .pantalla: "Haz clic en la pantalla que quieres."
        case .larga: "Marca una zona y desplázate: se une todo en una imagen."
        case .texto: "Marca una zona y copia su texto o su código QR."
        case .color: "Haz clic en un punto y se copia su color."
        case .medir: "Mide distancias en píxeles. No guarda nada."
        case .grabar: "Graba un vídeo de un área, una ventana o la pantalla."
        }
    }
}

private struct SeccionCapturar: View {
    @ObservedObject var m: ModeloInicio
    @ObservedObject var h: ModeloHistorial
    @ObservedObject var prueba: PruebaAtajo
    @ObservedObject private var a = Ajustes.yo
    @ObservedObject private var atajo = Atajo.yo
    @ObservedObject private var e = Coordinador.yo.estado
    @Local private var mal = false
    @Local private var oyendo = false
    @Local private var pega: String? = nil
    @Namespace private var n

    var body: some View {
        Desplazable {
            VStack(spacing: 14) {
                if !m.permitida { permiso }
                capturar; programar; atajoYRepetir; recientes
            }.padding(.horizontal, 18).padding(.bottom, 18)
        }
    }

    private var permiso: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 19)).foregroundStyle(Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Falta el permiso para ver la pantalla").letra(13.5, .bold).foregroundStyle(Color.tinta)
                Text("Sin él no se puede capturar ni grabar.").font(.system(size: 12)).foregroundStyle(Color.suave)
            }
            Spacer(); Pildora(titulo: "Arreglar…", principal: true) { Coordinador.yo.pedirPermiso() }
        }.padding(14).tarjeta()
    }

    private var capturar: some View {
        VStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach(Modo.allCases) { k in
                    let s = a.tipo == k
                    Button { withAnimation(Movimiento.resorte) { a.tipo = k } } label: {
                        VStack(spacing: 6) { Image(systemName: k.simbolo).font(.system(size: 20, weight: .semibold)).frame(height: 24); Text(k.titulo).letra(12) }
                            .foregroundStyle(s ? Color.sobreAcento : .tinta).frame(maxWidth: .infinity).frame(height: 64)
                            .background { if s { RoundedRectangle(cornerRadius: 15, style: .continuous).fill(LinearGradient(colors: [.acento, .acento.opacity(0.86)], startPoint: .top, endPoint: .bottom)).matchedGeometryEffect(id: "t", in: n) } }
                            .contentShape(Rectangle())
                    }.buttonStyle(Hundir()).accessibilityLabel(k.titulo).accessibilityHint(k.explicacion).accessibilityAddTraits(s ? .isSelected : [])
                }
            }
            if a.tipo == .grabar { OpcionesGrabar(e: e, objetivo: { e.objetivo = $0 }, permiso: { Coordinador.yo.pedir($0, alVolver: {}) }) }
            Text(a.tipo.explicacion).font(.system(size: 12.5)).foregroundStyle(Color.suave)
            Button { Coordinador.yo.empezar(a.tipo) } label: {
                HStack(spacing: 9) { Image(systemName: a.tipo == .grabar ? "record.circle" : "camera.fill").font(.system(size: 17, weight: .semibold)); Text(a.tipo == .grabar ? "Grabar" : "Capturar").letra(17, .bold) }
                    .foregroundStyle(Color.sobreAcento).frame(maxWidth: .infinity).frame(height: 50)
                    .background(Capsule().fill(LinearGradient(colors: [.acento, .acento.opacity(0.86)], startPoint: .top, endPoint: .bottom)))
                    .overlay(Capsule().strokeBorder(Color(nsColor: Tema.bordeAlto).opacity(0.6), lineWidth: 0.75)).contentShape(Capsule())
            }.buttonStyle(Hundir()).help("Capturar ahora (⌘N)")
            let admite = EstadoSeleccion.admite(a.tipo)
            HStack(spacing: 9) {
                Image(systemName: e.noGuardaCon(a.tipo) ? "eye.slash.fill" : "eye.slash").font(.system(size: 14, weight: .semibold)).foregroundStyle(e.noGuardaCon(a.tipo) ? Color.acento : .suave).frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text("No guardar esta captura").letra(13, .medium).foregroundStyle(Color.tinta)
                    Text(admite ? "Solo la próxima. Ni historial, ni carpeta, ni texto." : a.tipo == .grabar ? "Los vídeos sí se guardan: es solo para imágenes." : "\(a.tipo.titulo) no guarda nada.").font(.system(size: 11.5)).foregroundStyle(Color.suave)
                }
                Spacer(); Toggle("No guardar esta captura", isOn: Binding(get: { e.noGuardaCon(a.tipo) }, set: { e.privada = $0 })).toggleStyle(Interruptor()).disabled(!admite).opacity(admite ? 1 : 0.4)
            }.padding(.horizontal, 8)
        }.padding(12).tarjeta(22)
    }

    private var programar: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Image(systemName: "timer").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.acento)
                ElegirTiempo(valor: a.espera, mal: $mal, pedir: m.pedirTiempo, elegir: { a.espera = $0 })
                Spacer(minLength: 6)
                Pildora(titulo: "Programar", simbolo: "clock.arrow.circlepath", principal: true) { Coordinador.yo.empezar(a.tipo, espera: a.espera) }.disabled(mal).opacity(mal ? 0.4 : 1).help("Programar la captura (⌘P)")
            }
            Text(a.tipo == .color || a.tipo == .medir ? "Primero corre la cuenta y después se congela la pantalla para que elijas." : "Primero eliges qué capturar y después corre la cuenta: te da tiempo a abrir menús. Esc la cancela.").font(.system(size: 12)).foregroundStyle(Color.suave)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).tarjeta()
    }

    private var atajoYRepetir: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Atajo").letra(13, .medium).foregroundStyle(Color.tinta)
                GrabadorAtajo(oyendo: $oyendo, pega: $pega).frame(width: 118, height: 28).help("Haz clic y pulsa otras teclas para cambiarlo")
                Text(a.atajo?.palabras ?? "Sin atajo principal").letra(13).foregroundStyle(Color.tinta).lineLimit(1)
                Spacer(minLength: 6)
                Pildora(titulo: prueba.paso == .esperando ? "Esperando…" : "Probar atajo", simbolo: "keyboard") { prueba.empezar() }.disabled(!hayAtajo).opacity(hayAtajo ? 1 : 0.4)
                Pildora(titulo: "Repetir la última zona", simbolo: "arrow.counterclockwise") { Coordinador.yo.repetir() }.disabled(a.ultima == nil).opacity(a.ultima == nil ? 0.4 : 1).help("⌘R")
            }
            let falla = pega ?? atajo.aviso
            if let t = falla ?? prueba.texto {
                let bien = falla == nil && (prueba.paso == .llega || prueba.paso == .esperando)
                HStack(spacing: 6) { Image(systemName: prueba.paso == .llega && falla == nil ? "checkmark.circle.fill" : bien ? "keyboard" : "exclamationmark.circle.fill").foregroundStyle(bien ? Color.acento : .orange); Text(t).foregroundStyle(Color.tinta) }.font(.system(size: 12.5))
            } else if let d = a.atajo2 { Text("También sirve \(d.palabras) (\(d.texto)).").font(.system(size: 12)).foregroundStyle(Color.suave) }
        }.padding(14).tarjeta()
    }
    private var hayAtajo: Bool { atajo.activos.contains(true) || Entorno.demo }

    private var recientes: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text("Recientes").letra(13).foregroundStyle(Color.suave); Spacer(); Pildora(titulo: "Ver historial") { withAnimation(Movimiento.suave) { m.seccion = .historial } } }
            if h.recientes.isEmpty { Text("Aquí aparecerán tus capturas").font(.system(size: 12.5)).foregroundStyle(Color.suave).frame(maxWidth: .infinity, minHeight: 60) }
            else { HStack(spacing: 10) { ForEach(h.recientes) { Reciente(f: $0) }; ForEach(0..<max(0, 5 - h.recientes.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) } } }
        }.padding(.horizontal, 4)
    }
}

private struct Reciente: View {
    let f: Ficha
    @Local private var img: NSImage? = nil
    var body: some View {
        Button { f.abrir() } label: {
            Color.relleno.frame(height: 82).frame(maxWidth: .infinity).overlay(alignment: .top) { if let img { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) } }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).overlay(alignment: .bottomLeading) { if let d = f.duracion { Duracion(s: d) } }
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color(nsColor: Tema.linea))).contentShape(Rectangle())
        }.buttonStyle(Hundir()).help(f.esVideo ? "Abrir el vídeo" : "Abrir en el editor").accessibilityLabel(f.esVideo ? "Vídeo reciente" : "Captura reciente")
            .task(id: f.id) { img = await f.mini() }
    }
}
