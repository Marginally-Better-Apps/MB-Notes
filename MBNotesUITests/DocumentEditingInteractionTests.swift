import XCTest

final class DocumentEditingInteractionTests: UIInteractionTestCase {
    func testDuplicatedConnectedPageMovesItsOwnTargetsAndKeepsSourceAfterUndoAndRestart() throws {
        let title = "Duplicated connected page"
        let app = launch()
        createQuickNote(in: app)
        tap("editor-more", in: app); tap("Rename…", in: app)
        replaceText(in: app.alerts.textFields.firstMatch, with: title)
        app.alerts.buttons["Rename"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
        let original = try createPageDiagram(in: app)
        let originals = [original.source, original.destination, original.arrow]
        let originalIDList = originals.map(\.identifier)
        let originalIDs = Set(originalIDList)
        let originalFrames = originals.map { pageDiagramFrame($0, page: 1, in: app) }
        tap("editor-pages", in: app)
        pageAction("Duplicate", page: 1, in: app)
        tap("pages-row-2", in: app)
        expectPage(2, in: app)
        let copies = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "shape-"))
            .allElementsBoundByIndex.map { app.images[$0.identifier] }.filter { !originalIDs.contains($0.identifier) }
        XCTAssertEqual(copies.count, 3)
        guard let source = copies.first(where: { $0.value as? String == "Page source" }),
              let destination = copies.first(where: { $0.value as? String == "Page destination" }),
              let arrow = copies.first(where: { $0.label == "Arrow shape" }) else {
            XCTFail("Duplicate Page must create independently identified diagram nodes and their connector"); return
        }
        XCTAssertTrue(source.isHittable && destination.isHittable && arrow.isHittable)
        expectPageDiagramEndpoints(arrow, source: source, destination: destination)
        let copiedIDs = [source.identifier, destination.identifier, arrow.identifier]
        let beforeMove = [source, destination, arrow].map { pageDiagramFrame($0, page: 2, in: app) }
        let arrowWidth = arrow.frame.width
        try movePageDiagramNode(source, dx: -15, in: app)
        expectPageDiagramEndpoints(arrow, source: source, destination: destination)
        XCTAssertGreaterThan(arrow.frame.width, arrowWidth + 12, "The copied connector must grow when its own source moves")
        let moved = [source, destination, arrow].map { pageDiagramFrame($0, page: 2, in: app) }
        tap("editor-undo", in: app)
        for (element, frame) in zip([source, destination, arrow], beforeMove) {
            expectPageDiagramFrame(element, equals: frame, page: 2, in: app)
        }
        expectPageDiagramEndpoints(arrow, source: source, destination: destination)
        tap("editor-redo", in: app)
        expectPageDiagramEndpoints(arrow, source: source, destination: destination)
        for (element, frame) in zip([source, destination, arrow], moved) {
            expectPageDiagramFrame(element, equals: frame, page: 2, in: app)
        }
        tap("editor-pages", in: app); tap("pages-row-1", in: app)
        expectPage(1, in: app)
        for (element, frame) in zip(originals, originalFrames) {
            expectPageDiagramFrame(element, equals: frame, page: 1, in: app)
        }
        expectPageDiagramEndpoints(original.arrow, source: original.source, destination: original.destination)
        capture("Moving a duplicated page target preserves the original connected diagram", in: app)
        tap("editor-back", in: app); app.terminate()

