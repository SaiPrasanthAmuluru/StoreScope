import CoreData
import XCTest

@testable import StoreScopeCore

final class CoreDataSourceTests: XCTestCase {
    func testEntitiesListsAllEntitiesAndMarksAbstractOnes() async throws {
        let container = try TestStore.makeContainer()
        let source = CoreDataSource(container: container, name: "Test")

        let entities = try await source.entities()
        let names = entities.map(\.name).sorted()
        XCTAssertEqual(names, ["Author", "Book", "Media"])

        let media = entities.first { $0.name == "Media" }
        XCTAssertEqual(media?.isAbstract, true)
        let author = entities.first { $0.name == "Author" }
        XCTAssertEqual(author?.isAbstract, false)
    }

    func testAbstractEntityCannotBeOpened() async throws {
        let container = try TestStore.makeContainer()
        let source = CoreDataSource(container: container, name: "Test")
        let media = try await source.entities().first { $0.name == "Media" }!

        do {
            _ = try await source.recordCount(for: media)
            XCTFail("expected entityIsAbstract")
        } catch InspectorError.entityIsAbstract(let name) {
            XCTAssertEqual(name, "Media")
        }
    }

    func testRecordCountMatchesSeededRows() async throws {
        let container = try TestStore.makeContainer()
        try TestStore.seed(container, authors: 7)
        let source = CoreDataSource(container: container, name: "Test")
        let author = try await source.entities().first { $0.name == "Author" }!

        let count = try await source.recordCount(for: author)
        XCTAssertEqual(count, 7)
    }

    /// A5: paging always terminates and the total count is reported
    /// regardless of how many pages are walked, with no duplicate or
    /// skipped rows across pages on a store that isn't being mutated.
    func testPagingCoversEveryRowExactlyOnceAndTerminates() async throws {
        let container = try TestStore.makeContainer()
        try TestStore.seed(container, authors: 123)
        let source = CoreDataSource(container: container, name: "Test")
        let author = try await source.entities().first { $0.name == "Author" }!

        var seenIDs = Set<String>()
        var offset = 0
        var pagesWalked = 0
        let maxPages = 100 // iteration cap: a regression fails instead of hanging

        while true {
            pagesWalked += 1
            XCTAssertLessThan(pagesWalked, maxPages, "paging did not terminate")

            let page = try await source.records(for: author, query: RecordQuery(offset: offset, pageSize: 50))
            XCTAssertEqual(page.totalCount, 123)
            if page.records.isEmpty { break }

            for record in page.records {
                XCTAssertTrue(seenIDs.insert(record.id).inserted, "duplicate row across pages")
            }
            offset += page.records.count
        }

        XCTAssertEqual(seenIDs.count, 123)
        XCTAssertEqual(pagesWalked, 4) // 50 + 50 + 23 + empty terminator page
    }

    func testSearchMatchesCaseAndDiacriticInsensitively() async throws {
        let container = try TestStore.makeContainer()
        try TestStore.seed(container, authors: 0)
        let context = container.viewContext
        let author = NSEntityDescription.insertNewObject(forEntityName: "Author", into: context)
        author.setValue("José", forKey: "name")
        try context.save()

        let source = CoreDataSource(container: container, name: "Test")
        let authorEntity = try await source.entities().first { $0.name == "Author" }!

        let page = try await source.records(
            for: authorEntity,
            query: RecordQuery(searchText: "jose")
        )
        XCTAssertEqual(page.totalCount, 1)
    }

    func testNullIsDistinctFromEmptyString() async throws {
        let container = try TestStore.makeContainer()
        try TestStore.seed(container, authors: 1) // author 0 gets bio == ""
        let source = CoreDataSource(container: container, name: "Test")
        let author = try await source.entities().first { $0.name == "Author" }!

        let page = try await source.records(for: author, query: RecordQuery())
        let bioField = page.records[0].fields.first { $0.name == "bio" }
        XCTAssertEqual(bioField?.value, .string(""))

        // A second author with a nil bio, inserted directly to control the value precisely.
        let context = container.viewContext
        let secondAuthor = NSEntityDescription.insertNewObject(forEntityName: "Author", into: context)
        secondAuthor.setValue("No Bio", forKey: "name")
        secondAuthor.setValue(nil, forKey: "bio")
        try context.save()

        let page2 = try await source.records(for: author, query: RecordQuery(searchText: "No Bio"))
        let nilBioField = page2.records.first?.fields.first { $0.name == "bio" }
        XCTAssertEqual(nilBioField?.value, .null)
    }

    func testRelationshipsReportToManyCountAndToOneTarget() async throws {
        let container = try TestStore.makeContainer()
        try TestStore.seed(container, authors: 1, booksPerAuthor: 3)
        let source = CoreDataSource(container: container, name: "Test")

        let authorEntity = try await source.entities().first { $0.name == "Author" }!
        let authorPage = try await source.records(for: authorEntity, query: RecordQuery())
        let booksField = authorPage.records[0].fields.first { $0.name == "books" }
        XCTAssertEqual(booksField?.value, .toManyRelationship(entityName: "Book", count: 3))

        let bookEntity = try await source.entities().first { $0.name == "Book" }!
        let bookPage = try await source.records(for: bookEntity, query: RecordQuery())
        let authorField = bookPage.records[0].fields.first { $0.name == "author" }
        if case .toOneRelationship(let entityName, _) = authorField?.value {
            XCTAssertEqual(entityName, "Author")
        } else {
            XCTFail("expected a to-one relationship value")
        }
    }

