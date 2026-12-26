import AVFoundation
import AppKit
import ImageIO
import Nucleo
import VideoToolbox

func esperar<T>(_ f: @escaping () async throws -> T) throws -> T {
    let s = DispatchSemaphore(value: 0); var r: Result<T, Error>!
    Task.detached { do { r = .success(try await f()) } catch { r = .failure(error) }; s.signal() }
    s.wait(); return try r.get()
}
let W = 640, H = 360, cuadro = CGSize(width: W, height: H)
func lleno(_ r: Int, _ g: Int, _ b: Int, _ w: Int = W, _ h: Int = H) -> CVPixelBuffer {
    var p: CVPixelBuffer?; CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &p)
    CVPixelBufferLockBaseAddress(p!, []); let q = CVPixelBufferGetBaseAddress(p!)!.assumingMemoryBound(to: UInt8.self), f = CVPixelBufferGetBytesPerRow(p!)
    for y in 0..<h { for x in 0..<w { let i = y * f + x * 4; q[i] = UInt8(b); q[i + 1] = UInt8(g); q[i + 2] = UInt8(r); q[i + 3] = 255 } }
    CVPixelBufferUnlockBaseAddress(p!, []); return p!
}
let rojo = lleno(220, 30, 30), verde = lleno(30, 200, 30), azul = lleno(30, 30, 220), negro = lleno(0, 0, 0), blanco = lleno(255, 255, 255)
func tono(_ n: Int, ritmo: Double = 48_000, canales: AVAudioChannelCount = 2, _ f: (Int) -> Float) -> AVAudioPCMBuffer {
    let b = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: ritmo, channels: canales)!, frameCapacity: AVAudioFrameCount(n))!; b.frameLength = AVAudioFrameCount(n)
    for i in 0..<n { let v = f(i); for c in 0..<Int(canales) { b.floatChannelData![c][i] = v } }; return b
}
/// Color del centro del fotograma que se ve en `t`.
func color(_ u: URL, _ t: Double, _ x: Int = W / 2, _ y: Int = H / 2) -> (Int, Int, Int) {
    guard let i = Video.cartel(u, en: t), let m = Imagen.color(i, x, y) else { return (-1, -1, -1) }; return (Int(m.r), Int(m.g), Int(m.b))
}
func es(_ c: (Int, Int, Int), _ r: Int, _ g: Int, _ b: Int, _ m: Int = 45) -> Bool { abs(c.0 - r) < m && abs(c.1 - g) < m && abs(c.2 - b) < m }
func muestras(_ u: URL, pista: Int = 0) throws -> [Float] { try esperar {
    let a = AVURLAsset(url: u), t = try await a.loadTracks(withMediaType: .audio), l = try AVAssetReader(asset: a)
    let o = AVAssetReaderTrackOutput(track: t[pista], outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false]); l.add(o); l.startReading()
    var r: [Float] = []
    while let m = o.copyNextSampleBuffer() {
        guard let b = m.dataBuffer else { continue }; let n = CMBlockBufferGetDataLength(b) / 4, k = Int((m.presentationTimeStamp.seconds * 48_000).rounded())
        if k > r.count { r += [Float](repeating: 0, count: k - r.count) }
        var x = [Float](repeating: 0, count: n); CMBlockBufferCopyDataBytes(b, atOffset: 0, dataLength: n * 4, destination: &x); r += x
    }
    return r
} }
/// Segundos en que empieza cada pitido y cada destello.
func pitidos(_ u: URL) throws -> [Double] { var r: [Double] = [], ultimo = -1.0; for (i, v) in try muestras(u).enumerated() where abs(v) > 0.15 { let t = Double(i) / 48_000; if t - ultimo > 0.2 { r.append(t) }; ultimo = t }; return r }
func destellos(_ u: URL) throws -> [Double] { try esperar {
    let a = AVURLAsset(url: u), l = try AVAssetReader(asset: a), o = AVAssetReaderTrackOutput(track: try await a.loadTracks(withMediaType: .video)[0], outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]); l.add(o); l.startReading()
    var r: [Double] = [], antes = false
    while let m = o.copyNextSampleBuffer() { guard let b = m.imageBuffer else { continue }; CVPixelBufferLockBaseAddress(b, .readOnly); let v = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to: UInt8.self)[CVPixelBufferGetBytesPerRow(b) * 100 + 400]; CVPixelBufferUnlockBaseAddress(b, .readOnly)
        if v > 128, !antes { r.append(m.presentationTimeStamp.seconds) }; antes = v > 128 }
    return r
} }
func archivo(_ s: String) -> URL { temporal.appendingPathComponent("\(UUID().uuidString.prefix(6))-\(s)") }

