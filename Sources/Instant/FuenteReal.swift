import AppKit
import CoreMedia
import Nucleo
import ScreenCaptureKit

/// La pantalla de verdad, con ScreenCaptureKit. No llama a nada que pida permiso: si falta, falla con `sinPermiso`.
final class FuenteReal: FuenteCaptura {
    var permitida: Bool { CGPreflightScreenCaptureAccess() }

    private func contenido() async throws -> SCShareableContent {
        guard permitida else { throw FalloCaptura.sinPermiso }
        return try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    }
    func pantallas() async throws -> [PantallaInfo] {
        let c = try await contenido()
        let escalas = await MainActor.run { Dictionary(NSScreen.screens.map { ($0.numero, $0.backingScaleFactor) }, uniquingKeysWith: { a, _ in a }) }
        return c.displays.map { PantallaInfo(id: $0.displayID, marco: CGDisplayBounds($0.displayID), escala: escalas[$0.displayID] ?? 2) }
    }
    func ventanas() async throws -> [VentanaInfo] {
        // El orden de delante hacia atrás lo da el servidor de ventanas.
        let orden = ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]]) ?? []).compactMap { ($0[kCGWindowNumber] as? Int).map(UInt32.init) }
        let lugar = Dictionary(orden.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let inicio = await App.numeroInicio
        return try await contenido().windows.filter { $0.windowID != inicio && $0.windowLayer == 0 && $0.frame.width > 40 && $0.frame.height > 40 && lugar[$0.windowID] != nil }
            .sorted { lugar[$0.windowID]! < lugar[$1.windowID]! }
            .map { VentanaInfo(id: $0.windowID, titulo: $0.title ?? "", app: $0.owningApplication?.applicationName ?? "", marco: $0.frame) }
    }
    private func ajuste(_ w: CGFloat, _ h: CGFloat) -> SCStreamConfiguration {
        let c = SCStreamConfiguration()
        c.width = max(1, Int(w.rounded())); c.height = max(1, Int(h.rounded())); c.showsCursor = false; c.captureResolution = .best; c.pixelFormat = kCVPixelFormatType_32BGRA
        return c
    }
    func pantalla(_ p: PantallaInfo) async throws -> CGImage {
        let c = try await contenido()
        guard let d = c.displays.first(where: { $0.displayID == p.id }) else { throw FalloCaptura.noDisponible }
        let inicio = await App.numeroInicio
        // La ventana de inicio y las piezas flotantes propias (miniatura, avisos, cuenta atrás) no deben salir en la captura.
        let propias = c.windows.filter { $0.owningApplication?.processID == getpid() && ($0.title == PanelFlotante.titulo || $0.windowID == inicio) }
        return try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: d, excludingWindows: propias), configuration: ajuste(p.marco.width * p.escala, p.marco.height * p.escala))
    }
    func ventana(_ v: VentanaInfo, escala: CGFloat) async throws -> CGImage {
        guard let w = try await contenido().windows.first(where: { $0.windowID == v.id }) else { throw FalloCaptura.noDisponible }
        let a = ajuste(w.frame.width * escala, w.frame.height * escala)
        a.ignoreShadowsSingleWindow = true; a.shouldBeOpaque = false
        return try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: a)
    }
    func secuencia(_ p: PantallaInfo, zona: CGRect) -> AsyncThrowingStream<CGImage, Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(8)) { k in
            let t = Task {
                do {
                    let c = try await contenido()
                    guard let d = c.displays.first(where: { $0.displayID == p.id }) else { throw FalloCaptura.noDisponible }
                    let yo = c.applications.filter { $0.processID == getpid() }
                    let a = ajuste(zona.width * p.escala, zona.height * p.escala)
                    a.sourceRect = zona; a.minimumFrameInterval = CMTime(value: 1, timescale: 12); a.queueDepth = 4
                    let salida = Salida(k)
                    let s = SCStream(filter: SCContentFilter(display: d, excludingApplications: yo, exceptingWindows: []), configuration: a, delegate: salida)
                    try s.addStreamOutput(salida, type: .screen, sampleHandlerQueue: salida.cola)
                    try await s.startCapture()
                    while !Task.isCancelled { try? await Task.sleep(nanoseconds: 3_600_000_000_000) }
                    try? await s.stopCapture()
                    withExtendedLifetime(salida) {}
                    k.finish()
                } catch { k.finish(throwing: error) }
            }
            k.onTermination = { _ in t.cancel() }
        }
    }

    private final class Salida: NSObject, SCStreamOutput, SCStreamDelegate {
        let k: AsyncThrowingStream<CGImage, Error>.Continuation, cola = DispatchQueue(label: "larga")
        private let ci = CIContext(options: [.cacheIntermediates: false])
        init(_ k: AsyncThrowingStream<CGImage, Error>.Continuation) { self.k = k }
        func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of t: SCStreamOutputType) {
            guard t == .screen, let a = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
                  a[.status] as? Int == SCFrameStatus.complete.rawValue, let p = CMSampleBufferGetImageBuffer(b) else { return }
            let i = CIImage(cvPixelBuffer: p)
            if let c = ci.createCGImage(i, from: i.extent, format: .RGBA8, colorSpace: i.colorSpace ?? Imagen.srgb) { k.yield(c) }
        }
        func stream(_ s: SCStream, didStopWithError e: Error) { k.finish(throwing: e) }
    }
}

extension NSScreen {
    var numero: UInt32 { (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0 }
}
