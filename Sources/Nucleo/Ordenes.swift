import Foundation

public enum Modo: String, CaseIterable, Identifiable {
    case area, ventana, pantalla, larga, texto, color, medir, grabar
    public var id: String { rawValue }
    public var titulo: String {
        switch self { case .area: "Área"; case .ventana: "Ventana"; case .pantalla: "Pantalla"; case .larga: "Larga"; case .texto: "Texto"; case .color: "Color"; case .medir: "Medir"; case .grabar: "Grabar" }
    }
    public var simbolo: String {
        switch self {
        case .area: "rectangle.dashed"; case .ventana: "macwindow"; case .pantalla: "display"; case .larga: "arrow.up.and.down.text.horizontal"
        case .texto: "text.viewfinder"; case .color: "eyedropper"; case .medir: "ruler"; case .grabar: "record.circle"
        }
    }
}

/// Lo que se puede pedir por instant://… Una dirección solo abre la interfaz: nunca captura, guarda ni borra por sí sola.
public enum Orden: Equatable {
    case modo(Modo, espera: Int?)
    case inicio, repetir, historial(busqueda: String?), ajustes

    public static let esquema = "instant"

    public init?(_ u: URL) {
        guard u.scheme?.lowercased() == Self.esquema, let c = URLComponents(url: u, resolvingAgainstBaseURL: false) else { return nil }
        let n = (c.host ?? "").isEmpty ? c.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) : c.host!
        func dato(_ k: String) -> String? { c.queryItems?.first { $0.name == k }?.value }
        let nombre = (n.removingPercentEncoding ?? n).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        if let m = Modo(rawValue: nombre) {
            self = .modo(m, espera: dato("espera").flatMap(Int.init).map { min(max($0, 0), Espera.rango.upperBound) }); return
        }
        switch nombre {
        case "inicio": self = .inicio
        case "repetir": self = .repetir
        case "historial": self = .historial(busqueda: dato("buscar").map { String($0.prefix(200)) })
        case "ajustes": self = .ajustes
        default: return nil
        }
    }
}

/// Segundos de espera antes de capturar.
public enum Espera {
    public static let fijas = [3, 5, 8, 10], rango = 1...3600
    /// Segundos escritos a mano, o nil si no valen.
    public static func validar(_ s: String) -> Int? {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, t.count <= 4, t.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(t), rango.contains(n) else { return nil }
        return n
    }
    /// Lo que enseña la cuenta: se calcula con la hora de fin, así que no se atrasa.
    public static func quedan(_ fin: Double, _ ahora: Double) -> Int { max(0, Int((fin - ahora - 0.05).rounded(.up))) }
    public static func reloj(_ n: Int) -> String { n < 60 ? "\(n)" : n < 3600 ? String(format: "%d:%02d", n / 60, n % 60) : String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) }
}
