import AVFoundation
import CoreVideo

extension Demo {
    /// Copia una imagen a un fotograma como los que entrega la pantalla.
    public static func bufer(_ i: CGImage, _ t: CGSize) -> CVPixelBuffer? {
        var p: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(t.width), Int(t.height), kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &p)
        guard let p else { return nil }
        CVPixelBufferLockBaseAddress(p, []); defer { CVPixelBufferUnlockBaseAddress(p, []) }
        guard let g = CGContext(data: CVPixelBufferGetBaseAddress(p), width: Int(t.width), height: Int(t.height), bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(p), space: Imagen.srgb, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        g.interpolationQuality = .high; g.draw(i, in: CGRect(origin: .zero, size: t)); return p
    }

    /// Persona inventada para la burbuja de cámara: un dibujo.
    public static func retrato(_ paso: Double = 0) -> CGImage {
        let g = Imagen.contexto(640, 480)!, y = CGFloat(sin(paso) * 8)
        g.setFillColor(color(0x9ED8D0)); g.fill(CGRect(x: 0, y: 0, width: 640, height: 480))
        caja(CGRect(x: 160, y: 350 + y, width: 320, height: 300), 110, color(0x55408F), en: g)
        caja(CGRect(x: 280, y: 290 + y, width: 80, height: 100), 30, color(0xE8B796), en: g)
        g.setFillColor(color(0x3B2A22)); g.fillEllipse(in: CGRect(x: 205, y: 80 + y, width: 230, height: 230))
        g.setFillColor(color(0xF2C6A6)); g.fillEllipse(in: CGRect(x: 230, y: 125 + y, width: 180, height: 210))
        g.setFillColor(color(0x2A2230)); for x in [280.0, 344] { g.fillEllipse(in: CGRect(x: x, y: 215 + Double(y), width: 16, height: 20)) }
        g.setStrokeColor(color(0xB4553F)); g.setLineWidth(7); g.setLineCap(.round); g.addArc(center: CGPoint(x: 320, y: 262 + y), radius: 30, startAngle: 0.4, endAngle: .pi - 0.4, clockwise: false); g.strokePath()
        return g.makeImage()!
    }
}

/// Pantalla y sonido inventados: el escritorio de demostración con una pelota que se mueve y un pitido cada segundo.
public final class FuenteVideoDemo: FuenteVideo {
    private let escritorio: CGImage, fps: Int
    private let cola = DispatchQueue(label: "demo.video", qos: .userInitiated)
    private var reloj: DispatchSourceTimer?
    private var bufers: [CVPixelBuffer] = []
    /// Para medir: con la pantalla quieta solo llega el primer fotograma.
    public var quieta = false
    public private(set) var entregados = 0
    public init(_ e: CGImage, fps f: Int = 60) { escritorio = e; fps = f }

    public func empezar(_ o: ObjetivoVideo, _ op: OpcionesVideo, tamano: CGSize, _ r: ReceptorVideo) async throws {
        let z: CGRect
        switch o { case .zona(let p, let q): z = Geometria.aPixeles(q, escala: p.escala); case .pantalla: z = CGRect(x: 0, y: 0, width: escritorio.width, height: escritorio.height); case .ventana(let v, let e): z = Geometria.aPixeles(v.marco, escala: e) }
        guard let base = Imagen.recortar(escritorio, z) else { throw FalloCaptura.noDisponible }
        // Pocos fotogramas ya hechos que se repiten: así se mide la grabación y no el dibujo.
        bufers = (0..<8).compactMap { n in
            guard let g = Imagen.contexto(base.width, base.height) else { return nil }
            let W = CGFloat(base.width), H = CGFloat(base.height), d = min(W, H) * 0.08; Imagen.dibujar(base, CGRect(x: 0, y: 0, width: W, height: H), en: g)
            g.setFillColor(Demo.color(0xF0904C)); g.fillEllipse(in: CGRect(x: W * 0.3 + CGFloat(n) * W * 0.05, y: H * 0.86 - abs(sin(CGFloat(n) / 8 * .pi)) * H * 0.2, width: d, height: d)); return g.makeImage().flatMap { Demo.bufer($0, tamano) }
        }
        guard !bufers.isEmpty else { throw FalloCaptura.noDisponible }
        let T = Reloj.ahora, paso = 48_000 / fps; var n = 0, fase = 0
        let t = DispatchSource.makeTimerSource(queue: cola); t.schedule(deadline: .now(), repeating: 1 / Double(fps), leeway: .milliseconds(1))
        t.setEventHandler { [weak self, weak r] in
            guard let self, let r else { return }
            while T + Double(n) / Double(self.fps) <= Reloj.ahora {
                let x = T + Double(n) / Double(self.fps)
                if !self.quieta || n == 0 { r.fotograma(self.bufers[(n / 4) % self.bufers.count], x); self.entregados += 1 }
                for p in op.pistas {
                    let b = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!, frameCapacity: AVAudioFrameCount(paso))!; b.frameLength = AVAudioFrameCount(paso)
                    for i in 0..<paso { let k = fase + i, v: Float = k % 48_000 < 4_800 ? 0.2 * sin(Float(k) * (p == .mac ? 0.0576 : 0.0864)) : 0; b.floatChannelData![0][i] = v; b.floatChannelData![1][i] = v }
                    r.sonido(b, x, p)
                }
                fase += paso; n += 1
            }
        }
        cola.sync { reloj = t }; t.resume()
    }
    public func parar() async { cola.sync { reloj?.cancel(); reloj = nil; bufers = [] } }
}