/// Graba fuera de tiempo real: destello y pitido a la vez en cada instante de `marcas`, con las pausas pedidas.
func grabarMarcas(_ marcas: [Double], hasta: Double, pausas: [(Double, Double)] = [], op: OpcionesVideo = OpcionesVideo(), baile: Bool = false) throws -> URL {
    let u = archivo("m.mov"), g = try Grabador(u, tamano: cuadro, op, tiempoReal: false), T = 5000.0
    var eventos: [(Double, () -> Void)] = []
    for n in 0..<Int(hasta * 30) { let t = Double(n) / 30, luz = marcas.contains { t >= $0 - 0.001 && t < $0 + 0.15 }; eventos.append((t + 0.04, { g.fotograma(luz ? blanco : negro, T + t) })) }
    let trozo = 960
    for n in 0..<Int(hasta * 48_000) / trozo {
        let t0 = Double(n * trozo) / 48_000, d = baile ? Double([0, 3, -4, 2, 5][n % 5]) / 1000 : 0
        for p in op.pistas { eventos.append((t0 + 0.05, { g.sonido(tono(trozo) { i in let t = t0 + Double(i) / 48_000; return marcas.contains { t >= $0 && t < $0 + 0.15 } ? 0.5 * sin(Float(t) * 2 * .pi * 880) : 0 }, T + t0 + d, p) })) }
    }
    // Las órdenes llegan antes que los datos de ese momento, que siempre vienen con retraso.
    for p in pausas { eventos.append((p.0, { g.pausar(T + p.0) })); eventos.append((p.1, { g.seguir(T + p.1) })) }
    for e in eventos.sorted(by: { $0.0 < $1.0 }) { e.1() }
    let d = try esperar { try await g.terminar(T + hasta) }, bien = hasta - pausas.reduce(0) { $0 + $1.1 - $1.0 }
    comprobar(abs(d - bien) < 0.001, "dura lo grabado", "\(d) y no \(bien)"); return u
}
func duraciones(_ u: URL) throws -> (Double, [Double], [Double]) { try esperar {
    let a = AVURLAsset(url: u); var v: [Double] = [], s: [Double] = []
    for t in try await a.loadTracks(withMediaType: .video) { v.append(try await t.load(.timeRange).end.seconds) }
    for t in try await a.loadTracks(withMediaType: .audio) { s.append(try await t.load(.timeRange).end.seconds) }
    return (try await a.load(.duration).seconds, v, s)
} }
func pasar(_ u: URL, _ r: ClosedRange<Double>? = nil, _ c: CodecVideo = .hevc) throws -> URL { let d = archivo("s.mp4"); try esperar { try await Video.mp4(u, rango: r, codec: c, a: d) }; return d }

