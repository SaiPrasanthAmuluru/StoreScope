import XCTest

@testable import StoreScopeCore

final class ContainerRegistryTests: XCTestCase {
    func testRegisteringSameNameTwiceReplacesTheEntry() async throws {
        let registry = ContainerRegistry()
        let containerA = try TestStore.makeContainer()
        let containerB = try TestStore.makeContainer()
        try TestStore.seed(containerA, authors: 1)
        try TestStore.seed(containerB, authors: 9)

        registry.register(CoreDataSource(container: containerA, name: "Shop"), name: "Shop")
        registry.register(CoreDataSource(container: containerB, name: "Shop"), name: "Shop")

        XCTAssertEqual(registry.names(), ["Shop"]) // replaced, not duplicated

        let source = try registry.source(named: "Shop")
        let author = try await source.entities().first { $0.name == "Author" }!
        let count = try await source.recordCount(for: author)
        XCTAssertEqual(count, 9) // the second registration won
    }

    func testUnknownNameThrows() {
        let registry = ContainerRegistry()
        do {
            _ = try registry.source(named: "Missing")
            XCTFail("expected containerNotFound")
        } catch InspectorError.containerNotFound(let name) {
            XCTAssertEqual(name, "Missing")
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    /// Registration is synchronous, so calls made back to back land in the
    /// order they were made — no unstructured `Task` can reorder them.
    func testNamesPreservesRegistrationOrder() throws {
        let registry = ContainerRegistry()
        let container = try TestStore.makeContainer()

        registry.register(CoreDataSource(container: container, name: "Cart"), name: "Cart")
        registry.register(CoreDataSource(container: container, name: "Catalog"), name: "Catalog")
        registry.register(CoreDataSource(container: container, name: "Orders"), name: "Orders")

        XCTAssertEqual(registry.names(), ["Cart", "Catalog", "Orders"])
    }

    func testUnregisterRemovesTheEntryAndItsOrderSlot() throws {
        let registry = ContainerRegistry()
        let container = try TestStore.makeContainer()

        registry.register(CoreDataSource(container: container, name: "Cart"), name: "Cart")
        registry.register(CoreDataSource(container: container, name: "Catalog"), name: "Catalog")
        registry.unregister(name: "Cart")

        XCTAssertEqual(registry.names(), ["Catalog"])
        XCTAssertThrowsError(try registry.source(named: "Cart")) { error in
            XCTAssertEqual(error as? InspectorError, .containerNotFound(name: "Cart"))
        }
    }

    func testRemoveAllClearsEveryEntry() throws {
        let registry = ContainerRegistry()
        let container = try TestStore.makeContainer()

        registry.register(CoreDataSource(container: container, name: "Cart"), name: "Cart")
        registry.register(CoreDataSource(container: container, name: "Catalog"), name: "Catalog")
        registry.removeAll()

        XCTAssertEqual(registry.names(), [])
    }
}
