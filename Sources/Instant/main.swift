import AppKit
import Nucleo

// Opciones de desarrollo. Con --demo nada es real: pantalla inventada, y portapapeles, Papelera, preferencias e historial aparte.
//   --demo CARPETA               trabaja solo dentro de CARPETA
//   --captura MODO SALIDA.png    dibuja una parte de la interfaz sin mostrarla (requiere --demo)
//   --autoprueba                 maneja la interfaz fuera de pantalla con ratón y teclas simulados (requiere --demo)
//   --clics [PARTE]              hace clic en todos los botones de todas las ventanas, sin enseñarlas (requiere --demo)
//   --editor PARTE               ventana, zoom-portatil, zoom-externa, herramientas o fluidez del editor, con clics y gestos (requiere --demo)
//   --medir                      tiempos de respuesta (requiere --demo)
//   --autoprueba-video          lo mismo con las grabaciones, con imagen y sonido inventados (requiere --demo)
//   --medir-video CASO          procesador y memoria al grabar (requiere --demo)
//   --probar-atajo SEGUNDOS      registra de verdad un atajo que nadie usa (⌃⌥⇧⌘F19) y manda su aviso a la propia app (requiere --demo)
//   --reposo                     hace una captura completa y se queda quieta, para medir el reposo (requiere --demo)
let args = CommandLine.arguments
if let i = args.firstIndex(of: "--demo"), args.count > i + 1 {
    Entorno.raiz = URL(fileURLWithPath: args[i + 1])
    Ajustes.almacen = AlmacenEnMemoria()
    Entorno.fuente = FuenteDemo()
    Entorno.portapapeles = PortapapelesFalso(); Entorno.permisos = PermisosFalsos()
    Entorno.fuenteVideo = { FuenteVideoDemo((Entorno.fuente as! FuenteDemo).escritorio, fps: Ajustes.yo.vFps) }; Entorno.camara = { CamaraDemo() }
}
setvbuf(stdout, nil, _IOLBF, 0)
let app = NSApplication.shared
let delegado = App()
app.delegate = delegado
let oculta = ["--captura", "--autoprueba", "--medir", "--reposo", "--autoprueba-video", "--medir-video", "--probar-atajo", "--clics", "--editor"].contains { args.contains($0) }
if oculta {
    guard Entorno.demo else { print("Hace falta --demo CARPETA"); exit(2) }
    Entorno.captura = true
    app.setActivationPolicy(.prohibited)
    Task { @MainActor in
        if let i = args.firstIndex(of: "--captura"), args.count > i + 2 { await Muestrario.hacer(args[i + 1], URL(fileURLWithPath: args[i + 2])); exit(0) }
        if args.contains("--autoprueba-video") { exit(await AutopruebaVideo.hacer()) }
        if let i = args.firstIndex(of: "--medir-video") { await AutopruebaVideo.medir(args.count > i + 1 ? args[i + 1] : "normal"); exit(0) }
        if let i = args.firstIndex(of: "--probar-atajo") { exit(await Autoprueba.atajo(args.count > i + 1 ? Double(args[i + 1]) ?? 0 : 0)) }
        if let i = args.firstIndex(of: "--clics") { Vigia.activo = true; exit(await AutopruebaClics.hacer(args.count > i + 1 ? Int(args[i + 1]) : nil)) }
        if args.contains("--editor") { Vigia.activo = true; exit(await AutopruebaEditor.hacer(args.last!)) }
        if args.contains("--medir") { await Medidor.medir(); exit(0) }
        if args.contains("--reposo") { await Medidor.quedarse(); return }
        exit(await Autoprueba.hacer())
    }
} else { app.setActivationPolicy(.accessory) }
app.run()
