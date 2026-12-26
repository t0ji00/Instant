import Foundation

/// Carpetas y archivos que solo puede abrir su dueño.
public enum Privado {
    /// La crea si falta. Los permisos se ponen siempre: `createDirectory` no toca los de una que ya existe.
    public static func carpeta(_ u: URL) throws {
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); chmod(u.path, 0o700)
    }
    public static func archivo(_ u: URL) { chmod(u.path, 0o600) }

    /// Corrige los permisos de lo que ya hay, sin abrir ningún archivo ni seguir enlaces. Devuelve cuántos ha cambiado.
    @discardableResult
    public static func cerrar(_ c: URL) -> Int {
        var n = 0
        func uno(_ p: String) {
            var s = stat(); guard lstat(p, &s) == 0 else { return }
            let t = s.st_mode & S_IFMT, m: mode_t = t == S_IFDIR ? 0o700 : 0o600
            if t == S_IFDIR || t == S_IFREG, s.st_mode & 0o777 != m, chmod(p, m) == 0 { n += 1 }
        }
        uno(c.path)
        if let e = FileManager.default.enumerator(atPath: c.path) { for case let x as String in e { uno(c.appendingPathComponent(x).path) } }
        return n
    }

    /// Spotlight no mira dentro de una carpeta acabada en «.noindex» (el archivo `.metadata_never_index` ya no sirve en macOS 27).
    /// La anterior cambia de nombre, sin copiar ni abrir nada, y deja un enlace para que una versión antigua de la app la siga encontrando.
    public static func sinIndice(_ n: String, en c: URL) -> URL {
        let vieja = c.appendingPathComponent(n), nueva = c.appendingPathComponent(n + ".noindex"), fm = FileManager.default
        var s = stat()
        guard lstat(vieja.path, &s) == 0, s.st_mode & S_IFMT == S_IFDIR else { return nueva }
        if !fm.fileExists(atPath: nueva.path) {
            // Si no se puede mover, se sigue usando la de siempre: antes eso que perder de vista las capturas.
            guard (try? fm.moveItem(at: vieja, to: nueva)) != nil else { return vieja }
            try? fm.createSymbolicLink(atPath: vieja.path, withDestinationPath: n + ".noindex")
        }
        return nueva
    }
}
