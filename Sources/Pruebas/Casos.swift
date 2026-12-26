import AppKit
import ImageIO
import Nucleo
import PDFKit

let pagina = Demo.pagina()

func unir(_ ys: [Int], alto: Int = 1200, cabecera: Int = 0, pie: Int = 0, retoque: ((CGImage, Int) -> CGImage)? = nil) -> (CGImage?, [UnionLarga.Resultado]) {
    let u = UnionLarga()
    var r: [UnionLarga.Resultado] = []
    for (i, y) in ys.enumerated() {
        var f = Demo.fotograma(pagina, y: y, alto: alto, cabecera: cabecera, pie: pie)!
        if let retoque { f = retoque(f, i) }
        r.append(u.anadir(f))
    }
    return (u.imagen(), r)
}
func original(_ hasta: Int) -> CGImage { Imagen.recortar(pagina, CGRect(x: 0, y: 0, width: pagina.width, height: hasta))! }

func casosUnion() {
    caso("Larga: une píxel a píxel con pasos irregulares") {
        let ys = [0, 137, 141, 402, 900, 1391, 1392, 2100, 2850, 3333, 4100, pagina.height - 1200]
        let (i, r) = unir(ys)
        comprobar(i != nil && iguales(i!, pagina), "idéntica al original", "\(i?.height ?? 0) de \(pagina.height), \(r)")
    }
    caso("Larga: cabecera y pie fijos salen una sola vez") {
        let ys = Array(stride(from: 0, through: 3000, by: 300)), (i, r) = unir(ys, cabecera: 90, pie: 70)
        comprobar(i?.height == 3000 + 1200, "alto", "\(i?.height ?? 0) \(r)")
        if let i, i.height == 4200 {
            let medio = Imagen.recortar(i, CGRect(x: 0, y: 90, width: i.width, height: 4040))!
            comprobar(iguales(medio, original(4040)), "contenido intacto entre cabecera y pie")
            let f = Demo.fotograma(pagina, y: 3000, alto: 1200)!
            comprobar(iguales(Imagen.recortar(i, CGRect(x: 0, y: 4130, width: i.width, height: 70))!, Imagen.recortar(f, CGRect(x: 0, y: 1130, width: i.width, height: 70))!), "pie al final")
        }
    }
    caso("Larga: volver atrás y seguir no duplica") {
        let (i, r) = unir([0, 400, 800, 500, 200, 700, 1100, 1500])
        comprobar(i != nil && iguales(i!, original(2700)), "igual", "\(i?.height ?? 0) \(r)")
        comprobar(r[3] == .yaVista && r[4] == .yaVista, "avisa de lo ya visto", "\(r)")
    }
    caso("Larga: un salto demasiado grande se avisa y se recupera") {
        let (i, r) = unir([0, 500, 2900, 700, 1200])
        comprobar(r[2] == .perdida, "detecta el salto", "\(r)")
        comprobar(i != nil && iguales(i!, original(2400)), "se recupera", "\(i?.height ?? 0)")
    }
    caso("Larga: sin desplazamiento y cursor parpadeando") {
        let (i, r) = unir([0, 0, 0, 350, 350]) { f, n in
            guard n % 2 == 1 else { return f }
            let g = Imagen.contexto(f.width, f.height)!; Imagen.dibujar(f, CGRect(x: 0, y: 0, width: f.width, height: f.height), en: g)
            g.setFillColor(CGColor(gray: 0, alpha: 1)); g.fill(CGRect(x: 500, y: 600, width: 4, height: 30)); return g.makeImage()!
        }
        comprobar(i?.height == 1550, "alto", "\(i?.height ?? 0) \(r)")
    }
    caso("Larga: barra lateral fija") {
        let (i, r) = unir([0, 310, 640, 900]) { f, _ in
            let g = Imagen.contexto(f.width, f.height)!; Imagen.dibujar(f, CGRect(x: 0, y: 0, width: f.width, height: f.height), en: g)
            g.setFillColor(CGColor(gray: 0.9, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: 220, height: f.height))
            g.setFillColor(CGColor(gray: 0.2, alpha: 1)); for k in 0..<20 { g.fill(CGRect(x: 30, y: 40 + k * 52, width: 80 + k * 5, height: 14)) }
            return g.makeImage()!
        }
        comprobar(i?.height == 2100, "alto", "\(i?.height ?? 0) \(r)")
        if let i, i.height == 2100 { comprobar(iguales(Imagen.recortar(i, CGRect(x: 240, y: 0, width: 700, height: 2100))!, Imagen.recortar(pagina, CGRect(x: 240, y: 0, width: 700, height: 2100))!), "contenido igual") }
    }
    caso("Larga: una sola imagen y límite de tamaño") {
        let (i, _) = unir([600]); comprobar(i?.height == 1200, "una")
        let u = UnionLarga(maxPixeles: 1000 * 1500)
        _ = u.anadir(Demo.fotograma(pagina, y: 0, alto: 1200, cabecera: 0, pie: 0)!)
        _ = u.anadir(Demo.fotograma(pagina, y: 200, alto: 1200, cabecera: 0, pie: 0)!)
        comprobar(u.anadir(Demo.fotograma(pagina, y: 500, alto: 1200, cabecera: 0, pie: 0)!) == .llena, "llena")
        comprobar(u.imagen().map { iguales($0, original(1400)) } == true, "conserva lo unido")
    }
    caso("Larga: velocidad por fotograma de 2400 × 1600") {
        let p = Demo.pagina(ancho: 2400), u = UnionLarga()
        let fs = (0..<6).map { Demo.fotograma(p, y: $0 * 260, alto: 1600)! }
        let t = Date(); fs.forEach { _ = u.anadir($0) }
        let ms = Date().timeIntervalSince(t) * 1000 / 6
        print("    \(Int(ms)) ms por fotograma"); comprobar(ms < 100, "por debajo de 100 ms", "\(ms)")
    }
}

