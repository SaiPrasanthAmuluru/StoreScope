import Foundation

/// Holds every data source the host app has registered, keyed by the name
/// it chose (A1).
///
/// Re-registering a name replaces the earlier entry, so an app can safely
/// call `register` again after rebuilding a store (for example after a
/// logout). Registration must apply synchronously and in call order — an
/// app that registers "Shop" then re-registers it after a logout relies on
/// the second call winning — so this is a lock-protected class rather than
/// an actor: an actor's callers would each need their own unstructured
/// `Task`, and tasks started back to back have no ordering guarantee.
public final class ContainerRegistry: @unchecked Sendable {
    public static let shared = ContainerRegistry()

    private let lock = NSLock()
    private var sources: [String: any InspectorDataSource] = [:]
    private var order: [String] = []

    public init() {}

    /// Registers `source` under `name`, replacing any existing entry with
    /// that name. The new entry is appended to the end of `names()` only if
    /// the name is new; replacing an entry keeps its original position.
    public func register(_ source: any InspectorDataSource, name: String) {
        lock.lock()
        defer { lock.unlock() }
        if sources[name] == nil {
            order.append(name)
        }
        sources[name] = source
    }

    /// Removes the entry for `name`, if any. Not called by `StoreScope`
    /// today; available for a host app that wants to drop a module's
    /// container explicitly rather than let it be replaced.
    public func unregister(name: String) {
        lock.lock()
        defer { lock.unlock() }
        sources.removeValue(forKey: name)
        order.removeAll { $0 == name }
    }

    /// The registered names, in registration order.
    public func names() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return order
    }

    /// The data source registered under `name`.
    public func source(named name: String) throws -> any InspectorDataSource {
        lock.lock()
        defer { lock.unlock() }
        guard let source = sources[name] else {
            throw InspectorError.containerNotFound(name: name)
        }
        return source
    }

    /// Removes every registered entry. Not called by `StoreScope.stop()`,
    /// which only removes triggers and leaves registered containers in
    /// place; this exists for a host app that wants a full reset.
    public func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        sources.removeAll()
        order.removeAll()
    }
}
