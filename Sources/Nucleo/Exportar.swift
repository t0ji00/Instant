import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum Formato: String, CaseIterable, Identifiable {
    case png, jpg, heic, pdf
    public var id: String { rawValue }
    public var titulo: String { rawValue.uppercased() }
    public var tipo: UTType { switch self { case .png: .png; case .jpg: .jpeg; case .heic: .heic; case .pdf: .pdf } }
}

public enum FalloArchivo: LocalizedError {
    case codificar(Formato), muyGrande(Formato)
    public var errorDescription: String? {
        switch self {
        case .codificar(let f): "No se pudo crear el archivo \(f.titulo)."
        case .muyGrande(let f): "La captura es demasiado alta para \(f.titulo). Usa PNG o PDF."
        }
    }
}

public enum Exportar {
    public static func datos(_ i: CGImage, _ f: Formato, escala: CGFloat = 2, calidad: Double = 0.9) throws -> Data {
        let d = NSMutableData()
        if f == .pdf {
            var caja = CGRect(x: 0, y: 0, width: CGFloat(i.width) / escala, height: CGFloat(i.height) / escala)
            guard let c = CGDataConsumer(data: d as CFMutableData), let g = CGContext(consumer: c, mediaBox: &caja, nil) else { throw FalloArchivo.codificar(f) }
            g.beginPDFPage(nil); g.draw(i, in: caja); g.endPDFPage(); g.closePDF()
            return d as Data
        }
        if f == .jpg, max(i.width, i.height) > 65_500 { throw FalloArchivo.muyGrande(f) }
        if f == .heic, max(i.width, i.height) > 16_384 { throw FalloArchivo.muyGrande(f) }
        var img = i
        if f == .jpg, let g = Imagen.contexto(i.width, i.height, espacio: Imagen.espacio(i), volteado: false) {
            // JPG no tiene transparencia: se pone sobre blanco.
            let r = CGRect(x: 0, y: 0, width: i.width, height: i.height)
            g.setFillColor(CGColor(gray: 1, alpha: 1)); g.fill(r); g.draw(i, in: r); img = g.makeImage() ?? i
        }
        guard let s = CGImageDestinationCreateWithData(d as CFMutableData, f.tipo.identifier as CFString, 1, nil) else { throw FalloArchivo.codificar(f) }
        var p: [CFString: Any] = [kCGImagePropertyDPIWidth: 72 * escala, kCGImagePropertyDPIHeight: 72 * escala]
        if f != .png { p[kCGImageDestinationLossyCompressionQuality] = calidad }
        CGImageDestinationAddImage(s, img, p as CFDictionary)
        guard CGImageDestinationFinalize(s) else { throw FalloArchivo.codificar(f) }
        return d as Data
    }

    public static func nombre(_ fecha: Date = Date()) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "es_ES_POSIX"); f.dateFormat = "yyyy-MM-dd 'a las' HH.mm.ss"
        return "Captura " + f.string(from: fecha)
    }

    public static func nombreVideo(_ fecha: Date = Date()) -> String { nombre(fecha).replacingOccurrences(of: "Captura", with: "Grabación") }

    /// Mueve sin sobrescribir nunca: si el nombre existe, añade un número.
    public static func mover(_ o: URL, a carpeta: URL, nombre: String, ext: String) throws -> URL { try llevar(o, carpeta, nombre, ext, FileManager.default.moveItem) }
    public static func copiar(_ o: URL, a carpeta: URL, nombre: String, ext: String) throws -> URL { try llevar(o, carpeta, nombre, ext, FileManager.default.copyItem) }
    private static func llevar(_ o: URL, _ carpeta: URL, _ nombre: String, _ ext: String, _ f: (URL, URL) throws -> Void) throws -> URL {
        try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        for n in 1...9999 {
            let u = carpeta.appendingPathComponent(nombre + (n == 1 ? "" : " \(n)")).appendingPathExtension(ext)
            // Lo que sale del historial es privado; en la carpeta de la persona es un archivo normal.
            do { try f(o, u); chmod(u.path, 0o644); return u }
            catch let e as CocoaError where e.code == .fileWriteFileExists { continue }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    /// Escribe sin sobrescribir nunca: si el nombre existe, añade un número.
    @discardableResult
    public static func escribir(_ d: Data, en carpeta: URL, nombre: String, ext: String) throws -> URL {
        try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        let limpio = nombre.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: ".")
        for n in 1...9999 {
            let u = carpeta.appendingPathComponent(limpio + (n == 1 ? "" : " \(n)")).appendingPathExtension(ext)
            do { try d.write(to: u, options: .withoutOverwriting); return u }
            catch let e as CocoaError where e.code == .fileWriteFileExists { continue }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    public static func leer(_ u: URL) -> CGImage? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(s, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
    public static func leer(_ d: Data) -> CGImage? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(s, 0, nil)
    }
}
