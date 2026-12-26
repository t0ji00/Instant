import AppKit
import AVFoundation
import Carbon.HIToolbox
import Nucleo
import ScreenCaptureKit

/// Graba la pantalla con ScreenCaptureKit. La propia app, con su barra y su marco, no sale nunca.
final class FuenteVideoReal: NSObject, FuenteVideo, SCStreamOutput, SCStreamDelegate {
    private var flujo: SCStream?
    private weak var receptor: ReceptorVideo?
    private let cola = DispatchQueue(label: "grabar.pantalla", qos: .userInitiated), colaSonido = DispatchQueue(label: "grabar.sonido", qos: .userInitiated)

    func empezar(_ o: ObjetivoVideo, _ op: OpcionesVideo, tamano: CGSize, _ r: ReceptorVideo) async throws {
        guard CGPreflightScreenCaptureAccess() else { throw FalloCaptura.sinPermiso }
        let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true), a = SCStreamConfiguration(), filtro: SCContentFilter
        switch o {
        case .zona(let p, _), .pantalla(let p):
            guard let d = c.displays.first(where: { $0.displayID == p.id }) else { throw FalloCaptura.noDisponible }
            filtro = SCContentFilter(display: d, excludingApplications: c.applications.filter { $0.processID == getpid() }, exceptingWindows: [])
            if case .zona(_, let z) = o { a.sourceRect = z }
        case .ventana(let v, _):
            guard let w = c.windows.first(where: { $0.windowID == v.id }) else { throw FalloCaptura.noDisponible }
            filtro = SCContentFilter(desktopIndependentWindow: w); a.ignoreShadowsSingleWindow = true; a.shouldBeOpaque = true
        }
        a.width = Int(tamano.width); a.height = Int(tamano.height); a.scalesToFit = true; a.captureResolution = .best
        a.pixelFormat = kCVPixelFormatType_32BGRA; a.colorSpaceName = CGColorSpace.sRGB
        a.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(op.fps)); a.queueDepth = 6; a.showsCursor = true
        a.capturesAudio = op.sonido; a.excludesCurrentProcessAudio = true; a.sampleRate = 48_000; a.channelCount = 2
        a.captureMicrophone = op.microfono
        receptor = r
        let s = SCStream(filter: filtro, configuration: a, delegate: self)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: cola)
        if op.sonido { try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: colaSonido) }
        if op.microfono { try s.addStreamOutput(self, type: .microphone, sampleHandlerQueue: colaSonido) }
        flujo = s
        try await s.startCapture()
    }
    func parar() async { let s = flujo; flujo = nil; try? await s?.stopCapture(); cola.sync {}; colaSonido.sync {}; receptor = nil }

    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of t: SCStreamOutputType) {
        let hora = b.presentationTimeStamp.seconds
        if t == .screen {
            guard let a = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
                  a[.status] as? Int == SCFrameStatus.complete.rawValue, let p = b.imageBuffer else { return }
            receptor?.fotograma(p, hora)
        } else if let d = b.formatDescription, b.numSamples > 0 {
            let f = AVAudioFormat(cmAudioFormatDescription: d)
            guard let q = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(b.numSamples)) else { return }
            q.frameLength = AVAudioFrameCount(b.numSamples)
            if CMSampleBufferCopyPCMDataIntoAudioBufferList(b, at: 0, frameCount: Int32(b.numSamples), into: q.mutableAudioBufferList) == noErr { receptor?.sonido(q, hora, t == .audio ? .mac : .microfono) }
        }
    }
    func stream(_ s: SCStream, didStopWithError e: Error) { if flujo != nil { receptor?.interrumpida(e) } }
}

// MARK: Cámara