        let reopened = launch(keepLibrary: true)
        tap("note-tile-" + title, in: reopened)
        XCTAssertTrue(reopened.scrollViews["note-canvas"].waitForExistence(timeout: 10))
        tap("editor-pages", in: reopened); tap("pages-row-2", in: reopened)
        expectPage(2, in: reopened)
        let saved = copiedIDs.map { reopened.images[$0] }
        for element in saved { XCTAssertTrue(element.waitForExistence(timeout: 5)) }
        for (element, frame) in zip(saved, moved) { expectPageDiagramFrame(element, equals: frame, page: 2, in: reopened) }
        expectPageDiagramEndpoints(saved[2], source: saved[0], destination: saved[1])
        tap("editor-undo", in: reopened)
        for (element, frame) in zip(saved, beforeMove) { expectPageDiagramFrame(element, equals: frame, page: 2, in: reopened) }
        expectPageDiagramEndpoints(saved[2], source: saved[0], destination: saved[1])
        tap("editor-redo", in: reopened)
        expectPageDiagramEndpoints(saved[2], source: saved[0], destination: saved[1])
        tap("editor-pages", in: reopened); tap("pages-row-1", in: reopened)
        expectPage(1, in: reopened)
        let savedOriginals = originalIDList.map { reopened.images[$0] }
        for (element, frame) in zip(savedOriginals, originalFrames) {
            expectPageDiagramFrame(element, equals: frame, page: 1, in: reopened)
        }
        expectPageDiagramEndpoints(savedOriginals[2], source: savedOriginals[0], destination: savedOriginals[1])
        capture("Restart and durable Undo keep each page's connector attached to its own saved targets", in: reopened)
    }

    func testRejectedInkShowsOpeningErrorAndKeepsHealthyNotesUsable() {
        let arguments = ["-uiTestingDocumentFixture", "-uiTestingCorruptInkFixture"]
        let app = launch(extraArguments: arguments)
        tap("note-tile-Damaged ink fixture", in: app)
        XCTAssertTrue(app.staticTexts["Couldn't Open This Note"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["The note's ink could not be read. Its original files have been kept."].exists)
        XCTAssertFalse(app.scrollViews["note-canvas"].exists)
        capture("Rejected ink opens a visible error while retaining original files", in: app)
        tap("Close", in: app)
        XCTAssertTrue(app.buttons["note-tile-Damaged ink fixture"].waitForExistence(timeout: 5))
        tap("note-tile-Document editing fixture", in: app)
        XCTAssertTrue(app.scrollViews["note-canvas"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textViews["note-text-editor"].firstMatch.value as? String, "Typed overlay stays aligned")
        tap("editor-pages", in: app)
        tap("pages-row-2", in: app)
        expectPage(2, in: app)
        expectInkCount(1, element: ink(onPage: 2, in: app))
        tap("editor-back", in: app)
        app.terminate()
        let restarted = launch(keepLibrary: true, extraArguments: arguments)
        tap("note-tile-Damaged ink fixture", in: restarted)
        XCTAssertTrue(restarted.staticTexts["Couldn't Open This Note"].waitForExistence(timeout: 10))
        XCTAssertTrue(restarted.staticTexts["The note's ink could not be read. Its original files have been kept."].exists)
        capture("Restart still reports damaged ink without replacing it with a blank note", in: restarted)
        tap("Close", in: restarted)
        XCTAssertTrue(restarted.buttons["note-tile-Document editing fixture"].waitForExistence(timeout: 5))
    }

    func testFindNavigatesTypedImportedPDFAndSavedHandwritingIndex() {
        let app = fixture()
        find("BIOLOGY", result: "note-find-result-2-document-0", in: app)
        expectPage(2, in: app)
        expectInkCount(1, element: ink(onPage: 2, in: app))
        capture("Imported PDF search reached the actual second page and its saved ink", in: app)
        find("chemistry", result: "note-find-result-2-handwriting-0", in: app)
        expectPage(2, in: app)
        expectInkCount(1, element: ink(onPage: 2, in: app))
        find("overlay", result: "note-find-result-1-text-0", in: app)
        expectPage(1, in: app)
        XCTAssertEqual(app.textViews["note-text-editor"].firstMatch.value as? String, "Typed overlay stays aligned")
        capture("Typed-text search returns to saved overlay content", in: app)
        tap("editor-back", in: app)
        app.terminate()
        let reopened = fixture(keepLibrary: true)
        find("astronomy", result: "note-find-result-1-document-0", in: reopened)
        expectPage(1, in: reopened)
        XCTAssertEqual(reopened.textViews["note-text-editor"].firstMatch.value as? String, "Typed overlay stays aligned")
        find("chemistry", result: "note-find-result-2-handwriting-0", in: reopened)
        expectPage(2, in: reopened)
        expectInkCount(1, element: ink(onPage: 2, in: reopened))
        capture("Reopened cached handwriting index still finds chemistry and its actual saved ink", in: reopened)
    }

    func testBookmarksAndThreeLevelOutlineNavigateAndPersist() {
        let app = fixture()
        tap("editor-pages", in: app)
        pageAction("Bookmark Page", page: 1, in: app)
        XCTAssertTrue(app.buttons["pages-bookmark-1"].waitForExistence(timeout: 5))
        outline("Introduction", page: 1, level: 1, in: app)
        outline("Details", page: 2, level: 2, in: app)
        tap("pages-add", in: app)
        outline("Example", page: 3, level: 3, in: app)
        for page in 1...3 {
            let entry = app.buttons["pages-outline-\(page)"]
            XCTAssertTrue(entry.waitForExistence(timeout: 5))
            XCTAssertTrue((entry.value as? String ?? "").contains("Level \(page)"))
        }
        capture("Bookmarks and a genuine three-level outline", in: app)
        tap("pages-outline-2", in: app)
        expectPage(2, in: app)
        expectInkCount(1, element: ink(onPage: 2, in: app))
        tap("editor-pages", in: app)
        tap("pages-bookmark-1", in: app)
        expectPage(1, in: app)
        XCTAssertEqual(app.textViews["note-text-editor"].firstMatch.value as? String, "Typed overlay stays aligned")
        tap("editor-back", in: app)
        app.terminate()

        let reopened = fixture(keepLibrary: true)
        tap("editor-pages", in: reopened)
        XCTAssertTrue(reopened.buttons["pages-bookmark-1"].waitForExistence(timeout: 5))
        XCTAssertTrue(reopened.buttons["pages-outline-3"].waitForExistence(timeout: 5))
        XCTAssertTrue((reopened.buttons["pages-outline-3"].value as? String ?? "").contains("Level 3"))
        pageAction("Remove Bookmark", page: 1, in: reopened)
        XCTAssertTrue(reopened.buttons["pages-bookmark-1"].waitForNonExistence(timeout: 5))
        pageAction("Outline…", page: 3, in: reopened)
        tap("page-outline-remove", in: reopened)
        XCTAssertTrue(reopened.buttons["pages-outline-3"].waitForNonExistence(timeout: 5))
        tap("pages-outline-2", in: reopened)
        expectPage(2, in: reopened)
        capture("Saved outline still navigates after removing a bookmark and a child entry", in: reopened)
    }

    func testRotationTransformsActualPageTextInkAndPDFBackgroundThenRestarts() {
        let app = fixture()
        let paper = app.images["page-surface-1"]
        XCTAssertTrue(paper.waitForExistence(timeout: 5))
        XCTAssertLessThan(paper.frame.width, paper.frame.height)
        let text = app.textViews["note-text-editor"].firstMatch
        XCTAssertGreaterThan(text.frame.width, text.frame.height)
        capture("Unrotated imported PDF with asymmetric source geometry and typed overlay", in: app)
        tap("editor-pages", in: app)
        pageAction("Rotate Clockwise", page: 1, in: app)
        tap("pages-row-1", in: app)
        expectLandscapePaper(1, in: app)
        XCTAssertEqual(text.value as? String, "Typed overlay stays aligned")
        XCTAssertGreaterThan(text.frame.height, text.frame.width, "The actual typed object must rotate with the source page")
        capture("Clockwise PDF rotation preserves source blocks and rotates actual typed text", in: app)

        tap("editor-pages", in: app)
        tap("pages-row-2", in: app)
        expectInkCount(1, element: ink(onPage: 2, in: app))
        tap("editor-pages", in: app)
        pageAction("Rotate Clockwise", page: 2, in: app)
        tap("pages-row-2", in: app)
        expectLandscapePaper(2, in: app)
        expectInkCount(1, element: ink(onPage: 2, in: app))
        capture("Clockwise rotation transforms saved ink alongside imported PDF background", in: app)
        tap("editor-undo", in: app)
        XCTAssertLessThan(app.images["page-surface-2"].frame.width, app.images["page-surface-2"].frame.height)
        expectInkCount(1, element: ink(onPage: 2, in: app))
        tap("editor-redo", in: app)
        expectLandscapePaper(2, in: app)
        tap("editor-back", in: app)
        app.terminate()

        let reopened = fixture(keepLibrary: true)
        // The durable rotation/Redo snapshot restores its active second page.
        // Navigate to page one explicitly rather than measuring offscreen paper.
        expectLandscapePaper(2, in: reopened)
        expectInkCount(1, element: ink(onPage: 2, in: reopened))
        capture("Restart restores the active rotated second page and its saved ink", in: reopened)
        tap("editor-pages", in: reopened)
        tap("pages-row-1", in: reopened)
        expectLandscapePaper(1, in: reopened)
        let saved = reopened.textViews["note-text-editor"].firstMatch
        XCTAssertEqual(saved.value as? String, "Typed overlay stays aligned")
        XCTAssertGreaterThan(saved.frame.height, saved.frame.width)
        tap("editor-pages", in: reopened)
        tap("pages-row-2", in: reopened)
        expectLandscapePaper(2, in: reopened)
        expectInkCount(1, element: ink(onPage: 2, in: reopened))
        capture("Both rotated source pages and their actual content survive restart", in: reopened)
    }

    private func fixture(keepLibrary: Bool = false) -> XCUIApplication {
        let app = launch(keepLibrary: keepLibrary, extraArguments: ["-uiTestingDocumentFixture"])
        tap("note-tile-Document editing fixture", in: app)
        XCTAssertTrue(app.scrollViews["note-canvas"].waitForExistence(timeout: 10))
        return app
    }

    private func find(_ query: String, result: String, in app: XCUIApplication) {
        tap("editor-more", in: app)
        tap("editor-find", in: app)
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        search.typeText(query)
        XCTAssertEqual(search.value as? String, query, "Search must contain the exact typed query")
        guard app.buttons[result].waitForExistence(timeout: 15) else {
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.name = "Missing actual Find result for " + query
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
            capture("Missing saved Find match for " + query, in: app)
            XCTFail("Expected real indexed match " + result + " for " + query)
            return
        }
        XCTAssertTrue(app.buttons[result].label.localizedCaseInsensitiveContains(query),
                      "The actual result snippet must contain the searched content")
        capture("Find \(query) shows a real indexed result", in: app)
        tap(result, in: app)
        XCTAssertTrue(app.buttons["note-find-done"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    }

    private func pageAction(_ title: String, page: Int, in app: XCUIApplication) {
        scrollToAndTap("pages-options-\(page)", in: app)
        tap(title, in: app)
        XCTAssertTrue(app.buttons[title].firstMatch.waitForNonExistence(timeout: 5))
    }

    private func outline(_ title: String, page: Int, level: Int, in app: XCUIApplication) {
        pageAction("Outline…", page: page, in: app)
        let field = app.textFields["page-outline-title"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(title)
        tap("page-outline-level", in: app)
        tap("Level \(level)", in: app)
        tap("page-outline-save", in: app)
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["pages-outline-\(page)"].waitForExistence(timeout: 5))
    }

    private func expectPage(_ number: Int, in app: XCUIApplication) {
        let current = app.buttons["editor-pages"]
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "Page \(number) of"), object: current)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 10), .completed)
        expectPaperCentered(in: app, page: number)
    }

    private func expectLandscapePaper(_ number: Int, in app: XCUIApplication) {
        let paper = app.images["page-surface-\(number)"]
        XCTAssertTrue(paper.waitForExistence(timeout: 5))
        let geometry = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in paper.frame.width > paper.frame.height }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [geometry], timeout: 10), .completed)
        expectPaperCentered(in: app, page: number)
    }

    private func ink(onPage number: Int, in app: XCUIApplication) -> XCUIElement {
        let paper = app.images["page-surface-\(number)"]
        XCTAssertTrue(paper.waitForExistence(timeout: 5))
        let frame = paper.frame
        let canvases = app.images.matching(identifier: "note-ink")
        for index in 0..<canvases.count {
            let canvas = canvases.element(boundBy: index)
            let candidate = canvas.frame
            if abs(candidate.midX - frame.midX) < 2 && abs(candidate.midY - frame.midY) < 2 { return canvas }
        }
        XCTFail("The actual handwriting canvas for page \(number) must match its paper geometry")
        return canvases.firstMatch
    }
}