func casosVideo() {
    caso("Vídeo: las pausas se descuentan de la hora") {
        var l = LineaTiempo(); l.empezar(100); l.pausar(102); comprobar(l.activo(103) == nil && l.duracion(110) == 2, "en pausa no avanza"); l.seguir(105); l.pausar(106); l.seguir(107)
        comprobar(l.activo(101) == 1 && l.activo(105) == 2 && l.activo(108) == 4, "tiempo", "\(String(describing: l.activo(108)))"); comprobar(l.duracion(101.5) == 1.5, "un dato atrasado")
        let t = l.tramos(101, 108); comprobar(t.map(\.de) == [101, 105, 107] && t.map(\.a) == [102, 106, 108] && t.map(\.vez) == [0, 1, 2], "tramos", "\(t)")
    }
    caso("Vídeo: duración con tres pausas y pantalla que cambia mientras tanto") {
        let u = archivo("p.mov"), g = try Grabador(u, tamano: cuadro, OpcionesVideo(), tiempoReal: false)
        for n in 0..<60 { g.fotograma(rojo, 10 + Double(n) / 30) }
        g.pausar(12); g.fotograma(verde, 12.5); g.seguir(13.5)      // al seguir no llega nada nuevo: la pantalla ya estaba verde
        for t in stride(from: 13.6, to: 15.5, by: 0.1) { g.pulso(t) }
        g.pausar(15.5); g.seguir(20); g.fotograma(azul, 20.02); g.pausar(21); g.seguir(21.5); g.pulso(22.4)
        let d = try esperar { try await g.terminar(22.5) }; comprobar(abs(d - 6) < 0.001, "6 s", "\(d)")
        let m = try pasar(u), x = try duraciones(m); comprobar(abs(x.0 - 6) < 0.03 && abs(x.1[0] - 6) < 0.03 && abs(x.2[0] - 6) < 0.03, "imagen y sonido", "\(x)")
        comprobar(es(color(m, 1.9), 220, 30, 30), "antes, rojo", "\(color(m, 1.9))"); comprobar(es(color(m, 2.02), 30, 200, 30), "al seguir, lo que hay ahora", "\(color(m, 2.02))"); comprobar(es(color(m, 4.5), 30, 30, 220), "después, azul", "\(color(m, 4.5))")
    }
    caso("Vídeo: pantalla quieta, un solo fotograma en 8 segundos") {
        let u = archivo("q.mov"), g = try Grabador(u, tamano: cuadro, OpcionesVideo(), tiempoReal: false); g.fotograma(verde, 50); for n in 1..<16 { g.pulso(50 + Double(n) / 2) }
        _ = try esperar { try await g.terminar(58) }; let x = try duraciones(try pasar(u)); comprobar(abs(x.0 - 8) < 0.03 && abs(x.1[0] - 8) < 0.03, "8 s", "\(x)"); comprobar(g.escritos < 12, "casi no escribe", "\(g.escritos)")
    }
    caso("Vídeo: en tiempo real y sin que llegue sonido, no se salta fotogramas") {
        var op = OpcionesVideo(); op.microfono = true; let u = archivo("v.mov"), g = try Grabador(u, tamano: cuadro, op), T = Reloj.ahora; g.latir()
        for n in 0..<240 { let x = T + Double(n) / 60; usleep(useconds_t(max(0, x - Reloj.ahora) * 1e6)); g.fotograma(n % 2 == 0 ? rojo : verde, x) }
        let d = try esperar { try await g.terminar(T + 4) }, x = try duraciones(u); comprobar(g.perdidos == 0 && g.escritos >= 240, "ninguno perdido", "\(g.perdidos) de \(g.escritos)"); comprobar(abs(d - 4) < 0.01 && x.2.allSatisfy { abs($0 - 4) < 0.03 }, "duración", "\(x)")
    }
    caso("Vídeo: el codificador es el de la tarjeta gráfica") {
        for (c, t, w, h) in [("HEVC", kCMVideoCodecType_HEVC, 2880, 1800), ("H.264", kCMVideoCodecType_H264, 2880, 1800)] {
            var s: VTCompressionSession?; let e = VTCompressionSessionCreate(allocator: nil, width: Int32(w), height: Int32(h), codecType: t, encoderSpecification: [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true] as CFDictionary, imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &s)
            comprobar(e == noErr, "\(c) a \(w) × \(h)", "\(e)"); s.map { VTCompressionSessionInvalidate($0) }
        }
        comprobar(CodecVideo.h264.ajustar(5120, 2881) == CGSize(width: 4096, height: 2304), "H.264 se reduce si no cabe", "\(CodecVideo.h264.ajustar(5120, 2881))"); comprobar(CodecVideo.hevc.ajustar(401, 301) == CGSize(width: 400, height: 300), "medida par")
    }
}