protocol FuenteCamara: AnyObject {
    func empezar(_ f: @escaping (CVPixelBuffer) -> Void) throws
    func parar()
    /// Lo que se ve en la burbuja de la pantalla.
    func capa() -> CALayer
}
final class CamaraReal: NSObject, FuenteCamara, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let sesion = AVCaptureSession(), cola = DispatchQueue(label: "camara", qos: .userInitiated)
    private var entregar: (CVPixelBuffer) -> Void = { _ in }
    func empezar(_ f: @escaping (CVPixelBuffer) -> Void) throws {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized, let d = AVCaptureDevice.default(for: .video) else { throw FalloCaptura.noDisponible }
        entregar = f
        let e = try AVCaptureDeviceInput(device: d), o = AVCaptureVideoDataOutput()
        o.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]; o.alwaysDiscardsLateVideoFrames = true; o.setSampleBufferDelegate(self, queue: cola)
        sesion.beginConfiguration(); if sesion.canSetSessionPreset(.hd1280x720) { sesion.sessionPreset = .hd1280x720 }
        guard sesion.canAddInput(e), sesion.canAddOutput(o) else { sesion.commitConfiguration(); throw FalloCaptura.noDisponible }
        sesion.addInput(e); sesion.addOutput(o); sesion.commitConfiguration()
        cola.async { [sesion] in sesion.startRunning() }
    }
    func parar() { cola.sync { sesion.stopRunning() } }
    func capa() -> CALayer { let l = AVCaptureVideoPreviewLayer(session: sesion); l.videoGravity = .resizeAspectFill; if let c = l.connection, c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = true }; return l }
    func captureOutput(_ o: AVCaptureOutput, didOutput b: CMSampleBuffer, from c: AVCaptureConnection) { if let p = b.imageBuffer { entregar(p) } }
}
/// Un dibujo que se mueve un poco.
final class CamaraDemo: FuenteCamara {
    private var reloj: DispatchSourceTimer?
    func empezar(_ f: @escaping (CVPixelBuffer) -> Void) throws {
        let b = (0..<8).compactMap { Demo.bufer(Demo.retrato(Double($0) / 8 * 2 * .pi), CGSize(width: 640, height: 480)) }; var n = 0
        let t = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "camara.demo")); t.schedule(deadline: .now(), repeating: 1 / 30.0)
        t.setEventHandler { f(b[(n / 5) % b.count]); n += 1 }; t.resume(); reloj = t
    }
    func parar() { reloj?.cancel(); reloj = nil }
    func capa() -> CALayer { let l = CALayer(); l.contents = Demo.retrato(); l.contentsGravity = .resizeAspectFill; return l }
}

// MARK: Clics y teclas

/// Escucha clics y atajos solo mientras se graba. Los clics no necesitan permiso; las teclas, «Monitorización de entrada».
final class Entradas {
    private var vigias: [Any] = [], toma: CFMachPort?, fuente: CFRunLoopSource?
    /// En puntos, con el origen arriba a la izquierda de la pantalla principal.
    var alPulsar: (CGPoint) -> Void = { _ in }
    var alTeclear: (String) -> Void = { _ in }

    func empezar(clics: Bool, teclas: Bool) {
        if clics {
            let m: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown], f = { [weak self] in let p = NSEvent.mouseLocation; self?.alPulsar(CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - p.y)) }
            if let v = NSEvent.addGlobalMonitorForEvents(matching: m, handler: { _ in f() }) { vigias.append(v) }
        }
        // Sin permiso concedido no se intenta: crear la escucha haría que macOS preguntara.
        if teclas, CGPreflightListenEventAccess() {
            let yo = Unmanaged.passUnretained(self).toOpaque()
            toma = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly, eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue), callback: { _, t, e, yo in
                let s = Unmanaged<Entradas>.fromOpaque(yo!).takeUnretainedValue()
                if t == .tapDisabledByTimeout || t == .tapDisabledByUserInput { if let q = s.toma { CGEvent.tapEnable(tap: q, enable: true) } } else { s.tecla(e) }
                return Unmanaged.passUnretained(e)
            }, userInfo: yo)
            if let q = toma { fuente = CFMachPortCreateRunLoopSource(nil, q, 0); CFRunLoopAddSource(CFRunLoopGetMain(), fuente, .commonModes) }
        }
    }
    private func tecla(_ e: CGEvent) {
        // Se mira antes de leer nada: con una contraseña delante la tecla ni se consulta.
        guard !IsSecureEventInputEnabled(), let n = NSEvent(cgEvent: e) else { return }
        var m: TeclaVisible.Mods = []; let f = n.modifierFlags
        if f.contains(.control) { m.insert(.control) }; if f.contains(.option) { m.insert(.opcion) }; if f.contains(.shift) { m.insert(.mayus) }; if f.contains(.command) { m.insert(.comando) }
        if let s = TeclaVisible.texto(codigo: Int(n.keyCode), caracter: n.charactersIgnoringModifiers ?? "", m, segura: IsSecureEventInputEnabled()) { alTeclear(s) }
    }
    func parar() {
        vigias.forEach { NSEvent.removeMonitor($0) }; vigias = []
        if let q = toma { CGEvent.tapEnable(tap: q, enable: false); CFMachPortInvalidate(q) }
        if let f = fuente { CFRunLoopRemoveSource(CFRunLoopGetMain(), f, .commonModes) }; toma = nil; fuente = nil
    }
}
