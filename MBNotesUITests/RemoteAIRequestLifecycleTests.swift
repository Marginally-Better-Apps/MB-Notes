import Foundation
import XCTest

/// Closing AI cancels the real provider connection without changing saved notes.
final class RemoteAIRequestLifecycleTests: UIInteractionTestCase {
    @MainActor
    func testClosingInspectorCancelsRemoteRequestAndRetainsSavedContent() async throws {
        let fixtureModel = "fixture-cancel-" + UUID().uuidString
        let arguments = ["-ai.backend", "remote", "-ai.baseURL", "http://127.0.0.1:18766/v1", "-ai.model", fixtureModel]
        let app = launch(extraArguments: arguments)
        createQuickNote(in: app)
        let content = "Saved note survives closing AI"
        enterText(content, in: app)
        openAI(in: app)

        let question = app.descendants(matching: .any)["ai-question"].firstMatch
        focusForTyping(question, in: app)
        question.typeText("Explain this fixture note")
        tap("ai-send", in: app)
        XCTAssertTrue(app.buttons["ai-stop"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Fixture request is still running."].waitForExistence(timeout: 10),
                      "The app must consume a real stream chunk before closing AI")
        let started = try await waitForFixture(model: fixtureModel) { $0.started == true }
        XCTAssertFalse(started.completed ?? false)
        capture("Actual remote AI stream before closing the inspector", in: app)

        tap("inspector-done", in: app)
        XCTAssertTrue(app.buttons["inspector-done"].waitForNonExistence(timeout: 5))
        let cancelled = try await waitForFixture(model: fixtureModel) { $0.cancelled == true }
        XCTAssertFalse(cancelled.completed ?? false, "Closing the panel must stop the network stream before its late answer")
        XCTAssertTrue(app.textViews["note-text-editor"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, content)

        openAI(in: app)
        XCTAssertTrue(app.buttons["ai-send"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["ai-stop"].exists, "A reopened panel must not keep working on the cancelled request")
        XCTAssertFalse(app.staticTexts["Fixture request is still running."].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Fixture late answer")).firstMatch.exists)
        XCTAssertFalse(app.buttons["ai-add-page"].exists, "A cancelled request must not become a completed answer")
        XCTAssertFalse(app.descendants(matching: .any)["ai-error"].firstMatch.exists, "Cancellation must not show a provider error")
        capture("Reopened AI has no pending or late answer", in: app)

        focusForTyping(question, in: app)
        question.typeText("Start another fixture answer")
        tap("ai-send", in: app)
        XCTAssertTrue(app.buttons["ai-stop"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Fixture request is still running."].waitForExistence(timeout: 10))
        let restarted = try await waitForFixture(model: fixtureModel) { $0.started == true && $0.cancelled == false }
        XCTAssertFalse(restarted.completed ?? false)
        tap("ai-stop", in: app)
        XCTAssertTrue(app.buttons["ai-stop"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["ai-add-page"].waitForExistence(timeout: 5),
                      "Stop must preserve the partial answer as an answer that can be added to the note")
        XCTAssertEqual(app.buttons.matching(identifier: "ai-add-page").count, 1)
        XCTAssertTrue(app.staticTexts["Fixture request is still running."].exists)
        XCTAssertFalse(app.descendants(matching: .any)["ai-error"].firstMatch.exists)
        let stopped = try await waitForFixture(model: fixtureModel) { $0.cancelled == true }
        XCTAssertFalse(stopped.completed ?? false)
        capture("Explicit Stop retains the actual streamed partial answer", in: app)
        tap("inspector-done", in: app)
        tap("editor-back", in: app)
        app.terminate()

        let reopened = launch(keepLibrary: true, extraArguments: arguments)
        let note = reopened.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note ")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        note.tap()
        let savedText = reopened.textViews["note-text-editor"]
        XCTAssertTrue(savedText.waitForExistence(timeout: 10))
        XCTAssertEqual(savedText.value as? String, content)
        XCTAssertEqual(reopened.buttons["editor-pages"].label, "Page 1 of 1")
        capture("Saved content after AI cancellation and app restart", in: reopened)
    }

    private func openAI(in app: XCUIApplication) {
        tap("editor-more", in: app)
        tap("editor-inspector", in: app)
        tap("AI", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["ai-question"].firstMatch.waitForExistence(timeout: 5))
    }

    private struct FixtureState: Decodable {
        var started: Bool?
        var cancelled: Bool?
        var completed: Bool?
    }

    private func waitForFixture(model: String, matching predicate: (FixtureState) -> Bool) async throws -> FixtureState {
        var components = URLComponents(string: "http://127.0.0.1:18766/lifecycle")!
        components.queryItems = [URLQueryItem(name: "model", value: model)]
        let deadline = Date().addingTimeInterval(10)
        var state = FixtureState()
        repeat {
            var request = URLRequest(url: components.url!)
            request.timeoutInterval = 3
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await URLSession.shared.data(for: request)
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
            state = try JSONDecoder().decode(FixtureState.self, from: data)
            if predicate(state) { return state }
            try await Task.sleep(for: .milliseconds(100))
        } while Date() < deadline
        XCTFail("The remote fixture did not reach the expected request lifecycle state")
        return state
    }
}