func casosSincronia() {
    func revisar(_ u: URL, _ esperado: [Double], _ s: String) throws {
        let a = try pitidos(u), v = try destellos(u)
        comprobar(a.count == esperado.count && v.count == esperado.count, "\(s): están todas", "\(a) \(v)"); guard a.count == v.count, a.count == esperado.count else { return }
        let entre = zip(a, v).map { abs($0 - $1) * 1000 }.max() ?? 0, hora = zip(a, esperado).map { abs($0 - $1) * 1000 }.max() ?? 0
        print(String(format: "    %@: sonido e imagen a %.1f ms como mucho; sonido a %.1f ms de su sitio", s, entre, hora)); comprobar(entre < 20 && hora < 12, "\(s): sincronía", "\(a) \(v)")
    }
    caso("Sincronía: sin pausas, con pausas y recortado") {
        let op = OpcionesVideo(), a = try grabarMarcas([1, 3, 5], hasta: 6, op: op); try revisar(try pasar(a), [1, 3, 5], "seguido")
        let b = try grabarMarcas([1, 4, 8], hasta: 10, pausas: [(2.013, 3.207), (5.5, 7.111)], op: op, baile: true); let m = try pasar(b)
        try revisar(m, [1, 4 - 1.194, 8 - 1.194 - 1.611], "con dos pausas"); try revisar(try pasar(m, 0.5...6), [0.5, 2.306, 4.695], "recortado")
    }
    caso("Sincronía: sonido del Mac y micrófono mezclados, con huecos y otro ritmo") {
        var op = OpcionesVideo(); op.microfono = true; let u = archivo("x.mov"), g = try Grabador(u, tamano: cuadro, op, tiempoReal: false)
        g.sonido(tono(960) { _ in 0.4 }, 99.99, .mac)       // llega antes que la imagen
        // El Mac solo suena en 1…1,2 s; el micrófono, mono a 44,1 kHz, en 3…3,2 s. Lo demás no llega.
        for n in 0..<120 {
            let t = 100 + Double(n) / 30; g.fotograma(negro, t); g.pulso(t)
            if n == 31 { g.sonido(tono(9600) { 0.5 * sin(Float($0) * 0.1) }, 101, .mac) }; if n == 91 { g.sonido(tono(8820, ritmo: 44_100, canales: 1) { 0.5 * sin(Float($0) * 0.1) }, 103, .microfono) }
        }
        _ = try esperar { try await g.terminar(104) }
        let c = try duraciones(u); comprobar(c.2.count == 2, "dos pistas al grabar", "\(c)"); let m = try pasar(u), d = try duraciones(m); comprobar(d.2.count == 1 && abs(d.2[0] - 4) < 0.05, "una al terminar", "\(d)")
        let p = try pitidos(m); comprobar(p.count >= 2 && abs(p[p.count - 2] - 1) < 0.012 && abs(p.last! - 3) < 0.012, "cada uno en su sitio", "\(p)")
        let q = try muestras(m); comprobar(q[Int(3.05 * 48_000)..<Int(3.15 * 48_000)].map(abs).max()! > 0.3, "el micrófono se oye")
    }
}

