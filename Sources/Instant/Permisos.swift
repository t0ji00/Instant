import AppKit
import AVFoundation
import Nucleo

enum Permiso: String {
    case microfono, camara, teclas
    var titulo: String { switch self { case .microfono: "Falta permiso para el micrófono"; case .camara: "Falta permiso para la cámara"; case .teclas: "Falta permiso para ver las teclas" } }
    var simbolo: String { switch self { case .microfono: "mic"; case .camara: "web.camera"; case .teclas: "keyboard" } }
    var texto: String {
        switch self {
        case .microfono: "\(Marca.nombre) solo escucha mientras grabas con el micrófono encendido. Nada sale de este Mac."
        case .camara: "\(Marca.nombre) solo enciende la cámara mientras grabas con la burbuja puesta. Nada sale de este Mac."
        case .teclas: "macOS lo llama «Monitorización de entrada». \(Marca.nombre) solo enseña atajos como ⌘C, y solo mientras grabas. Nunca enseña lo que escribes ni las contraseñas."
        }
    }
}

/// Los permisos solo se piden cuando la persona enciende la opción que los necesita.
protocol Permisos: AnyObject {
    /// Consulta sin preguntar.
    func tiene(_ p: Permiso) -> Bool
    func pedir(_ p: Permiso, _ fin: @escaping (Bool) -> Void)
    /// Pantalla: macOS solo enseña su aviso la primera vez, y la app tiene que abrirse de nuevo para usar el permiso.
    func pedirPantalla()
    func ajustesPantalla()
    func reabrir()
}
final class PermisosSistema: Permisos {
    func tiene(_ p: Permiso) -> Bool {
        switch p {
        case .microfono: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        case .camara: AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        case .teclas: CGPreflightListenEventAccess()
        }
    }
    func pedirPantalla() { CGRequestScreenCaptureAccess() }
    func ajustesPantalla() { if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(u) } }
    /// Espera a que esta copia se cierre, como mucho un minuto, y la vuelve a abrir.
    func reabrir() {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "n=0; while kill -0 \"$1\" 2>/dev/null; do n=$((n+1)); [ $n -gt 300 ] && exit; sleep 0.2; done; open \"$2\"", "sh", "\(getpid())", Bundle.main.bundlePath]
        do { try p.run(); NSApp.terminate(nil) } catch { Aviso.mostrar("Cierra \(Marca.nombre) y vuelve a abrirla", "arrow.clockwise") }
    }
    func pedir(_ p: Permiso, _ fin: @escaping (Bool) -> Void) {
        if p == .teclas { CGRequestListenEventAccess(); fin(tiene(.teclas)); return }
        let m: AVMediaType = p == .microfono ? .audio : .video
        if AVCaptureDevice.authorizationStatus(for: m) == .notDetermined { AVCaptureDevice.requestAccess(for: m) { b in DispatchQueue.main.async { fin(b) } }; return }
        // Ya se negó antes: macOS no vuelve a preguntar.
        if !tiene(p), let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(p == .microfono ? "Microphone" : "Camera")") { NSWorkspace.shared.open(u) }
        fin(tiene(p))
    }
}
/// El de las pruebas: anota lo que se pide y contesta lo que se le diga.
final class PermisosFalsos: Permisos {
    var dados: Set<Permiso> = [], pedidos: [Permiso] = [], respuesta = true, pantalla: [String] = []
    func pedirPantalla() { pantalla.append("pedir") }
    func ajustesPantalla() { pantalla.append("ajustes") }
    func reabrir() { pantalla.append("reabrir") }
    func tiene(_ p: Permiso) -> Bool { dados.contains(p) }
    func pedir(_ p: Permiso, _ fin: @escaping (Bool) -> Void) { pedidos.append(p); if respuesta { dados.insert(p) }; fin(respuesta) }
}
