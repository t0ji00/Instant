import AVFoundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers

public enum Video {
    /// Duración y tamaño. Lee el archivo en el momento: no usar en el hilo principal con archivos grandes.
    public static func datos(_ u: URL) -> (duracion: Double, tamano: CGSize)? {
        let a = AVURLAsset(url: u), s = DispatchSemaphore(value: 0); var r: (Double, CGSize)?
        Task.detached { if let d = try? await a.load(.duration).seconds, let v = try? await a.loadTracks(withMediaType: .video).first, let t = try? await v.load(.naturalSize), d.isFinite, d > 0 { r = (d, t) }; s.signal() }
        s.wait(); return r
    }
    public static func cartel(_ u: URL, en t: Double = 0.4, lado: CGFloat = 0) -> CGImage? {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: u)); g.appliesPreferredTrackTransform = true
        if lado > 0 { g.maximumSize = CGSize(width: lado, height: lado) }
        g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
        let s = DispatchSemaphore(value: 0); var r: CGImage?
        g.generateCGImageAsynchronously(for: CMTime(seconds: t, preferredTimescale: 600)) { i, _, _ in r = i; s.signal() }
        s.wait()
        return r ?? (t > 0 ? cartel(u, en: 0, lado: lado) : nil)
    }

    private static func juntar(_ a: AVAssetWriter, _ xs: [(AVAssetWriterInput, () -> CMSampleBuffer?)], _ lectores: [AVAssetReader], fin: Double) async throws {
        await withTaskCancellationHandler {
            await withTaskGroup(of: Void.self) { g in
                for (n, x) in xs.enumerated() {
                    g.addTask { await withCheckedContinuation { k in
                        let q = DispatchQueue(label: "exportar.\(n)", qos: .userInitiated); var hecho = false
                        x.0.requestMediaDataWhenReady(on: q) {
                            while !hecho, x.0.isReadyForMoreMediaData {
                                if a.status == .writing, let m = autoreleasepool(invoking: x.1) { if x.0.append(m) { continue } }
                                hecho = true; x.0.markAsFinished(); k.resume()
                            }
                            // Si el escritor falla, deja de pedir datos: no hay que quedarse esperando.
                            if !hecho, a.status != .writing { hecho = true; k.resume() }
                        }
                    } }
                }
            }
        } onCancel: { lectores.forEach { $0.cancelReading() } }
        if Task.isCancelled { a.cancelWriting(); try? FileManager.default.removeItem(at: a.outputURL); throw CancellationError() }
        if let e = lectores.first(where: { $0.status == .failed })?.error { a.cancelWriting(); throw e }
        a.endSession(atSourceTime: CMTime(seconds: fin, preferredTimescale: 90_000))
        await a.finishWriting()
        guard a.status == .completed else { throw a.error ?? FalloVideo.escribir("") }
    }

    /// Crea un MP4. Entero, copia la imagen sin recodificar. Recortado, recodifica: lo quitado no queda dentro del archivo.
    /// Si hay sonido del Mac y micrófono, los mezcla en una pista.
    public static func mp4(_ origen: URL, rango: ClosedRange<Double>? = nil, codec: CodecVideo = .hevc, a destino: URL, progreso: ((Double) -> Void)? = nil) async throws {
        let act = AVURLAsset(url: origen), total = try await act.load(.duration).seconds
        guard total > 0, let v = try await act.loadTracks(withMediaType: .video).first else { throw FalloVideo.leer }
        let audios = try await act.loadTracks(withMediaType: .audio), corte = rango.map { max(0, $0.lowerBound)...min(total, $0.upperBound) }.flatMap { $0.lowerBound > 0.001 || $0.upperBound < total - 0.001 ? $0 : nil }
        let de = corte?.lowerBound ?? 0, dura = (corte?.upperBound ?? total) - de
        guard dura > 0.01 else { throw FalloVideo.vacio }
        let w = try AVAssetWriter(outputURL: destino, fileType: .mp4); w.shouldOptimizeForNetworkUse = true
        var xs: [(AVAssetWriterInput, () -> CMSampleBuffer?)] = [], lectores: [AVAssetReader] = []

        func siguiente(_ o: AVAssetReaderOutput) -> CMSampleBuffer? { while let m = o.copyNextSampleBuffer() { if m.numSamples > 0 { return m } }; return nil }
        func mover(_ m: CMSampleBuffer, a t: CMTime) -> CMSampleBuffer? {
            var n: CMSampleBuffer?, i = CMSampleTimingInfo(duration: m.formatDescription?.mediaType == .audio ? CMTime(value: 1, timescale: 48_000) : .invalid, presentationTimeStamp: t, decodeTimeStamp: .invalid)
            CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: m, sampleTimingEntryCount: 1, sampleTimingArray: &i, sampleBufferOut: &n); return n
        }
        func avisar(_ m: CMSampleBuffer) { progreso?(min(1, max(0, (m.presentationTimeStamp.seconds - de) / dura))) }

        let lv = try AVAssetReader(asset: act)
        if corte == nil {
            let o = AVAssetReaderTrackOutput(track: v, outputSettings: nil); o.alwaysCopiesSampleData = false; lv.add(o)
            let e = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: try await v.load(.formatDescriptions).first); e.expectsMediaDataInRealTime = false; w.add(e)
            xs.append((e, { siguiente(o).map { avisar($0); return $0 } }))
        } else {
            let t = codec.ajustar(try await v.load(.naturalSize).width, try await v.load(.naturalSize).height)
            // Con la pantalla quieta hay al menos un fotograma por segundo: empezando algo antes siempre se encuentra el que se veía en el corte.
            lv.timeRange = CMTimeRange(start: CMTime(seconds: max(0, de - 2.5), preferredTimescale: 90_000), end: CMTime(seconds: de + dura, preferredTimescale: 90_000))
            let o = AVAssetReaderTrackOutput(track: v, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]]); o.alwaysCopiesSampleData = false; lv.add(o)
            let e = AVAssetWriterInput(mediaType: .video, outputSettings: codec.ajustes(t, fps: 60)); e.expectsMediaDataInRealTime = false; e.mediaTimeScale = 90_000; w.add(e)
            var guardado: CMSampleBuffer?, empezado = false, acabado = false
            xs.append((e, {
                if !empezado {
                    empezado = true
                    var previo: CMSampleBuffer?
                    while let m = siguiente(o) { if m.presentationTimeStamp.seconds > de + 0.0005 { guardado = m; break }; previo = m }
                    if let p = previo { return mover(p, a: .zero) }
                }
                if acabado { return nil }
                let m = guardado ?? siguiente(o); guardado = nil
                guard let m, m.presentationTimeStamp.seconds < de + dura - 0.0005 else { acabado = true; return nil }
                avisar(m); return mover(m, a: CMTime(seconds: m.presentationTimeStamp.seconds - de, preferredTimescale: 90_000))
            }))
        }
        lectores.append(lv)
        if !audios.isEmpty {
            let la = try AVAssetReader(asset: act)
            if corte == nil, audios.count == 1 {
                let o = AVAssetReaderTrackOutput(track: audios[0], outputSettings: nil); la.add(o)
                let e = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: try await audios[0].load(.formatDescriptions).first); e.expectsMediaDataInRealTime = false; w.add(e)
                xs.append((e, { siguiente(o) }))
            } else {
                la.timeRange = CMTimeRange(start: CMTime(seconds: de, preferredTimescale: 48_000), duration: CMTime(seconds: dura, preferredTimescale: 48_000))
                let o = AVAssetReaderAudioMixOutput(audioTracks: audios, audioSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false]); la.add(o)
                let e = AVAssetWriterInput(mediaType: .audio, outputSettings: CintaAudio.ajustes); e.expectsMediaDataInRealTime = false; w.add(e)
                xs.append((e, { siguiente(o).flatMap { mover($0, a: CMTime(seconds: max(0, $0.presentationTimeStamp.seconds - de), preferredTimescale: 48_000)) } }))
            }
            lectores.append(la)
        }
        guard w.startWriting() else { throw w.error ?? FalloVideo.escribir("") }
        w.startSession(atSourceTime: .zero)
        for l in lectores { guard l.startReading() else { w.cancelWriting(); throw l.error ?? FalloVideo.leer } }
        try await juntar(w, xs, lectores, fin: dura)
    }

    /// Recorre un vídeo a ritmo fijo. `f` recibe la imagen y su tiempo.
    static func recorrer(_ u: URL, rango: ClosedRange<Double>?, fps: Double, ancho: Int, _ f: (CGImage, Double) throws -> Void) async throws {
        let act = AVURLAsset(url: u), total = try await act.load(.duration).seconds
        guard total > 0, let v = try await act.loadTracks(withMediaType: .video).first else { throw FalloVideo.leer }
        let de = max(0, rango?.lowerBound ?? 0), hasta = min(total, rango?.upperBound ?? total), t = try await v.load(.naturalSize)
        let k = min(1, CGFloat(ancho) / t.width), W = max(2, Int(t.width * k)), H = max(2, Int(t.height * k))
        let l = try AVAssetReader(asset: act); l.timeRange = CMTimeRange(start: CMTime(seconds: max(0, de - 2.5), preferredTimescale: 90_000), end: CMTime(seconds: hasta, preferredTimescale: 90_000))
        let o = AVAssetReaderTrackOutput(track: v, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H, kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]])
        o.alwaysCopiesSampleData = false; l.add(o)
        guard l.startReading() else { throw l.error ?? FalloVideo.leer }
        defer { l.cancelReading() }
        let ci = CIContext(options: [.cacheIntermediates: false])
        func leer() -> (CVPixelBuffer, Double)? { while let m = o.copyNextSampleBuffer() { if let b = m.imageBuffer { return (b, m.presentationTimeStamp.seconds) } }; return nil }
        var hay = leer(), sigue = leer(), hecha: CGImage?
        for n in 0..<max(1, Int(((hasta - de) * fps).rounded(.up))) {
            if Task.isCancelled { throw CancellationError() }
            let t = de + Double(n) / fps
            while let s = sigue, s.1 <= t + 0.0005 { hay = s; hecha = nil; sigue = leer() }
            guard let h = hay else { throw FalloVideo.leer }
            try autoreleasepool {
                if hecha == nil { let i = CIImage(cvPixelBuffer: h.0); hecha = ci.createCGImage(i, from: i.extent, format: .RGBA8, colorSpace: Imagen.srgb) }
                if let i = hecha { try f(i, t - de) }
            }
        }
        if l.status == .failed { throw l.error ?? FalloVideo.leer }
    }

    /// GIF animado. Cada fotograma guarda solo la parte que cambia, y se escribe al momento: la memoria no crece con la duración.
    public static func gif(_ u: URL, rango: ClosedRange<Double>? = nil, fps: Double = 12, ancho: Int = 960, a destino: URL, progreso: ((Double) -> Void)? = nil) async throws {
        guard FileManager.default.createFile(atPath: destino.path, contents: nil), let h = FileHandle(forWritingAtPath: destino.path) else { throw FalloVideo.escribir("") }
        do {
            var antes: [UInt8]?, W = 0, H = 0, espera: (Data, Double)?
            let total = try await { () async throws -> Double in let d = try await AVURLAsset(url: u).load(.duration).seconds; return min(d, rango?.upperBound ?? d) - max(0, rango?.lowerBound ?? 0) }()
            func soltar(hasta t: Double) throws {
                guard let e = espera else { return }
                // Las centésimas se cuentan desde el principio para no acumular redondeos.
                let c = max(2, Int((t * 100).rounded()) - Int((e.1 * 100).rounded())); var d = e.0
                d[4] = UInt8(c & 255); d[5] = UInt8(min(c >> 8, 255)); try h.write(contentsOf: d); espera = nil
            }
            try await recorrer(u, rango: rango, fps: fps, ancho: ancho) { i, t in
                progreso?(min(1, t / max(total, 0.01)))
                guard let b = Imagen.bytes(i) else { throw FalloVideo.leer }
                var r = CGRect(x: 0, y: 0, width: i.width, height: i.height)
                if let a = antes { guard let c = cambio(a, b, i.width, i.height) else { return }; r = c }
                else {
                    W = i.width; H = i.height
                    var d = Data("GIF89a".utf8); d += [UInt8(W & 255), UInt8(W >> 8), UInt8(H & 255), UInt8(H >> 8), 0x70, 0, 0]
                    d += [0x21, 0xFF, 11] + Array("NETSCAPE2.0".utf8) + [3, 1, 0, 0, 0]; try h.write(contentsOf: d)
                }
                antes = b
                guard let t0 = i.cropping(to: r), let bloque = trozo(t0, Int(r.minX), Int(r.minY)) else { throw FalloVideo.escribir("") }
                try soltar(hasta: t); espera = (bloque, t)
            }
            try soltar(hasta: total); try h.write(contentsOf: Data([0x3B])); try h.close()
        } catch { try? h.close(); try? FileManager.default.removeItem(at: destino); throw error }
    }
    /// Rectángulo que cambia entre dos imágenes, o nulo si son iguales. Ignora el ruido del codificador.
    static func cambio(_ a: [UInt8], _ b: [UInt8], _ w: Int, _ h: Int, umbral: Int = 10) -> CGRect? {
        var x0 = w, x1 = -1, y0 = h, y1 = -1
        a.withUnsafeBufferPointer { a in b.withUnsafeBufferPointer { b in
            for y in 0..<h {
                let f = y * w * 4
                if memcmp(a.baseAddress! + f, b.baseAddress! + f, w * 4) == 0 { continue }
                for x in 0..<w { let i = f + x * 4; if abs(Int(a[i]) - Int(b[i])) > umbral || abs(Int(a[i + 1]) - Int(b[i + 1])) > umbral || abs(Int(a[i + 2]) - Int(b[i + 2])) > umbral { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = y } }
            }
        } }
        return x1 < 0 ? nil : CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)
    }
    /// Codifica una imagen con ImageIO y saca de ese GIF la paleta y los datos, colocados en (x, y).
    private static func trozo(_ i: CGImage, _ x: Int, _ y: Int) -> Data? {
        let d = NSMutableData()
        guard let s = CGImageDestinationCreateWithData(d as CFMutableData, UTType.gif.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(s, i, nil); guard CGImageDestinationFinalize(s) else { return nil }
        let b = [UInt8](d as Data); guard b.count > 13 else { return nil }
        var p = 13, paleta: ArraySlice<UInt8> = [], bits = 0
        if b[10] & 0x80 != 0 { bits = Int(b[10] & 7); let n = 3 << (bits + 1); guard b.count > p + n else { return nil }; paleta = b[p..<(p + n)]; p += n }
        func saltar(_ q: Int) -> Int? { var q = q; while q < b.count, b[q] != 0 { q += Int(b[q]) + 1 }; return q < b.count ? q + 1 : nil }
        while p < b.count, b[p] == 0x21 { guard let q = saltar(p + 2) else { return nil }; p = q }
        guard p + 10 < b.count, b[p] == 0x2C else { return nil }
        let c = b[p + 9], entrelazado = c & 0x40, ancho = b[(p + 5)..<(p + 9)]; p += 10
        if c & 0x80 != 0 { bits = Int(c & 7); let n = 3 << (bits + 1); guard b.count > p + n else { return nil }; paleta = b[p..<(p + n)]; p += n }
        guard !paleta.isEmpty, let fin = saltar(p + 1) else { return nil }
        // Control: se deja lo anterior debajo; la espera se rellena después (posiciones 4 y 5).
        var r = Data([0x21, 0xF9, 4, 0x04, 0, 0, 0, 0, 0x2C, UInt8(x & 255), UInt8(x >> 8), UInt8(y & 255), UInt8(y >> 8)])
        r += ancho; r.append(0x80 | entrelazado | UInt8(bits)); r += paleta; r += b[p..<fin]; return r
    }
}

