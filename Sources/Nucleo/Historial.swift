import CoreGraphics
import Foundation
import ImageIO

public protocol Papelera { @discardableResult func tirar(_ u: URL) throws -> URL? }
public struct PapeleraSistema: Papelera {
    public init() {}
    public func tirar(_ u: URL) throws -> URL? { var r: NSURL?; try FileManager.default.trashItem(at: u, resultingItemURL: &r); return r as URL? }
}
/// Papelera de mentira para las pruebas.
public struct PapeleraDeCarpeta: Papelera {
    let c: URL
    public init(_ c: URL) { self.c = c }
    public func tirar(_ u: URL) throws -> URL? {
        try FileManager.default.createDirectory(at: c, withIntermediateDirectories: true)
        let d = c.appendingPathComponent("\(UUID().uuidString.prefix(6)) \(u.lastPathComponent)")
        try FileManager.default.moveItem(at: u, to: d); return d
    }
}

public struct Ficha: Codable, Identifiable, Equatable {
    public var id: String { archivo }
    public let archivo: String
    public let fecha: Date
    public let ancho: Int, alto: Int
    public var bytes: Int
    public var modo: String
    public var texto: String
    /// Segundos, si es un vídeo.
    public var duracion: Double?
    public var esVideo: Bool { archivo.hasSuffix(".mp4") }
    public init(archivo: String, fecha: Date, ancho: Int, alto: Int, bytes: Int, modo: String, texto: String, duracion: Double? = nil) {
        self.duracion = duracion; self.archivo = archivo; self.fecha = fecha; self.ancho = ancho; self.alto = alto; self.bytes = bytes; self.modo = modo; self.texto = texto
    }
}

/// Capturas guardadas en este Mac. Cada una es un PNG o un MP4 normal; su texto y su miniatura van en una carpeta aparte que se puede rehacer.
public final class Historial {
    public let carpeta: URL
    private let papelera: Papelera
    private let cola = DispatchQueue(label: "historial")
    private var lista: [Ficha] = []          // de la más nueva a la más antigua
    private var claves: [String: String] = [:]
    private var cargado = false
    /// La última borrada y el texto que se terminó de leer después, por si se deshace.
    private var borrada: String?, textoTarde: String?
    /// Tope en bytes; al pasarlo, las más antiguas van a la Papelera.
    public var limite: Int
    /// Días que se conserva una captura; 0 es para siempre. Se mira al abrir y al guardar.
    public var dias = 0
    /// Las que están a la vista, fijadas o abiertas: no caducan mientras tanto.
    private var protegidas: Set<String> = []
    /// Se cambia en las pruebas.
    public var reloj: () -> Date = { Date() }
    /// Los vídeos ocupan mucho más y llevan su propio tope: uno largo no debe echar las capturas.
    public var limiteVideos: Int { limite * 10 }
    public var alCambiar: (() -> Void)?

    public init(_ c: URL, papelera: Papelera, limite: Int = 1_000_000_000) { carpeta = c; self.papelera = papelera; self.limite = limite }

    private var indice: URL { carpeta.appendingPathComponent(".indice") }
    private func ficha(_ a: String) -> URL { indice.appendingPathComponent(a + ".json") }
    public func miniatura(_ f: Ficha) -> URL { indice.appendingPathComponent(f.archivo + ".mini.png") }
    public func url(_ f: Ficha) -> URL { carpeta.appendingPathComponent(f.archivo) }

