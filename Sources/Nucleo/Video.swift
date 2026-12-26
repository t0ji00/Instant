import AVFoundation
import CoreVideo

public enum CodecVideo: String, CaseIterable, Identifiable {
    case hevc, h264
    public var id: String { rawValue }
    public var titulo: String { self == .hevc ? "HEVC" : "H.264" }
    var tipo: AVVideoCodecType { self == .hevc ? .hevc : .h264 }
    /// Lado máximo que codifica la tarjeta gráfica.
    var lado: CGFloat { self == .hevc ? 8192 : 4096 }

    /// Medida par que admite el códec, sin cambiar la proporción.
    public func ajustar(_ w: CGFloat, _ h: CGFloat) -> CGSize {
        let k = min(1, lado / max(w, h, 1))
        func par(_ x: CGFloat) -> CGFloat { max(16, (x * k / 2).rounded(.down) * 2) }
        return CGSize(width: par(w), height: par(h))
    }
    func ajustes(_ t: CGSize, fps: Int) -> [String: Any] {
        // Texto nítido sin archivos enormes: 0,07 bits por píxel en HEVC y 0,11 en H.264, contando hasta 30 fotogramas llenos por segundo.
        let bits = Double(t.width * t.height) * Double(min(fps, 30)) * (self == .hevc ? 0.07 : 0.11)
        var c: [String: Any] = [AVVideoAverageBitRateKey: Int(min(max(bits, 600_000), 60_000_000)), AVVideoExpectedSourceFrameRateKey: fps, AVVideoMaxKeyFrameIntervalDurationKey: 2, AVVideoAllowFrameReorderingKey: false]
        if self == .h264 { c[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        return [AVVideoCodecKey: tipo, AVVideoWidthKey: Int(t.width), AVVideoHeightKey: Int(t.height), AVVideoCompressionPropertiesKey: c,
                AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]]
    }
}

public enum PistaAudio: Int, CaseIterable { case mac, microfono }

public struct OpcionesVideo: Equatable {
    public var sonido = true, microfono = false, camara = false, clics = false, teclas = false
    public var fps = 60
    public var codec = CodecVideo.hevc
    public init() {}
    public var pistas: [PistaAudio] { (sonido ? [.mac] : []) + (microfono ? [.microfono] : []) }
    public var conCapas: Bool { camara || clics || teclas }
}

public enum ObjetivoVideo: Equatable {
    /// En puntos de esa pantalla.
    case zona(PantallaInfo, CGRect)
    case pantalla(PantallaInfo)
    case ventana(VentanaInfo, escala: CGFloat)
    public var escala: CGFloat { switch self { case .zona(let p, _), .pantalla(let p): p.escala; case .ventana(_, let e): e } }
    /// Tamaño en píxeles de la pantalla.
    public var pixeles: CGSize {
        switch self {
        case .zona(let p, let z): return Geometria.aPixeles(z, escala: p.escala).size
        case .pantalla(let p): return CGSize(width: p.marco.width * p.escala, height: p.marco.height * p.escala)
        case .ventana(let v, let e): return CGSize(width: v.marco.width * e, height: v.marco.height * e)
        }
    }
}

public enum FalloVideo: LocalizedError, Equatable {
    case escribir(String), vacio, leer
    public var errorDescription: String? {
        switch self { case .escribir(let s): "No se pudo escribir el vídeo. \(s)"; case .vacio: "La grabación está vacía."; case .leer: "No se pudo leer el vídeo." }
    }
}

/// Quien recibe lo grabado. Los tiempos van en segundos del reloj del Mac (`Reloj.ahora`).
public protocol ReceptorVideo: AnyObject {
    func fotograma(_ b: CVPixelBuffer, _ t: Double)
    func sonido(_ b: AVAudioPCMBuffer, _ t: Double, _ p: PistaAudio)
    func interrumpida(_ e: Error)
}

/// De dónde salen los fotogramas y el sonido: la pantalla real o la demostración.
public protocol FuenteVideo: AnyObject {
    func empezar(_ o: ObjetivoVideo, _ op: OpcionesVideo, tamano: CGSize, _ r: ReceptorVideo) async throws
    /// Al volver ya no llega nada más.
    func parar() async
}

public enum Reloj {
    public static var ahora: Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds }
}

