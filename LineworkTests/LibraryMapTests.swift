import XCTest
@testable import Linework

/// The Map's layout: folders are hubs with their notebooks around them,
/// links are drawn between whatever stands for each notebook at a level.
final class LibraryMapTests: XCTestCase {
    private let physics = UUID(), maths = UUID(), mechanics = UUID()
    private let nb1 = UUID(), nb2 = UUID(), nb3 = UUID(), loose = UUID()

    private var library: MapLibrary {
        MapLibrary(
            folders: [.init(id: physics, name: "Physics", parentID: nil),
                      .init(id: maths, name: "Maths", parentID: nil),
                      .init(id: mechanics, name: "Mechanics", parentID: physics)],
            notebooks: [.init(id: nb1, title: "Waves", folderID: physics, pageCount: 4, modifiedAt: .now),
                        .init(id: nb2, title: "Calculus", folderID: maths, pageCount: 9, modifiedAt: .now),
                        .init(id: nb3, title: "Statics", folderID: mechanics, pageCount: 1, modifiedAt: .now),
                        .init(id: loose, title: "Ideas", folderID: nil, pageCount: 2, modifiedAt: .now)],
            notebookLinks: [.init(a: nb3, b: nb2), .init(a: nb3, b: nb2), .init(a: nb1, b: loose)])
    }

    func testRoot_foldersAreHubs_withTheirOwnNotebooks_andLooseNotebooksAroundTheCentre() {
        let scene = MapScene.build(library, level: nil)
        XCTAssertEqual(scene.nodes[0].kind, .center)
        let hubs = scene.nodes.filter { $0.kind == .folder }.map(\.title)
        XCTAssertEqual(hubs, ["Maths", "Physics"], "only top-level folders; Mechanics is inside Physics")
        let notebooks = Set(scene.nodes.filter { $0.kind == .notebook }.compactMap(\.id))
        XCTAssertEqual(notebooks, [nb1, nb2, loose], "Statics is two levels down")
        let physicsHub = scene.nodes.first { $0.id == physics }!
        XCTAssertEqual(physicsHub.count, 2, "a hub counts every notebook below it")
        XCTAssertEqual(scene.nodes.first { $0.id == nb1 }?.hue, physicsHub.hue, "notebooks take their folder's colour")
    }

    func testLinks_projectOntoWhatIsVisible_andAddUp() {
        let scene = MapScene.build(library, level: nil)
        func index(_ id: UUID) -> Int { scene.nodes.firstIndex { $0.id == id }! }
        // Statics (inside Physics > Mechanics) to Calculus: drawn from the Physics hub.
        let edge = scene.links.first { Set([$0.a, $0.b]) == Set([index(physics), index(nb2)]) }
        XCTAssertEqual(edge?.weight, 2)
        XCTAssertNotNil(scene.links.first { Set([$0.a, $0.b]) == Set([index(nb1), index(loose)]) })
    }

    func testInsideAFolder_itsSubfoldersAreHubs_andOutsideLinksAreDropped() {
        let scene = MapScene.build(library, level: physics)
        XCTAssertEqual(scene.nodes[0].title, "Physics")
        XCTAssertEqual(scene.nodes.filter { $0.kind == .folder }.map(\.title), ["Mechanics"])
        XCTAssertEqual(Set(scene.nodes.filter { $0.kind == .notebook }.compactMap(\.id)), [nb1, nb3],
                       "its own notebooks, and those of its subfolders")
        XCTAssertTrue(scene.links.isEmpty, "Calculus and Ideas aren't in Physics")
    }

    func testNothingOverlaps() {
        var folders: [MapLibrary.FolderInfo] = []
        var notebooks: [MapLibrary.NotebookInfo] = []
        for f in 0..<9 {
            let id = UUID()
            folders.append(.init(id: id, name: "Folder \(f)", parentID: nil))
            for n in 0..<(f * 7) {
                notebooks.append(.init(id: UUID(), title: "N\(n)", folderID: id, pageCount: n, modifiedAt: .now))
            }
        }
        for n in 0..<25 { notebooks.append(.init(id: UUID(), title: "L\(n)", folderID: nil, pageCount: 3, modifiedAt: .now)) }
        let scene = MapScene.build(MapLibrary(folders: folders, notebooks: notebooks), level: nil)
        for i in scene.nodes.indices {
            for j in scene.nodes.indices where j > i {
                let a = scene.nodes[i], b = scene.nodes[j]
                let d = hypot(a.position.x - b.position.x, a.position.y - b.position.y)
                XCTAssertGreaterThan(d, a.radius + b.radius, "\(a.title) overlaps \(b.title)")
            }
        }
    }

    func testSiblingFolders_haveDifferentColours_andKeepThemInside() {
        let folders = (0..<8).map { MapLibrary.FolderInfo(id: UUID(), name: "F\($0)", parentID: nil) }
        let library = MapLibrary(folders: folders)
        let hubs = MapScene.build(library, level: nil).nodes.filter { $0.kind == .folder }
        XCTAssertEqual(Set(hubs.map(\.hue)).count, 8)
        for hub in hubs { XCTAssertEqual(MapScene.build(library, level: hub.id).nodes[0].hue, hub.hue) }
    }

    func testSameLibrary_sameLayout() {
        XCTAssertEqual(MapScene.build(library, level: nil), MapScene.build(library, level: nil))
    }

    func testCamera_roundTrips_andFits() {
        let size = CGSize(width: 800, height: 600)
        let camera = MapCamera(center: CGPoint(x: 120, y: -40), scale: 1.7)
        let p = CGPoint(x: 33, y: 71)
        let back = camera.world(camera.screen(p, in: size), in: size)
        XCTAssertEqual(back.x, p.x, accuracy: 0.001)
        XCTAssertEqual(back.y, p.y, accuracy: 0.001)
        let rect = CGRect(x: -500, y: -300, width: 1000, height: 600)
        let fit = MapCamera.fitting(rect, in: size)
        let topLeft = fit.screen(CGPoint(x: rect.minX, y: rect.minY), in: size)
        XCTAssertGreaterThanOrEqual(topLeft.x, -0.5)
        XCTAssertGreaterThanOrEqual(topLeft.y, -0.5)
    }
}