func casosRecorte() {
    caso("Recorte: duración exacta, primer fotograma correcto y nada de lo quitado") {
        let u = archivo("r.mov"), g = try Grabador(u, tamano: cuadro, OpcionesVideo(), tiempoReal: false)
        // Rojo 0…2 (quieto), verde 2…4, azul 4…6.
        g.fotograma(rojo, 0); g.pulso(1); for n in 0..<60 { g.fotograma(verde, 2 + Double(n) / 30) }; for n in 0..<60 { g.fotograma(azul, 4 + Double(n) / 30) }
        _ = try esperar { try await g.terminar(6) }; let m = try pasar(u)
        for (r, ini, fin) in [(0.7...3.0, rojo, verde), (2.0...4.0, verde, verde), (3.21...5.555, verde, azul)] as [(ClosedRange<Double>, CVPixelBuffer, CVPixelBuffer)] {
            for c in CodecVideo.allCases {
                let x = try pasar(m, r, c), d = try duraciones(x), l = r.upperBound - r.lowerBound; comprobar(abs(d.0 - l) < 0.03 && abs(d.1[0] - l) < 0.03, "\(r) \(c.titulo): dura \(l)", "\(d)")
                func tinta(_ p: CVPixelBuffer) -> (Int, Int, Int) { p === rojo ? (220, 30, 30) : p === verde ? (30, 200, 30) : (30, 30, 220) }
                let a = tinta(ini), b = tinta(fin); comprobar(es(color(x, 0), a.0, a.1, a.2), "empieza bien", "\(color(x, 0))"); comprobar(es(color(x, l - 0.1), b.0, b.1, b.2), "acaba bien", "\(color(x, l - 0.1))")
                // Se leen todos los fotogramas del archivo, también los que un reproductor no enseñaría.
                let ts = try esperar { () -> [Double] in let a = AVURLAsset(url: x), l = try AVAssetReader(asset: a), o = AVAssetReaderTrackOutput(track: try await a.loadTracks(withMediaType: .video)[0], outputSettings: nil); l.add(o); l.startReading(); var r: [Double] = []; while let s = o.copyNextSampleBuffer() { if s.numSamples > 0 { r.append(s.presentationTimeStamp.seconds) } }; return r }
                comprobar(ts.min()! >= -0.001 && ts.max()! < l, "sin fotogramas de fuera", "\(ts.min()!) \(ts.max()!)")
            }
        }
        comprobar((try? pasar(m, 5.999...6.0)) == nil, "un recorte vacío falla")
    }
    caso("GIF: duración, bucle, tamaño y cada fotograma en su momento") {
        let u = archivo("g.mov"), g = try Grabador(u, tamano: cuadro, OpcionesVideo(), tiempoReal: false)
        // Un cuadrado blanco que salta cada medio segundo sobre fondo azul.
        for n in 0..<90 { let k = n / 15, c = Imagen.contexto(W, H)!; c.setFillColor(CGColor(srgbRed: 0.1, green: 0.1, blue: 0.8, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: W, height: H)); c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 40 + k * 90, y: 100, width: 60, height: 60)); g.fotograma(Demo.bufer(c.makeImage()!, cuadro)!, Double(n) / 30) }
        _ = try esperar { try await g.terminar(4) }     // el último segundo, quieto
        let d = archivo("g.gif"); try esperar { try await Video.gif(u, fps: 12, ancho: 480, a: d) }
        guard let s = CGImageSourceCreateWithURL(d as CFURL, nil) else { comprobar(false, "se abre"); return }
        let n = CGImageSourceGetCount(s); var t = 0.0, mal: [String] = []
        for i in 0..<n {
            let q = (CGImageSourceCopyPropertiesAtIndex(s, i, nil) as! [CFString: Any])[kCGImagePropertyGIFDictionary] as! [CFString: Any], im = CGImageSourceCreateImageAtIndex(s, i, nil)!
            if im.width != 480 || im.height != 270 { mal.append("tamaño \(im.width)") }
            let k = min(5, Int((t + 0.01) / 0.5)); for j in 0..<6 { let c = Imagen.color(im, Int(Double(70 + j * 90) * 0.75), 97)!; if (c.r > 200) != (j == k) { mal.append("fotograma \(i) a \(t): \(j)") } }
            t += q[kCGImagePropertyGIFUnclampedDelayTime] as! Double
        }
        comprobar(n == 6, "solo guarda los cambios", "\(n)"); comprobar(abs(t - 4) < 0.02, "dura 4 s", "\(t)"); comprobar(mal.isEmpty, "contenido", "\(mal.prefix(4))")
        let p = (CGImageSourceCopyProperties(s, nil) as! [CFString: Any])[kCGImagePropertyGIFDictionary] as! [CFString: Any]; comprobar(p[kCGImagePropertyGIFLoopCount] as? Int == 0, "se repite siempre")
        let r = archivo("r.gif"); try esperar { try await Video.gif(u, rango: 1.0...2.0, a: r) }; comprobar(CGImageSourceCreateWithURL(r as CFURL, nil).map(CGImageSourceGetCount) == 2, "recortado")
    }
}

