import XCTest

/// 在列表上真的點鈴鐺：要設好提醒、而且留在列表（不能被整列的 NavigationLink 吃掉而跳到詳情）。
/// 使用 Debug 的 -uiFixture（今天固定 2026-12-10 08:00）與 -uiAuth authorized（不跳權限詢問）。
final class RaceListBellUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiFixture", "-uiAuth", "authorized"]
        app.launch()
    }

    /// fx-notyet：12/20 開報，可以設提醒，fixture 預設沒設。
    func testTappingBellInListSetsReminderAndStaysOnList() {
        let bell = app.buttons["bell.fx-notyet"]
        XCTAssertTrue(bell.waitForExistence(timeout: 10), "找不到 fx-notyet 的鈴鐺")
        XCTAssertEqual(bell.label, "設提醒")

        bell.tap()

        let predicate = NSPredicate(format: "label == %@", "取消提醒")
        expectation(for: predicate, evaluatedWith: bell)
        waitForExpectations(timeout: 5)

        XCTAssertTrue(app.navigationBars["最近的賽事"].exists, "點鈴鐺後應該還在列表")
        XCTAssertFalse(app.buttons["前往報名"].exists, "點鈴鐺不應該打開詳情頁")
    }

    /// fx-soon：今天截止（即將截止），截止提醒已過，但 17 天後比賽，「比賽前一天」還排得到 → 要有鈴鐺。
    /// （1.0.2 前會誤擋；真的排不出任何提醒時沒鈴鐺，見 ReviewFixesTests.testNoBellWhenNothingCanBeScheduled）
    func testClosingSoonRaceWithRaceEveStillHasBell() {
        let name = app.staticTexts["2026 新北河濱耶誕路跑"]
        XCTAssertTrue(name.waitForExistence(timeout: 10), "找不到 fx-soon 這一列")
        XCTAssertTrue(app.staticTexts["即將截止"].exists)
        // 對照組：可以設提醒的賽事確實找得到鈴鐺，避免「找不到」只是因為識別碼不存在。
        XCTAssertTrue(app.buttons["bell.fx-notyet"].exists, "對照組 fx-notyet 應有鈴鐺")
        XCTAssertTrue(app.buttons["bell.fx-soon"].exists, "比賽前一天提醒還排得到，應有鈴鐺")
    }
}