func casosSeleccion() {
    let l = CGRect(x: 0, y: 0, width: 1000, height: 600)
    caso("Selección: crear, límites y proporción") {
        comprobar(Geometria.crear(CGPoint(x: 300, y: 200), CGPoint(x: 100, y: 50), limites: l) == CGRect(x: 100, y: 50, width: 200, height: 150), "hacia atrás")
        comprobar(Geometria.crear(CGPoint(x: 900, y: 500), CGPoint(x: 5000, y: 9000), limites: l) == CGRect(x: 900, y: 500, width: 100, height: 100), "no sale de la pantalla")
        let r = Geometria.crear(CGPoint(x: 100, y: 100), CGPoint(x: 5000, y: 200), limites: l, proporcion: 16.0 / 9)
        comprobar(abs(r.width / r.height - 16.0 / 9) < 0.001 && l.contains(r), "16:9 dentro", "\(r)")
        let c = Geometria.crear(CGPoint(x: 500, y: 300), CGPoint(x: 600, y: 350), limites: l, desdeCentro: true)
        comprobar(c == CGRect(x: 400, y: 250, width: 200, height: 100), "desde el centro", "\(c)")
    }
    caso("Selección: los ocho tiradores y mover") {
        let r = CGRect(x: 200, y: 200, width: 300, height: 200)
        for t in Tirador.allCases {
            let p = Geometria.punto(t, r)
            comprobar(Geometria.tirador(en: p, r, radio: 8) == t, "encuentra \(t)")
            comprobar(Geometria.arrastrar(r, t, a: p, limites: l) == r, "\(t) sin mover no cambia")
            let n = Geometria.arrastrar(r, t, a: CGPoint(x: -500, y: -500), limites: l, proporcion: 1.5)
            comprobar(l.insetBy(dx: -0.01, dy: -0.01).contains(n) && (n.height < 1 || abs(n.width / n.height - 1.5) < 0.01), "\(t) con proporción", "\(n)")
        }
        comprobar(Geometria.arrastrar(r, .e, a: CGPoint(x: 150, y: 0), limites: l) == CGRect(x: 150, y: 200, width: 50, height: 200), "cruzar al otro lado")
        comprobar(Geometria.mover(r, 9999, -9999, limites: l) == CGRect(x: 700, y: 0, width: 300, height: 200), "mover con tope")
        comprobar(Geometria.aPixeles(CGRect(x: 10.24, y: 5.5, width: 20.1, height: 9.9), escala: 2) == CGRect(x: 20, y: 11, width: 41, height: 20), "píxeles enteros", "\(Geometria.aPixeles(CGRect(x: 10.24, y: 5.5, width: 20.1, height: 9.9), escala: 2))")
    }
    caso("Medir y color") {
        let g = Imagen.contexto(200, 100)!
        g.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        g.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); g.fill(CGRect(x: 40, y: 20, width: 60, height: 30))
        let i = g.makeImage()!, p = Imagen.pixeles(i)!
        comprobar(Geometria.bordes(p, 50, 30) == CGRect(x: 40, y: 20, width: 60, height: 30), "caja exacta")
        comprobar(Imagen.color(i, 50, 30) == Muestra(r: 255, g: 0, b: 0), "color"); comprobar(Imagen.color(i, 0, 99)?.hex == "#FFFFFF", "hex"); comprobar(Imagen.color(i, 200, 0) == nil, "fuera")
        comprobar(Muestra(r: 139, g: 92, b: 240).hsl == "hsl(259, 83%, 65%)", "hsl", Muestra(r: 139, g: 92, b: 240).hsl)
    }
}

func lisa(_ w: Int, _ h: Int, _ c: CGFloat = 1) -> CGImage {
    let g = Imagen.contexto(w, h)!; g.setFillColor(CGColor(srgbRed: c, green: c, blue: c, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: w, height: h)); return g.makeImage()!
}

