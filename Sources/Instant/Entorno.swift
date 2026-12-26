import AppKit
import Nucleo
import SwiftUI

enum Marca {
    static let nombre = "Instant"
}

protocol Portapapeles {
    /// `oculto`: que los gestores de portapapeles no lo guarden y que no pase a otros aparatos.
    func poner(_ i: CGImage, escala: CGFloat, oculto: Bool)
    func poner(_ s: String, oculto: Bool)
    func poner(archivo: URL)
}
extension Portapapeles {
    func poner(_ i: CGImage, escala: CGFloat) { poner(i, escala: escala, oculto: false) }
    func poner(_ s: String) { poner(s, oculto: false) }
}
struct PortapapelesSistema: Portapapeles {
    /// Acuerdo de nspasteboard.org: los gestores que lo siguen no guardan lo que lleva esta marca.
    static let marca = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    var p = NSPasteboard.general
    private func vaciar(_ oculto: Bool) { if oculto { p.prepareForNewContents(with: .currentHostOnly); p.setData(Data(), forType: Self.marca) } else { p.clearContents() } }
    func poner(_ i: CGImage, escala: CGFloat, oculto: Bool) {
        guard let d = try? Exportar.datos(i, .png, escala: escala) else { return }
        vaciar(oculto); p.setData(d, forType: .png)
    }
    func poner(_ s: String, oculto: Bool) { vaciar(oculto); p.setString(s, forType: .string) }
    func poner(archivo u: URL) { p.clearContents(); p.writeObjects([u as NSURL]) }
}
/// El de las pruebas: el portapapeles real no se toca.
final class PortapapelesFalso: Portapapeles {
    var imagen: CGImage?, texto: String?, archivo: URL?, oculto = false
    func poner(_ i: CGImage, escala: CGFloat, oculto o: Bool) { imagen = i; oculto = o }
    func poner(_ s: String, oculto o: Bool) { texto = s; oculto = o }
    func poner(archivo u: URL) { archivo = u; oculto = false }
}

final class AlmacenEnMemoria: UserDefaults {
    private var d: [String: Any] = [:]
    override func object(forKey k: String) -> Any? { d[k] }
    override func string(forKey k: String) -> String? { d[k] as? String }
    override func set(_ v: Any?, forKey k: String) { d[k] = v }
    override func removeObject(forKey k: String) { d[k] = nil }
}

/// Con qué trabaja la app. En demostración nada es real: ni la pantalla, ni el portapapeles, ni la Papelera, ni las preferencias.
enum Entorno {
    static var raiz: URL?
    static var captura = false
    static var demo: Bool { raiz != nil }
    static var fuente: FuenteCaptura = FuenteReal()
    static var portapapeles: Portapapeles = PortapapelesSistema()

    static var permisos: Permisos = PermisosSistema()
    static var fuenteVideo: () -> FuenteVideo = { FuenteVideoReal() }
    static var camara: () -> FuenteCamara = { CamaraReal() }

    static let datos: URL = { let d = carpetaDatos; try? Privado.carpeta(d); return d }()
    /// Corrige los permisos de lo guardado por versiones anteriores. Solo mira nombres y permisos.
    static func cerrarDatos() { Privado.cerrar(datos) }
    private static let carpetaDatos: URL = raiz ?? Privado.sinIndice(Marca.nombre, en: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
    static let papelera: Papelera = raiz.map { PapeleraDeCarpeta($0.appendingPathComponent("Papelera")) } ?? PapeleraSistema()
    /// Grabaciones en curso, o a medias si la app se cerró de golpe.
    static let taller = Taller(datos.appendingPathComponent("Grabando"))
    private(set) static var historialListo = false
    static let historial: Historial = {
        let h = Historial(datos.appendingPathComponent("Historial"), papelera: papelera, limite: Ajustes.yo.limite * 1_000_000)
        h.dias = Ajustes.yo.caducidad; historialListo = true; return h
    }()

    /// Archivos de paso para arrastrar y compartir. Se vacía al abrir y al salir.
    static let paso: URL = (raiz ?? FileManager.default.temporaryDirectory).appendingPathComponent("Instant-paso")
    static func limpiarPaso() { try? FileManager.default.removeItem(at: paso) }
}

enum Apariencia: String, CaseIterable { case sistema, claro, oscuro
    var titulo: String { rawValue.capitalized }
}

final class Ajustes: ObservableObject {
    static var almacen: UserDefaults = .standard
    static let yo = Ajustes()

    private static func leer<T>(_ k: String, _ d: T) -> T { almacen.object(forKey: k) as? T ?? d }
    private func guardar(_ k: String, _ v: Any) { Self.almacen.set(v, forKey: k) }

