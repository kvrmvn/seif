import XCTest

final class SeifUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false }
    private func start(_ arguments: String...) { app = XCUIApplication(); app.launchArguments = arguments; app.launch() }
    private func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
    private func tap(_ label: String) { let b = app.buttons[label].firstMatch; XCTAssertTrue(b.waitForExistence(timeout: 8), "нет кнопки «\(label)»"); b.tap() }

    func testLookAndFlip() {
        start("-demo")
        let doc = app.buttons["doc-licence"]; XCTAssertTrue(doc.waitForExistence(timeout: 20)); shot("1-home")
        doc.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        let card = app.buttons["card"].firstMatch; XCTAssertTrue(card.waitForExistence(timeout: 8)); sleep(1); shot("2-doc"); XCTAssertEqual(card.label, "Лицевая сторона")
        card.tap(); sleep(1); XCTAssertEqual(card.label, "Обратная сторона"); shot("3-flipped")
        card.swipeLeft(); sleep(1); XCTAssertEqual(card.label, "Лицевая сторона", "переворот пальцем")
        tap("Во весь экран"); sleep(1); shot("4-full"); tap("Закрыть")
        tap("Изменить"); sleep(1); shot("5-edit"); tap("Отмена")
        app.navigationBars.buttons.firstMatch.tap(); tap("Настройки"); sleep(1); shot("6-settings")
        app.navigationBars.buttons.firstMatch.tap(); tap("Сканировать документ"); sleep(1); shot("7-kinds")
    }
    func testScanFillsFields() {
        start("-demo", "-camera"); tap("Сканировать документ"); tap("Вид на жительство")
        let number = app.textFields["field-number"]; XCTAssertTrue(number.waitForExistence(timeout: 60)); XCTAssertTrue(app.staticTexts["Читаю документ"].waitForNonExistence(timeout: 60)); sleep(1); shot("8-scanned")
        XCTAssertEqual(number.value as? String, "AB1234567", "номер прочитан со снимка"); XCTAssertEqual(app.textFields["field-person"].value as? String, "Anna Primerova")
        tap("Сохранить"); XCTAssertTrue(app.buttons["card"].waitForExistence(timeout: 8)); sleep(1); shot("9-saved")
        XCTAssertTrue(app.buttons["Номер: AB1234567"].exists)
    }
    func testFirstLaunch() {
        start("-fresh"); XCTAssertTrue(app.buttons["Создать сейф"].waitForExistence(timeout: 20)); shot("a-welcome"); tap("Создать сейф")
        let one = app.secureTextFields["secret1"], two = app.secureTextFields["secret2"]; XCTAssertTrue(one.waitForExistence(timeout: 5))
        one.tap(); one.typeText("short"); app.swipeUp(); tap("Создать сейф"); XCTAssertTrue(app.staticTexts["error"].waitForExistence(timeout: 5)); shot("b-password")
        one.tap(); one.typeText("correct horse battery\n"); two.tap(); two.typeText("correct horse battery\n")
        app.swipeUp(); tap("Создать сейф"); XCTAssertTrue(app.buttons["Сканировать документ"].waitForExistence(timeout: 25)); shot("c-empty")
        tap("Настройки"); app.swipeUp(); tap("Закрыть сейф"); XCTAssertTrue(app.buttons["Открыть по Face ID"].waitForExistence(timeout: 8)); shot("d-locked")
        tap("Открыть по Face ID"); XCTAssertTrue(app.buttons["Сканировать документ"].waitForExistence(timeout: 15))
    }
}