func ejemplo(_ t: Herramienta) -> Anotacion {
    var a = Anotacion(t, a: CGPoint(x: 150, y: 120), b: CGPoint(x: 420, y: 300), color: 0xEB5545, grosor: 10, letra: 40)
    if t.esTrazo { a.trazo = [CGPoint(x: 150, y: 150), CGPoint(x: 220, y: 190), CGPoint(x: 300, y: 160), CGPoint(x: 400, y: 250)] }
    if t == .texto { a.texto = "Hola" }
    if t == .imagen { a.foto = Foto(lisa(50, 50, 0.2)) }
    return a
}

func casosEditor() {
    caso("Editor: cada herramienta pinta, y solo en su alcance") {
        let base = Imagen.recortar(Demo.escritorio(), CGRect(x: 300, y: 300, width: 640, height: 480))!
        let limpia = Imagen.pixeles(Pintor.aplanar(Documento(base))!)!
        comprobar(limpia.bytes == Imagen.bytes(base)!, "sin elementos sale igual que la captura")
        for t in Herramienta.allCases where t != .mover && t != .recortar {
            var d = Documento(base); let a = ejemplo(t); d.anotaciones = [a]
            let p = Imagen.pixeles(Pintor.aplanar(d)!)!, z = a.alcance.insetBy(dx: -30, dy: -30)
            var dentro = 0, fuera = 0
            for y in 0..<p.alto { for x in 0..<p.ancho where p.rgb(x, y) != limpia.rgb(x, y) { if z.contains(CGPoint(x: x, y: y)) { dentro += 1 } else { fuera += 1 } } }
            if t == .foco { comprobar(fuera > 100_000, "foco oscurece fuera"); comprobar(p.rgb(285, 210) == limpia.rgb(285, 210), "foco respeta el centro") }
            else { comprobar(dentro > 300 && fuera == 0, "\(t.titulo)", "dentro \(dentro), fuera \(fuera)") }
        }
    }
    caso("Editor: tocar, mover y cambiar de tamaño") {
        for t in Herramienta.allCases where t != .mover && t != .recortar {
            var a = ejemplo(t); let m = a.marco
            let p = t.esTrazo ? a.trazo[1] : t == .paso ? a.a : (t == .rectangulo) ? CGPoint(x: m.minX, y: m.midY) : t == .elipse ? CGPoint(x: m.minX, y: m.midY) : CGPoint(x: m.midX, y: m.midY)
            comprobar(a.contiene(p, holgura: 4), "\(t.titulo) se puede tocar"); comprobar(!a.contiene(CGPoint(x: 5000, y: 5000), holgura: 4), "\(t.titulo) lejos no")
            a.desplazar(30, -20); comprobar(abs(a.marco.minX - m.minX - 30) < 0.01 && abs(a.marco.minY - m.minY + 20) < 0.01, "\(t.titulo) se mueve")
            a.encajar(CGRect(x: 10, y: 10, width: m.width * 2, height: m.height * 2)); comprobar(abs(a.marco.minX - 10) < 2 && abs(a.marco.height - m.height * 2) < 4, "\(t.titulo) crece", "\(a.marco)")
        }
        comprobar(!ejemplo(.rectangulo).contiene(CGPoint(x: 285, y: 210), holgura: 4), "un rectángulo vacío no se toca por dentro")
    }
    caso("Editor: recortar, fondo y proporción") {
        var d = Documento(Demo.escritorio()); d.recorte = CGRect(x: 100.4, y: 80.2, width: 600, height: 400)
        let i = Pintor.aplanar(d)!
        comprobar(iguales(i, Imagen.recortar(d.base.cg, d.recorte)!), "el recorte coincide", "\(i.width)×\(i.height)")
        d.fondo.degradado = Degradado.todos[0]
        for k in [nil, 1, 16.0 / 9, 9.0 / 16] as [CGFloat?] {
            d.fondo.proporcion = k
            let c = Pintor.componer(d), o = Pintor.aplanar(d)!
            comprobar(CGFloat(o.width) == c.total.width && CGFloat(o.height) == c.total.height, "tamaño")
            comprobar(CGRect(origin: .zero, size: c.total).contains(c.contenido), "la captura cabe")
            if let k { comprobar(abs(c.total.width / c.total.height - k) < 0.005, "proporción \(k)", "\(c.total)") }
            let m = Imagen.color(o, o.width / 2, o.height / 2), b = Imagen.color(i, o.width / 2 - Int(c.contenido.minX), o.height / 2 - Int(c.contenido.minY))
            comprobar(m == b, "el centro no cambia", "\(String(describing: m)) \(String(describing: b))")
        }
    }
    caso("Editor: pasos numerados, deshacer y rehacer") {
        var p = Pila(Documento(lisa(400, 300)))
        for _ in 0..<3 { var d = p.actual; var a = ejemplo(.paso); a.numero = d.siguientePaso; d.anotaciones.append(a); p.cambiar(d) }
        comprobar(p.actual.anotaciones.map(\.numero) == [1, 2, 3], "1, 2, 3")
        var d = p.actual; d.borrar(d.anotaciones[0].id); p.cambiar(d); comprobar(p.actual.anotaciones.map(\.numero) == [1, 2], "se renumeran")
        p.deshacer(); comprobar(p.actual.anotaciones.count == 3, "deshacer"); p.rehacer(); comprobar(p.actual.anotaciones.count == 2, "rehacer")
        for _ in 0..<9 { p.deshacer() }; comprobar(p.actual.anotaciones.isEmpty && !p.puedeDeshacer && p.puedeRehacer, "hasta el principio")
        p.cambiar(d); comprobar(!p.puedeRehacer, "un cambio nuevo olvida lo rehecho"); p.cambiar(d); p.deshacer(); comprobar(!p.puedeDeshacer, "sin cambio no se anota")
    }
}

