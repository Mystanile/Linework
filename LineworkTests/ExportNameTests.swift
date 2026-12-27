import XCTest
import SwiftData
@testable import Linework

@MainActor
final class ExportNameTests: XCTestCase {
    func testFolderNamedDotDotCannotOverwriteAFileBesideTheArchive() async throws {
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("LibraryExportHunt-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: destination) }

        let collision = destination.appendingPathComponent("Collision.md")
        try Data("user file must survive".utf8).write(to: collision)

        let schema = Schema([
            Folder.self, Notebook.self, Page.self, TypedTextBlock.self,
            ImportedDocument.self, Link.self, Sticker.self, Recording.self
        ])
        let container = try ModelContainer(for: schema,
                                           configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        let context = ModelContext(container)
        let folder = Folder(name: "..")
        let notebook = Notebook(title: "Collision", folder: folder)
        context.insert(folder)
        context.insert(notebook)
        try context.save()

        _ = try await LibraryExport.makeArchive(of: [notebook], documents: [], in: destination)

        XCTAssertEqual(try String(contentsOf: collision, encoding: .utf8), "user file must survive",
                       "an unsafe folder name must not write outside the archive root")
    }
}
