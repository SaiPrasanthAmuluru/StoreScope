@preconcurrency import CoreData
import Foundation

/// Reads a Core Data store the host app already owns.
///
/// Holds the container **weakly**: if the host app tears its stack down,
/// calls here throw `.containerReleased` instead of crashing. All reads run
/// on a dedicated background context, created once and reused, so this
/// never touches the app's `viewContext`.
public final class CoreDataSource: InspectorDataSource, @unchecked Sendable {
    private weak var container: NSPersistentContainer?
    private let name: String
    private let backgroundContext: NSManagedObjectContext?
    private let showsRelationships: Bool

    public init(container: NSPersistentContainer, name: String, showsRelationships: Bool = true) {
        self.container = container
        self.name = name
        self.showsRelationships = showsRelationships
        let context = container.newBackgroundContext()
        context.automaticallyMergesChangesFromParent = false
        self.backgroundContext = context
    }

    private func context() throws -> NSManagedObjectContext {
        guard container != nil, let backgroundContext else {
            throw InspectorError.containerReleased(name: name)
        }
        return backgroundContext
    }

    private func entityDescription(named entityName: String) throws -> NSEntityDescription {
        guard let container else {
            throw InspectorError.containerReleased(name: name)
        }
        guard let entity = container.managedObjectModel.entitiesByName[entityName] else {
            throw InspectorError.unknownEntity(name: entityName)
        }
        return entity
    }

    public func entities() async throws -> [InspectedEntity] {
        guard let container else {
            throw InspectorError.containerReleased(name: name)
        }
        return container.managedObjectModel.entities
            .compactMap { entity -> InspectedEntity? in
                guard let name = entity.name else { return nil }
                return InspectedEntity(name: name, isAbstract: entity.isAbstract)
            }
            .sorted { $0.name < $1.name }
    }

    public func recordCount(for entity: InspectedEntity) async throws -> Int {
        try requireOpenable(entity)
        let context = try context()
        let entityDescription = try entityDescription(named: entity.name)
        return try await context.perform {
            let request = NSFetchRequest<NSManagedObject>()
            request.entity = entityDescription
            return try context.count(for: request)
        }
    }

    public func records(for entity: InspectedEntity, query: RecordQuery) async throws -> RecordPage {
        try requireOpenable(entity)
        let context = try context()
        let entityDescription = try entityDescription(named: entity.name)
        let sortKey = try Self.sortDescriptor(for: query, entity: entityDescription)?.key
        let sortAscending = query.sortAscending
        let offset = max(0, query.offset)
        let pageSize = max(1, query.pageSize)
        let showsRelationships = showsRelationships

        return try await context.perform {
            let countRequest = NSFetchRequest<NSManagedObject>()
            countRequest.entity = entityDescription
            countRequest.predicate = Self.searchPredicate(for: entityDescription, text: query.searchText)
            let total = try context.count(for: countRequest)

            let request = NSFetchRequest<NSManagedObject>()
            request.entity = entityDescription
            request.predicate = countRequest.predicate
            request.fetchOffset = offset
            request.fetchLimit = pageSize
            // The object ID is unique, so it fixes the order when there is no
            // sort key and breaks ties when the sort key has equal values.
            let sortByKey = sortKey.map { [NSSortDescriptor(key: $0, ascending: sortAscending)] } ?? []
            request.sortDescriptors = sortByKey + [NSSortDescriptor(key: "objectID", ascending: true)]

            let objects = try context.fetch(request)
            let records = objects.map {
                Self.record(from: $0, entityName: entity.name, showsRelationships: showsRelationships)
            }
            return RecordPage(records: records, totalCount: total, offset: offset)
        }
    }

    public func record(id: String, entityName: String) async throws -> InspectedRecord? {
        let context = try context()
        guard
            let container,
            let url = URL(string: id),
            let objectID = container.persistentStoreCoordinator.managedObjectID(forURIRepresentation: url)
        else {
            return nil
        }

        let showsRelationships = showsRelationships
        return await context.perform {
            guard let object = try? context.existingObject(with: objectID) else { return nil }
            return Self.record(from: object, entityName: entityName, showsRelationships: showsRelationships)
        }
    }

