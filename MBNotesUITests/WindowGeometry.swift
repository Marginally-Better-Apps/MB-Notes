import XCTest

/// Application bounds can include keyboard windows with a different orientation.
/// Measure the window containing the document, then the library's primary window.
func interactionWindow(in app: XCUIApplication) -> XCUIElement {
    for identifier in ["note-canvas", "whiteboard-canvas"] {
        let window = app.windows.containing(.scrollView, identifier: identifier).firstMatch
        if window.exists { return window }
    }
    let library = app.windows.containing(.button, identifier: "new-note-button").firstMatch
    return library.exists ? library : app.windows.firstMatch
}
