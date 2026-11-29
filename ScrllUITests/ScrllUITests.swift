import XCTest

/// Walks the main flow end to end and keeps a screenshot of every step.
final class ScrllUITests: XCTestCase {
    private var app: XCUIApplication!
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uitest-reset"]
        app.launch()
    }

    @MainActor
    func testCreateDesignAndExportCarousel() throws {
        // Home (empty)
        let newButton = app.buttons["newProjectButton"]
        XCTAssertTrue(newButton.waitForExistence(timeout: 20))
        capture("01-Home")

        // New carousel: portrait, 3 slides, seamless layout (defaults)
        newButton.tap()
        let create = app.buttons["createProjectButton"]
        XCTAssertTrue(create.waitForExistence(timeout: 10))
        capture("02-NewCarousel")
        create.tap()

        // Editor
        let export = app.buttons["exportButton"]
        XCTAssertTrue(export.waitForExistence(timeout: 15), "Editor should open after creating")
        XCTAssertTrue(app.staticTexts["3 slides"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.otherElements["Empty photo frame"].firstMatch.exists
                      || app.buttons["Empty photo frame"].firstMatch.exists,
                      "Seamless layout should add empty photo frames")
        capture("03-Editor")

        // Background preset
        app.buttons["tool-Background"].tap()
        let preset = app.buttons["background-4"]
        XCTAssertTrue(preset.waitForExistence(timeout: 10))
        preset.tap()
        app.buttons["Done"].firstMatch.tap()

        // Layout
        app.buttons["tool-Layouts"].tap()
        let grid = app.buttons["layout-grid"]
        XCTAssertTrue(grid.waitForExistence(timeout: 10))
        capture("04-Layouts")
        grid.tap()

        // Text
        XCTAssertTrue(app.buttons["tool-Text"].waitForExistence(timeout: 10))
        app.buttons["tool-Text"].tap()
        // A vertical-axis TextField may appear as a text field or a text view.
        let field = app.descendants(matching: .any)["textEditorField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Summer recap")
        app.buttons["textDoneButton"].tap()
        let textElement = app.descendants(matching: .any)["Text: Summer recap"]
        XCTAssertTrue(textElement.waitForExistence(timeout: 10), "Text should be on the canvas")
        XCTAssertTrue(app.buttons["editTextButton"].waitForExistence(timeout: 5), "Text inspector should show")
        capture("05-TextSelected")
        app.buttons["deselectButton"].tap()

        // Slides: add one, then undo it
        let stepper = app.steppers["slideStepper"]
        XCTAssertTrue(stepper.waitForExistence(timeout: 5))
        stepper.buttons.element(boundBy: 1).tap() // increment
        XCTAssertTrue(app.staticTexts["4 slides"].waitForExistence(timeout: 5))
        app.buttons["Undo"].tap()
        XCTAssertTrue(app.staticTexts["3 slides"].waitForExistence(timeout: 5), "Undo should restore 3 slides")
        capture("06-EditorDesigned")

        // Export
        export.tap()
        XCTAssertTrue(app.otherElements["exportSlide-2"].waitForExistence(timeout: 30)
                      || app.images["exportSlide-2"].waitForExistence(timeout: 1),
                      "Three slides should render")
        capture("07-Export")
        let save = app.buttons["saveToPhotosButton"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        save.tap()
        allowPhotoAddingIfAsked()
        XCTAssertTrue(app.staticTexts["Saved 3 slides to Photos."].waitForExistence(timeout: 20),
                      "Slides should be saved to Photos")
        capture("08-Saved")
        app.buttons["Done"].firstMatch.tap()

        // Back home: the project is listed
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["project-Carousel 1"].waitForExistence(timeout: 10))
        capture("09-HomeWithProject")
    }

    // MARK: - Helpers

    private func allowPhotoAddingIfAsked() {
        for label in ["Allow", "Allow Access", "OK"] {
            let button = springboard.buttons[label]
            if button.waitForExistence(timeout: 3) {
                button.tap()
                return
            }
        }
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
