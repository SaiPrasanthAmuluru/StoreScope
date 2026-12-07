import Foundation

/// A named entity in an inspected store, independent of the underlying
/// persistence technology (Core Data today, SwiftData later).
public struct InspectedEntity: Identifiable, Hashable, Sendable {
    public let name: String
    public let isAbstract: Bool

    public var id: String { name }

    public init(name: String, isAbstract: Bool) {
        self.name = name
        self.isAbstract = isAbstract
    }
}

/// One attribute or relationship value on a record, shown in the detail screen.
public struct InspectedField: Identifiable, Hashable, Sendable {
    public enum Value: Hashable, Sendable {
        case null
        case string(String)
        case number(String)
        case date(Date)
        case toOneRelationship(entityName: String, recordID: String)
        case toManyRelationship(entityName: String, count: Int)
    }

    public let name: String
    public let value: Value

    public var id: String { name }

    public init(name: String, value: Value) {
        self.name = name
        self.value = value
    }
}

/// One row in a paged record list.
public struct InspectedRecord: Identifiable, Hashable, Sendable {
    public let id: String
    public let entityName: String
    public let summary: String
    public let fields: [InspectedField]

    public init(id: String, entityName: String, summary: String, fields: [InspectedField]) {
        self.id = id
        self.entityName = entityName
        self.summary = summary
        self.fields = fields
    }
}

/// A page of a 50-row window into an entity's records.
public struct RecordPage: Sendable {
    public let records: [InspectedRecord]
    public let totalCount: Int
    public let offset: Int

    public init(records: [InspectedRecord], totalCount: Int, offset: Int) {
        self.records = records
        self.totalCount = totalCount
        self.offset = offset
    }
}

/// Everything the inspector UI needs from a single registered store.
///
/// A conforming type reads committed data only, through its own context or
/// connection — it must never read or write the host app's main context.
public protocol InspectorDataSource: Sendable {
    /// Entities declared by this store's model, in a stable order.
    func entities() async throws -> [InspectedEntity]

    /// The number of rows currently in `entity`, computed in the store
    /// (never by fetching and counting in memory).
    func recordCount(for entity: InspectedEntity) async throws -> Int

    /// A single 50-row page of `entity`, starting at `query.offset`.
    func records(for entity: InspectedEntity, query: RecordQuery) async throws -> RecordPage

    /// The full field list for one record, resolved by its stable identifier.
    func record(id: String, entityName: String) async throws -> InspectedRecord?
}
