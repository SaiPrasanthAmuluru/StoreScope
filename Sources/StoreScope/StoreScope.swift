import CoreData
import StoreScopeCore

/// The public entry point. Every method here is a real call in `DEBUG` and
/// an empty stub in every other build configuration (A8) — call sites never
/// need `#if DEBUG`.
///
/// `DEBUG` is the only flag this package can see. An app configuration that
/// builds with Release settings under another name (QA, Staging) will not
/// trigger the `#if DEBUG` branch, so the inspector is off there too; see
/// the README for how to opt a custom configuration in.
public enum StoreScope {
    /// Registers `container` under `name` so its entities become browsable.
    /// Registering the same name again replaces the earlier entry.
    ///
    /// Call this after the container's persistent stores have loaded.
    public static func register(
        _ container: NSPersistentContainer,
        name: String,
        showsRelationships: Bool = true
    ) {
        #if DEBUG
        let source = CoreDataSource(container: container, name: name, showsRelationships: showsRelationships)
        ContainerRegistry.shared.register(source, name: name)
        #endif
    }

    /// Turns on the given triggers. Defaults to both shake and the floating
    /// button; pass a subset to disable the others.
    public static func start(triggers: Set<Trigger> = [.shake, .floatingButton]) {
        #if DEBUG
        Task { @MainActor in TriggerController.shared.start(triggers: triggers) }
        #endif
    }

    /// Opens the inspector from app code, e.g. a hidden debug menu item.
    public static func present() {
        #if DEBUG
        Task { @MainActor in TriggerController.shared.present() }
        #endif
    }

    /// Removes every trigger and hides the floating button. Registered
    /// containers are left in place.
    public static func stop() {
        #if DEBUG
        Task { @MainActor in TriggerController.shared.stop() }
        #endif
    }
}