    static func clave(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "es")) }

    private func cargar() {
        guard !cargado else { return }
        cargado = true
        let fm = FileManager.default
        let archivos = ((try? fm.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: [.fileSizeKey, .creationDateKey], options: .skipsHiddenFiles)) ?? []).filter { ["png", "mp4"].contains($0.pathExtension) }
        for u in archivos {
            let n = u.lastPathComponent
            if let d = try? Data(contentsOf: ficha(n)), let f = try? JSONDecoder().decode(Ficha.self, from: d) { lista.append(f) }
            else if u.pathExtension == "mp4" {
                guard let d = Video.datos(u) else { continue }
                let v = try? u.resourceValues(forKeys: [.fileSizeKey, .creationDateKey])
                lista.append(Ficha(archivo: n, fecha: v?.creationDate ?? .distantPast, ancho: Int(d.tamano.width), alto: Int(d.tamano.height), bytes: v?.fileSize ?? 0, modo: Modo.grabar.rawValue, texto: "", duracion: d.duracion))
            }
            else if let s = CGImageSourceCreateWithURL(u as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] {
                let v = try? u.resourceValues(forKeys: [.fileSizeKey, .creationDateKey])
                lista.append(Ficha(archivo: n, fecha: v?.creationDate ?? .distantPast, ancho: p[kCGImagePropertyPixelWidth] as? Int ?? 0, alto: p[kCGImagePropertyPixelHeight] as? Int ?? 0, bytes: v?.fileSize ?? 0, modo: "area", texto: ""))
            }
        }
        lista.sort { $0.fecha > $1.fecha }
        for f in lista { claves[f.archivo] = Self.clave(f.texto + " " + f.archivo) }
    }

    private func ponerMini(_ d: Data, _ f: Ficha) { try? d.write(to: miniatura(f), options: .atomic); Privado.archivo(miniatura(f)) }
    private func guardarFicha(_ f: Ficha) {
        try? Privado.carpeta(indice)
        if let d = try? JSONEncoder().encode(f) { try? d.write(to: ficha(f.archivo), options: .atomic); Privado.archivo(ficha(f.archivo)) }
        claves[f.archivo] = Self.clave(f.texto + " " + f.archivo)
    }

    @discardableResult
    public func anadir(_ i: CGImage, modo: Modo, fecha: Date = Date(), escala: CGFloat = 2) throws -> Ficha {
        let d = try Exportar.datos(i, .png, escala: escala)
        let mini = try Exportar.datos(Imagen.reducir(i.height > i.width * 2 ? (Imagen.recortar(i, CGRect(x: 0, y: 0, width: i.width, height: i.width * 2)) ?? i) : i, lado: 480), .png)
        let f = try cola.sync { () -> Ficha in
            cargar()
            try Privado.carpeta(carpeta)
            let u = try Exportar.escribir(d, en: carpeta, nombre: Exportar.nombre(fecha), ext: "png"); Privado.archivo(u)
            let f = Ficha(archivo: u.lastPathComponent, fecha: fecha, ancho: i.width, alto: i.height, bytes: d.count, modo: modo.rawValue, texto: "")
            guardarFicha(f)
            ponerMini(mini, f)
            lista.insert(f, at: lista.firstIndex { $0.fecha <= fecha } ?? lista.count)
            podar(salvo: f.archivo)
            return f
        }
        alCambiar?()
        return f
    }

    /// Mueve al historial un MP4 ya terminado.
    @discardableResult
    public func anadirVideo(_ mp4: URL, cartel: CGImage, duracion: Double, fecha: Date = Date()) throws -> Ficha {
        let mini = try Exportar.datos(Imagen.reducir(cartel, lado: 480), .png)
        let f = try cola.sync { () -> Ficha in
            cargar()
            try Privado.carpeta(carpeta)
            let u = try Exportar.mover(mp4, a: carpeta, nombre: Exportar.nombreVideo(fecha), ext: "mp4"); Privado.archivo(u)
            let f = Ficha(archivo: u.lastPathComponent, fecha: fecha, ancho: cartel.width, alto: cartel.height, bytes: (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0, modo: Modo.grabar.rawValue, texto: "", duracion: duracion)
            guardarFicha(f)
            ponerMini(mini, f)
            lista.insert(f, at: lista.firstIndex { $0.fecha <= fecha } ?? lista.count)
            podar(salvo: f.archivo)
            return f
        }
        alCambiar?()
        return f
    }

    public func ponerTexto(_ archivo: String, _ t: String) {
        cola.sync {
            cargar()
            guard let i = lista.firstIndex(where: { $0.archivo == archivo }) else { if archivo == borrada { textoTarde = t }; return }
            lista[i].texto = t; guardarFicha(lista[i])
        }
        alCambiar?()
    }

    /// Las que contienen todas las palabras, sin distinguir tildes ni mayúsculas.
    public func buscar(_ s: String = "") -> [Ficha] {
        cola.sync {
            cargar()
            let p = Self.clave(s).split(whereSeparator: \.isWhitespace)
            return p.isEmpty ? lista : lista.filter { f in let c = claves[f.archivo] ?? ""; return p.allSatisfy { c.contains($0) } }
        }
    }

    public var ocupado: Int { ocupado(videos: false) }
    public func ocupado(videos: Bool) -> Int { cola.sync { cargar(); return lista.reduce(0) { $0 + ($1.esVideo == videos ? $1.bytes : 0) } } }

    /// Devuelve la ficha al día, con su texto, y dónde quedó en la Papelera, para poder deshacer.
    @discardableResult
    public func borrar(_ f: Ficha) throws -> (ficha: Ficha, papelera: URL?) {
        let r = try cola.sync { () -> (Ficha, URL?) in
            cargar(); let a = lista.first { $0.archivo == f.archivo } ?? f
            let u = try quitar(f); borrada = f.archivo; textoTarde = nil; return (a, u)
        }
        alCambiar?()
        return r
    }

    /// Devuelve una captura desde la Papelera.
    public func recuperar(_ f: Ficha, desde u: URL) throws {
        try cola.sync {
            let d = url(f)
            guard !FileManager.default.fileExists(atPath: d.path) else { throw CocoaError(.fileWriteFileExists) }
            try FileManager.default.moveItem(at: u, to: d)
            var f = f
            if borrada == f.archivo { if let t = textoTarde { f.texto = t }; borrada = nil; textoTarde = nil }
            guardarFicha(f)
            if let i = f.esVideo ? Video.cartel(d) : Exportar.leer(d), let m = try? Exportar.datos(Imagen.reducir(i, lado: 480), .png) { ponerMini(m, f) }
            lista.insert(f, at: lista.firstIndex { $0.fecha <= f.fecha } ?? lista.count)
        }
        alCambiar?()
    }

    private func quitar(_ f: Ficha) throws -> URL? {
        let u = url(f)
        let r = FileManager.default.fileExists(atPath: u.path) ? try papelera.tirar(u) : nil
        // El texto leído y la miniatura son copias de la captura: no deben quedarse atrás.
        try? FileManager.default.removeItem(at: ficha(f.archivo)); try? FileManager.default.removeItem(at: miniatura(f))
        lista.removeAll { $0.archivo == f.archivo }; claves[f.archivo] = nil
        return r
    }

    public func proteger(_ s: Set<String>) { cola.async { self.protegidas = s } }
    /// Las que se irían a la Papelera con ese plazo.
    public func caducadas(_ d: Int) -> [Ficha] { cola.sync { cargar(); return pasadas(d) } }
    private func pasadas(_ d: Int) -> [Ficha] {
        guard d > 0 else { return [] }
        let corte = reloj().addingTimeInterval(-Double(d) * 86400)
        return lista.filter { $0.fecha < corte && !protegidas.contains($0.archivo) }
    }

    private func podar(salvo: String) {
        for f in pasadas(dias) where f.archivo != salvo { _ = try? quitar(f) }
        for (videos, tope) in [(false, limite), (true, limiteVideos)] {
            var t = lista.reduce(0) { $0 + ($1.esVideo == videos ? $1.bytes : 0) }
            for f in lista.reversed() where t > tope && f.esVideo == videos && f.archivo != salvo { if (try? quitar(f)) != nil { t -= f.bytes } }
        }
    }
    /// Retira lo que pasa del tamaño o del plazo.
    public func aplicarLimite() { cola.sync { cargar(); podar(salvo: "") }; alCambiar?() }
}