/// Convierte la hora del Mac en tiempo de la grabación, descontando las pausas.
public struct LineaTiempo {
    public private(set) var inicio: Double?
    private var pausas: [(de: Double, a: Double?)] = []
    public init() {}
    public mutating func empezar(_ t: Double) { if inicio == nil { inicio = t } }
    public var pausada: Bool { pausas.last.map { $0.a == nil } ?? false }
    public mutating func pausar(_ t: Double) { if !pausada { pausas.append((max(t, pausas.last?.a ?? t), nil)) } }
    public mutating func seguir(_ t: Double) { if pausada { pausas[pausas.count - 1].a = max(t, pausas.last!.de) } }

    /// Tiempo grabado hasta `t`. Durante una pausa no avanza.
    public func duracion(_ t: Double) -> Double {
        guard let i = inicio else { return 0 }
        return max(0, t - i - pausas.reduce(0) { $0 + max(0, min($1.a ?? t, t) - max($1.de, i)) })
    }
    /// Nulo si `t` cae en una pausa.
    public func activo(_ t: Double) -> Double? {
        pausas.contains { t >= $0.de && t < ($0.a ?? .infinity) } ? nil : inicio.map { t < $0 ? t - $0 : duracion(t) }
    }
    /// Partes grabadas de un intervalo, con el número de pausas anteriores a cada una.
    public func tramos(_ a: Double, _ b: Double) -> [(de: Double, a: Double, vez: Int)] {
        var r: [(Double, Double, Int)] = [], x = a
        for (n, p) in pausas.enumerated() {
            if p.de >= b { return r + (x < b ? [(x, b, n)] : []) }
            if p.de > x { r.append((x, p.de, n)) }
            x = max(x, p.a ?? .infinity)
            if x >= b { return r }
        }
        return x < b ? r + [(x, b, pausas.count)] : r
    }
}

/// Sonido continuo de una pista: los huecos se rellenan con silencio y lo que se solapa se descarta, así nunca se separa de la imagen.
final class CintaAudio {
    static let ritmo = 48_000.0
    static let formato = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: ritmo, channels: 2, interleaved: true)!
    static let ajustes: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: ritmo, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 160_000]
    /// Las horas de los trozos bailan un poco; por debajo de esto se dan por seguidos.
    private static let margen = 960

    private(set) var siguiente = 0
    private var vez = -1
    private var conversor: AVAudioConverter?
    private let entregar: (CMSampleBuffer) -> Void
    init(_ e: @escaping (CMSampleBuffer) -> Void) { entregar = e }

    func anadir(_ b: AVAudioPCMBuffer, _ t: Double, _ linea: LineaTiempo) {
        guard let c = convertir(b), let d = c.floatChannelData?[0], c.frameLength > 0 else { return }
        let n = Int(c.frameLength)
        for x in linea.tramos(t, t + Double(n) / Self.ritmo) {
            guard let activo = linea.activo(x.de) else { continue }
            var i = min(n, Int(((x.de - t) * Self.ritmo).rounded())); let j = min(n, Int(((x.a - t) * Self.ritmo).rounded()))
            let salto = Int((activo * Self.ritmo).rounded()) - siguiente
            if x.vez != vez || abs(salto) > Self.margen {
                if salto > 0 { silencio(salto) } else { i -= salto }
            }
            guard i < j else { continue }
            vez = x.vez; poner(d + i * 2, j - i)
        }
    }
    /// Rellena hasta ese segundo de la grabación.
    func rellenar(hasta s: Double) { let n = Int((s * Self.ritmo).rounded()) - siguiente; if n > 0 { silencio(n) } }

    private func silencio(_ n: Int) {
        var q = n; let z = [Float](repeating: 0, count: min(n, 48_000) * 2)
        while q > 0 { let k = min(q, 48_000); z.withUnsafeBufferPointer { poner($0.baseAddress!, k) }; q -= k }
    }
    private func poner(_ p: UnsafePointer<Float>, _ n: Int) {
        var bloque: CMBlockBuffer?, m: CMSampleBuffer?; let bytes = n * 8
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &bloque) == noErr, let bloque,
              CMBlockBufferReplaceDataBytes(with: p, blockBuffer: bloque, offsetIntoDestination: 0, dataLength: bytes) == noErr,
              CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: bloque, formatDescription: Self.formato.formatDescription, sampleCount: n, presentationTimeStamp: CMTime(value: CMTimeValue(siguiente), timescale: 48_000), packetDescriptions: nil, sampleBufferOut: &m) == noErr, let m else { return }
        siguiente += n; entregar(m)
    }
    private func convertir(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if b.format == Self.formato { return b }
        if conversor?.inputFormat != b.format {
            conversor = AVAudioConverter(from: b.format, to: Self.formato); conversor?.primeMethod = .none
            if b.format.channelCount == 1 { conversor?.channelMap = [0, 0] }
        }
        guard let c = conversor, let s = AVAudioPCMBuffer(pcmFormat: Self.formato, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * Self.ritmo / b.format.sampleRate) + 32) else { return nil }
        var dado = false, e: NSError?
        c.convert(to: s, error: &e) { _, k in if dado { k.pointee = .noDataNow; return nil }; dado = true; k.pointee = .haveData; return b }
        return e == nil ? s : nil
    }
}

