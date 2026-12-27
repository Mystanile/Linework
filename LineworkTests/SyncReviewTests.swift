import XCTest
import SwiftData
@testable import Linework

/// Regression repros for data-layer failures found in the Dec 26 review.
@MainActor
final class SyncReviewTests: XCTestCase {
    private var harness: SyncTestHarness!

    override func setUpWithError() throws {
        harness = try SyncTestHarness()
    }

    override func tearDown() {
        harness.tearDown()
        harness = nil
    }

    func testTranscriptOnlySaveReachesTheOtherDevice() throws {
        let ipad = try harness.makeDevice("iPad")
        let mac = try harness.makeDevice("Mac")
        let notebook = try ipad.createNotebook(title: "Lecture", pageCount: 1)
        let page = try XCTUnwrap(try ipad.pages(ofNotebook: notebook.id)?.first)
        let recording = try ipad.addRecording(to: page, named: "lecture.m4a", bytes: Data("audio".utf8))

        harness.clock.advance(); try ipad.sync()
        harness.clock.advance(); try mac.sync()
        XCTAssertNil(try mac.recordings(onPageID: page.id).first?.transcript, "precondition")

        recording.transcript = "the corrected lecture words"
        recording.transcriptSegments = TranscriptSegment.encode([
            TranscriptSegment(start: 0, end: 3, text: "the corrected lecture words")
        ])
        try ipad.context.save() // Transcripts intentionally do not bump Page.modifiedAt.
        harness.clock.advance(); try ipad.sync()
        harness.clock.advance(); try mac.sync()

        XCTAssertEqual(try mac.recordings(onPageID: page.id).first?.transcript,
                       "the corrected lecture words",
                       "a transcript saved by itself should travel with its page")
    }

    func testFailedRebuildLeavesTheExistingIndexIntact() throws {
        let ipad = try harness.makeDevice("iPad")
        _ = try ipad.createNotebook(title: "Keep me", pageCount: 2)
        let before = try ipad.shape()

        enum Offline: Error { case unavailable }
        var environment = ipad.environment
        environment.withFolder = { _ in throw Offline.unavailable }

        XCTAssertThrowsError(try LibraryRebuild.rebuild(container: ipad.container, environment: environment))
        XCTAssertEqual(try ipad.shape(), before,
                       "a rebuild whose source cannot be read must not leave the local index empty")
    }

    func testNewerNotebookFileIsRefusedBeforeAnOlderBuildOverwritesIt() throws {
        let ipad = try harness.makeDevice("iPad")
        let mac = try harness.makeDevice("Mac")
        let notebook = try ipad.createNotebook(title: "Future format", pageCount: 1)
        harness.clock.advance(); try ipad.sync()

        let path = harness.folderFile("notebooks/\(notebook.id.uuidString).json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: path)) as? [String: Any])
        json["formatVersion"] = librarySnapshotFormatVersion + 1
        json["futurePageStorageMode"] = "required-by-newer-build"
        try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]).write(to: path)

        harness.clock.advance()
        XCTAssertThrowsError(try mac.sync(), "a newer per-notebook format must be refused") { error in
            XCTAssertTrue(error is SyncRunner.SyncFormatError)
        }
        let after = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: path)) as? [String: Any])
        XCTAssertEqual(after["futurePageStorageMode"] as? String, "required-by-newer-build",
                       "the unsupported notebook file must remain intact")
    }

    func testRebuildKeepsPagesWhenANotebookFileIsStillDownloading() throws {
        let device = try harness.makeDevice("iPad")
        let notebook = try device.createNotebook(title: "Keep", pageCount: 1)
        try device.sync()
        let file = harness.folderFile("notebooks/\(notebook.id.uuidString).json")
        try FileManager.default.moveItem(at: file, to: file.deletingLastPathComponent()
            .appendingPathComponent(".\(file.lastPathComponent).icloud"))

        XCTAssertThrowsError(try LibraryRebuild.rebuild(container: device.container, environment: device.environment))
        XCTAssertEqual(try device.pages(ofNotebook: notebook.id)?.count, 1)
    }

    func testARenameDoesNotOverwriteANewerNotebookFile() throws {
        let ipad = try harness.makeDevice("iPad")
        let mac = try harness.makeDevice("Mac")
        let notebook = try ipad.createNotebook(title: "N", pageCount: 1)
        try ipad.sync(); try mac.sync()
        let file = harness.folderFile("notebooks/\(notebook.id.uuidString).json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        json["formatVersion"] = librarySnapshotFormatVersion + 1
        json["futureField"] = "keep"
        try JSONSerialization.data(withJSONObject: json).write(to: file)

        harness.clock.advance()
        try mac.rename(try XCTUnwrap(mac.notebook(id: notebook.id)), to: "Renamed")
        XCTAssertThrowsError(try mac.sync())
        let after = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertEqual(after["futureField"] as? String, "keep")
    }

    func testRebuildRejectsANewerNotebookFileBeforeTheWipe() throws {
        let device = try harness.makeDevice("iPad")
        let notebook = try device.createNotebook(title: "Keep me", pageCount: 2)
        try device.sync()
        let before = try device.shape()
        let path = harness.folderFile("notebooks/\(notebook.id.uuidString).json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: path)) as? [String: Any])
        json["formatVersion"] = librarySnapshotFormatVersion + 1
        try JSONSerialization.data(withJSONObject: json).write(to: path)

        XCTAssertThrowsError(try LibraryRebuild.rebuild(container: device.container, environment: device.environment))
        XCTAssertEqual(try device.shape(), before)
    }

    /// Record a lecture on the iPad while the Mac edits the same page later:
    /// the Mac's page wins, and the audio it never saw must stay.
    func testAudioAndPhotosAddedOffline_surviveANewerEditOnTheOtherDevice() throws {
        let ipad = try harness.makeDevice("iPad")
        let mac = try harness.makeDevice("Mac")
        let notebook = try ipad.createNotebook(title: "Lecture", pageCount: 1)
        harness.clock.advance(); try ipad.sync()
        harness.clock.advance(); try mac.sync()
        let page = try XCTUnwrap(ipad.pages(ofNotebook: notebook.id)?.first)
        let macPage = try XCTUnwrap(mac.pages(ofNotebook: notebook.id)?.first)

        harness.clock.advance()
        let audio = try ipad.addRecording(to: page, named: "lecture.m4a", bytes: Data("audio".utf8))
        let photo = try ipad.importArtwork(onto: page, named: "board.png", bytes: Data("photo".utf8), stackOrder: 0)
        harness.clock.advance()
        macPage.title = "Edited later"
        macPage.markModified(at: harness.clock.now)
        try mac.context.save(); try mac.sync()

        harness.clock.advance(); try ipad.sync()
        harness.clock.advance(); try mac.sync()
        for device in [ipad, mac] {
            XCTAssertEqual(try device.recordings(onPageID: page.id).map(\.id), [audio.id], device.name)
            XCTAssertEqual(try device.artwork(onPageID: page.id).map(\.id), [photo.id], device.name)
            // A fresh context: the test still holds the page from before the sync.
            let stored = try ModelContext(device.container).fetch(FetchDescriptor<Page>())
            XCTAssertEqual(stored.map(\.title), ["Edited later"], device.name)
            XCTAssertEqual(try Data(contentsOf: device.filesDirectory.appendingPathComponent("lecture.m4a")), Data("audio".utf8))
        }
    }
}