func conSecreto(_ s: String) -> CGImage {
    let g = Imagen.contexto(900, 400)!
    g.setFillColor(CGColor(srgbRed: 0.97, green: 0.97, blue: 0.99, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: 900, height: 400))
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true)
    NSAttributedString(string: s, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 44, weight: .bold), .foregroundColor: NSColor.black]).draw(at: CGPoint(x: 120, y: 160))
    NSGraphicsContext.restoreGraphicsState()
    return g.makeImage()!
}

func casosTapado() {
    let zona = (a: CGPoint(x: 99.3, y: 149.6), b: CGPoint(x: 800.2, y: 230.7))
    let s1 = conSecreto("CLAVE 4821 XKQZ"), s2 = conSecreto("otra 0000 mmmm")
    comprobar(!iguales(s1, s2), "los secretos se distinguen antes de tapar")
    caso("Tapar: el resultado no depende de lo tapado (píxel a píxel)") {
        for t in Herramienta.allCases where t.destruye {
            for fondo in [false, true] {
                func hacer(_ i: CGImage) -> CGImage {
                    var d = Documento(i), a = Anotacion(t, a: zona.a, b: zona.b); a.semilla = 7
                    var l = Anotacion(.lupa, a: CGPoint(x: 300, y: 60), b: CGPoint(x: 560, y: 320)); l.aumento = 2
                    d.anotaciones = [l, a, l]
                    if fondo { d.fondo.degradado = Degradado.todos[1] }
                    return Pintor.aplanar(d)!
                }
                comprobar(iguales(hacer(s1), hacer(s2)), "\(t.titulo)\(fondo ? " con fondo" : "") y lupa encima")
            }
        }
    }
    caso("Tapar: tampoco se filtra en los archivos exportados") {
        for t in Herramienta.allCases where t.destruye {
            func hacer(_ i: CGImage) -> CGImage { var d = Documento(i), a = Anotacion(t, a: zona.a, b: zona.b); a.semilla = 7; d.anotaciones = [a]; return Pintor.aplanar(d)! }
            for f in [Formato.png, .jpg, .heic] { comprobar(try Exportar.datos(hacer(s1), f) == Exportar.datos(hacer(s2), f), "\(t.titulo) en \(f.titulo) idéntico") }
            let pdf = PDFDocument(data: try Exportar.datos(hacer(s1), .pdf))
            comprobar(pdf?.pageCount == 1 && (pdf?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(t.titulo): PDF sin texto oculto")
            comprobar(try Lector.lineas(hacer(s1)).allSatisfy { !$0.texto.contains("4821") && !$0.texto.contains("XKQZ") }, "\(t.titulo): ilegible")
        }
    }
    caso("Tapar: dos zonas juntas no se delatan entre sí") {
        func hacer(_ i: CGImage) -> CGImage {
            var d = Documento(i), a = Anotacion(.pixelar, a: CGPoint(x: 100, y: 150), b: CGPoint(x: 400, y: 230)), b = Anotacion(.desenfocar, a: CGPoint(x: 400, y: 150), b: CGPoint(x: 800, y: 230))
            a.semilla = 1; b.semilla = 2; d.anotaciones = [a, b]; return Pintor.aplanar(d)!
        }
        comprobar(iguales(hacer(s1), hacer(s2)), "iguales")
    }
    caso("Tapar: también cubre una imagen insertada debajo") {
        func hacer(_ i: CGImage) -> CGImage {
            var d = Documento(lisa(900, 400)), f = Anotacion(.imagen, a: .zero, b: CGPoint(x: 900, y: 400)); f.foto = Foto(i)
            var a = Anotacion(.desenfocar, a: zona.a, b: zona.b); a.semilla = 3; d.anotaciones = [f, a]; return Pintor.aplanar(d)!
        }
        comprobar(iguales(hacer(s1), hacer(s2)), "iguales")
    }
    caso("Recortar: lo recortado no está en el archivo") {
        func hacer(_ i: CGImage) throws -> Data { var d = Documento(i); d.recorte = CGRect(x: 0, y: 0, width: 900, height: 140); return try Exportar.datos(Pintor.aplanar(d)!, .png) }
        comprobar(try hacer(s1) == hacer(s2), "iguales")
    }
}

func casosExportar() {
    caso("Exportar: PNG, JPG, HEIC y PDF se vuelven a abrir") {
        let i = Imagen.recortar(Demo.escritorio(), CGRect(x: 200, y: 200, width: 801, height: 603))!
        for f in [Formato.png, .jpg, .heic] {
            let d = try Exportar.datos(i, f), v = Exportar.leer(d)
            comprobar(v?.width == 801 && v?.height == 603, "\(f.titulo) tamaño"); if f == .png, let v { comprobar(iguales(v, i), "PNG sin pérdida") }
            let p = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(d as CFData, nil)!, 0, nil) as! [CFString: Any]
            comprobar(p[kCGImagePropertyDPIWidth] as? Double == 144, "\(f.titulo) densidad", "\(String(describing: p[kCGImagePropertyDPIWidth]))")
            comprobar(p[kCGImagePropertyGPSDictionary] == nil, "\(f.titulo) sin ubicación")
        }
        let pdf = PDFDocument(data: try Exportar.datos(i, .pdf)); comprobar(pdf?.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 400.5, height: 301.5), "PDF tamaño")
        let t = Imagen.contexto(40, 40)!.makeImage()!; let j = Exportar.leer(try Exportar.datos(t, .jpg))!
        comprobar(Imagen.color(j, 5, 5)?.hex == "#FFFFFF", "JPG pone blanco en lo transparente")
        comprobar((try? Exportar.datos(lisa(10, 66_000), .jpg)) == nil, "JPG demasiado alto avisa"); comprobar((try? Exportar.datos(lisa(10, 66_000), .png)) != nil, "PNG alto sí")
    }
    caso("Guardar: nunca sobrescribe, ni con guardados a la vez") {
        let c = temporal.appendingPathComponent("guardar")
        let r = (0..<3).map { try! Exportar.escribir(Data("n\($0)".utf8), en: c, nombre: "Captura: a/b", ext: "png") }
        comprobar(r.map(\.lastPathComponent) == ["Captura. a-b.png", "Captura. a-b 2.png", "Captura. a-b 3.png"], "nombres", "\(r.map(\.lastPathComponent))")
        comprobar(try String(contentsOf: r[0], encoding: .utf8) == "n0", "el primero sigue intacto")
        DispatchQueue.concurrentPerform(iterations: 30) { try! Exportar.escribir(Data("v\($0)".utf8), en: c, nombre: "Vez", ext: "txt") }
        let v = try FileManager.default.contentsOfDirectory(at: c, includingPropertiesForKeys: nil).filter { $0.pathExtension == "txt" }
        comprobar(Set(v.map { try! String(contentsOf: $0, encoding: .utf8) }).count == 30, "30 a la vez, 30 archivos")
    }
}

