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

    /// Two devices with one synced one-page notebook.
    private func shared() throws -> (ipad: SyncTestDevice, mac: SyncTestDevice, onIPad: Page, onMac: Page) {
        let ipad = try harness.makeDevice("iPad"), mac = try harness.makeDevice("Mac")
        let notebook = try ipad.createNotebook(title: "L", pageCount: 1)
        harness.clock.advance(); try ipad.sync()
        harness.clock.advance(); try mac.sync()
        return (ipad, mac, try XCTUnwrap(ipad.pages(ofNotebook: notebook.id)?.first),
                try XCTUnwrap(mac.pages(ofNotebook: notebook.id)?.first))
    }

    func testKeptAudio_doesNotOutrankNewerInk() throws {
        let (ipad, mac, page, macPage) = try shared()
        harness.clock.advance()
        let audio = try ipad.addRecording(to: page, named: "a.m4a", bytes: Data("audio".utf8))
        harness.clock.advance(); try mac.edit(page: macPage, ink: Data("older".utf8)); try mac.sync()
        harness.clock.advance(); try mac.edit(page: macPage, ink: Data("newest".utf8))
        for device in [ipad, mac, ipad, mac] { harness.clock.advance(); try device.sync() }
        for device in [ipad, mac] {
            XCTAssertEqual(device.ink(forPageID: page.id), Data("newest".utf8), device.name)
            XCTAssertEqual(try device.recordings(onPageID: page.id).map(\.id), [audio.id], device.name)
        }
    }

    func testUploadedAudio_survivesAnEditMadeBeforePulling() throws {
        let (ipad, mac, page, macPage) = try shared()
        harness.clock.advance()
        let audio = try ipad.addRecording(to: page, named: "a.m4a", bytes: Data("audio".utf8))
        try ipad.sync()
        harness.clock.advance(); try mac.edit(page: macPage, ink: Data("later".utf8))
        for device in [mac, ipad, mac] { harness.clock.advance(); try device.sync() }
        for device in [ipad, mac] {
            XCTAssertEqual(try device.recordings(onPageID: page.id).map(\.id), [audio.id], device.name)
            XCTAssertEqual(device.ink(forPageID: page.id), Data("later".utf8), device.name)
            XCTAssertEqual(try Data(contentsOf: device.filesDirectory.appendingPathComponent("a.m4a")), Data("audio".utf8))
        }
    }

    func testDeletedAudio_staysDeletedAfterTheTrashIsSwept() throws {
        let ipad = try harness.makeDevice("iPad"), mac = try harness.makeDevice("Mac")
        let notebook = try ipad.createNotebook(title: "L", pageCount: 1)
        let page = try XCTUnwrap(ipad.pages(ofNotebook: notebook.id)?.first)
        _ = try ipad.addRecording(to: page, named: "a.m4a", bytes: Data("audio".utf8))
        try ipad.sync(); try mac.sync()
        let macPage = try XCTUnwrap(mac.pages(ofNotebook: notebook.id)?.first)
        let recording = try XCTUnwrap(mac.recordings(onPageID: page.id).first)
        Recording.delete(recording, in: mac.context, store: DrawingStore.inDirectory(mac.filesDirectory),
                         now: harness.clock.now, tombstones: mac.state)
        for days in [0.01, 8, 31] {
            harness.clock.advance(seconds: days * 86_400)
            try mac.edit(page: macPage, ink: Data("\(days)".utf8)); try mac.sync()
        }
        try ipad.sync()
        XCTAssertTrue(try ipad.recordings(onPageID: page.id).isEmpty)
    }

    /// The other direction: deleted here, still named by the older remote page.
    func testDeletedAudio_isNotAddedBackByAnOlderRemotePage() throws {
        let (ipad, mac, page, macPage) = try shared()
        harness.clock.advance()
        _ = try ipad.addRecording(to: page, named: "a.m4a", bytes: Data("audio".utf8))
        try ipad.sync(); try mac.sync()
        harness.clock.advance(); try ipad.edit(page: page, ink: Data("ink".utf8)); try ipad.sync()
        let recording = try XCTUnwrap(mac.recordings(onPageID: page.id).first)
        harness.clock.advance()
        Recording.delete(recording, in: mac.context, store: DrawingStore.inDirectory(mac.filesDirectory),
                         now: harness.clock.now, tombstones: mac.state)
        macPage.markModified(at: harness.clock.now)
        try mac.context.save()
        for device in [mac, ipad, mac] { harness.clock.advance(); try device.sync() }
        for device in [ipad, mac] { XCTAssertTrue(try device.recordings(onPageID: page.id).isEmpty, device.name) }
    }

    func testDeletedPhoto_goesAwayOnBothDevices_andUndoBringsItBack() throws {
        let (ipad, mac, page, macPage) = try shared()
        harness.clock.advance()
        let photo = try ipad.importArtwork(onto: page, named: "p.png", bytes: Data("photo".utf8), stackOrder: 0)
        try ipad.sync(); try mac.sync()
        let onMac = try XCTUnwrap(mac.artwork(onPageID: page.id).first)
        let snapshot = ArtworkSnapshot(onMac)

        harness.clock.advance()
        ArtworkEdits.apply(nil, id: photo.id, page: macPage, in: mac.context, now: harness.clock.now, tombstones: mac.state)
        macPage.markModified(at: harness.clock.now)
        try mac.context.save(); try mac.sync(); try ipad.sync()
        XCTAssertTrue(try ipad.artwork(onPageID: page.id).isEmpty)

        harness.clock.advance()
        ArtworkEdits.apply(snapshot, id: photo.id, page: macPage, in: mac.context)
        macPage.markModified(at: harness.clock.now)
        try mac.context.save(); try mac.sync(); try ipad.sync(); try mac.sync()
        for device in [ipad, mac] { XCTAssertEqual(try device.artwork(onPageID: page.id).map(\.id), [photo.id], device.name) }
    }

    /// iCloud: the Mac writes from a folder copy that never got the iPad's
    /// push, and the iPad's version becomes the conflict copy.
    func testStaleNotebookConflictKeepsAudioPushedHere() throws {
        let (ipad, mac, page, macPage) = try shared()
        let notebookID = try XCTUnwrap(page.notebook?.id)
        let notebookPath = harness.folderFile("notebooks/\(notebookID.uuidString).json")
        let indexPath = harness.folderFile("index.json")
        let baseNotebook = try Data(contentsOf: notebookPath), baseIndex = try Data(contentsOf: indexPath)

        harness.clock.advance()
        let audio = try ipad.addRecording(to: page, named: "a.m4a", bytes: Data("audio".utf8))
        try ipad.sync()
        let conflict = harness.root.appendingPathComponent("ipad-notebook.json")
        try Data(contentsOf: notebookPath).write(to: conflict)
        try baseNotebook.write(to: notebookPath)
        try baseIndex.write(to: indexPath)
        harness.clock.advance(); try mac.edit(page: macPage, ink: Data("newer ink".utf8)); try mac.sync()

        ipad.plantedConflicts[notebookPath.standardizedFileURL] = [conflict.standardizedFileURL]
        try ipad.sync(); try mac.sync()
        for device in [ipad, mac] {
            XCTAssertEqual(try device.recordings(onPageID: page.id).map(\.id), [audio.id], device.name)
            XCTAssertEqual(device.ink(forPageID: page.id), Data("newer ink".utf8), device.name)
        }
    }

    func testRebuildRejectsANewerConflictCopyBeforeTheWipe() throws {
        let device = try harness.makeDevice("iPad")
        let notebook = try device.createNotebook(title: "Keep me", pageCount: 1)
        try device.sync()
        let before = try device.shape()
        let file = harness.folderFile("notebooks/\(notebook.id.uuidString).json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        json["formatVersion"] = librarySnapshotFormatVersion + 1
        let conflict = harness.root.appendingPathComponent("future-conflict.json")
        try JSONSerialization.data(withJSONObject: json).write(to: conflict)
        device.plantedConflicts[file.standardizedFileURL] = [conflict.standardizedFileURL]

        XCTAssertThrowsError(try LibraryRebuild.rebuild(container: device.container, environment: device.environment))
        XCTAssertEqual(try device.shape(), before)
    }

    func testRebuildDoesNotRestoreDeletedAttachmentsFromAStaleNotebookFile() throws {
        let owner = try harness.makeDevice("iPad")
        let notebook = try owner.createNotebook(title: "L", pageCount: 1)
        let page = try XCTUnwrap(owner.pages(ofNotebook: notebook.id)?.first)
        let audio = try owner.addRecording(to: page, named: "a.m4a", bytes: Data("audio".utf8))
        let photo = try owner.importArtwork(onto: page, named: "p.png", bytes: Data("photo".utf8), stackOrder: 0)
        try owner.sync()
        let path = harness.folderFile("notebooks/\(notebook.id.uuidString).json")
        let stale = try Data(contentsOf: path)

        harness.clock.advance()
        ArtworkEdits.apply(nil, id: photo.id, page: page, in: owner.context, now: harness.clock.now, tombstones: owner.state)
        Recording.delete(audio, in: owner.context, store: DrawingStore.inDirectory(owner.filesDirectory),
                         now: harness.clock.now, tombstones: owner.state)
        try owner.context.save(); try owner.sync()

        try stale.write(to: path)
        let fresh = try harness.makeDevice("New iPad")
        try LibraryRebuild.rebuild(container: fresh.container, environment: fresh.environment)
        XCTAssertEqual(try fresh.pages(ofNotebook: notebook.id)?.count, 1)
        XCTAssertTrue(try fresh.recordings(onPageID: page.id).isEmpty)
        XCTAssertTrue(try fresh.artwork(onPageID: page.id).isEmpty)
        XCTAssertNil(try fresh.pages(ofNotebook: notebook.id)?.first?.backgroundRef)
    }

    func testDeletingARecording_isSavedBeforeItsAudioMoves() throws {
        let device = try harness.makeDevice("iPad")
        let notebook = try device.createNotebook(title: "L", pageCount: 1)
        let page = try XCTUnwrap(device.pages(ofNotebook: notebook.id)?.first)
        let audio = try device.addRecording(to: page, named: "a.m4a", bytes: Data("audio".utf8))
        Recording.delete(audio, in: device.context, store: DrawingStore.inDirectory(device.filesDirectory),
                         now: harness.clock.now, tombstones: device.state)
        // What a relaunch reads: only what was saved.
        XCTAssertTrue(try ModelContext(device.container).fetch(FetchDescriptor<Recording>()).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: device.filesDirectory.appendingPathComponent("a.m4a").path))
    }
}
