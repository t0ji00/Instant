// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Instant",
    platforms: [.macOS("26.0")],
    targets: [
        // Unión de capturas, selección, documento del editor, pintado, exportación, texto e historial. Sin ventanas.
        .target(name: "Nucleo", path: "Sources/Nucleo"),
        .executableTarget(name: "Instant", dependencies: ["Nucleo"], path: "Sources/Instant"),
        // Ejecutor de pruebas propio: las Command Line Tools no traen XCTest.
        .executableTarget(name: "Pruebas", dependencies: ["Nucleo"], path: "Sources/Pruebas"),
    ]
)
