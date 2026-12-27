import XCTest

/// The library Map, and the notebook toolbar in portrait.
final class MapUITests: LineworkUITestCase {
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    func testMap_opensANotebook_inPortraitAndLandscape() {
        XCUIDevice.shared.orientation = .portrait
        openNewNotebook("Mapped")
        save("notebook-portrait")
        for name in ["Pen", "Eraser", "Lasso", "More", "Share"] {
            let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            XCTAssertTrue(button.exists && button.isHittable, "\(name) is cut off in portrait")
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        save("notebook-landscape")
        XCUIDevice.shared.orientation = .portrait
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["View"].firstMatch.tap()
        app.buttons["Map"].firstMatch.tap()
        let node = node("Notebook Mapped")
        XCTAssertTrue(node.waitForExistence(timeout: 5))
        save("map-portrait")
        node.tap()
        XCTAssertTrue(app.buttons["Open"].waitForExistence(timeout: 3))
        save("map-selected")
        XCUIDevice.shared.orientation = .landscapeLeft
        save("map-landscape")
        app.buttons["Open"].tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 8))

        app.buttons["More"].firstMatch.tap()
        save("more-menu")
        app.buttons["Related Pages"].tap()
        XCTAssertTrue(app.navigationBars["Related Pages"].waitForExistence(timeout: 5))
        save("related-pages")
    }

    func testMap_newFolder_thenDragANotebookIn() {
        XCUIDevice.shared.orientation = .portrait
        openNewNotebook("Filed")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["View"].firstMatch.tap()
        app.buttons["Map"].firstMatch.tap()
        for name in ["Physics", "Maths", "Robotics"] {
            app.buttons["Add"].firstMatch.tap()
            app.buttons["New Folder"].tap()
            XCTAssertTrue(app.textFields["Folder name"].waitForExistence(timeout: 4))
            app.typeText(name)
            app.buttons["Create"].tap()
            XCTAssertTrue(node("Folder \(name)").waitForExistence(timeout: 4))
        }
        XCTAssertTrue(onScreen("Folder Maths"), "a new folder must come into view")
        let mid = middle
        Touches.drag([CGPoint(x: mid.x - 300, y: mid.y - 300), CGPoint(x: mid.x + 340, y: mid.y - 300)], duration: 0.3)
        app.buttons["Fit map"].tap()
        XCTAssertTrue(onScreen("Folder Maths"), "Fit must bring everything back")
        node("Notebook Filed").press(forDuration: 0.1, thenDragTo: node("Folder Maths"))
        XCTAssertTrue(node("Folder Maths, 1 notebook").waitForExistence(timeout: 4), "the drag did not file it")
        save("map-folders")
        node("Folder Maths").tap()
        XCTAssertTrue(app.buttons["Folder Actions"].waitForExistence(timeout: 4))
        XCTAssertTrue(node("Notebook Filed").exists)
        XCTAssertFalse(node("Folder Physics").exists)
        save("map-inside")
        app.buttons["Library"].firstMatch.tap()
        XCTAssertTrue(node("Folder Physics").waitForExistence(timeout: 4), "the breadcrumb leads back out")
    }

    private func onScreen(_ prefix: String) -> Bool {
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        return app.windows.firstMatch.frame.contains(node(prefix).frame)
    }

    private func node(_ prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }
}
