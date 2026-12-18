import Foundation
import Testing
@testable import Backbone

@Suite("Catalog rollout")
struct CatalogSchemaTests {
    private func catalog(_ schema: Int) -> LineCatalog? {
        Catalog.decode(Data("""
        {"schemaVersion":\(schema),"version":"fixture","lines":[],"stations":[],"styles":[]}
        """.utf8))
    }

    @Test(arguments: [2, 3])
    func supportedCatalogDoesNotForceOnboarding(_ schema: Int) throws {
        let cached = try #require(catalog(schema))
        #expect(Catalog.supportedSchemaVersions.contains(schema))
        #expect(!cached.needsSchemaUpgrade)
    }

    @Test func olderCacheRequiresRefresh() throws {
        let cached = try #require(catalog(1))
        #expect(cached.needsSchemaUpgrade)
        #expect(!Catalog.supportedSchemaVersions.contains(1))
    }

    @Test func newerCatalogIsRejected() {
        #expect(catalog(4) == nil)
    }

    @Test func firstInstallStartsWithLatestSchema() {
        #expect(LineCatalog.empty.schemaVersion == 3)
        #expect(!LineCatalog.empty.needsSchemaUpgrade)
    }
}
