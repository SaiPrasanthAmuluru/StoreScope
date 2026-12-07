import Foundation

/// Holds every data source the host app has registered, keyed by the name
/// it chose (A1).
///
/// Re-registering a name replaces the earlier entry, so an app can safely
/// call `register` again after rebuilding a store (for example after a
/// logout). An `actor` because registration can happen from app launch code
/// while the inspector UI reads concurrently.
public actor ContainerRegistry {
    public static let shared = ContainerRegistry()

    private var sources: [String: any InspectorDataSource] = [:]
    private var order: [String] = []

    public init() {}

    /// Registers `source` under `name`, replacing any existing entry with
    /// that name. The new entry is appended to the end of `names()` only if
    /// the name is new; replacing an entry keeps its original position.
    public func register(_ source: any InspectorDataSource, name: String) {
        if sources[name] == nil {
            order.append(name)
        }
        sources[name] = source
    }

    /// Removes the entry for `name`, if any.
    public func unregister(name: String) {
        sources.removeValue(forKey: name)
        order.removeAll { $0 == name }
    }

    /// The registered names, in registration order.
    public func names() -> [String] {
        order
    }

    /// The data source registered under `name`.
    public func source(named name: String) throws -> any InspectorDataSource {
        guard let source = sources[name] else {
            throw InspectorError.containerNotFound(name: name)
        }
        return source
    }

    /// Removes every registered entry (used by `StoreScope.stop()`).
    public func removeAll() {
        sources.removeAll()
        order.removeAll()
    }
}
