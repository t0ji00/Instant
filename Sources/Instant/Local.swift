import SwiftUI

/// Sustituto de @State: en este SDK es una macro y las Command Line Tools no traen su complemento.
@propertyWrapper
struct Local<T>: DynamicProperty {
    private final class Caja: ObservableObject { @Published var v: T; init(_ v: T) { self.v = v } }
    @StateObject private var caja: Caja
    init(wrappedValue v: @autoclosure @escaping () -> T) { _caja = StateObject(wrappedValue: Caja(v())) }
    var wrappedValue: T { get { caja.v } nonmutating set { caja.v = newValue } }
    var projectedValue: Binding<T> { let c = caja; return Binding { c.v } set: { c.v = $0 } }
}
extension Local {
    init<W>() where T == W? { self.init(wrappedValue: nil) }
}