public struct VideoListo {
    public let archivo: URL, duracion: Double, cartel: CGImage, fecha: Date, escala: CGFloat
}

/// Grabaciones en curso. Cada una tiene su .mov y una nota con un cerrojo: si la app muere, el cerrojo se suelta y al volver se recupera.
public final class Taller {
    struct Nota: Codable { let fecha: Date; let escala: Double }
    public let carpeta: URL
    private var cerrojos: [URL: Int32] = [:]
    private let paso = NSLock()
    public init(_ c: URL) { carpeta = c }

    private func nota(_ u: URL) -> URL { u.deletingPathExtension().appendingPathExtension("json") }
    private func parcial(_ u: URL) -> URL { u.deletingPathExtension().appendingPathExtension("mp4") }
    private func cerrar(_ u: URL) -> Bool {
        let f = open(nota(u).path, O_RDONLY | O_CLOEXEC); guard f >= 0 else { return false }
        guard flock(f, LOCK_EX | LOCK_NB) == 0 else { close(f); return false }
        paso.withLock { cerrojos[u] = f }; return true
    }
    private func soltar(_ u: URL) { paso.withLock { if let f = cerrojos.removeValue(forKey: u) { close(f) } } }

    public func nueva(escala: CGFloat, fecha: Date = Date()) throws -> URL {
        try Privado.carpeta(carpeta)
        let u = carpeta.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
        try JSONEncoder().encode(Nota(fecha: fecha, escala: escala)).write(to: nota(u)); Privado.archivo(nota(u))
        guard cerrar(u) else { throw FalloVideo.escribir("") }
        return u
    }
    /// Pasa el .mov a MP4. El .mov se conserva hasta llamar a `quitar`.
    public func acabar(_ u: URL) async throws -> VideoListo {
        let n = (try? Data(contentsOf: nota(u))).flatMap { try? JSONDecoder().decode(Nota.self, from: $0) }, d = parcial(u)
        try? FileManager.default.removeItem(at: d)
        try await Video.mp4(u, a: d)
        guard let x = await Task.detached(operation: { Video.datos(d) }).value, let c = await Task.detached(operation: { Video.cartel(d, en: min(0.4, x.duracion / 2)) }).value else { throw FalloVideo.leer }
        return VideoListo(archivo: d, duracion: x.duracion, cartel: c, fecha: n?.fecha ?? Date(), escala: n?.escala ?? 2)
    }
    /// Borra lo que queda de una grabación ya guardada o descartada.
    public func quitar(_ u: URL) { for x in [u, parcial(u), nota(u)] { try? FileManager.default.removeItem(at: x) }; soltar(u) }