func casosHistorial() {
    let c = temporal.appendingPathComponent("historial"), basura = temporal.appendingPathComponent("papelera")
    func nuevo(_ l: Int = 1_000_000_000) -> Historial { Historial(c, papelera: PapeleraDeCarpeta(basura), limite: l) }
    caso("Historial: guardar, buscar y volver a abrir") {
        let h = nuevo(), t0 = Date(timeIntervalSince1970: 1_800_000_000)
        for (i, t) in ["Reserva del taller de Cerámica", "Factura de la luz", "Receta: canción y café"].enumerated() {
            let f = try h.anadir(lisa(100 + i, 80, 0.5), modo: .area, fecha: t0.addingTimeInterval(Double(i))); h.ponerTexto(f.archivo, t)
            comprobar(FileManager.default.fileExists(atPath: h.miniatura(f).path), "miniatura")
        }
        let r = nuevo()
        comprobar(r.buscar().map(\.ancho) == [102, 101, 100], "la más nueva primero"); comprobar(r.buscar("ceramica RESERVA").count == 1, "sin tildes ni orden")
        comprobar(r.buscar("cancion").first?.ancho == 102, "canción"); comprobar(r.buscar("luz taller").isEmpty, "todas las palabras")
        let f = try r.anadir(lisa(50, 50), modo: .area, fecha: t0); comprobar(f.archivo.hasSuffix(" 2.png"), "misma hora, otro nombre", f.archivo)
        try r.borrar(f)
    }
    caso("Historial: borrar va a la Papelera, no deja texto atrás y se recupera") {
        let h = nuevo(), f = h.buscar("factura")[0], u = try h.borrar(f).papelera
        comprobar(h.buscar("factura").isEmpty && u != nil && FileManager.default.fileExists(atPath: u!.path), "en la Papelera")
        let resto = try FileManager.default.contentsOfDirectory(atPath: c.appendingPathComponent(".indice").path).filter { $0.hasPrefix(f.archivo) }
        comprobar(resto.isEmpty, "sin restos", "\(resto)")
        try h.recuperar(f, desde: u!); comprobar(nuevo().buscar("factura").count == 1, "recuperada con su texto")
    }
    caso("Historial: sin índice se reconstruye") {
        let d = temporal.appendingPathComponent("suelto"); _ = try Exportar.escribir(try Exportar.datos(lisa(70, 30), .png), en: d, nombre: "Vieja", ext: "png")
        comprobar(Historial(d, papelera: PapeleraDeCarpeta(basura)).buscar("vieja").first?.ancho == 70, "la encuentra")
    }
    caso("Historial: el límite retira las más antiguas y conserva la nueva") {
        let d = temporal.appendingPathComponent("limite"), una = try Exportar.datos(Demo.fotograma(pagina, y: 0, alto: 600)!, .png).count
        let h = Historial(d, papelera: PapeleraDeCarpeta(basura), limite: una * 7 / 2), antes = (try? FileManager.default.contentsOfDirectory(atPath: basura.path).count) ?? 0
        for i in 0..<6 { try h.anadir(Demo.fotograma(pagina, y: 0, alto: 600)!, modo: .area, fecha: Date(timeIntervalSince1970: Double(i) * 60)) }
        comprobar(h.buscar().count == 3 && h.ocupado <= h.limite, "quedan 3", "\(h.buscar().count)"); comprobar(h.buscar().first?.fecha == Date(timeIntervalSince1970: 300), "la nueva sigue")
        comprobar(try FileManager.default.contentsOfDirectory(atPath: basura.path).count == antes + 3, "las otras, en la Papelera")
        h.limite = 10; h.aplicarLimite(); comprobar(h.buscar().isEmpty, "al bajar el límite")
    }
    caso("Historial: las antiguas caducan al abrir y al guardar, salvo las que están a la vista") {
        let d = temporal.appendingPathComponent("caduca"), h = Historial(d, papelera: PapeleraDeCarpeta(basura)), hoy = Date(timeIntervalSince1970: 1_800_000_000), dia = 86400.0; h.reloj = { hoy }
        func van(_ n: Int) -> [Int] { h.caducadas(n).map(\.ancho) }
        for (i, x) in [0.5, 2, 8, 31, 91, 400].enumerated() { let f = try h.anadir(lisa(10 + i, 9), modo: .area, fecha: hoy.addingTimeInterval(-x * dia)); h.ponerTexto(f.archivo, "nota \(i)") }
        comprobar(h.buscar().count == 6 && h.dias == 0 && van(0).isEmpty, "de fábrica no caduca nada"); h.aplicarLimite(); comprobar(h.buscar().count == 6, "ni al abrir")
        comprobar([1, 7, 30, 90].map { van($0).count } == [5, 4, 3, 2], "cuenta las que se irían", "\([1, 7, 30, 90].map { van($0) })"); comprobar(h.buscar().count == 6, "contar no borra")
        let fija = h.buscar().last!; h.proteger([fija.archivo]); comprobar(van(90).count == 1, "la fijada no cuenta")
        let antes = try FileManager.default.contentsOfDirectory(atPath: basura.path).count; h.dias = 30; h.aplicarLimite()
        comprobar(h.buscar().map(\.ancho) == [10, 11, 12, 15], "quedan las recientes y la fijada", "\(h.buscar().map(\.ancho))"); comprobar(try FileManager.default.contentsOfDirectory(atPath: basura.path).count == antes + 2, "las otras, a la Papelera")
        comprobar(try FileManager.default.contentsOfDirectory(atPath: d.appendingPathComponent(".indice").path).count == 8, "sin su texto ni su miniatura")
        h.dias = 7; let r = try h.anadir(lisa(77, 9), modo: .area, fecha: hoy.addingTimeInterval(-50 * dia)); comprobar(h.buscar().map(\.ancho) == [10, 11, 77, 15], "al guardar también, sin tocar la nueva", "\(h.buscar().map(\.ancho))")
        h.proteger([]); h.aplicarLimite(); comprobar(h.buscar().map(\.ancho) == [10, 11] && r.ancho == 77, "al soltarla caduca")
    }
    caso("Permisos: solo su dueño, también lo que ya había, y sin abrir nada") {
        let d = temporal.appendingPathComponent("permisos"), fm = FileManager.default
        func modo(_ u: URL) -> Int { (try? fm.attributesOfItem(atPath: u.path)[.posixPermissions] as? Int) ?? -1 }
        func todos() -> [Int] { [modo(d)] + ((fm.enumerator(atPath: d.path)?.allObjects as? [String]) ?? []).map { modo(d.appendingPathComponent($0)) } }
        let h = Historial(d, papelera: PapeleraDeCarpeta(basura)), f = try h.anadir(lisa(9, 9), modo: .area); h.ponerTexto(f.archivo, "x")
        comprobar(Set(todos()) == [0o700, 0o600] && modo(h.url(f)) == 0o600 && modo(d) == 0o700, "lo nuevo nace cerrado", "\(todos().map { String($0, radix: 8) })")
        let u = try h.borrar(f).papelera!; chmod(u.path, 0o644); try h.recuperar(f, desde: u); comprobar(modo(h.miniatura(f)) == 0o600, "y lo recuperado")
        // Como lo dejó la versión anterior, con un archivo que ni su dueño puede leer: basta el nombre.
        for x in (fm.enumerator(atPath: d.path)?.allObjects as? [String]) ?? [] { let p = d.appendingPathComponent(x); chmod(p.path, x == ".indice" ? 0o755 : 0o644) }; chmod(d.path, 0o755); chmod(h.miniatura(f).path, 0)
        let fuera = temporal.appendingPathComponent("ajeno"); try Data([1]).write(to: fuera); chmod(fuera.path, 0o644); try fm.createSymbolicLink(at: d.appendingPathComponent("enlace"), withDestinationURL: fuera)
        comprobar(Privado.cerrar(d) == 5, "corrige lo que había"); comprobar(modo(h.url(f)) == 0o600 && modo(h.miniatura(f)) == 0o600 && modo(d) == 0o700, "todo cerrado"); comprobar(modo(fuera) == 0o644, "no sigue enlaces"); comprobar(Privado.cerrar(d) == 0, "la segunda vez no toca nada")
        let c = try Exportar.copiar(h.url(f), a: temporal.appendingPathComponent("salida"), nombre: "copia", ext: "png"); comprobar(modo(c) == 0o644, "lo que se saca es un archivo normal")
    }
    caso("Fuera de Spotlight: la carpeta cambia de nombre sin perder nada") {
        let r = temporal.appendingPathComponent("mudanza"), fm = FileManager.default
        // Cada vez se forma de nuevo, como hace la app al abrirse.
        func abrir(_ n: String) -> Historial { Historial(r.appendingPathComponent(n).appendingPathComponent("Historial"), papelera: PapeleraDeCarpeta(basura)) }
        let f = try abrir("Instant").anadir(lisa(33, 9), modo: .area), n = Privado.sinIndice("Instant", en: r)
        comprobar(n.lastPathComponent == "Instant.noindex" && abrir("Instant.noindex").buscar() == [f], "siguen todas")
        let g = try abrir("Instant").anadir(lisa(34, 9), modo: .area); comprobar(abrir("Instant").buscar().count == 2 && abrir("Instant.noindex").buscar().contains(g), "una versión antigua las ve y guarda en el mismo sitio")
        comprobar(Privado.sinIndice("Instant", en: r).path == n.path, "una sola vez"); comprobar(try fm.contentsOfDirectory(atPath: r.path).count == 2, "sin copias")
        comprobar(Privado.sinIndice("Otra", en: r).lastPathComponent == "Otra.noindex", "si es nueva, nace así")
    }
    caso("Historial: buscar entre 2000") {
        let d = temporal.appendingPathComponent("muchas"), i = d.appendingPathComponent(".indice"), png = try Exportar.datos(lisa(4, 4), .png)
        try FileManager.default.createDirectory(at: i, withIntermediateDirectories: true)
        for n in 0..<2000 {
            let a = "c\(n).png"; try png.write(to: d.appendingPathComponent(a))
            try JSONEncoder().encode(Ficha(archivo: a, fecha: Date(timeIntervalSince1970: Double(n)), ancho: 4, alto: 4, bytes: 90, modo: "area", texto: String(repeating: "palabra número \(n) ", count: 60))).write(to: i.appendingPathComponent(a + ".json"))
        }
        let h = Historial(d, papelera: PapeleraDeCarpeta(basura)); var t = Date(); _ = h.buscar(); print("    abrir: \(Int(Date().timeIntervalSince(t) * 1000)) ms")
        t = Date(); let r = h.buscar("numero 1999"); let ms = Date().timeIntervalSince(t) * 1000; print("    buscar: \(Int(ms)) ms")
        comprobar(r.count == 1 && ms < 150, "rápido", "\(r.count) \(ms)")
    }
}