    func testRecordByIDRoundTripsThroughFetchedRows() async throws {
        let container = try TestStore.makeContainer()
        try TestStore.seed(container, authors: 1)
        let source = CoreDataSource(container: container, name: "Test")
        let author = try await source.entities().first { $0.name == "Author" }!

        let page = try await source.records(for: author, query: RecordQuery())
        let id = page.records[0].id

        let fetched = try await source.record(id: id, entityName: "Author")
        XCTAssertEqual(fetched?.id, id)
    }

    /// A model with a transient string attribute (`Author.displayLabel`, see
    /// `TestStore`) must not break search: a predicate referencing a
    /// transient attribute can't be translated to SQL and would fail the
    /// whole entity's search if it weren't excluded.
    func testSearchExcludesTransientAttributes() async throws {
        let container = try TestStore.makeContainer()
        try TestStore.seed(container, authors: 1) // "Author 0"
        let source = CoreDataSource(container: container, name: "Test")
        let author = try await source.entities().first { $0.name == "Author" }!

        let page = try await source.records(for: author, query: RecordQuery(searchText: "Author 0"))
        XCTAssertEqual(page.totalCount, 1)
    }

    func testSortingOrdersRecordsBySortKey() async throws {
        let container = try TestStore.makeContainer()
        try TestStore.seed(container, authors: 3) // "Author 0", "Author 1", "Author 2"
        let source = CoreDataSource(container: container, name: "Test")
        let author = try await source.entities().first { $0.name == "Author" }!

        let descending = try await source.records(
            for: author,
            query: RecordQuery(sortKey: "name", sortAscending: false)
        )
        let names = descending.records.compactMap { record -> String? in
            guard case .string(let value) = record.fields.first(where: { $0.name == "name" })?.value else { return nil }
            return value
        }
        XCTAssertEqual(names, ["Author 2", "Author 1", "Author 0"])
    }

    func testRecordsAreOrderedByObjectIDWithoutASortKey() async throws {
        let container = try TestStore.makeContainer()
        try TestStore.seed(container, authors: 20)
        let source = CoreDataSource(container: container, name: "Test")
        let author = try await source.entities().first { $0.name == "Author" }!

        let page = try await source.records(for: author, query: RecordQuery())
        XCTAssertEqual(try primaryKeys(of: page), Array(1...20))
    }

    /// `bio` is "" for one author and NULL for the other 19, so a descending
    /// sort puts "" first and leaves 19 ties for the object ID to order.
    func testEqualSortValuesAreOrderedByObjectID() async throws {
        let container = try TestStore.makeContainer()
        let authors = try TestStore.seed(container, authors: 20)
        let source = CoreDataSource(container: container, name: "Test")
        let author = try await source.entities().first { $0.name == "Author" }!

        let page = try await source.records(for: author, query: RecordQuery(sortKey: "bio", sortAscending: false))
        let keys = try primaryKeys(of: page)
        XCTAssertEqual(page.records.first?.id, authors[0].objectID.uriRepresentation().absoluteString)
        XCTAssertEqual(keys.count, 20)
        XCTAssertEqual(Array(keys.dropFirst()), keys.dropFirst().sorted())
    }

    /// The numeric primary key at the end of each object ID (`…/Author/p12`).
    private func primaryKeys(of page: RecordPage) throws -> [Int] {
        try page.records.map { record in
            try XCTUnwrap(record.id.components(separatedBy: "/p").last.flatMap { Int($0) })
        }
    }

    /// A4/A6-adjacent: an invalid sort key must throw, not crash the host
    /// app with an uncatchable Objective-C exception from NSSortDescriptor.
    func testInvalidSortKeyThrows() async throws {
        let container = try TestStore.makeContainer()
        try TestStore.seed(container, authors: 1)
        let source = CoreDataSource(container: container, name: "Test")
        let author = try await source.entities().first { $0.name == "Author" }!

        do {
            _ = try await source.records(for: author, query: RecordQuery(sortKey: "notAnAttribute"))
            XCTFail("expected invalidSortKey")
        } catch InspectorError.invalidSortKey(let name, let entityName) {
            XCTAssertEqual(name, "notAnAttribute")
            XCTAssertEqual(entityName, "Author")
        }
    }

    /// A transient attribute is a valid Core Data property but has no SQL
    /// column, so sorting by one must also be rejected, not just a typo.
    func testSortKeyOnTransientAttributeThrows() async throws {
        let container = try TestStore.makeContainer()
        try TestStore.seed(container, authors: 1)
        let source = CoreDataSource(container: container, name: "Test")
        let author = try await source.entities().first { $0.name == "Author" }!

        do {
            _ = try await source.records(for: author, query: RecordQuery(sortKey: "displayLabel"))
            XCTFail("expected invalidSortKey")
        } catch InspectorError.invalidSortKey(let name, _) {
            XCTAssertEqual(name, "displayLabel")
        }
    }

    func testShowsRelationshipsFalseOmitsRelationshipFields() async throws {
        let container = try TestStore.makeContainer()
        try TestStore.seed(container, authors: 1, booksPerAuthor: 2)
        let source = CoreDataSource(container: container, name: "Test", showsRelationships: false)
        let author = try await source.entities().first { $0.name == "Author" }!

        let page = try await source.records(for: author, query: RecordQuery())
        XCTAssertNil(page.records[0].fields.first { $0.name == "books" })
    }

    /// A8-adjacent for Core: a released container surfaces an error, never a crash.
    func testReleasedContainerThrowsInsteadOfCrashing() async throws {
        let source: CoreDataSource
        do {
            let container = try TestStore.makeContainer()
            source = CoreDataSource(container: container, name: "Test")
            // container goes out of scope here and is deallocated.
        }

        do {
            _ = try await source.entities()
            XCTFail("expected containerReleased")
        } catch InspectorError.containerReleased(let name) {
            XCTAssertEqual(name, "Test")
        }
    }
}
