import CoreGraphics
import Foundation

/// Une los fotogramas de una zona que la persona va desplazando.
///
/// Cada fila se resume en 64 medias de gris. Con eso se busca cuántos píxeles se movió el contenido respecto al fotograma
/// anterior y se añaden solo las filas nuevas. Las franjas fijas de arriba y abajo (cabeceras y barras) salen una sola vez.
public final class UnionLarga {
    public enum Resultado: Equatable {
        case primera
        case anadida(Int)
        case sinCambios
        /// Se volvió a una parte ya capturada.
        case yaVista
        /// No encaja con lo anterior: se movió demasiado deprisa. Se arregla volviendo un poco atrás.
        case perdida
        case llena
    }

    private static let N = 64
    private let maxPixeles: Int
    private var ancho = 0, alto = 0
    private var espacio = Imagen.srgb
    private var datos = Data()
    private var previa: [UInt8] = []
    private var honda: [UInt8] = []      // último fotograma que añadió filas
    private var yPrevia = 0, yHonda = 0
    private var fin = 0                  // filas ya guardadas
    private var pie = Int.max
    private(set) public var fotogramas = 0

    public init(maxPixeles: Int = 60_000_000) { self.maxPixeles = maxPixeles }

    /// Alto que tendría la imagen si se terminase ahora.
    public var altoTotal: Int { fin == 0 ? alto : yHonda + alto }

    public func anadir(_ i: CGImage) -> Resultado {
        if alto == 0 {
            espacio = Imagen.espacio(i)
            guard let b = Imagen.bytes(i, espacio: espacio) else { return .perdida }
            ancho = i.width; alto = i.height
            previa = firma(b); honda = b; fotogramas = 1
            return .primera
        }
        guard i.width == ancho, i.height == alto, let b = Imagen.bytes(i, espacio: espacio) else { return .perdida }
        let nueva = firma(b)
        guard let m = movimiento(previa, nueva) else { return .perdida }
        fotogramas += 1
        guard m.d != 0 else { return .sinCambios }
        previa = nueva; yPrevia += m.d
        pie = min(pie, m.pie)
        if fin == 0 { anotar(honda, 0, alto - pie) }
        let hasta = yPrevia + alto - pie
        guard hasta > fin else { return .yaVista }
        let desde = fin - yPrevia
        guard desde >= 0 else { return .perdida }
        if (hasta + pie) * ancho > maxPixeles { return .llena }
        let n = hasta - fin
        anotar(b, desde, alto - pie)
        honda = b; yHonda = yPrevia
        return .anadida(n)
    }

    public func imagen() -> CGImage? {
        guard alto > 0 else { return nil }
        if fin == 0 { return Imagen.desdeBytes(Data(honda), ancho, alto, espacio: espacio) }
        var d = datos
        let r = (fin - yHonda) * ancho * 4
        if r < honda.count { d.append(contentsOf: honda[r...]) }
        return Imagen.desdeBytes(d, ancho, d.count / (ancho * 4), espacio: espacio)
    }

    private func anotar(_ b: [UInt8], _ desde: Int, _ hasta: Int) {
        guard hasta > desde else { return }
        datos.append(contentsOf: b[(desde * ancho * 4)..<(hasta * ancho * 4)])
        fin += hasta - desde
    }

    private func firma(_ b: [UInt8]) -> [UInt8] {
        let n = Self.N
        var f = [UInt8](repeating: 0, count: alto * n)
        let bordes = (0...n).map { $0 * ancho / n }
        b.withUnsafeBufferPointer { p in
            f.withUnsafeMutableBufferPointer { s in
                for y in 0..<alto {
                    let fila = y * ancho * 4
                    for k in 0..<n {
                        let x0 = bordes[k], x1 = max(bordes[k + 1], x0 + 1)
                        var t = 0
                        var q = fila + min(x0, ancho - 1) * 4
                        for _ in x0..<x1 {
                            t &+= Int(p[q]) &* 2 &+ Int(p[q + 1]) &* 5 &+ Int(p[q + 2])
                            q += 4
                            if q >= p.count { q = p.count - 4 }
                        }
                        s[y * n + k] = UInt8(t / ((x1 - x0) * 8))
                    }
                }
            }
        }
        return f
    }

