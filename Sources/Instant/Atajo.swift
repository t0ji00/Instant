import AppKit
import Carbon.HIToolbox

struct Combinacion: Equatable {
    let tecla: UInt32
    let mods: UInt32       // de Carbon
    let nombre: String
    /// Los de fábrica: ⌃⌘X, y ⌃⇧⌘S de la primera versión. Van por tecla física, así que valen en teclado español e inglés.
    static let inicial = Combinacion(tecla: UInt32(kVK_ANSI_X), mods: UInt32(controlKey | cmdKey), nombre: "X")
    static let primera = Combinacion(tecla: UInt32(kVK_ANSI_S), mods: UInt32(controlKey | shiftKey | cmdKey), nombre: "S")

    init(tecla: UInt32, mods: UInt32, nombre: String) { self.tecla = tecla; self.mods = mods; self.nombre = nombre }
    init?(guardada s: String) {
        let p = s.split(separator: "|").map(String.init)
        guard p.count == 3, let t = UInt32(p[0]), let m = UInt32(p[1]) else { return nil }
        self.init(tecla: t, mods: m, nombre: p[2])
    }
    init?(_ e: NSEvent) {
        let f = e.modifierFlags
        var m = 0
        if f.contains(.command) { m |= cmdKey }; if f.contains(.shift) { m |= shiftKey }; if f.contains(.option) { m |= optionKey }; if f.contains(.control) { m |= controlKey }
        let especiales: [Int: String] = [kVK_Space: "Espacio", kVK_Return: "↩", kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"]
        guard let n = especiales[Int(e.keyCode)] ?? e.charactersIgnoringModifiers?.uppercased().trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty else { return nil }
        self.init(tecla: UInt32(e.keyCode), mods: UInt32(m), nombre: n)
    }
    var guardada: String { "\(tecla)|\(mods)|\(nombre)" }
    var texto: String {
        (mods & UInt32(controlKey) != 0 ? "⌃" : "") + (mods & UInt32(optionKey) != 0 ? "⌥" : "") + (mods & UInt32(shiftKey) != 0 ? "⇧" : "") + (mods & UInt32(cmdKey) != 0 ? "⌘" : "") + nombre
    }

    /// Con palabras, para quien no conozca los símbolos.
    var palabras: String {
        ([(controlKey, "Control"), (optionKey, "Opción"), (shiftKey, "Mayúsculas"), (cmdKey, "Comando")].filter { mods & UInt32($0.0) != 0 }.map(\.1) + [nombre == "↩" ? "Intro" : nombre]).joined(separator: " + ")
    }

    /// Por qué no se puede usar, o nil si vale. Solo consulta los atajos del sistema; no cambia ninguno.
    var pega: String? {
        let c = mods & UInt32(cmdKey) != 0, k = mods & UInt32(controlKey) != 0, o = mods & UInt32(optionKey) != 0, s = mods & UInt32(shiftKey) != 0
        if !(c || k || o) { return "Añade ⌘, ⌃ o ⌥." }
        if c, s, [kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6].contains(Int(tecla)) { return "macOS lo usa para sus capturas." }
        if c, !k, !(o && s) { return "Muchas apps usan ese atajo. Añade ⌃." }
        if k, o, !c, !s { return "VoiceOver usa ⌃⌥. Añade otra tecla." }
        var lista: Unmanaged<CFArray>?
        if CopySymbolicHotKeys(&lista) == noErr, let l = lista?.takeRetainedValue() as? [[String: Any]] {
            for a in l where a[kHISymbolicHotKeyEnabled as String] as? Bool == true {
                if (a[kHISymbolicHotKeyCode as String] as? NSNumber)?.uint32Value == tecla, let m = (a[kHISymbolicHotKeyModifiers as String] as? NSNumber)?.uint32Value, m & 0x1F00 == mods { return "macOS ya usa ese atajo." }
            }
        }
        return nil
    }
}

/// Teclas globales con el registro de Carbon: no lee el teclado ni necesita permisos.
enum TeclasGlobales {
    private static var acciones: [UInt32: () -> Void] = [:], listo = false
    static func registrar(_ id: UInt32, _ tecla: UInt32, _ mods: UInt32, exclusiva: Bool, _ f: @escaping () -> Void) -> (EventHotKeyRef?, OSStatus) {
        if !listo {
            listo = true
            var e = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, e, _ in
                var k = EventHotKeyID()
                guard GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &k) == noErr else { return OSStatus(eventNotHandledErr) }
                DispatchQueue.main.async { TeclasGlobales.acciones[k.id]?() }; return noErr
            }, 1, &e, nil, nil)
        }
        var r: EventHotKeyRef?
        let x = RegisterEventHotKey(tecla, mods, EventHotKeyID(signature: OSType(0x494E_5354), id: id), GetApplicationEventTarget(), exclusiva ? OptionBits(kEventHotKeyExclusive) : 0, &r)
        if x == noErr { acciones[id] = f }
        return (r, x)
    }
    static func quitar(_ id: UInt32, _ r: EventHotKeyRef?) { if let r { UnregisterEventHotKey(r) }; acciones[id] = nil }
}

/// Los dos atajos para capturar: el principal y el segundo.
final class Atajo: ObservableObject {
    static let yo = Atajo()
    /// Por qué no funciona cada uno, o nil si está bien.
    @Published private(set) var avisos: [String?] = [nil, nil]
    @Published private(set) var activos = [false, false]
    var aviso: String? { avisos.compactMap { $0 }.first }
    var alPulsar: () -> Void = {}
    private var refs: [EventHotKeyRef?] = [nil, nil]

    func aplicar() {
        guard !Entorno.demo else { return }
        let a = Ajustes.yo; registrar([a.atajo, a.atajo2])
    }
    /// Mientras se graba otro, para que las teclas lleguen a la ventana y no capturen.
    func pausar() { if !Entorno.demo { registrar([nil, nil]) } }
    /// En exclusiva: es la única forma de que macOS diga si otra app ya lo tiene reservado.
    func registrar(_ cs: [Combinacion?]) {
        var v: [String?] = [nil, nil], s = [false, false]
        for i in 0..<2 { TeclasGlobales.quitar(UInt32(i + 1), refs[i]); refs[i] = nil }
        for (i, c) in cs.prefix(2).enumerated() {
            guard let c else { continue }
            if let p = c.pega { v[i] = "\(c.palabras): \(p)"; continue }
            let (r, x) = TeclasGlobales.registrar(UInt32(i + 1), c.tecla, c.mods, exclusiva: true) { Atajo.yo.alPulsar() }
            refs[i] = r; s[i] = x == noErr
            if x == OSStatus(eventHotKeyExistsErr) { v[i] = "Otra app tiene reservado \(c.palabras). Elige otro." }
            else if x != noErr { v[i] = "macOS no ha aceptado \(c.palabras) (error \(x)). Elige otro." }
        }
        avisos = v; activos = s
    }
}
