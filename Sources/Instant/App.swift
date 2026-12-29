import AppKit
import Nucleo
import SwiftUI

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var icono: NSStatusItem?
    private(set) static var inicio: (NSWindow, ModeloInicio)?
    /// La ventana de inicio cuando enseña el historial.
    static var historial: (NSWindow, ModeloHistorial)? { inicio.flatMap { $0.1.seccion == .historial ? ($0.0, $0.1.historial) : nil } }
    private(set) static var inicioVisible = false
    /// Para que no salga en las capturas.
    @MainActor static var numeroInicio: UInt32? { inicio.flatMap { $0.0.windowNumber > 0 ? UInt32($0.0.windowNumber) : nil } }
    /// La app que estaba delante, para devolverle el sitio al capturar.
    private static var anterior: NSRunningApplication?
    private(set) static var ajustes: NSWindow?
    var alArrancar: () -> Void = {}
    private var pendientes: [URL] = [], listo = false

    func applicationDidFinishLaunching(_ n: Notification) {
        Ajustes.yo.aplicar(); Entorno.limpiarPaso()
        let h = Entorno.historial; DispatchQueue.global(qos: .utility).async { Entorno.cerrarDatos(); if h.dias > 0 { h.aplicarLimite() } }
        NSApp.mainMenu = Self.menuPrincipal()
        if !Entorno.demo {
            let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            i.button?.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: Marca.nombre); i.menu = menuIcono(); icono = i
        }
        Atajo.yo.alPulsar = { MainActor.assumeIsolated { Self.pulsado() } }
        Atajo.yo.aplicar()
        if !Entorno.demo {
            let w = NSWorkspace.shared.notificationCenter
            // Al despertar o volver a la sesión se registra otra vez, por si macOS lo hubiera soltado.
            for n in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] { w.addObserver(forName: n, object: nil, queue: .main) { _ in Atajo.yo.aplicar() } }
            w.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { n in
                if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, a.processIdentifier != getpid() { Self.anterior = a }
            }
            Self.anterior = NSWorkspace.shared.frontmostApplication.flatMap { $0.processIdentifier == getpid() ? nil : $0 }
        }
        Coordinador.yo.alGrabar = { [weak self] s in self?.pintarIcono(s) }
        Task { @MainActor in let n = await Archivador.recuperar(); if n > 0 { Aviso.mostrar(n == 1 ? "He recuperado una grabación que quedó a medias" : "He recuperado \(n) grabaciones que quedaron a medias", "film", accion: ("Ver", { Self.abrirHistorial() })) } }
        if !Entorno.demo { DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5) { Lector.preparar(.standard) } }
        listo = true
        if pendientes.isEmpty, !Entorno.captura { Self.abrirInicio() }
        pendientes.forEach(abrir); pendientes = []
        alArrancar()
    }
    func applicationWillTerminate(_ n: Notification) { Entorno.limpiarPaso() }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows v: Bool) -> Bool { if !Self.inicioVisible { Self.abrirInicio(.capturar) } else { Self.abrirInicio() }; return false }
    func applicationDidBecomeActive(_ n: Notification) { Self.inicio?.1.refrescar() }
    func applicationDockMenu(_ s: NSApplication) -> NSMenu? { let m = NSMenu(); ponerCaptura(m, teclas: false); return m }
    /// El atajo global hace lo mismo que el botón Capturar.
    @MainActor static func pulsado() { if inicio?.1.prueba.recibido() == true { return }; Coordinador.yo.empezar(Ajustes.yo.tipo) }
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        guard let e = VentanaEditor.abiertas.first(where: { $0.m.pendiente }) else {
            guard let g = MainActor.assumeIsolated({ Coordinador.yo.grabando }) else { return .terminateNow }
            // Se guarda lo grabado antes de salir.
            Task { @MainActor in await g.acabar(); s.reply(toApplicationShouldTerminate: true) }; return .terminateLater
        }
        // Quedan dibujos sin guardar: se pregunta en su ventana y no se cierra la app.
        Self.traer(e.ventana); e.ventana.performClose(nil); return .terminateCancel
    }
    func application(_ a: NSApplication, open us: [URL]) { if listo { us.forEach(abrir) } else { pendientes += us } }
    private func abrir(_ u: URL) { if let o = Orden(u) { MainActor.assumeIsolated { Self.cumplir(o) } } }

    /// Una dirección solo abre la interfaz: capturar siempre lo decide la persona.
    @MainActor static func cumplir(_ o: Orden) {
        switch o {
        case .modo(let m, let s): Coordinador.yo.empezarDesdeFuera(m, espera: s)
        case .repetir: Coordinador.yo.empezarDesdeFuera(.area, proponerUltima: true)
        case .inicio: abrirInicio(.capturar)
        case .historial(let b): abrirHistorial(b)
        case .ajustes: abrirAjustes()
        }
    }

    // MARK: Ventanas

    static func frente() { guard !Entorno.captura else { return }; NSApp.setActivationPolicy(.regular); NSApp.activate() }
    /// Enseña una ventana y la deja activa. Al pasar de la barra de menús al Dock, macOS puede no hacer caso a la primera: la ventana quedaría inactiva, con los botones apagados, o detrás de otra app.
    static func traer(_ w: NSWindow) {
        guard !Entorno.captura else { return }
        frente(); w.makeKeyAndOrderFront(nil); w.orderFrontRegardless(); insistir(w, 5)
    }
    private static func insistir(_ w: NSWindow, _ n: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak w] in
            guard let w, w.isVisible, !NSApp.isActive else { return }
            NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil)
            if n > 1 { insistir(w, n - 1) }
        }
    }
    /// Sin ventanas abiertas, la app vuelve a vivir solo en la barra de menús.
    static func revisarDock() {
        DispatchQueue.main.async { if !Entorno.captura, VentanaEditor.abiertas.isEmpty, MainActor.assumeIsolated({ VentanaVideo.abiertas.isEmpty }), !inicioVisible, ajustes == nil { NSApp.setActivationPolicy(.accessory) } }
    }
    @objc static func abrirHistorial() { abrirHistorial(nil) }
    static func abrirHistorial(_ b: String?) { abrirInicio(.historial); if let b { inicio!.1.historial.busca = b } }
    static func abrirInicio(_ s: ModeloInicio.Seccion? = nil) {
        if inicio == nil {
            let m = ModeloInicio(), w = ventanaDeCristal(Marca.nombre, CGSize(width: 820, height: 650), minimo: CGSize(width: 740, height: 440))
            let h = Alojada(rootView: VistaInicio(m: m)); h.sizingOptions = []
            w.contentView = h; w.delegate = NSApp.delegate as? App; inicio = (w, m)
        }
        inicioVisible = true; inicio!.1.refrescar(); if let s { inicio!.1.seccion = s }
        if !Entorno.captura { traer(inicio!.0) }
    }
    /// Esconde la ventana de inicio para capturar y devuelve el sitio a la app de antes. Dice si estaba a la vista.
    @discardableResult static func apartarInicio() -> Bool {
        guard let w = inicio?.0, inicioVisible else { return false }
        inicioVisible = false; inicio?.1.prueba.parar()
        guard !Entorno.captura else { return true }
        w.orderOut(nil)
        if NSApp.isActive, let a = anterior, !a.isTerminated { NSApp.yieldActivation(to: a); a.activate(from: .current) }
        return true
    }
    static func abrirAjustes() {
        if ajustes == nil {
            let w = ventanaDeCristal("Ajustes", CGSize(width: 560, height: 700), minimo: CGSize(width: 520, height: 400))
            let h = Alojada(rootView: VistaAjustes()); h.sizingOptions = []
            w.contentView = h; w.delegate = NSApp.delegate as? App; ajustes = w
        }
        if !Entorno.captura { traer(ajustes!) }
    }
    func windowWillClose(_ n: Notification) {
        guard let w = n.object as? NSWindow else { return }
        w.contentView = nil
        if w === Self.inicio?.0 { Self.inicio?.1.prueba.parar(); Self.inicio = nil; Self.inicioVisible = false; Entorno.historial.alCambiar = nil } else if w === Self.ajustes { Self.ajustes = nil }
        Self.revisarDock()
    }

    // MARK: Menús

    @objc private func modo(_ s: NSMenuItem) { if let m = s.representedObject as? String, let k = Modo(rawValue: m) { MainActor.assumeIsolated { Ajustes.yo.tipo = k; Coordinador.yo.empezar(k) } } }
    @objc private func capturar() { MainActor.assumeIsolated { Coordinador.yo.empezar(Ajustes.yo.tipo) } }
    @objc private func programar(_ s: NSMenuItem) { MainActor.assumeIsolated { if s.tag > 0 { Ajustes.yo.espera = s.tag }; Coordinador.yo.empezar(Ajustes.yo.tipo, espera: Ajustes.yo.espera) } }
    @objc private func otroTiempo() { Self.abrirInicio(.capturar); DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { Self.inicio?.1.pedirTiempo += 1 } }
    @objc private func verInicio() { Self.abrirInicio(.capturar) }
    /// Lo mismo en el menú de la app, el del icono y el del Dock.
    private func ponerCaptura(_ m: NSMenu, teclas: Bool) {
        func item(_ t: String, _ s: Selector, _ k: String = "") -> NSMenuItem { let i = m.addItem(withTitle: t, action: s, keyEquivalent: teclas ? k : ""); i.target = self; return i }
        _ = item("Capturar", #selector(capturar), "n")
        let p = item("Programar", #selector(programar(_:))), q = NSMenu(); p.submenu = q
        for n in Espera.fijas { let i = q.addItem(withTitle: "En \(n) segundos", action: #selector(programar(_:)), keyEquivalent: ""); i.target = self; i.tag = n }
        q.addItem(.separator())
        let u = q.addItem(withTitle: "Con el último tiempo", action: #selector(programar(_:)), keyEquivalent: teclas ? "p" : ""); u.target = self
        q.addItem(withTitle: "Otro tiempo…", action: #selector(otroTiempo), keyEquivalent: "").target = self
        m.addItem(.separator())
        for (n, k) in Modo.allCases.enumerated() { let i = item(k.titulo, #selector(modo(_:)), "\(n + 1)"); i.representedObject = k.rawValue; i.image = NSImage(systemSymbolName: k.simbolo, accessibilityDescription: nil) }
        m.addItem(.separator())
        _ = item("Repetir la última zona", #selector(repetir), "r")
    }
    @objc private func repetir() { MainActor.assumeIsolated { Coordinador.yo.repetir() } }
    @objc private func verHistorial() { Self.abrirHistorial() }
    @objc func verAjustes() { Self.abrirAjustes() }
    /// Mientras se graba, el icono es rojo, enseña el tiempo y su menú manda sobre la grabación.
    @MainActor private func pintarIcono(_ s: SesionVideo?) {
        guard let i = icono, let b = i.button else { return }
        guard let s else {
            i.length = NSStatusItem.squareLength; b.title = ""; b.contentTintColor = nil
            b.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: Marca.nombre); i.menu = menuIcono(); return
        }
        i.length = NSStatusItem.variableLength; b.imagePosition = .imageLeading; b.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium); b.title = " " + s.m.tiempo
        b.image = NSImage(systemSymbolName: s.m.pausada ? "pause.circle.fill" : "record.circle.fill", accessibilityDescription: s.m.pausada ? "Grabación en pausa" : "Grabando"); b.contentTintColor = s.m.pausada ? .systemOrange : .systemRed
        if i.menu?.title != "grabando" { i.menu = menuGrabando(); i.menu?.title = "grabando" }
        i.menu?.items.first { $0.action == #selector(pausarVideo) }?.title = s.m.pausada ? "Seguir grabando" : "Pausar"
    }
    @objc private func pausarVideo() { MainActor.assumeIsolated { Coordinador.yo.grabando?.alternarPausa() } }
    @objc private func terminarVideo() { MainActor.assumeIsolated { Coordinador.yo.grabando?.terminar() } }
    private func menuGrabando() -> NSMenu {
        let m = NSMenu()
        m.addItem(withTitle: "Terminar y guardar", action: #selector(terminarVideo), keyEquivalent: "").target = self
        m.addItem(withTitle: "Pausar", action: #selector(pausarVideo), keyEquivalent: "").target = self
        m.addItem(.separator()); m.addItem(withTitle: "Salir de \(Marca.nombre)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        return m
    }
    func menuIcono() -> NSMenu {
        let m = NSMenu()
        ponerCaptura(m, teclas: false)
        m.addItem(.separator())
        m.addItem(withTitle: "Abrir \(Marca.nombre)", action: #selector(verInicio), keyEquivalent: "").target = self
        m.addItem(withTitle: "Historial", action: #selector(verHistorial), keyEquivalent: "").target = self
        m.addItem(withTitle: "Ajustes…", action: #selector(verAjustes), keyEquivalent: "").target = self
        m.addItem(.separator()); m.addItem(withTitle: "Salir de \(Marca.nombre)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        return m
    }
    static func menuPrincipal() -> NSMenu {
        let b = NSMenu()
        func sub(_ t: String, _ xs: [(String, Selector?, String, NSEvent.ModifierFlags)]) {
            let i = NSMenuItem(), m = NSMenu(title: t)
            for (n, s, k, f) in xs { if n == "-" { m.addItem(.separator()) } else { let x = m.addItem(withTitle: n, action: s, keyEquivalent: k); x.keyEquivalentModifierMask = f } }
            i.submenu = m; b.addItem(i)
        }
        let c: NSEvent.ModifierFlags = .command, cs: NSEvent.ModifierFlags = [.command, .shift], raya: (String, Selector?, String, NSEvent.ModifierFlags) = ("-", nil, "", c)
        sub(Marca.nombre, [("Ajustes…", #selector(verAjustes), ",", c), raya, ("Ocultar \(Marca.nombre)", #selector(NSApplication.hide(_:)), "h", c), ("Salir de \(Marca.nombre)", #selector(NSApplication.terminate(_:)), "q", c)])
        let k = NSMenuItem(), mk = NSMenu(title: "Capturar"); (NSApp.delegate as? App)?.ponerCaptura(mk, teclas: true); k.submenu = mk; b.addItem(k)
        sub("Archivo", [("Guardar", #selector(VentanaEditor.guardar(_:)), "s", c), ("Copiar imagen", #selector(VentanaEditor.copiar(_:)), "c", cs), raya, ("Cerrar", #selector(NSWindow.performClose(_:)), "w", c)])
        sub("Edición", [("Deshacer", #selector(VentanaEditor.deshacer(_:)), "z", c), ("Rehacer", #selector(VentanaEditor.rehacer(_:)), "z", cs), raya,
                        ("Cortar", #selector(NSText.cut(_:)), "x", c), ("Copiar", #selector(NSText.copy(_:)), "c", c), ("Pegar", #selector(NSText.paste(_:)), "v", c), ("Seleccionar todo", #selector(NSText.selectAll(_:)), "a", c), ("Duplicar", #selector(VentanaEditor.duplicar(_:)), "d", c)])
        sub("Visualización", [("Inicio", #selector(verInicio), "i", cs), ("Historial", #selector(verHistorial), "h", cs), raya, ("Acercar", #selector(VentanaEditor.acercar(_:)), "+", c), ("Alejar", #selector(VentanaEditor.alejar(_:)), "-", c), ("Ajustar a la ventana", #selector(VentanaEditor.ajustar(_:)), "0", c), ("Tamaño real", #selector(VentanaEditor.real(_:)), "1", c)])
        return b
    }
}