func casosLector() {
    let e = Demo.escritorio(), v = Demo.ventanas[0].marco, nota = Imagen.recortar(e, CGRect(x: v.minX * 2, y: v.minY * 2, width: v.width * 2, height: v.height * 2))!
    caso("Preparar la lectura de texto: una vez por versión de macOS") {
        let n = "es.instant.pruebas", d = UserDefaults(suiteName: n)!; defer { d.removePersistentDomain(forName: n) }
        Lector.preparar(d); comprobar(d.string(forKey: "textoPreparado") == ProcessInfo.processInfo.operatingSystemVersionString, "lee la muestra y lo apunta")
        let t = Date(); Lector.preparar(d); comprobar(Date().timeIntervalSince(t) < 0.01, "la segunda vez no hace nada")
        comprobar(!(try Lector.lineas(nota, rapido: true)).isEmpty, "la lectura rápida también lee")
    }
    caso("Texto y QR en el dispositivo") {
        let t = Lector.texto(try Lector.lineas(nota))
        for p in ["Taller de cerámica", "lucia.ejemplo@example.com", "Teléfono", "48,50"] { comprobar(t.contains(p), "lee «\(p)»", t) }
        comprobar(try Lector.codigos(nota).map(\.valor) == ["https://example.com/taller/entrada-2048"], "QR")
    }
    caso("Datos personales: qué cuenta y qué no") {
        func tipos(_ s: String) -> [DatoPersonal] { Lector.buscarDatos(s).map(\.0) }
        for s in ["ana.perez+x@correo.example.com", "Escribe a jose@ejemplo.do hoy"] { comprobar(tipos(s) == [.correo], s) }
        for s in ["+34 600 123 456", "809-555-0134", "(809) 555-0134", "Tel. 600123456", "+1 829 555 0199"] { comprobar(tipos(s) == [.telefono], s, "\(tipos(s))") }
        for s in ["4111 1111 1111 1111", "5500-0000-0000-0004", "378282246310005", "4111 1111 1111 1112"] { comprobar(tipos(s) == [.tarjeta], s, "\(tipos(s))") }
        for s in ["Paso 3 de 14", "2026-12-25", "25/12/2026", "1.250.000", "48,50 €", "10:00 a 13:00", "12.480", "versión 27.2.1"] { comprobar(tipos(s).isEmpty, "no: \(s)", "\(tipos(s))") }
    }
    caso("Tapar datos personales de una captura entera") {
        let h = try Lector.datosPersonales(nota)
        comprobar(Set(h.map(\.tipo)) == Set(DatoPersonal.allCases), "encuentra los tres", "\(h)")
        var d = Documento(nota); d.anotaciones = h.map { Anotacion(.pixelar, a: $0.marco.origin, b: CGPoint(x: $0.marco.maxX, y: $0.marco.maxY)) }
        let t = Lector.texto(try Lector.lineas(Pintor.aplanar(d)!))
        for p in ["lucia", "@", "600", "4111", "1111", "456"] { comprobar(!t.contains(p), "ya no se lee «\(p)»", t) }
        for p in ["Lucía Ejemplo", "48,50", "Correo"] { comprobar(t.contains(p), "sigue «\(p)»", t) }
    }
    caso("Texto en una captura larga") {
        let t = Lector.texto(try Lector.lineas(pagina)); var faltan: [Int] = []
        for n in 1...14 where t.components(separatedBy: "Paso \(n) de 14").count != 2 { faltan.append(n) }
        comprobar(faltan.isEmpty, "cada paso una vez", "\(faltan)")
    }
}