func casosEscena() {
    caso("Teclas: solo atajos, nunca lo escrito ni las contraseñas") {
        func t(_ c: Int, _ s: String, _ m: TeclaVisible.Mods = [], _ seg: Bool = false) -> String? { TeclaVisible.texto(codigo: c, caracter: s, m, segura: seg) }
        comprobar(t(8, "c", .comando) == "⌘C" && t(1, "s", [.control, .mayus, .comando]) == "⌃⇧⌘S" && t(36, "\r") == "↩" && t(123, "", .opcion) == "⌥←", "atajos y especiales")
        for (c, s, m) in [(0, "a", []), (0, "A", .mayus), (19, "@", .opcion), (18, "1", []), (49, " ", []), (51, "", []), (14, "€", [.opcion, .mayus])] as [(Int, String, TeclaVisible.Mods)] { comprobar(t(c, s, m) == nil, "no enseña «\(s)»") }
        for (c, s, m) in [(8, "c", .comando), (36, "\r", []), (0, "a", []), (123, "", [])] as [(Int, String, TeclaVisible.Mods)] { comprobar(t(c, s, m, true) == nil, "con entrada segura, nada: \(c)") }
    }
    caso("Capas: clic, tecla y cámara en su sitio, y desaparecen") {
        var op = OpcionesVideo(); op.clics = true; op.sonido = false
        let u = archivo("c.mov"), g = try Grabador(u, tamano: cuadro, op, tiempoReal: false), e = Escena(escala: 1, acento: CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); g.escena = e
        g.fotograma(negro, 0); var t = 0.0
        while t < 7 { t += 1 / 30.0; if abs(t - 1) < 0.01 { e.clic(CGPoint(x: 100, y: 80), t) }; if abs(t - 3) < 0.01 { e.teclear("⌘C", t) }; if abs(t - 5) < 0.01 { e.moverCamara(centro: CGPoint(x: 0.25, y: 0.5), lado: 0.5); e.ponerCamara(lleno(30, 200, 30, 320, 240)) }; g.pulso(t) }
        _ = try esperar { try await g.terminar(7) }; let m = try pasar(u)
        comprobar(es(color(m, 0.9, 100, 80), 0, 0, 0), "antes, nada"); let c = color(m, 1.1, 100, 80); comprobar(c.0 > 40 && c.1 < 30, "clic donde se pulsó", "\(c)"); comprobar(es(color(m, 1.1, 400, 80), 0, 0, 0), "y no en otro sitio"); comprobar(es(color(m, 1.8, 100, 80), 0, 0, 0), "el clic se va", "\(color(m, 1.8, 100, 80))")
        let i = Video.cartel(m, en: 3.5)!, b = Imagen.bytes(i)!; let abajo = (290..<335).flatMap { y in (280..<360).map { x in Int(b[(y * W + x) * 4]) } }.max()!; comprobar(abajo > 200, "la tecla, abajo en el centro", "\(abajo)"); comprobar(Imagen.bytes(Video.cartel(m, en: 4.8)!)!.enumerated().allSatisfy { $0.offset % 4 == 3 || $0.element < 24 }, "la tecla se va")
        comprobar(es(color(m, 6, 160, 180), 30, 200, 30), "cámara", "\(color(m, 6, 160, 180))"); comprobar(es(color(m, 6, 80, 100), 0, 0, 0), "redonda", "\(color(m, 6, 80, 100))"); comprobar(es(color(m, 6, 500, 180), 0, 0, 0), "solo en su esquina")
        comprobar(g.escritos < 145, "sin nada que mover, no trabaja", "\(g.escritos)")
    }
}