    private func requireOpenable(_ entity: InspectedEntity) throws {
        if entity.isAbstract {
            throw InspectorError.entityIsAbstract(name: entity.name)
        }
    }

    /// A predicate matching `text` against every string attribute on
    /// `entity`, case- and diacritic-insensitive (A6). `nil` when there is
    /// no search text, or the entity has no string attributes to search.
    ///
    /// Transient attributes are excluded: they have no column in the store,
    /// so a predicate referencing one cannot be translated to SQL and the
    /// fetch would fail for the whole entity.
    private static func searchPredicate(for entity: NSEntityDescription, text: String?) -> NSPredicate? {
        guard let text, !text.isEmpty else { return nil }

        let stringAttributes = entity.attributesByName.values.filter {
            $0.attributeType == .stringAttributeType && !$0.isTransient
        }
        guard !stringAttributes.isEmpty else { return nil }

        let subpredicates = stringAttributes.map { attribute in
            NSPredicate(format: "%K CONTAINS[cd] %@", attribute.name, text)
        }
        return NSCompoundPredicate(orPredicateWithSubpredicates: subpredicates)
    }

    /// Validates `query.sortKey` against the entity's own persisted,
    /// non-transient attributes before it ever reaches `NSSortDescriptor`.
    /// An unvalidated key (a typo, a relationship, a transient attribute)
    /// makes Core Data raise an Objective-C exception at fetch time, which
    /// Swift's `try` cannot catch and which would crash the host app.
    private static func sortDescriptor(for query: RecordQuery, entity: NSEntityDescription) throws -> NSSortDescriptor? {
        guard let sortKey = query.sortKey else { return nil }

        guard
            let attribute = entity.attributesByName[sortKey],
            !attribute.isTransient
        else {
            throw InspectorError.invalidSortKey(name: sortKey, entityName: entity.name ?? "?")
        }
        return NSSortDescriptor(key: sortKey, ascending: query.sortAscending)
    }

    private static func record(
        from object: NSManagedObject,
        entityName: String,
        showsRelationships: Bool
    ) -> InspectedRecord {
        let entity = object.entity
        let objectIDString = object.objectID.uriRepresentation().absoluteString

        var fields: [InspectedField] = []
        var summary: String?

        for (attributeName, attribute) in entity.attributesByName.sorted(by: { $0.key < $1.key }) {
            let value = object.value(forKey: attributeName)
            let field = InspectedField(name: attributeName, value: fieldValue(value, type: attribute.attributeType))
            fields.append(field)
            if summary == nil, case .string(let text) = field.value, !text.isEmpty {
                summary = text
            }
        }

        if showsRelationships {
            for (relationshipName, relationship) in entity.relationshipsByName.sorted(by: { $0.key < $1.key }) {
                let value: InspectedField.Value
                if relationship.isToMany {
                    let set = object.value(forKey: relationshipName) as? NSSet
                    value = .toManyRelationship(
                        entityName: relationship.destinationEntity?.name ?? "?",
                        count: set?.count ?? 0
                    )
                } else if let related = object.value(forKey: relationshipName) as? NSManagedObject {
                    value = .toOneRelationship(
                        entityName: related.entity.name ?? "?",
                        recordID: related.objectID.uriRepresentation().absoluteString
                    )
                } else {
                    value = .null
                }
                fields.append(InspectedField(name: relationshipName, value: value))
            }
        }

        return InspectedRecord(
            id: objectIDString,
            entityName: entityName,
            summary: summary ?? objectIDString,
            fields: fields
        )
    }

    private static func fieldValue(_ value: Any?, type: NSAttributeType) -> InspectedField.Value {
        guard let value else { return .null }

        switch type {
        case .stringAttributeType:
            return .string(value as? String ?? "")
        case .dateAttributeType:
            if let date = value as? Date { return .date(date) }
            return .null
        case .integer16AttributeType, .integer32AttributeType, .integer64AttributeType,
             .decimalAttributeType, .doubleAttributeType, .floatAttributeType, .booleanAttributeType:
            return .number("\(value)")
        default:
            return .string("\(value)")
        }
    }
}