    @Published var apariencia = Apariencia(rawValue: leer("apariencia", "")) ?? .sistema { didSet { guardar("apariencia", apariencia.rawValue); aplicar() } }
    @Published var acento = UInt32(leer("acento", 0x8B5CF0)) { didSet { guardar("acento", Int(acento)) } }
    @Published var formato = Formato(rawValue: leer("formato", "")) ?? .png { didSet { guardar("formato", formato.rawValue) } }
    @Published var alSoltar = leer("alSoltar", true) { didSet { guardar("alSoltar", alSoltar) } }
    @Published var miniatura = leer("miniatura", true) { didSet { guardar("miniatura", miniatura) } }
    @Published var guardarSolo = leer("guardarSolo", false) { didSet { guardar("guardarSolo", guardarSolo) } }
    @Published var historial = leer("historial", true) { didSet { guardar("historial", historial) } }
    // Vídeo: todo apagado de fábrica salvo el sonido del Mac.
    @Published var vSonido = leer("v.sonido", true) { didSet { guardar("v.sonido", vSonido) } }
    @Published var vMicrofono = leer("v.microfono", false) { didSet { guardar("v.microfono", vMicrofono) } }
    @Published var vCamara = leer("v.camara", false) { didSet { guardar("v.camara", vCamara) } }
    @Published var vClics = leer("v.clics", false) { didSet { guardar("v.clics", vClics) } }
    @Published var vTeclas = leer("v.teclas", false) { didSet { guardar("v.teclas", vTeclas) } }
    @Published var vFps = leer("v.fps", 60) { didSet { guardar("v.fps", vFps) } }
    @Published var vCodec = CodecVideo(rawValue: leer("v.codec", "")) ?? .hevc { didSet { guardar("v.codec", vCodec.rawValue) } }
    var opcionesVideo: OpcionesVideo { var o = OpcionesVideo(); o.sonido = vSonido; o.microfono = vMicrofono; o.camara = vCamara; o.clics = vClics; o.teclas = vTeclas; o.fps = vFps; o.codec = vCodec; return o }
    /// En MB.
    @Published var limite = leer("limite", 1000) { didSet { guardar("limite", limite); Entorno.historial.limite = limite * 1_000_000; let h = Entorno.historial; DispatchQueue.global(qos: .utility).async { h.aplicarLimite() } } }
    /// Días que se conservan las capturas; 0 es para siempre.
    static let plazos = [0, 1, 7, 30, 90]
    @Published private(set) var caducidad = { let d = leer("caducidad", 0); return plazos.contains(d) ? d : 0 }() { didSet { guardar("caducidad", caducidad) } }
    /// Plazo elegido que espera confirmación, y cuántas capturas se irían.
    struct Plazo: Equatable { let dias: Int, capturas: Int }
    @Published private(set) var plazo: Plazo?
    private let colaPlazo = DispatchQueue(label: "plazo", qos: .userInitiated)
    /// Si con ese plazo se va algo, antes se pregunta.
    func pedirCaducidad(_ d: Int) {
        plazo = nil; let h = Entorno.historial
        if d == caducidad { return }
        if d == 0 { ponerCaducidad(0); return }
        colaPlazo.async { let n = h.caducadas(d).count; DispatchQueue.main.async { if n == 0 { self.ponerCaducidad(d) } else { self.plazo = Plazo(dias: d, capturas: n) } } }
    }
    func aceptarPlazo() { if let p = plazo { plazo = nil; ponerCaducidad(p.dias) } }
    func rechazarPlazo() { plazo = nil }
    private func ponerCaducidad(_ d: Int) { caducidad = d; let h = Entorno.historial; h.dias = d; if d > 0 { colaPlazo.async { h.aplicarLimite() } } }
    /// Último tipo elegido: lo usan el botón Capturar y el atajo.
    @Published var tipo = Modo(rawValue: leer("tipo", "")) ?? .area { didSet { guardar("tipo", tipo.rawValue) } }
    /// Segundos del botón Programar y el último valor escrito a mano.
    @Published var espera = Espera.validar("\(leer("espera", 5))") ?? 5 { didSet { guardar("espera", espera) } }
    @Published var esperaPropia = Espera.validar("\(leer("esperaPropia", 15))") ?? 15 { didSet { guardar("esperaPropia", esperaPropia) } }
    var pantallaPedida: Bool { get { Self.leer("pantallaPedida", false) } set { guardar("pantallaPedida", newValue) } }
    /// El principal y el segundo; nil si la persona lo ha quitado.
    @Published var atajo = atajoGuardado(0) { didSet { guardar("atajo.1", atajo?.guardada ?? "no"); Atajo.yo.aplicar() } }
    @Published var atajo2 = atajoGuardado(1) { didSet { guardar("atajo.2", atajo2?.guardada ?? "no"); Atajo.yo.aplicar() } }
    /// La primera versión tenía un solo atajo, en «atajo». Si no se había cambiado, ahora hay dos; si se había elegido otro, se respeta y es el único.
    static func atajoGuardado(_ i: Int) -> Combinacion? {
        let s = leer("atajo.\(i + 1)", "")
        if s == "no" { return nil }
        if let c = Combinacion(guardada: s) { return c }
        if !leer("atajoActivo", true) { return nil }
        if let v = Combinacion(guardada: leer("atajo", "")), v != .primera { return i == 0 ? v : nil }
        return i == 0 ? .inicial : .primera
    }
    @Published var carpetaElegida: String? = almacen.string(forKey: "carpeta") { didSet { guardar("carpeta", carpetaElegida ?? "") } }

    var carpeta: URL {
        if let r = Entorno.raiz { return r.appendingPathComponent("Guardadas") }
        if let c = carpetaElegida, !c.isEmpty { return URL(fileURLWithPath: c) }
        return FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent(Marca.nombre)
    }
    /// Última zona capturada, en puntos de su pantalla.
    var ultima: (UInt32, CGRect)? {
        get {
            guard let a = Self.almacen.object(forKey: "ultima") as? [Double], a.count == 5 else { return nil }
            return (UInt32(a[0]), CGRect(x: a[1], y: a[2], width: a[3], height: a[4]))
        }
        set { if let n = newValue { guardar("ultima", [Double(n.0), Double(n.1.minX), Double(n.1.minY), Double(n.1.width), Double(n.1.height)]) } }
    }
    func aplicar() { NSApp.appearance = apariencia == .sistema ? nil : NSAppearance(named: apariencia == .claro ? .aqua : .darkAqua) }
}
