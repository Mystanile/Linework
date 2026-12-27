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
}
