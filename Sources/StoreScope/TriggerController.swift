#if DEBUG
/// Owns the on/off state of shake detection and the floating button, and
/// the single entry point for presenting the inspector.
///
/// The actual UIKit wiring (shake swizzling, the floating-button window,
/// and presenting the StoreScopeUI screens) lands with A2; this holds the
/// state so `StoreScope`'s public API has something real to call today.
@MainActor
final class TriggerController {
    static let shared = TriggerController()

    private var activeTriggers: Set<Trigger> = []

    private init() {}

    func start(triggers: Set<Trigger>) {
        activeTriggers = triggers
        // TODO(A2): install shake detection and/or the floating-button window.
    }

    func present() {
        // TODO(A2): present the inspector root screen.
    }

    func stop() {
        activeTriggers = []
        // TODO(A2): tear down shake detection and remove the floating button.
    }
}
#endif
