import CoreGraphics
import Foundation

public struct PantallaInfo: Equatable {
    public let id: UInt32
    /// En puntos, con el origen arriba a la izquierda de la pantalla principal.
    public let marco: CGRect
    public let escala: CGFloat
    public init(id: UInt32, marco: CGRect, escala: CGFloat) { self.id = id; self.marco = marco; self.escala = escala }
}

public struct VentanaInfo: Equatable, Identifiable {
    public let id: UInt32
    public let titulo: String, app: String
    public let marco: CGRect
    public init(id: UInt32, titulo: String, app: String, marco: CGRect) { self.id = id; self.titulo = titulo; self.app = app; self.marco = marco }
}

public enum FalloCaptura: Error, Equatable { case sinPermiso, noDisponible }

/// De dónde salen las imágenes: la pantalla real o la demostración. Grabar vídeo, si se añade, partiría de `secuencia`.
public protocol FuenteCaptura: AnyObject {
    /// Consulta el permiso sin pedirlo.
    var permitida: Bool { get }
    func pantallas() async throws -> [PantallaInfo]
    /// De delante hacia atrás.
    func ventanas() async throws -> [VentanaInfo]
    func pantalla(_ p: PantallaInfo) async throws -> CGImage
    func ventana(_ v: VentanaInfo, escala: CGFloat) async throws -> CGImage
    /// Fotogramas de una zona (en puntos de esa pantalla). Termina al cancelar la tarea que los lee.
    func secuencia(_ p: PantallaInfo, zona: CGRect) -> AsyncThrowingStream<CGImage, Error>
}
