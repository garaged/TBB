import XCTest

final class TBBUITests: XCTestCase {
    private let wallet = "account.00000000-0000-0000-0000-000000000001"
    private let spare = "account.00000000-0000-0000-0000-000000000002"
    private let activity = "activity.00000000-0000-0000-0000-000000000004"

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["TBB_UI_TEST_MODE"] = "1"
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons[wallet].waitForExistence(timeout: 15))
        return app
    }

    func testAccountEditArchiveAndRestore() {
        let app = launch()
        app.buttons[wallet].tap()
        let name = app.textFields["account.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Test Wallet".count) + "Renamed Wallet")
        app.switches["Archive account"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Archived accounts"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons[wallet].label.contains("Renamed Wallet"))
        app.buttons[wallet].tap()
        app.switches["Archive account"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons[wallet].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Archived accounts"].exists)
    }

    func testUnusedAccountDeletionCanBeCancelledAndRecovered() {
        let app = launch()
        app.buttons[spare].tap()
        app.buttons["account.delete"].tap()
        XCTAssertTrue(app.buttons["account.cancelDelete"].waitForExistence(timeout: 5))
        app.buttons["account.cancelDelete"].tap()
        XCTAssertTrue(app.buttons["account.delete"].exists)
        app.buttons["account.delete"].tap()
        app.buttons["account.confirmDelete"].tap()
        XCTAssertTrue(app.buttons["Restore removed accounts"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons[spare].exists)
        app.buttons["Restore removed accounts"].tap()
        app.buttons["Test Spare"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons[spare].waitForExistence(timeout: 5))
    }

    func testActivityDetailDeletionAndPrivacy() {
        let app = launch()
        let total = app.staticTexts["overview.available"]
        XCTAssertTrue(total.waitForExistence(timeout: 5))
        let before = total.label
        app.buttons["privacy.toggle"].tap()
        XCTAssertEqual(total.label, "Amounts hidden")
        app.buttons["privacy.toggle"].tap()
        if !app.buttons[activity].isHittable { app.swipeUp() }
        app.buttons[activity].tap()
        if !app.buttons["activity.delete"].isHittable { app.swipeUp() }
        app.buttons["activity.delete"].tap()
        XCTAssertTrue(app.buttons["activity.cancelDelete"].waitForExistence(timeout: 5))
        app.buttons["activity.cancelDelete"].tap()
        XCTAssertTrue(app.buttons["activity.delete"].exists)
        app.buttons["activity.delete"].tap()
        app.buttons["activity.confirmDelete"].tap()
        XCTAssertTrue(app.staticTexts["Record your first expense, income, or transfer."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons[activity].exists)
        XCTAssertNotEqual(total.label, before)
    }

    func testAddAccountAndEditTransaction() {
        let app = launch()
        if !app.buttons["account.add"].isHittable { app.swipeUp() }
        app.buttons["account.add"].tap()
        let name = app.textFields["account.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Test New Account")
        app.buttons["Add"].tap()
        XCTAssertTrue(app.staticTexts["Test New Account"].waitForExistence(timeout: 5))
        if !app.buttons[activity].isHittable { app.swipeUp() }
        app.buttons[activity].tap()
        let note = app.textFields["activity.note"]
        if !note.isHittable { app.swipeUp() }
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        note.tap()
        note.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Test lunch".count) + "Changed lunch")
        app.buttons["Update"].tap()
        XCTAssertTrue(app.staticTexts["Changed lunch"].waitForExistence(timeout: 5))
    }

    func testRecordExpenseUsingSelectedAccountAndCategory() {
        let app = launch()
        let add = app.buttons["activity.add"]
        if !add.isHittable { app.swipeUp() }
        add.tap()
        let amount = app.textFields["activity.amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap(); amount.typeText("12.34")
        if !app.buttons["activity.account"].isHittable { app.swipeUp() }
        app.buttons["activity.account"].tap()
        app.staticTexts["Test Wallet"].tap()
        if !app.buttons["activity.category"].isHittable { app.swipeUp() }
        app.buttons["activity.category"].tap()
        app.staticTexts["Test Food"].tap()
        let note = app.textFields["activity.note"]
        if !note.isHittable { app.swipeUp() }
        note.tap(); note.typeText("New UI expense")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["New UI expense"].waitForExistence(timeout: 5))
    }

    func testCategoryAndTwoPlansForSameCategory() {
        let app = launch()
        app.tabBars.buttons["Budgets"].tap()
        let addCategory = app.buttons["category.add"]
        if !addCategory.isHittable { app.swipeUp() }
        addCategory.tap()
        let name = app.textFields["category.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Test Travel")
        app.buttons["Add"].tap()
        XCTAssertTrue(app.staticTexts["Test Travel"].waitForExistence(timeout: 5))
        for amount in ["100", "200"] {
            let addBudget = app.buttons["budget.add"]
            if !addBudget.isHittable { app.swipeDown() }
            addBudget.tap()
            app.buttons["budget.category"].tap()
            app.staticTexts["Test Food"].tap()
            let field = app.textFields["budget.amount"]
            field.tap(); field.typeText(amount)
            app.buttons["Add"].tap()
        }
        XCTAssertEqual(app.buttons.matching(identifier: "budget.row").count, 2)
    }
}
