import XCTest

final class SidebarReorderUITests: LineworkUITestCase {
    private func addBlankPage(expectedPageCount: String) {
        let addPage = app.buttons["Add page"].firstMatch
        XCTAssertTrue(addPage.waitForExistence(timeout: 5), "page sidebar did not open")
        addPage.tap()
        let blankButton = app.buttons["Blank Page"].firstMatch
        if blankButton.waitForExistence(timeout: 1) {
            blankButton.tap()
        } else {
            let blankItem = app.menuItems["Blank Page"].firstMatch
            XCTAssertTrue(blankItem.waitForExistence(timeout: 4), "Add page menu did not open")
            blankItem.tap()
        }
        XCTAssertTrue(app.descendants(matching: .any)[expectedPageCount].firstMatch.waitForExistence(timeout: 5), "blank page was not added")
    }

    func testPressHoldDragPageTwoBelowPageThreeAndCanvasStillAcceptsInk() {
        app.launchArguments += ["-pageStripVisible", "YES"]
        openNewNotebook("Reorder touch")
        addBlankPage(expectedPageCount: "Page 2 of 2")
        addBlankPage(expectedPageCount: "Page 3 of 3")

        let page2 = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "2")).firstMatch
        let page3 = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "3")).firstMatch
        XCTAssertTrue(page2.waitForExistence(timeout: 5), "page 2 is not in the sidebar")
        XCTAssertTrue(page3.waitForExistence(timeout: 5), "page 3 is not in the sidebar")
        page2.press(forDuration: 0.4, thenDragTo: page3)

        let mid = middle
        Touches.drag([CGPoint(x: mid.x - 100, y: mid.y), CGPoint(x: mid.x + 100, y: mid.y + 8)], duration: 0.5)
        expectStrokes(1, "canvas should remain responsive after lifting the reordered page")
    }
}
