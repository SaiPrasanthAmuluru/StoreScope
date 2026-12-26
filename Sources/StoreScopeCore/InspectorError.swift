import Foundation

/// Errors surfaced to the UI layer. These describe states the inspector
/// recovers from (a released container, an unknown name) rather than
/// programmer errors.
public enum InspectorError: Error, Equatable, Sendable {
    /// No data source is registered under this name.
    case containerNotFound(name: String)

    /// The container was registered but has since been deallocated
    /// (containers are held weakly; the host app tore its stack down).
    case containerReleased(name: String)

    /// The requested entity does not exist in this store's model.
    case unknownEntity(name: String)

    /// The entity is abstract and therefore cannot be opened directly.
    case entityIsAbstract(name: String)

    /// `RecordQuery.sortKey` does not name a persisted, non-transient
    /// attribute of the entity, so it cannot be sorted in the store.
    case invalidSortKey(name: String, entityName: String)
}