func casosOrdenes() {
    caso("Direcciones instant://") {
        func o(_ s: String) -> Orden? { Orden(URL(string: s)!) }
        comprobar(o("instant://area") == .modo(.area, espera: nil), "area"); comprobar(o("Instant://Pantalla?espera=5") == .modo(.pantalla, espera: 5), "espera")
        comprobar(o("instant:texto") == .modo(.texto, espera: nil), "sin barras"); comprobar(o("instant://%C3%A1rea") == .modo(.area, espera: nil), "con tilde")
        comprobar(o("instant://historial?buscar=caf%C3%A9") == .historial(busqueda: "café"), "buscar"); comprobar(o("instant://area?espera=99999") == .modo(.area, espera: 3600), "tope"); comprobar(o("instant://inicio") == .inicio, "inicio")
        comprobar(o("instant://borrar") == nil && o("https://area") == nil, "lo desconocido se ignora")
    }
    caso("Segundos escritos a mano y cuenta atrás") {
        comprobar(Espera.validar("1") == 1 && Espera.validar(" 3600 ") == 3600 && Espera.validar("007") == 7, "valen")
        for s in ["", "0", "3601", "-5", "2,5", "2.5", "diez", "99999", "٣", "5 s", "+5"] { comprobar(Espera.validar(s) == nil, "se rechaza «\(s)»") }
        comprobar([Espera.quedan(10, 5), Espera.quedan(10, 5.01), Espera.quedan(10, 5.99), Espera.quedan(10, 9.97), Espera.quedan(10, 12)] == [5, 5, 4, 0, 0], "quedan", "\([Espera.quedan(10, 5), Espera.quedan(10, 5.01), Espera.quedan(10, 5.99), Espera.quedan(10, 9.97), Espera.quedan(10, 12)])")
        comprobar(Espera.reloj(9) == "9" && Espera.reloj(75) == "1:15" && Espera.reloj(3600) == "1:00:00", "reloj")
    }
}