/// Se llama en otro proceso para matarlo a mitad de grabación.
func grabarHastaMorir(_ c: URL) -> Never {
    let t = Taller(c), u = try! t.nueva(escala: 2); var op = OpcionesVideo(); op.microfono = true; op.fps = 30
    let g = try! Grabador(u, tamano: cuadro, op); g.latir(); let T = Reloj.ahora; print("GRABANDO")
    for n in 0... { let x = T + Double(n) / 30; usleep(useconds_t(max(0, x - Reloj.ahora) * 1e6)); g.fotograma([rojo, verde, azul][n / 30 % 3], x); for p in op.pistas { g.sonido(tono(1600) { 0.3 * sin(Float($0) * 0.1) }, x, p) } }
    exit(0)
}
func casosCierre() {
    caso("Cierre: se mata la app a los 5 s y se recupera lo grabado") {
        let c = archivo("taller"); try FileManager.default.createDirectory(at: c, withIntermediateDirectories: true)
        let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]); p.arguments = ["--morir", c.path]; p.standardOutput = o; try p.run()
        _ = o.fileHandleForReading.availableData; let t0 = Date(); usleep(2_500_000)
        let t = Taller(c); comprobar(t.huerfanas().isEmpty, "mientras se graba, nadie la toca"); usleep(useconds_t(max(0, 5 - Date().timeIntervalSince(t0)) * 1e6)); kill(p.processIdentifier, SIGKILL); p.waitUntilExit(); let vivido = Date().timeIntervalSince(t0)
        let h = t.huerfanas(); comprobar(h.count == 1, "la encuentra", "\(h)"); guard let u = h.first else { return }
        comprobar(Taller(c).huerfanas().isEmpty, "solo la recupera uno"); let v = try esperar { try await t.acabar(u) }
        print(String(format: "    grabó %.1f s y se recuperan %.1f s", vivido, v.duracion)); comprobar(v.duracion > vivido - 2.2, "se pierde menos de 2 s", "\(v.duracion) de \(vivido)")
        let d = try duraciones(v.archivo); comprobar(d.2.count == 1 && abs(d.2[0] - d.1[0]) < 1.2, "con su sonido", "\(d)"); comprobar(es(color(v.archivo, 1.5), 30, 200, 30), "y su imagen", "\(color(v.archivo, 1.5))")
        t.quitar(u); comprobar(try FileManager.default.contentsOfDirectory(atPath: c.path).isEmpty, "no deja restos")
    }
    caso("Historial con vídeos: guardar, volver a abrir, borrar, recuperar y topes") {
        let c = archivo("h"), b = archivo("b"), t = Taller(archivo("t2")), h = Historial(c, papelera: PapeleraDeCarpeta(b), limite: 1_000_000)
        func uno(_ s: Double) throws -> Ficha { let u = try t.nueva(escala: 2, fecha: Date(timeIntervalSince1970: 1_798_000_000 + s)); let g = try Grabador(u, tamano: cuadro, OpcionesVideo(), tiempoReal: false); for n in 0..<30 { g.fotograma(verde, Double(n) / 30) }; _ = try esperar { try await g.terminar(1) }; let v = try esperar { try await t.acabar(u) }; let f = try h.anadirVideo(v.archivo, cartel: v.cartel, duracion: v.duracion, fecha: v.fecha); t.quitar(u); return f }
        let f = try uno(0); comprobar(f.esVideo && abs((f.duracion ?? 0) - 1) < 0.03 && f.ancho == W, "ficha", "\(f)"); comprobar(f.archivo.hasPrefix("Grabación "), "nombre", f.archivo)
        comprobar(Exportar.leer(h.miniatura(f)) != nil, "miniatura"); let otro = Historial(c, papelera: PapeleraDeCarpeta(b)); comprobar(otro.buscar().first?.duracion == f.duracion, "se recuerda")
        try FileManager.default.removeItem(at: c.appendingPathComponent(".indice")); let sin = Historial(c, papelera: PapeleraDeCarpeta(b)).buscar(); comprobar(sin.count == 1 && abs((sin[0].duracion ?? 0) - 1) < 0.03 && sin[0].modo == "grabar", "sin índice también", "\(sin)")
        let q = try h.borrar(f).papelera!; comprobar(h.buscar().isEmpty, "borrado"); try h.recuperar(f, desde: q); comprobar(h.buscar().count == 1 && Exportar.leer(h.miniatura(f)) != nil, "recuperado")
        try h.anadir(lisa(500, 500), modo: .area); comprobar(h.ocupado(videos: true) == f.bytes && h.ocupado > 0 && h.ocupado < 20_000, "se cuentan aparte", "\(h.ocupado)"); h.limite = f.bytes / 12; _ = try uno(5); let r = h.buscar(); comprobar(r.filter(\.esVideo).count == 1, "el tope de vídeos quita el más antiguo", "\(r)")
    }
}
