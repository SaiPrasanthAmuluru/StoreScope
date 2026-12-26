import CoreData
import Foundation

/// Builds a throwaway, on-disk SQLite store (never in-memory, so paging and
/// counts exercise the real store) with a small model: `Author` has many
/// `Book`s, plus an abstract `Media` entity to exercise A3's "abstract
/// entities are marked and not openable."
enum TestStore {
    static func makeContainer() throws -> NSPersistentContainer {
        let model = NSManagedObjectModel()

        let media = NSEntityDescription()
        media.name = "Media"
        media.isAbstract = true
        let titleAttribute = NSAttributeDescription()
        titleAttribute.name = "title"
        titleAttribute.attributeType = .stringAttributeType
        titleAttribute.isOptional = true
        media.properties = [titleAttribute]

        let author = NSEntityDescription()
        author.name = "Author"
        let nameAttribute = NSAttributeDescription()
        nameAttribute.name = "name"
        nameAttribute.attributeType = .stringAttributeType
        nameAttribute.isOptional = true
        let bioAttribute = NSAttributeDescription()
        bioAttribute.name = "bio"
        bioAttribute.attributeType = .stringAttributeType
        bioAttribute.isOptional = true
        let transientAttribute = NSAttributeDescription()
        transientAttribute.name = "displayLabel"
        transientAttribute.attributeType = .stringAttributeType
        transientAttribute.isOptional = true
        transientAttribute.isTransient = true

        let book = NSEntityDescription()
        book.name = "Book"
        media.subentities = [book]
        let publishedAttribute = NSAttributeDescription()
        publishedAttribute.name = "publishedAt"
        publishedAttribute.attributeType = .dateAttributeType
        publishedAttribute.isOptional = true

        let booksRelationship = NSRelationshipDescription()
        booksRelationship.name = "books"
        booksRelationship.destinationEntity = book
        booksRelationship.minCount = 0
        booksRelationship.maxCount = 0 // to-many
        booksRelationship.deleteRule = .cascadeDeleteRule

        let authorRelationship = NSRelationshipDescription()
        authorRelationship.name = "author"
        authorRelationship.destinationEntity = author
        authorRelationship.minCount = 0
        authorRelationship.maxCount = 1 // to-one
        authorRelationship.deleteRule = .nullifyDeleteRule

        booksRelationship.inverseRelationship = authorRelationship
        authorRelationship.inverseRelationship = booksRelationship

        author.properties = [nameAttribute, bioAttribute, transientAttribute, booksRelationship]
        book.properties = [publishedAttribute, authorRelationship]

        model.entities = [media, author, book]

        let container = NSPersistentContainer(name: "TestStore", managedObjectModel: model)
        let storeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("sqlite")
        let description = NSPersistentStoreDescription(url: storeURL)
        container.persistentStoreDescriptions = [description]

        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }

        return container
    }

    /// Inserts `count` authors, each with `booksPerAuthor` books, and saves.
    @discardableResult
    static func seed(_ container: NSPersistentContainer, authors count: Int, booksPerAuthor: Int = 0) throws -> [NSManagedObject] {
        let context = container.viewContext
        var authors: [NSManagedObject] = []
        for i in 0..<count {
            let author = NSEntityDescription.insertNewObject(forEntityName: "Author", into: context)
            author.setValue("Author \(i)", forKey: "name")
            author.setValue(i == 0 ? "" : nil, forKey: "bio") // exercise empty-string vs NULL
            authors.append(author)

            for _ in 0..<booksPerAuthor {
                let book = NSEntityDescription.insertNewObject(forEntityName: "Book", into: context)
                book.setValue(Date(), forKey: "publishedAt")
                book.setValue(author, forKey: "author")
            }
        }
        try context.save()
        return authors
    }
}
