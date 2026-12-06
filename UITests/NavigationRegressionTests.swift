import XCTest

/// Guards three flows that once broke in ways unit tests could not see: a navigation loop that froze
/// the exercise library, a picker whose dismiss closed the meal editor, and a list row that fired
/// every strength link at once.
final class NavigationRegressionTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "YES", "-skipOnboarding", "YES"] + arguments
        app.launch()
        return app
    }

    @MainActor
    func testExerciseLibraryOpensAndPushesOneExercise() {
        let app = launch(["-startTab", "train"])
        app.navigationBars["Train"].buttons["Exercises"].tap()
        XCTAssertTrue(app.navigationBars["Exercises"].waitForExistence(timeout: 5), "The library never appeared")

        let squat = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Back squat'")).firstMatch
        XCTAssertTrue(squat.waitForExistence(timeout: 5))
        squat.tap()
        XCTAssertTrue(app.navigationBars["Back squat"].waitForExistence(timeout: 5), "The exercise page did not open")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Exercises"].waitForExistence(timeout: 5), "Back did not return to the library")
    }

    @MainActor
    func testAddingAnIngredientKeepsTheMealEditorOpen() {
        let app = launch(["-startTab", "meals"])
        app.navigationBars["Meals"].buttons["New meal"].tap()
        XCTAssertTrue(app.navigationBars["New meal"].waitForExistence(timeout: 5))

        let name = app.textFields["Name"]
        name.tap()
        name.typeText("Test bowl")
        // With the on-screen keyboard up, Add ingredient sits behind it; close the keyboard as a person would.
        // Both the keyboard's return key and the toolbar button are called Done; either closes the keyboard.
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 2) { done.tap() }
        app.buttons["Add ingredient"].tap()

        // The Meals tab's own search field ("Search meals") stays in the hierarchy behind the sheet, so ask for
        // the picker's. Its prompt carries the food count once the library loads ("Search 2,350 foods").
        let search = app.searchFields.matching(NSPredicate(format: "label BEGINSWITH 'Search' AND label ENDSWITH 'foods'")).firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("granola")
        let result = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'granola' AND NOT (label BEGINSWITH 'Create')")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        result.tap()
        let add = app.buttons["Add"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()

        XCTAssertTrue(app.navigationBars["New meal"].waitForExistence(timeout: 5), "The meal editor closed")
        XCTAssertEqual(app.textFields["Name"].value as? String, "Test bowl", "The draft was lost")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'granola'")).firstMatch.exists,
                      "The ingredient is not listed")
    }

    @MainActor
    func testStrengthRowOpensOnlyTheExerciseTapped() {
        let app = launch(["-startTab", "progress"])
        app.segmentedControls.buttons["Training"].tap()

        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Hip thrust'")).firstMatch
        for _ in 0..<6 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.isHittable)
        row.tap()
        XCTAssertTrue(app.navigationBars["Hip thrust"].waitForExistence(timeout: 5)
            || app.staticTexts["Hip thrust"].waitForExistence(timeout: 2), "A different exercise opened")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Progress"].waitForExistence(timeout: 5), "Back did not return to Progress")
    }

    /// The Health card's header on Today opens Progress on Health, even when the full weigh-in list was
    /// left open on Progress.
    @MainActor
    func testHealthLinkPopsTheWeighInList() {
        let app = launch(["-startTab", "progress"])
        app.segmentedControls.buttons["Body"].tap()
        let showAll = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Show all'")).firstMatch
        for _ in 0..<8 where !showAll.isHittable { app.swipeUp() }
        XCTAssertTrue(showAll.isHittable, "No full weigh-in list to open")
        showAll.tap()
        XCTAssertTrue(app.navigationBars["Weigh-ins"].waitForExistence(timeout: 5), "The weigh-in list did not open")

        // Scrolling down shrinks the tab bar to the current tab; scrolling back up brings the others back.
        let today = app.tabBars.buttons["Today"]
        for _ in 0..<4 where !today.exists { app.swipeDown() }
        XCTAssertTrue(today.waitForExistence(timeout: 3), "The tab bar did not expand")
        today.tap()
        let header = app.buttons.matching(NSPredicate(format: "label == 'Health'"))
        var target: XCUIElement?
        for _ in 0..<10 {
            target = header.allElementsBoundByIndex.first { $0.isHittable }
            if target != nil { break }
            app.swipeUp()
        }
        XCTAssertNotNil(target, "The Health card's header was not found on Today")
        target?.tap()

        XCTAssertTrue(app.navigationBars["Progress"].waitForExistence(timeout: 5), "Progress did not come back to its root")
        XCTAssertFalse(app.navigationBars["Weigh-ins"].exists, "The weigh-in list was still open")
        XCTAssertTrue(app.segmentedControls.buttons["Health"].isSelected, "Progress did not open on Health")
    }
}