    /// Filas que subió el contenido entre dos fotogramas, y cuántas de abajo no se movieron. `nil` si no encajan.
    private func movimiento(_ a: [UInt8], _ b: [UInt8]) -> (d: Int, pie: Int)? {
        let n = Self.N, h = alto, tol = 2
        return a.withUnsafeBufferPointer { a in b.withUnsafeBufferPointer { b in
            func quieta(_ y: Int) -> Bool {
                for k in 0..<n where abs(Int(a[y * n + k]) - Int(b[y * n + k])) > tol { return false }
                return true
            }
            var c = 0; while c < h, quieta(c) { c += 1 }
            if c == h { return (0, h) }
            var p = 0; while p < h - c, quieta(h - 1 - p) { p += 1 }
            // Columnas que cambian: una barra lateral fija no debe pesar en la búsqueda.
            var viva = [Int](repeating: 0, count: n)
            for y in c..<(h - p) { for k in 0..<n where abs(Int(a[y * n + k]) - Int(b[y * n + k])) > tol { viva[k] = 1 } }
            let col = (0..<n).filter { viva[$0] == 1 }
            let y0 = c, y1 = h - p, zona = y1 - y0
            guard zona >= 8 else { return (0, p) }
            // Textura: cuánto cambia cada fila respecto a la siguiente. Las filas lisas no dicen nada del desplazamiento.
            func textura(_ f: UnsafeBufferPointer<UInt8>, _ y: Int) -> Int {
                guard y + 1 < h else { return 0 }
                var t = 0; for k in col { t += abs(Int(f[y * n + k]) - Int(f[(y + 1) * n + k])) }
                return t
            }
            let tb = (0..<h).map { $0 >= y0 && $0 < y1 ? textura(b, $0) : 0 }
            func dif(_ yb: Int, _ ya: Int) -> Int {
                var t = 0
                for k in col { t &+= min(abs(Int(b[yb * n + k]) &- Int(a[ya * n + k])), 60) }
                return t
            }
            // Muestra: la fila con más textura de cada tramo.
            let tramos = min(180, zona)
            var filas: [Int] = []
            for t in 0..<tramos {
                let i = y0 + t * zona / tramos, j = max(i + 1, y0 + (t + 1) * zona / tramos)
                if let m = (i..<j).max(by: { tb[$0] < tb[$1] }), tb[m] > 0 { filas.append(m) }
            }
            let total = filas.reduce(0) { $0 + tb[$1] }
            guard total > 0 else { return nil }
            func nota(_ d: Int, _ fs: [Int], _ total: Int) -> Double {
                var s = 0, t = 0
                for y in fs { let o = y + d; if o >= y0, o < y1 { s += dif(y, o); t += tb[y] } }
                guard t * 12 > total else { return .infinity }
                return Double(s) / Double(t) + 0.03 * Double(abs(d)) / Double(zona)
            }
            let minimo = max(8, zona / 10)
            var mejores: [(Double, Int)] = []
            for d in -(zona - minimo)...(zona - minimo) where d != 0 {
                let v = nota(d, filas, total)
                if mejores.count < 6 { mejores.append((v, d)); mejores.sort { $0.0 < $1.0 } }
                else if v < mejores[5].0 { mejores[5] = (v, d); mejores.sort { $0.0 < $1.0 } }
            }
            let todas = (y0..<y1).filter { tb[$0] > 0 }, tt = todas.reduce(0) { $0 + tb[$1] }
            var fino = (Double.infinity, 0)
            for (_, d) in mejores { let v = nota(d, todas, tt); if v < fino.0 { fino = (v, d) } }
            let quieto = nota(0, todas, tt)
            // Algo cambió sin desplazarse (un cursor, un vídeo pequeño).
            if quieto < 0.35, quieto <= fino.0 { return (0, p) }
            return fino.0 < 0.4 ? (fino.1, p) : nil
        } }
    }
}
