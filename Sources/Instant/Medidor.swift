import AppKit
import Nucleo

/// Tiempos de trabajo de la app por cada movimiento del ratón. No incluye lo que tarde la pantalla en refrescarse.
@MainActor
enum Medidor {
    private static func resumen(_ n: String, _ t: [Double]) { let s = t.sorted(); print(String(format: "%@: media %.2f ms, p95 %.2f ms, máximo %.2f ms", n, s.reduce(0, +) / Double(s.count), s[Int(Double(s.count) * 0.95)], s.last!)) }
    static func ms(_ f: () -> Void) -> Double { let a = CACurrentMediaTime(); f(); return (CACurrentMediaTime() - a) * 1000 }
    static var memoria: Double {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return Double(i.phys_footprint) / 1_048_576
    }

    static func medir() async {
        Ajustes.yo.alSoltar = false
        _ = (Entorno.fuente as! FuenteDemo).escritorio
        let c = Coordinador.yo, f = Entorno.fuente as! FuenteDemo
        print(String(format: "Abrir la selección con la imagen ya lista: %.1f ms", ms { c.estado.modo = .area; c.abrir([(f.info, f.escritorio)], Demo.ventanas); c.ventanas[0].contentView!.layoutSubtreeIfNeeded(); CATransaction.flush() }))
        guard let v = c.ventanas.first?.vista else { return }
        Autoprueba.raton(v, .leftMouseDown, CGPoint(x: 80, y: 80))
        var t: [Double] = []
        for i in 0..<600 { let p = CGPoint(x: 100 + Double(i) * 2, y: 100 + Double(i) * 1.2 + sin(Double(i) / 9) * 30); t.append(ms { Autoprueba.raton(v, .leftMouseDragged, p); CATransaction.flush() }); if i % 60 == 0 { await Muestrario.esperar(0.01) } }
        resumen("Arrastrar la selección, 2880 × 1800, con lupa", t)
        Autoprueba.raton(v, .leftMouseUp, CGPoint(x: 1300, y: 800)); c.cerrar()

        let e = VentanaEditor.abrir(Captura(f.escritorio, modo: .pantalla, escala: 2)); e.ventana.contentView?.layoutSubtreeIfNeeded(); await Muestrario.esperar(0.3)
        guard let l = e.m.lienzo else { return }
        e.m.cambiar { d in for i in 0..<40 { let x = CGFloat(i % 8) * 340 + 60, y = CGFloat(i / 8) * 340 + 60; d.anotaciones.append(Anotacion([.flecha, .rectangulo, .elipse, .pixelar, .desenfocar][i % 5], a: CGPoint(x: x, y: y), b: CGPoint(x: x + 260, y: y + 220))) } }
        let g = Imagen.contexto(Int(l.bounds.width * 2), Int(l.bounds.height * 2))!; g.scaleBy(x: 2, y: 2); l.pintar(en: g, esc: 2)
        for (h, n) in [(Herramienta.rectangulo, "Dibujar un rectángulo con otros 40 elementos"), (.lapiz, "Dibujar a lápiz con otros 40 elementos")] {
            e.m.herramienta = h; let a = l.aVista(CGPoint(x: 200, y: 200)); Autoprueba.raton(l, .leftMouseDown, a); t = []
            for i in 0..<300 {
                let p = CGPoint(x: a.x + Double(i) * 1.6, y: a.y + Double(i) + sin(Double(i) / 7) * 20)
                t.append(ms {
                    Autoprueba.raton(l, .leftMouseDragged, p)
                    // Peor caso razonable: repintar todo lo que abarca el elemento.
                    if let q = e.m.doc.anotaciones.last { g.saveGState(); g.clip(to: l.aVista(q.alcance).insetBy(dx: -16, dy: -16)); l.pintar(en: g, esc: 2); g.restoreGState() }
                })
            }
            Autoprueba.raton(l, .leftMouseUp, a); resumen(n, t); e.m.deshacer()
        }
        print(String(format: "Exportar 2880 × 1800 con 40 elementos: %.0f ms", ms { _ = Pintor.aplanar(e.m.doc) }))
        print(String(format: "Memoria con el editor abierto: %.0f MB", memoria))
        e.m.exportado = e.m.pila.actual; e.ventana.close()
    }

    /// Hace una captura completa, abre y cierra el editor y el historial, y se queda esperando.
    static func quedarse() async {
        Ajustes.yo.alSoltar = false
        print(String(format: "Memoria al arrancar: %.0f MB", memoria))
        let c = Coordinador.yo
        if let v = await Autoprueba.abrir() { Autoprueba.arrastrar(v, CGPoint(x: 100, y: 100), CGPoint(x: 900, y: 600)); v.confirmar() }
        _ = await Autoprueba.hasta(100) { Miniaturas.yo.lista.first?.0.ficha != nil }
        await Muestrario.esperar(4)
        if let k = Miniaturas.yo.lista.first?.0 { Miniaturas.yo.quitar(k); let e = VentanaEditor.abrir(k); await Muestrario.esperar(0.5); e.ventana.close() }
        App.abrirHistorial(); await Muestrario.esperar(0.5); App.historial?.0.close(); c.cerrar()
        // La pantalla inventada solo existe en la demostración.
        Entorno.fuente = FuenteDemo()
        await Muestrario.esperar(1); print(String(format: "Memoria tras una captura completa: %.0f MB\nLISTA", memoria))
    }
}