    /// Lleva lo grabado a la Papelera, por si se descartó sin querer.
    public func tirar(_ u: URL, a p: Papelera) throws {
        let f = (try? Data(contentsOf: nota(u))).flatMap { try? JSONDecoder().decode(Nota.self, from: $0) }?.fecha ?? Date()
        _ = try p.tirar(Exportar.mover(u, a: carpeta, nombre: Exportar.nombreVideo(f), ext: "descartada.mov")); quitar(u)
    }

    /// Grabaciones que quedaron a medias y que nadie está usando.
    public func huerfanas() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: nil)) ?? []).filter { u in u.pathExtension == "mov" && !u.lastPathComponent.hasSuffix(".descartada.mov") && paso.withLock { cerrojos[u] == nil } }.filter {
            if !FileManager.default.fileExists(atPath: nota($0).path) { try? JSONEncoder().encode(Nota(fecha: (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date(), escala: 2)).write(to: nota($0)) }
            return cerrar($0)
        }
    }
    /// Descartadas que no llegaron a la Papelera, por si macOS falló entonces.
    public func descartadas() -> [URL] { ((try? FileManager.default.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.hasSuffix(".descartada.mov") } }
    /// Una que no se pudo terminar ahora se deja para la próxima vez.
    public func dejar(_ u: URL) { soltar(u) }
    /// Tiene algo que se pueda ver.
    public func legible(_ u: URL) -> Bool { Video.datos(u) != nil }
}
