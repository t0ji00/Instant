import CoreGraphics

public enum Tirador: CaseIterable {
    case no, n, ne, e, se, s, so, o
    /// Posición relativa en el rectángulo (0…1), con el origen arriba.
    public var lugar: (x: CGFloat, y: CGFloat) {
        switch self {
        case .no: (0, 0); case .n: (0.5, 0); case .ne: (1, 0); case .e: (1, 0.5)
        case .se: (1, 1); case .s: (0.5, 1); case .so: (0, 1); case .o: (0, 0.5)
        }
    }
}

/// Geometría de la selección. Origen arriba a la izquierda.
public enum Geometria {
    public static func punto(_ t: Tirador, _ r: CGRect) -> CGPoint { CGPoint(x: r.minX + r.width * t.lugar.x, y: r.minY + r.height * t.lugar.y) }

    public static func tirador(en p: CGPoint, _ r: CGRect, radio: CGFloat) -> Tirador? {
        let esquinas: [Tirador] = [.no, .ne, .se, .so]
        if let t = esquinas.first(where: { let q = punto($0, r); return hypot(q.x - p.x, q.y - p.y) <= radio * 1.3 }) { return t }
        guard r.insetBy(dx: -radio, dy: -radio).contains(p) else { return nil }
        // Cada lado entero se puede arrastrar, no solo su punto central.
        if abs(p.y - r.minY) <= radio / 2 { return .n }
        if abs(p.y - r.maxY) <= radio / 2 { return .s }
        if abs(p.x - r.minX) <= radio / 2 { return .o }
        if abs(p.x - r.maxX) <= radio / 2 { return .e }
        return nil
    }

    public static func sujetar(_ p: CGPoint, _ l: CGRect) -> CGPoint { CGPoint(x: min(max(p.x, l.minX), l.maxX), y: min(max(p.y, l.minY), l.maxY)) }

    /// Rectángulo de `a` a `b` dentro de los límites, con proporción fija (ancho/alto) si se pide.
    public static func crear(_ a: CGPoint, _ b: CGPoint, limites: CGRect, proporcion: CGFloat? = nil, desdeCentro: Bool = false) -> CGRect {
        let a = sujetar(a, limites), b = sujetar(b, limites)
        var dx = b.x - a.x, dy = b.y - a.y
        let sx: CGFloat = dx < 0 ? -1 : 1, sy: CGFloat = dy < 0 ? -1 : 1
        var hx = sx > 0 ? limites.maxX - a.x : a.x - limites.minX, hy = sy > 0 ? limites.maxY - a.y : a.y - limites.minY
        if desdeCentro {
            hx = min(limites.maxX - a.x, a.x - limites.minX); hy = min(limites.maxY - a.y, a.y - limites.minY)
        }
        var w = min(abs(dx), hx), h = min(abs(dy), hy)
        if let k = proporcion, k > 0 {
            if w / k >= h { h = w / k } else { w = h * k }
            let q = min(1, hx / max(w, 0.001), hy / max(h, 0.001))
            w *= q; h *= q
        }
        dx = w * sx; dy = h * sy
        if desdeCentro { return CGRect(x: a.x - w, y: a.y - h, width: 2 * w, height: 2 * h) }
        return CGRect(x: min(a.x, a.x + dx), y: min(a.y, a.y + dy), width: w, height: h)
    }

    /// Nuevo rectángulo al llevar un tirador hasta `p`.
    public static func arrastrar(_ r: CGRect, _ t: Tirador, a p: CGPoint, limites: CGRect, proporcion: CGFloat? = nil) -> CGRect {
        let p = sujetar(p, limites), l = t.lugar
        if l.x != 0.5, l.y != 0.5 {
            let fijo = CGPoint(x: l.x == 0 ? r.maxX : r.minX, y: l.y == 0 ? r.maxY : r.minY)
            return crear(fijo, p, limites: limites, proporcion: proporcion)
        }
        var x0 = r.minX, x1 = r.maxX, y0 = r.minY, y1 = r.maxY
        switch t { case .n: y0 = p.y; case .s: y1 = p.y; case .o: x0 = p.x; default: x1 = p.x }
        var n = CGRect(x: min(x0, x1), y: min(y0, y1), width: abs(x1 - x0), height: abs(y1 - y0))
        if let k = proporcion, k > 0 {
            if l.x == 0.5 {
                let w = min(n.height * k, limites.width); n.size.height = w / k
                if t == .n { n.origin.y = r.maxY - n.height }
                n.origin.x = min(max(r.midX - w / 2, limites.minX), limites.maxX - w); n.size.width = w
            } else {
                let h = min(n.width / k, limites.height); n.size.width = h * k
                if t == .o { n.origin.x = r.maxX - n.width }
                n.origin.y = min(max(r.midY - h / 2, limites.minY), limites.maxY - h); n.size.height = h
            }
        }
        return n
    }

    public static func mover(_ r: CGRect, _ dx: CGFloat, _ dy: CGFloat, limites: CGRect) -> CGRect {
        CGRect(x: min(max(r.minX + dx, limites.minX), limites.maxX - r.width), y: min(max(r.minY + dy, limites.minY), limites.maxY - r.height), width: r.width, height: r.height)
    }

    /// Encaja el rectángulo en píxeles enteros de la pantalla.
    public static func aPixeles(_ r: CGRect, escala: CGFloat) -> CGRect {
        let x = (r.minX * escala).rounded(), y = (r.minY * escala).rounded()
        return CGRect(x: x, y: y, width: (r.maxX * escala).rounded() - x, height: (r.maxY * escala).rounded() - y)
    }

    /// Distancia en píxeles desde un punto hasta el primer cambio de color en cada dirección.
    public static func bordes(_ p: Pixeles, _ x: Int, _ y: Int, tolerancia: Int = 10) -> CGRect? {
        guard x >= 0, y >= 0, x < p.ancho, y < p.alto else { return nil }
        let c = p.rgb(x, y)
        func igual(_ x: Int, _ y: Int) -> Bool {
            let q = p.rgb(x, y)
            return abs(Int(q.r) - Int(c.r)) <= tolerancia && abs(Int(q.g) - Int(c.g)) <= tolerancia && abs(Int(q.b) - Int(c.b)) <= tolerancia
        }
        var x0 = x, x1 = x, y0 = y, y1 = y
        while x0 > 0, igual(x0 - 1, y) { x0 -= 1 }
        while x1 < p.ancho - 1, igual(x1 + 1, y) { x1 += 1 }
        while y0 > 0, igual(x, y0 - 1) { y0 -= 1 }
        while y1 < p.alto - 1, igual(x, y1 + 1) { y1 += 1 }
        return CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)
    }
}
