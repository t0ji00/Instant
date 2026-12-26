import AppKit
import Nucleo

if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "--icono" { Icono.hacer(URL(fileURLWithPath: CommandLine.arguments[2])) }

setvbuf(stdout, nil, _IOLBF, 0)
if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "--morir" { grabarHastaMorir(URL(fileURLWithPath: CommandLine.arguments[2])) }
var fallos = 0, bien = 0
func comprobar(_ c: Bool, _ que: String, _ mas: @autoclosure () -> String = "") {
    if c { bien += 1 } else { fallos += 1; print("  ✗ \(que) \(mas())") }
}
func caso(_ n: String, _ f: () throws -> Void) {
    let t = Date(), antes = fallos
    do { try f() } catch { fallos += 1; print("  ✗ error: \(error)") }
    print("\(fallos == antes ? "✓" : "✗") \(n) (\(Int(Date().timeIntervalSince(t) * 1000)) ms)")
}
let temporal = FileManager.default.temporaryDirectory.appendingPathComponent("Instant-pruebas-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: temporal, withIntermediateDirectories: true)

func iguales(_ a: CGImage, _ b: CGImage) -> Bool { a.width == b.width && a.height == b.height && Imagen.bytes(a) == Imagen.bytes(b) }

let grupos: [(String, () -> Void)] = [("union", casosUnion), ("seleccion", casosSeleccion), ("editor", casosEditor), ("tapado", casosTapado), ("exportar", casosExportar),
                                      ("historial", casosHistorial), ("lector", casosLector), ("ordenes", casosOrdenes),
                                      ("video", casosVideo), ("sincronia", casosSincronia), ("recorte", casosRecorte), ("escena", casosEscena), ("cierre", casosCierre)]
let pedidos = Set(CommandLine.arguments.dropFirst())
for (n, f) in grupos where pedidos.isEmpty || pedidos.contains(n) { f() }

try? FileManager.default.removeItem(at: temporal)
print("\n\(bien) comprobaciones bien, \(fallos) mal")
exit(fallos == 0 ? 0 : 1)