/// Escribe la grabación según llega. El archivo es un .mov por fragmentos: si la app se corta, se puede abrir hasta el último segundo escrito.
public final class Grabador: ReceptorVideo {
    public let archivo: URL, tamano: CGSize
    private let op: OpcionesVideo, escritor: AVAssetWriter, video: AVAssetWriterInput, adaptador: AVAssetWriterInputPixelBufferAdaptor
    private let tiempoReal: Bool
    private let cola = DispatchQueue(label: "grabador", qos: .userInitiated)
    private var audio: [PistaAudio: (AVAssetWriterInput, CintaAudio)] = [:]
    private var linea = LineaTiempo()
    private var ultimo: CVPixelBuffer?, marca = -1.0, cerrado = false
    private var pendientes: [(AVAudioPCMBuffer, Double, PistaAudio)] = []
    private var latido: DispatchSourceTimer?
    public private(set) var perdidos = 0, escritos = 0
    public var escena: Escena?
    /// Se llama una vez si la pantalla deja de llegar o el disco falla.
    public var alInterrumpir: ((Error) -> Void)?

    /// `tiempoReal` a falso espera al codificador en vez de saltarse fotogramas; es para las pruebas.
    public init(_ u: URL, tamano t: CGSize, _ o: OpcionesVideo, tiempoReal r: Bool = true) throws {
        archivo = u; tamano = t; op = o; tiempoReal = r
        escritor = try AVAssetWriter(outputURL: u, fileType: .mov)
        escritor.movieFragmentInterval = CMTime(value: 1, timescale: 1); escritor.shouldOptimizeForNetworkUse = false
        video = AVAssetWriterInput(mediaType: .video, outputSettings: o.codec.ajustes(t, fps: o.fps))
        video.expectsMediaDataInRealTime = true; video.mediaTimeScale = 90_000
        adaptador = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: Int(t.width), kCVPixelBufferHeightKey as String: Int(t.height), kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any], kCVPixelBufferMetalCompatibilityKey as String: true])
        escritor.add(video)
        for p in o.pistas {
            let e = AVAssetWriterInput(mediaType: .audio, outputSettings: CintaAudio.ajustes); e.expectsMediaDataInRealTime = true
            escritor.add(e)
            audio[p] = (e, CintaAudio { [weak self] m in if let self, self.listo(e), !e.append(m) { self.romper() } })
        }
        guard escritor.startWriting() else { throw FalloVideo.escribir(escritor.error?.localizedDescription ?? "") }
        Privado.archivo(u)
        escritor.startSession(atSourceTime: .zero)
    }

    private func listo(_ e: AVAssetWriterInput) -> Bool {
        if e.isReadyForMoreMediaData { return escritor.status == .writing }
        if tiempoReal, e === video { return false }
        // El escritor frena la imagen si el sonido va muy por detrás.
        if e === video { for (_, x) in audio.values where marca - Double(x.siguiente) / CintaAudio.ritmo > 1.5 { x.rellenar(hasta: marca - 1) } }
        // El sonido no se puede saltar: se espera un momento a que el disco avance.
        let t = Reloj.ahora
        while !e.isReadyForMoreMediaData, escritor.status == .writing, Reloj.ahora - t < (tiempoReal ? 0.5 : 20) { usleep(500) }
        return e.isReadyForMoreMediaData && escritor.status == .writing
    }
    private func romper() { let f = alInterrumpir; alInterrumpir = nil; f?(FalloVideo.escribir(escritor.error?.localizedDescription ?? "")) }

    // MARK: Entrada

    public func fotograma(_ b: CVPixelBuffer, _ t: Double) { hacer { [self] in
        guard !cerrado else { return }
        if linea.inicio == nil {
            linea.empezar(t)
            for x in pendientes { audio[x.2]?.1.anadir(x.0, x.1, linea) }; pendientes = []
        }
        // En pausa también se recuerda: al seguir hay que enseñar lo que hay ahora, no lo de antes.
        ultimo = b
        if let a = linea.activo(t) { emitir(a, t) }
    } }
    public func sonido(_ b: AVAudioPCMBuffer, _ t: Double, _ p: PistaAudio) { hacer { [self] in
        guard !cerrado else { return }
        if linea.inicio == nil { if pendientes.count < 400 { pendientes.append((b, t, p)) } } else { audio[p]?.1.anadir(b, t, linea) }
    } }
    public func interrumpida(_ e: Error) { hacer { [self] in let f = alInterrumpir; alInterrumpir = nil; f?(e) } }

    private func hacer(_ f: @escaping () -> Void) { if tiempoReal { cola.async(execute: f) } else { cola.sync(execute: f) } }

    private func emitir(_ a: Double, _ t: Double) {
        guard let b = ultimo else { return }
        guard listo(video) else { perdidos += 1; return }
        let q = marca < 0 ? 0 : max(a, marca + 0.001)
        let s = escena?.componer(b, t, tamano: tamano, adaptador.pixelBufferPool) ?? b
        if adaptador.append(s, withPresentationTime: CMTime(seconds: q, preferredTimescale: 90_000)) { marca = q; escritos += 1 } else { romper() }
    }

    // MARK: Mando

    /// Mantiene viva la grabación cuando la pantalla está quieta y mueve la cámara, los clics y las teclas. Solo existe mientras se graba.
    public func latir() {
        let r = DispatchSource.makeTimerSource(queue: cola), paso = op.conCapas ? 1 / Double(min(op.fps, 30)) : 0.5
        r.schedule(deadline: .now() + paso, repeating: paso, leeway: .milliseconds(op.conCapas ? 3 : 100))
        r.setEventHandler { [weak self] in self?.tic(Reloj.ahora - 0.03) }
        r.resume(); latido = r
    }
    /// Para las pruebas, con hora inventada.
    public func pulso(_ t: Double) { hacer { [self] in tic(t) } }
    private func tic(_ t: Double) {
        guard !cerrado, linea.inicio != nil, let a = linea.activo(t) else { return }
        let hueco = a - marca
        if hueco >= 1 || (escena?.viva(t) == true && hueco >= 0.8 / Double(min(op.fps, 30))) { emitir(a, t) }
        // Una pista que no recibe nada no debe frenar a las demás.
        for (_, x) in audio.values where a - Double(x.siguiente) / CintaAudio.ritmo > 1.5 { x.rellenar(hasta: a - 0.75) }
    }
    public func pausar(_ t: Double = Reloj.ahora) { cola.sync { linea.pausar(t) } }
    public func seguir(_ t: Double = Reloj.ahora) { cola.sync { guard linea.pausada else { return }; linea.seguir(t); if let a = linea.activo(t) { emitir(a, t) } } }
    public var pausada: Bool { cola.sync { linea.pausada } }
    public func duracion(_ t: Double = Reloj.ahora) -> Double { cola.sync { linea.duracion(t) } }

    /// Cierra el archivo en `t`. Devuelve los segundos grabados.
    @discardableResult
    public func terminar(_ t: Double = Reloj.ahora) async throws -> Double {
        let fin: Double = cola.sync {
            guard !cerrado else { return 0 }
            latido?.cancel(); latido = nil
            let d = linea.duracion(t)
            // El último fotograma se repite al final: si la pantalla estaba quieta, el vídeo dura lo que debe.
            if marca >= 0, d - marca > 1.5 / Double(op.fps) { emitir(d - 1 / Double(op.fps), t) }
            for (_, x) in audio.values { x.rellenar(hasta: d) }
            cerrado = true; ultimo = nil
            return d
        }
        guard escritor.status == .writing else { throw FalloVideo.escribir(escritor.error?.localizedDescription ?? "") }
        guard marca >= 0, fin > 0 else { escritor.cancelWriting(); throw FalloVideo.vacio }
        escritor.endSession(atSourceTime: CMTime(seconds: fin, preferredTimescale: 90_000))
        video.markAsFinished(); audio.values.forEach { $0.0.markAsFinished() }
        await escritor.finishWriting()
        guard escritor.status == .completed else { throw FalloVideo.escribir(escritor.error?.localizedDescription ?? "") }
        return fin
    }
    public func descartar() { cola.sync { latido?.cancel(); latido = nil; cerrado = true; ultimo = nil }; if escritor.status == .writing { escritor.cancelWriting() } }
}
