// apps/ergoptia/src/ios/tests/ui/KeyboardUITests.swift

import XCTest

/// Types with the real keyboard in the app, and keeps a picture of each screen for the maintainer to judge.
/// The job turns the keyboard on before it starts them (run-simulator.mjs).
@MainActor
final class KeyboardUITests: XCTestCase {
	private static let patience = 20.0
	private static let taps = 3
	private static let focusTime = 5.0
	private let app = XCUIApplication()

	override func setUp() async throws {
		continueAfterFailure = false
		KeyboardUITests.keepTheScreenKeyboard()
		app.launch()
	}

	/// The tests connect the keyboard of the Mac, and iOS would then fold away the one on the screen.
	/// No public setting prevents it in a simulator; the name is checked, so that a later iOS says so.
	private static func keepTheScreenKeyboard() {
		let name = "automaticMinimizationEnabled"
		guard let kind = NSClassFromString("UIKeyboardImpl") as? NSObject.Type,
			let keyboard = kind.perform(NSSelectorFromString("sharedInstance"))?.takeUnretainedValue() as? NSObject,
			keyboard.responds(to: NSSelectorFromString("setAutomaticMinimizationEnabled:"))
		else { return XCTFail("iOS no longer has \(name)") }
		keyboard.setValue(false, forKey: name)
	}

	private func picture(_ name: String) {
		let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
		picture.name = "\(UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone")-\(name)"
		picture.lifetime = .keepAlways
		add(picture)
	}

	/// The key of the layout at a place of a computer keyboard.
	private func key(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

	/// Opens a field, and waits for our keyboard rather than the one of iOS.
	private func open(_ field: String) -> XCUIElement {
		let field = app.descendants(matching: .any).matching(identifier: field).firstMatch
		XCTAssertTrue(field.waitForExistence(timeout: KeyboardUITests.patience))
		// A busy Mac loses a tap now and then: the field, not the keyboard, says whether it came.
		for _ in 0..<KeyboardUITests.taps {
			field.tap()
			let focus = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
			if XCTWaiter().wait(for: [focus], timeout: KeyboardUITests.focusTime) == .completed { break }
		}
		let isShown = key("back").waitForExistence(timeout: KeyboardUITests.patience)
		if !isShown { picture("missing-keyboard") }
		XCTAssertTrue(isShown, "our keyboard did not appear")
		return field
	}

	private func press(_ keys: String...) { for id in keys { key(id).tap() } }

	private func text(_ field: XCUIElement) -> String { field.value as? String ?? "" }

	func testWritesAHotstringAndTakesItBack() {
		let field = open("try")
		picture("letters")
		// « bjr » on Ergopti, by the places of its keys.
		press("KeyT")
		XCTAssertEqual(text(field), "B", "a sentence starts with a capital")
		press("KeyC", "Semicolon")
		picture("bar")
		press("star")
		XCTAssertEqual(text(field), "Bonjour ")
		picture("hotstring")
		press("back")
		XCTAssertEqual(text(field), "Bonjour", "the space goes first")
		press("back")
		XCTAssertEqual(text(field), "Bjr", "the next erasing gives back what was typed")
	}

	func testShowsSuggestionsAndEveryPage() {
		_ = open("try")
		press("KeyT", "KeyE")
		XCTAssertTrue(app.buttons["tip"].firstMatch.waitForExistence(timeout: KeyboardUITests.patience), "nothing offered")
		picture("suggestions")
		let offers = app.buttons.matching(identifier: "tip")
		for i in 0..<min(3, offers.count) { XCTAssertTrue(offers.element(boundBy: i).isHittable, "offer \(i) is out of sight") }
		XCTAssertTrue(app.buttons["bar-hide"].isHittable, "the keyboard can be hidden beside the offers")
		press("alt")
		picture("altgr")
		press("alt", "alt")
		// The offers are still there: they must leave a way to the emojis.
		let (inBar, inKeys) = (app.buttons["bar-emoji"], key("emoji"))
		XCTAssertNotEqual(inBar.exists, inKeys.exists, "one way to the emojis, in the bar or among the keys")
		(inBar.exists ? inBar : inKeys).tap()
		XCTAssertTrue(app.collectionViews["emojis"].waitForExistence(timeout: KeyboardUITests.patience))
		picture("emojis")
		XCTAssertTrue(app.buttons["bar-hide"].isHittable, "the keyboard can be hidden from a page")
		app.buttons["bar-clips"].tap()
		picture("clipboard")
	}

	func testGivesANumberFieldItsPad() {
		let field = open("number")
		press("text4", "text2")
		XCTAssertEqual(text(field), "42")
		picture("numbers")
	}

	func testTurnsWithTheScreen() {
		_ = open("try")
		XCUIDevice.shared.orientation = .landscapeLeft
		XCTAssertTrue(key("back").waitForExistence(timeout: KeyboardUITests.patience))
		picture("landscape")
		XCUIDevice.shared.orientation = .portrait
	}

	func testDrawsTheSettings() {
		picture("home")
		let page = app.descendants(matching: .any).matching(identifier: "page-look").firstMatch
		for _ in 0..<4 where !page.isHittable { app.swipeUp() }
		page.tap()
		XCTAssertTrue(app.navigationBars["Thème et touches"].waitForExistence(timeout: KeyboardUITests.patience))
		picture("look")
		app.buttons["preview"].tap()
		picture("preview")
	}

	/// Keys narrowed and pushed to the right, for one thumb, then all sizes put back in one tap.
	func testNarrowsTheKeyboard() {
		let page = app.descendants(matching: .any).matching(identifier: "page-size").firstMatch
		for _ in 0..<4 where !page.isHittable { app.swipeUp() }
		page.tap()
		let width = app.sliders["width"]
		XCTAssertTrue(width.waitForExistence(timeout: KeyboardUITests.patience))
		let whole = width.value as? String
		width.adjust(toNormalizedSliderPosition: 0.3)
		XCTAssertNotEqual(width.value as? String, whole)
		app.buttons["preview"].tap()
		picture("narrow")
		app.buttons["preview"].tap()
		let reset = app.buttons["slot:resetSize"]
		for _ in 0..<6 where !reset.exists || !reset.isHittable { app.swipeUp() }
		reset.tap()
		for _ in 0..<6 where !width.exists || !width.isHittable { app.swipeDown() }
		XCTAssertEqual(width.value as? String, whole)
	}

	func testSortsTheLayouts() {
		let layouts = app.descendants(matching: .any).matching(identifier: "layouts").firstMatch
		for _ in 0..<4 where !layouts.isHittable { app.swipeUp() }
		layouts.tap()
		app.buttons["layouts-sort"].tap()
		let best = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Performance'")).firstMatch
		XCTAssertTrue(best.waitForExistence(timeout: KeyboardUITests.patience))
		picture("sort-menu")
		best.tap()
		let reset = app.buttons["layouts-reset"]
		XCTAssertTrue(reset.waitForExistence(timeout: KeyboardUITests.patience), "the list says how it is sorted")
		picture("sorted")
		reset.tap()
		XCTAssertTrue(reset.waitForNonExistence(timeout: KeyboardUITests.patience))
	}

	func testChangesTheLayout() {
		let layouts = app.descendants(matching: .any).matching(identifier: "layouts").firstMatch
		for _ in 0..<4 where !layouts.isHittable { app.swipeUp() }
		layouts.tap()
		app.searchFields.firstMatch.tap()
		picture("search")
		XCTAssertTrue(app.buttons["layout-ergopti"].waitForExistence(timeout: KeyboardUITests.patience))
	}
}
