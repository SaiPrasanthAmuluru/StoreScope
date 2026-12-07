import XCTest

@testable import StoreScopeCore

final class ContainerRegistryTests: XCTestCase {
    func testRegisteringSameNameTwiceReplacesTheEntry() async throws {
        let registry = ContainerRegistry()
        let containerA = try TestStore.makeContainer()
        let containerB = try TestStore.makeContainer()
        try TestStore.seed(containerA, authors: 1)
        try TestStore.seed(containerB, authors: 9)

        await registry.register(CoreDataSource(container: containerA, name: "Shop"), name: "Shop")
        await registry.register(CoreDataSource(container: containerB, name: "Shop"), name: "Shop")

        let names = await registry.names()
        XCTAssertEqual(names, ["Shop"]) // replaced, not duplicated

        let source = try await registry.source(named: "Shop")
        let author = try await source.entities().first { $0.name == "Author" }!
        let count = try await source.recordCount(for: author)
        XCTAssertEqual(count, 9) // the second registration won
    }

    func testUnknownNameThrows() async throws {
        let registry = ContainerRegistry()
        do {
            _ = try await registry.source(named: "Missing")
            XCTFail("expected containerNotFound")
        } catch InspectorError.containerNotFound(let name) {
            XCTAssertEqual(name, "Missing")
        }
    }

    func testNamesPreservesRegistrationOrder() async throws {
        let registry = ContainerRegistry()
        let container = try TestStore.makeContainer()

        await registry.register(CoreDataSource(container: container, name: "Cart"), name: "Cart")
        await registry.register(CoreDataSource(container: container, name: "Catalog"), name: "Catalog")
        await registry.register(CoreDataSource(container: container, name: "Orders"), name: "Orders")

        let names = await registry.names()
        XCTAssertEqual(names, ["Cart", "Catalog", "Orders"])
    }
}
