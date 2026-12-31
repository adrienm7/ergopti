// apps/ergoptia/src/ios/tests/ui/KeyboardUITests.swift

import XCTest

/// Types with the real keyboard in the app, and keeps a picture of each screen for the maintainer to judge.
/// The job turns the keyboard on before it starts them (run-simulator.mjs).
@MainActor
final class KeyboardUITests: XCTestCase {
	/// How many times longer than Apple silicon this Mac may take (run-simulator.mjs).
	private static let slower = ProcessInfo.processInfo.environment["SLOWER"].flatMap(Double.init) ?? 1
	/// What our keyboard says to the whole system once it is on the screen (Opening.swift).
	private static let shown = ProcessInfo.processInfo.environment["KEYBOARD"]!
	private static let patience = 20.0 * slower
	private static let taps = 3
	/// How many times a field may be opened. A loaded Intel Mac made ours ready after 3.5 s, when iOS had given up waiting: it
	/// then keeps its own keyboard until the field is left, however long a test waits. Apple silicon, as fast as a phone,
	/// has one try, and each opening lost is told by the run (ios-openings.cjs).
	private static let openings = slower > 1 ? 3 : 1
	/// How many times a slider may be dragged: a loaded Intel Mac lost a drag (run 52904894077).
	private static let slides = slower > 1 ? 3 : 1
	private static let focusTime = 5.0 * slower
	/// How far a finger goes from Backspace for each word, in points, as Eraser has it.
	private static let eraseStep = 22.0
	/// Whether iOS has started the process of our keyboard, which then serves every test.
	private static var isStarted = false
	private let app = XCUIApplication()

	/// Not « async »: on an Intel Mac, the Swift of the simulator then ended every test before the app was opened (« freed
	/// pointer was not the last allocation »). XCTest calls it on the main thread.
	override nonisolated func setUp() {
		nonisolated(unsafe) let test = self
		MainActor.assumeIsolated { test.begin() }
	}

	private func begin() {
		continueAfterFailure = false
		KeyboardUITests.keepTheScreenKeyboard()
		startTheKeyboard()
		launch()
	}

	/// Starts the process of our keyboard once, outside the tests. A loaded Mac took six seconds before the first line of
	/// ours ran, against one when idle: iOS had shown its own keyboard by then, and keeps it until the field is left.
	/// Nothing is excused: a keyboard that cannot open still fails every test that opens it.
	private func startTheKeyboard() {
		if KeyboardUITests.isStarted { return }
		KeyboardUITests.isStarted = true
		launch()
		bring(app.descendants(matching: .any).matching(identifier: "try").firstMatch, within: KeyboardUITests.patience)
		if !key("back").waitForExistence(timeout: KeyboardUITests.patience) { picture("slow-start") }
	}

	/// Starts the app with these settings and no others, so that no test depends on the one before.
	/// - Parameter values: « "id": value », as a file of settings holds them.
	/// - Parameter layout: The layout of the library to type with, the usual one when nil.
	/// - Parameter keyboards: The list of who has several, as the settings store it; none when nil.
	private func launch(_ values: String = "", layout: String? = nil, keyboards: String? = nil) {
		let list = keyboards.map { "\"keyboards\": \"\($0.replacingOccurrences(of: "\"", with: "\\\""))\", " } ?? ""
		let chosen = list + (layout.map { "\"layout\": \"\($0)\", " } ?? "")
		app.launchArguments = ["-settings", "{\(chosen)\"values\": {\(values)}, \"families\": {}}", "-slower", "\(KeyboardUITests.slower)"]
		app.launch()
	}

	/// The tests connect the keyboard of the Mac, and iOS would then fold away the one on the screen.
	/// No public setting prevents it in a simulator; the name is checked, so that a later iOS says so. It is asked at each
	/// touch, and what it was goes in the log: at the end of run 52904877795 it was on again, and iOS had left our keyboard
	/// folded without calling it.
	private static func keepTheScreenKeyboard() {
		let name = "automaticMinimizationEnabled"
		guard let kind = NSClassFromString("UIKeyboardImpl") as? NSObject.Type,
			let keyboard = kind.perform(NSSelectorFromString("sharedInstance"))?.takeUnretainedValue() as? NSObject,
			keyboard.responds(to: NSSelectorFromString("setAutomaticMinimizationEnabled:"))
		else { return XCTFail("iOS no longer has \(name)") }
		let (key, domain) = ("AutomaticMinimizationEnabled" as CFString, "com.apple.keyboard.preferences" as CFString)
		CFPreferencesAppSynchronize(domain)
		let written = CFPreferencesCopyAppValue(key, domain).map { "\($0)" } ?? "unknown"
		let held = keyboard.responds(to: NSSelectorFromString(name)) ? "\(keyboard.value(forKey: name) ?? "nil")" : "unknown"
		XCTContext.runActivity(named: "Folding of the keyboard: written \(written), held \(held)") { _ in }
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
	private func open(_ field: String) -> XCUIElement { open(app.descendants(matching: .any).matching(identifier: field).firstMatch) }

	/// - Parameter again: What brings the field back in sight once the app was started again.
	@discardableResult
	private func open(_ field: XCUIElement, again: () -> Void = {}) -> XCUIElement {
		for _ in 1..<KeyboardUITests.openings {
			touch(field)
			if key("back").waitForExistence(timeout: KeyboardUITests.patience / Double(KeyboardUITests.openings)) { return field }
			picture("late-keyboard")
			// Started again, with the same settings: the process of our keyboard is there now.
			app.launch()
			again()
		}
		touch(field)
		waitForTheKeys()
		return field
	}

	/// Touches a field, then asks nothing of the application until our keyboard says that it is there. XCTest has its
	/// questions answered on the main thread of the application, the one that brings the keyboard: on a busy Mac one took
	/// 5 to 17 s, iOS stopped waiting for ours meanwhile and showed its own (run 52869358985, four openings out of 19).
	/// Nothing is decided here: whoever calls looks for the keys afterwards.
	private func bring(_ field: XCUIElement, within seconds: Double = KeyboardUITests.focusTime) {
		KeyboardUITests.keepTheScreenKeyboard()
		let shown = XCTDarwinNotificationExpectation(notificationName: KeyboardUITests.shown)
		field.tap()
		_ = XCTWaiter().wait(for: [shown], timeout: seconds)
	}

	private func touch(_ field: XCUIElement) {
		XCTAssertTrue(field.waitForExistence(timeout: KeyboardUITests.patience))
		// A busy Mac loses a tap now and then: the field, not the keyboard, says whether it came.
		for _ in 0..<KeyboardUITests.taps {
			bring(field)
			let focus = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
			if XCTWaiter().wait(for: [focus], timeout: KeyboardUITests.focusTime) == .completed { break }
		}
	}

	/// Every field touched waits for them, even one that needs no key: a test that ends while iOS starts our keyboard takes
	/// its application away. iOS then ends the keyboard, and shows its own to the next tests.
	private func waitForTheKeys() {
		let isShown = key("back").waitForExistence(timeout: KeyboardUITests.patience)
		if !isShown { picture("missing-keyboard") }
		XCTAssertTrue(isShown, "our keyboard did not appear")
	}

	private func press(_ keys: String...) { for id in keys { key(id).tap() } }

	private func text(_ field: XCUIElement) -> String { field.value as? String ?? "" }

	/// Waits for a text: a touch is over before the application shows what its key wrote, and on a busy Mac the field was read
	/// one key too early (run 52938327436). What it holds after that time is compared, so a wrong or lost key is still seen.
	private func expect(_ field: XCUIElement, _ wanted: String, _ why: String = "", line: UInt = #line) {
		let isWritten = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", wanted), object: field)
		let start = Date()
		_ = XCTWaiter().wait(for: [isWritten], timeout: KeyboardUITests.patience)
		// Said each time, so that a keyboard that grows slow is seen while its tests still pass.
		let time = String(format: "%.1f s", Date().timeIntervalSince(start))
		XCTContext.runActivity(named: "The text took \(time)") { _ in }
		XCTAssertEqual(text(field), wanted, "\(why) (after \(time))", line: line)
	}

	func testWritesAHotstringAndTakesItBack() {
		let field = open("try")
		picture("letters")
		// « bjr » on Ergopti, by the places of its keys.
		press("KeyT")
		expect(field, "B", "a sentence starts with a capital")
		press("KeyC", "Semicolon")
		picture("bar")
		press("star")
		expect(field, "Bonjour ")
		picture("hotstring")
		press("back")
		expect(field, "Bonjour", "the space goes first")
		press("back")
		expect(field, "Bjr", "the next erasing gives back what was typed")
	}

	func testShowsSuggestionsAndEveryPage() {
		_ = open("try")
		press("KeyT", "KeyE")
		XCTAssertTrue(app.buttons["tip"].firstMatch.waitForExistence(timeout: KeyboardUITests.patience), "nothing offered")
		picture("suggestions")
		let offers = app.buttons.matching(identifier: "tip")
		for i in 0..<min(3, offers.count) { XCTAssertTrue(offers.element(boundBy: i).isHittable, "offer \(i) is out of sight") }
		XCTAssertTrue(app.buttons["bar-hide"].isHittable, "the keyboard can be hidden beside the offers")
		XCTAssertLessThan(app.buttons["bar-hide"].frame.maxX, offers.firstMatch.frame.minX, "hiding begins the bar, as on Android")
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
		XCTAssertTrue(app.collectionViews["clips"].waitForExistence(timeout: KeyboardUITests.patience))
		picture("clipboard")
		for name in ["page", "emoji", "clips", "layouts", "space", "back"] {
			XCTAssertTrue(app.buttons["bar-\(name)"].isHittable, "\(name) is out of sight")
		}
	}

	/// Opens a page from the bar, or from the key that takes its place there.
	private func openPage(_ name: String) { button(ofPage: name).tap() }

	/// The button of a page in the bar, or the key that takes its place there; the arrow brings it when offers hide it.
	private func button(ofPage name: String) -> XCUIElement {
		let (inBar, inKeys, more) = (app.buttons["bar-\(name)"], key(name), app.buttons["bar-more"])
		// The bar of a page leaves before the usual one is there: asked in between, none has a button (run 52933287235).
		let limit = Date().addingTimeInterval(KeyboardUITests.patience)
		while !inBar.exists, !more.exists, !inKeys.exists, Date() < limit { usleep(100_000) }
		// The offers take the place of the buttons, which the arrow brings back.
		if !inBar.exists, more.exists, name == "layouts" || !inKeys.exists {
			more.tap()
			_ = inBar.waitForExistence(timeout: KeyboardUITests.patience)
		}
		return inBar.exists ? inBar : inKeys
	}

	/// The keys write in the search of the page, then in the application again.
	func testFindsAnEmojiByItsName() {
		let field = open("try")
		openPage("emoji")
		app.buttons["page-search"].tap()
		XCTAssertTrue(key("back").waitForExistence(timeout: KeyboardUITests.patience), "the keys come back under the search")
		// « cat » on Ergopti, by the places of its keys, which the test of the layout holds.
		for letter in ["c", "a", "t"] { app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", letter)).firstMatch.tap() }
		picture("emoji-search")
		press("enter")
		app.buttons["page-search-close"].tap()
		openPage("page")
		expect(field, "🐈")
	}

	func testChoosesALayoutOverTheKeys() {
		_ = open("try")
		openPage("layouts")
		XCTAssertTrue(app.tables["layouts"].waitForExistence(timeout: KeyboardUITests.patience))
		picture("layouts")
		app.buttons["layout-order"].tap()
		picture("layouts-orders")
		app.cells["choice-2"].tap()
		picture("layouts-sorted")
		app.buttons["layout-all"].tap()
		app.cells["pick-azerty"].tap()
		XCTAssertTrue(key("back").waitForExistence(timeout: KeyboardUITests.patience))
		XCTAssertEqual(key("KeyQ").label.lowercased(), "a", "the keys are those of the layout chosen")
		picture("azerty")
	}

	/// Several keyboards: the button of the bar goes to the next one, a finger held on the space bar goes up to another, and
	/// a long press on the button lists them.
	func testChangesBetweenSeveralKeyboards() {
		launch(
			layout: "azerty",
			keyboards: """
				[{"id":"k1","layout":"azerty","languages":["fr","de"]},{"id":"k2","layout":"qwerty","languages":["en"]},\
				{"id":"k3","layout":"bepo","languages":["fr"]}]
				""")
		_ = open("try")
		picture("keyboards")
		let place = key("KeyQ")
		XCTAssertEqual(place.label.lowercased(), "a")
		openPage("layouts")
		XCTAssertTrue(has(place, "q"), "the button goes to the next keyboard")
		picture("keyboards-told")
		let space = key("space")
		let middle = space.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
		middle.press(forDuration: 1, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -space.frame.height)))
		XCTAssertTrue(has(place, "b"), "the finger went up to the one after")
		let opener = button(ofPage: "layouts")
		XCTAssertTrue(opener.exists, "neither the bar nor the keys show the button of the keyboards")
		opener.press(forDuration: 1)
		let isListed = app.tables["keyboards"].waitForExistence(timeout: KeyboardUITests.patience)
		if !isListed { picture("keyboards-missing") }
		XCTAssertTrue(isListed, "a long press on the button lists the keyboards; the key writes \(place.label)")
		picture("keyboards-list")
		app.cells["keyboard-k1"].tap()
		XCTAssertTrue(has(place, "a"), "the list goes to any of them")
	}

	/// Whether a key comes to write this letter.
	private func has(_ key: XCUIElement, _ letter: String) -> Bool {
		let writes = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label ==[c] %@", letter), object: key)
		return XCTWaiter().wait(for: [writes], timeout: KeyboardUITests.patience) == .completed
	}

	/// The menu offers a second keyboard to who has one, and lists them from then on.
	func testListsTheKeyboardsInTheMenu() {
		let add = app.descendants(matching: .any).matching(identifier: "keyboard-add").firstMatch
		reach(add)
		picture("menu-one-keyboard")
		launch(
			layout: "azerty",
			keyboards: "[{\"id\":\"k1\",\"layout\":\"azerty\",\"languages\":[\"fr\"]},{\"id\":\"k2\",\"layout\":\"qwerty\",\"languages\":[\"en\"]}]")
		let second = app.descendants(matching: .any).matching(identifier: "keyboard-k2").firstMatch
		reach(second)
		picture("menu-keyboards")
		second.tap()
		XCTAssertTrue(key("keyboard-remove").waitForExistence(timeout: KeyboardUITests.patience) || key("keyboard-layout").exists)
		picture("menu-keyboard")
	}

	/// Its own key hides it, and the field, which was never left, calls it back: in run 52839650263 it did not come the third
	/// time. The app is not started again here: a keyboard that does not come back is the fault looked for.
	func testComesBackEachTimeItWasHidden() {
		let field = open("try")
		press("KeyT")
		for time in 1...10 {
			app.buttons["bar-hide"].tap()
			XCTAssertTrue(key("back").waitForNonExistence(timeout: KeyboardUITests.patience), "the keyboard closes")
			bring(field)
			let isBack = key("back").waitForExistence(timeout: KeyboardUITests.patience)
			if !isBack { picture("not-back-\(time)") }
			XCTAssertTrue(isBack, "the keyboard came back \(time - 1) times out of 10")
		}
	}

	/// A slide to the left of Backspace removes a word at each step, here two steps and a half.
	func testSlidesOnBackspace() {
		let field = open("try")
		press("KeyT", "space", "KeyT", "space", "KeyT", "space")
		let back = key("back").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
		back.press(forDuration: 0.05, thenDragTo: back.withOffset(CGVector(dx: -2.5 * KeyboardUITests.eraseStep, dy: 0)))
		expect(field, "B ", "two words went, and the first one stays")
	}

	func testDrawsTheSizesAndTheBackup() {
		openSettings("size")
		XCTAssertTrue(app.segmentedControls["mode"].waitForExistence(timeout: KeyboardUITests.patience))
		sleep(1)
		picture("size")
		app.navigationBars.buttons.firstMatch.tap()
		openSettings("backup")
		XCTAssertTrue(app.buttons["backup-write"].waitForExistence(timeout: KeyboardUITests.patience))
		picture("backup")
	}

	private func openSettings(_ page: String) {
		let row = app.descendants(matching: .any).matching(identifier: "page-\(page)").firstMatch
		reach(row)
		row.tap()
	}

	/// Moves the page until a line is in sight, by its left margin. A swipe from the middle may fall on the thumb of a slider,
	/// which takes the finger, and so does the next one: six of them left the page where it was in run 52904894077. The drag
	/// stays above a keyboard that is open. A line under the search that floats at the bottom counts as touchable, and the
	/// search then took the touch (run 52933287235): the line has to be above it.
	private func reach(_ line: XCUIElement, isBelow: Bool = true) {
		let (near, far) = (CGVector(dx: 0.02, dy: 0.2), CGVector(dx: 0.02, dy: 0.5))
		let (start, end) = isBelow ? (far, near) : (near, far)
		let limit = Date().addingTimeInterval(2 * KeyboardUITests.patience)
		let isInSight = { line.exists && line.isHittable && (!isBelow || line.frame.midY < 0.88 * self.app.frame.height) }
		var drags = 0
		while !isInSight(), Date() < limit {
			app.coordinate(withNormalizedOffset: start)
				.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: end))
			drags += 1
		}
		XCTContext.runActivity(named: "The page was dragged \(drags) times") { _ in }
	}

	/// Drags a slider until its value moved, and says each drag that was lost.
	private func slide(_ slider: XCUIElement, to position: CGFloat) {
		let before = slider.value as? String
		for time in 1...KeyboardUITests.slides {
			slider.adjust(toNormalizedSliderPosition: position)
			if slider.value as? String != before { return }
			XCTContext.runActivity(named: "The slider did not move, \(time) of \(KeyboardUITests.slides)") { _ in }
		}
	}

	func testGivesANumberFieldItsPad() {
		let field = open("number")
		press("text4", "text2")
		expect(field, "42")
		picture("numbers")
	}

	func testTurnsWithTheScreen() {
		_ = open("try")
		XCUIDevice.shared.orientation = .landscapeLeft
		XCTAssertTrue(key("back").waitForExistence(timeout: KeyboardUITests.patience))
		picture("landscape")
		XCUIDevice.shared.orientation = .portrait
	}

	/// One hand reaches every key, and the strip beside them moves the keyboard or gives it the whole width.
	func testStandsAtOneSideForOneHand() {
		launch("\"standFold\": \"right\", \"standOpen\": \"right\"")
		let field = open("try")
		picture("one-hand")
		XCTAssertLessThan(key("space").frame.width, app.frame.width * 0.6)
		let right = key("back").frame.midX
		app.buttons["stand-other"].tap()
		XCTAssertLessThan(key("back").frame.midX, right, "the keyboard went to the other side")
		press("KeyT")
		expect(field, "B")
		let narrow = key("space").frame.width
		app.buttons["stand-full"].tap()
		XCTAssertGreaterThan(key("space").frame.width, narrow)
		XCTAssertFalse(app.buttons["stand-other"].exists)
	}

	func testDressesTheKeyboardInTheUsersOwnColors() {
		launch(
			"""
			"theme": "custom", "cBack": "#fdf6e3", "cKey": "#eee8d5", "cHot": "#268bd2", "space": 8, "sideFold": 20,
			"belowFold": 24, "text": 130, "digitsFold": true, "beforeFold": "layout=Backquote,cut,copy,paste"
			""".replacingOccurrences(of: "\n", with: " "))
		_ = open("try")
		XCTAssertTrue(key("Backquote").exists, "the key of the layout before the 1")
		picture("own-colors")
	}

	func testStandsOverThePictureOfTheUser() {
		launch("\"back\": \"image\", \"solid\": 60, \"veil\": 25")
		_ = open("try")
		press("KeyT", "KeyE")
		picture("behind")
	}

	/// The key that writes an offer in each of its ways, with the buttons that stay beside the offers.
	func testDrawsTheKeyOfAnOffer() {
		for key in ["part", "light_part", "light_key", "light"] {
			launch("\"tipKey\": \"\(key)\", \"barStay\": \(key == "part"), \"barMore\": true")
			_ = open("try")
			press("KeyT", "KeyC", "Semicolon")
			XCTAssertTrue(app.buttons["tip"].firstMatch.waitForExistence(timeout: KeyboardUITests.patience), "nothing offered")
			XCTAssertNotEqual(app.buttons["bar-more"].exists, key == "part", "the arrow brings back only what is away")
			picture("offer-\(key)")
		}
	}

	/// iOS lets no keyboard write in gray in the text: the bar shows what the star would add.
	func testShowsTheEndThatAKeyWouldWrite() {
		launch("\"learnTake\": \"star\", \"correct\": \"off\"")
		let field = open("try")
		let word = ["KeyT", "KeyT", "KeyC", "KeyC", "space"]
		for _ in 0..<3 { for id in word { key(id).tap() } }
		press("KeyT", "KeyT", "KeyC")
		let offer = app.buttons.matching(identifier: "tip").element(boundBy: 0)
		XCTAssertTrue(offer.waitForExistence(timeout: KeyboardUITests.patience), "nothing offered")
		XCTAssertEqual(offer.label, "bbjj")
		picture("gray-end")
		press("star")
		expect(field, "Bbjj bbjj bbjj bbjj")
	}

	func testWritesWithBigKeys() {
		launch(layout: "board-honeycomb")
		var field = open("try")
		press("k1")
		let sides = key("k0")
		sides.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
			.press(forDuration: 0, thenDragTo: sides.coordinate(withNormalizedOffset: CGVector(dx: 2.5, dy: 0.5)))
		expect(field, "Oé", "a touch, then a slide to the right")
		picture("board-honeycomb")
		launch(layout: "board-twelve")
		field = open("try")
		press("k0", "k6", "k6", "k3", "k6", "k10", "k7")
		expect(field, "Bonjour", "the words tell which letter of each key")
		picture("board-twelve")
	}

	/// Presses keys that make one letter, whose silence is the longest there is, and longer on a slow Mac (Silence.swift): one
	/// took four seconds for each key. A busy Mac may still take longer between two of them, which are then two letters. That
	/// try says nothing, and is made again.
	private func signal(_ keys: String..., opened: () -> XCUIElement) -> XCUIElement {
		for last in [false, false, true] {
			let field = opened()
			// Found before the first press: looking for a key is what takes long.
			let places = keys.map { id -> XCUICoordinate in
				let frame = key(id).frame
				return app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY))
			}
			let started = ProcessInfo.processInfo.systemUptime
			for place in places { place.tap() }
			let taken = ProcessInfo.processInfo.systemUptime - started
			if taken < KeyboardUITests.longestSilence || last {
				print("signals pressed in \(taken) s")
				return field
			}
		}
		preconditionFailure("the last try is given whatever it took")
	}

	/// The most the settings accept, in seconds, as the builds for the tests wait it.
	private static let longestSilence = 3.0 * slower

	func testWritesWithSignals() {
		var field = signal("k0", "k1") {
			launch("\"morsePause\": 3000", layout: "board-morse-two")
			return open("try")
		}
		picture("board-morse-two")
		press("space")
		expect(field, "A ", "a dot and a dash")
		field = signal("k0", "k1") {
			launch("\"braillePause\": 3000", layout: "board-braille")
			return open("try")
		}
		picture("board-braille")
		press("space")
		expect(field, "B ", "the points 1 and 2, one after the other")
		field = signal("k0", "k1", "space") {
			launch("\"braillePause\": 3000, \"brailleCode\": \"fr_contracted\"", layout: "board-braille")
			return open("try")
		}
		expect(field, "Bien ", "in contracted French the same points are a word")
	}

	func testDrawsTheOtherWays() {
		for layout in ["board-pen", "board-loops", "board-scan", "board-chords"] {
			launch(layout: layout)
			_ = open("try")
			picture(layout)
		}
	}

	func testForgetsAnOfferThatIsHeld() {
		_ = open("try")
		press("KeyT", "KeyE")
		let offer = app.buttons.matching(identifier: "tip").element(boundBy: 0)
		XCTAssertTrue(offer.waitForExistence(timeout: KeyboardUITests.patience), "nothing offered")
		let word = offer.label
		offer.press(forDuration: 1)
		let forget = app.buttons["tip-forget"]
		XCTAssertTrue(forget.waitForExistence(timeout: KeyboardUITests.patience), "\(word) was held")
		picture("forget")
		forget.tap()
		let same = app.buttons.matching(NSPredicate(format: "identifier == 'tip' AND label == %@", word)).firstMatch
		XCTAssertFalse(same.exists, "\(word) is gone")
	}

	func testGivesATurnedScreenItsOwnSizes() {
		launch("\"sizesApart\": true, \"height_flatOpen\": 34, \"text_flat\": 80, \"side_flatOpen\": 40")
		_ = open("try")
		XCUIDevice.shared.orientation = .landscapeLeft
		XCTAssertTrue(key("back").waitForExistence(timeout: KeyboardUITests.patience))
		picture("landscape-apart")
		XCUIDevice.shared.orientation = .portrait
	}

	/// The sizes of an open screen: an iPad stands for the inner screen of a foldable, and no other phone takes them.
	func testGivesAnOpenScreenItsOwnSizes() {
		func height(_ settings: String) -> CGFloat {
			launch(settings)
			_ = open("try")
			XCTAssertTrue(key("back").waitForExistence(timeout: KeyboardUITests.patience))
			return key("back").frame.height
		}
		let sizes = "\"height_openOpen\": 34, \"height_openWhole\": 34, \"height_openFold\": 34"
		let usual = height(sizes)
		let apart = height("\"openApart\": true, \(sizes)")
		picture("open-apart")
		if UIDevice.current.userInterfaceIdiom == .pad {
			XCTAssertLessThan(apart, usual - 5)
		} else {
			XCTAssertEqual(apart, usual, accuracy: 0.5)
		}
	}

	func testDrawsTheSettings() {
		picture("home")
		openSettings("look")
		XCTAssertTrue(app.navigationBars["Thème et touches"].waitForExistence(timeout: KeyboardUITests.patience))
		picture("look")
		app.buttons["preview"].tap()
		picture("preview")
		app.buttons["preview"].tap()
		// A name on two lines makes its tile longer: it is not to push the tile beside it down.
		let (dark, light) = (app.buttons["theme-contrast_dark"], app.buttons["theme-contrast_light"])
		reach(light)
		XCTAssertEqual(dark.frame.minY, light.frame.minY, accuracy: 0.5)
	}

	/// Keys narrowed and pushed to the right, for one thumb, then all sizes put back in one tap.
	func testNarrowsTheKeyboard() {
		let page = app.descendants(matching: .any).matching(identifier: "page-size").firstMatch
		reach(page)
		page.tap()
		let width = app.sliders["width"]
		XCTAssertTrue(width.waitForExistence(timeout: KeyboardUITests.patience))
		let whole = width.value as? String
		slide(width, to: 0.3)
		XCTAssertNotEqual(width.value as? String, whole)
		app.buttons["preview"].tap()
		picture("narrow")
		app.buttons["preview"].tap()
		let reset = app.buttons["slot:resetSize"]
		reach(reset)
		reset.tap()
		reach(width, isBelow: false)
		XCTAssertEqual(width.value as? String, whole)
	}

	/// Opens, types and opens the pages as a user does, for the figures the keyboard writes in its log (run-simulator.mjs).
	func testTypesForTheMeasures() {
		for ground in ["", "image"] {
			launch("\"back\": \"\(ground)\"")
			for _ in 0..<4 {
				_ = open("try")
				press("KeyT", "KeyE", "space", "KeyC", "KeyT", "space", "KeyE", "KeyC", "space", "back")
				app.buttons["bar-hide"].tap()
				XCTAssertTrue(key("back").waitForNonExistence(timeout: KeyboardUITests.patience), "the keyboard closes")
			}
			_ = open("try")
			for page in ["emoji", "clips"] {
				openPage(page)
				XCTAssertTrue(app.collectionViews[page == "emoji" ? "emojis" : page].waitForExistence(timeout: KeyboardUITests.patience))
				// The keyboard says what a page holds two seconds after it opened.
				sleep(3)
				openPage("page")
			}
			app.buttons["bar-hide"].tap()
			XCTAssertTrue(key("back").waitForNonExistence(timeout: KeyboardUITests.patience), "the keyboard closes")
		}
	}

	/// What the search finds opens its page on the row found.
	func testFindsASetting() {
		let search = app.searchFields.firstMatch
		open(search)
		// Found one letter after the other, as a finger writes it: the first ones find the most settings.
		for letter in "largeur" { search.typeText(String(letter)) }
		let found = app.descendants(matching: .any).matching(identifier: "found-width").firstMatch
		XCTAssertTrue(found.waitForExistence(timeout: KeyboardUITests.patience), "the width of the keyboard is found")
		picture("settings-search")
		found.tap()
		XCTAssertTrue(app.sliders["width"].waitForExistence(timeout: KeyboardUITests.patience))
	}

	/// The page of hotstrings finds an active one by a word of its text.
	func testFindsAHotstring() {
		openSettings("hotstrings")
		let search = app.searchFields.firstMatch
		XCTAssertTrue(search.waitForExistence(timeout: KeyboardUITests.patience))
		search.tap()
		waitForTheKeys()
		search.typeText("bonjour")
		XCTAssertTrue(app.staticTexts["bjr★"].firstMatch.waitForExistence(timeout: KeyboardUITests.patience), "the hotstring of the word is found")
		picture("hotstrings-search")
		search.typeText("zzz")
		XCTAssertTrue(app.staticTexts["bjr★"].firstMatch.waitForNonExistence(timeout: KeyboardUITests.patience), "no hotstring holds « bonjourzzz »")
	}

	/// Who wants nothing in the backups of iOS says so among them, and the keyboard follows: the run reads in its log what iOS
	/// was told, with and without (ios-backups.cjs).
	func testLeavesTheBackupsOfIOS() {
		_ = open("try")
		launch()
		openSettings("backup")
		let choice = app.switches["systemBackup"].firstMatch
		reach(choice)
		XCTAssertEqual(choice.value as? String, "1", "the backups have it at first")
		picture("system-backup")
		launch("\"systemBackup\": false")
		_ = open("try")
	}

	/// A profile says what it changes before it does, then the settings of before come back.
	func testTriesAProfile() {
		openSettings("backup")
		app.buttons["profile-large"].tap()
		XCTAssertTrue(app.buttons["replace"].waitForExistence(timeout: KeyboardUITests.patience))
		picture("profile")
		app.buttons["replace"].tap()
		let before = app.buttons["go-back"]
		XCTAssertTrue(before.waitForExistence(timeout: KeyboardUITests.patience))
		before.tap()
		let said = NSPredicate(format: "label == %@", "Réglages d’avant remis")
		XCTAssertTrue(app.staticTexts.matching(said).firstMatch.waitForExistence(timeout: KeyboardUITests.patience))
	}

	/// The signs over a key held, and the page that changes them.
	func testOffersTheSignsOfAKeyThatIsHeld() {
		let field = open("try")
		key("KeyT").press(forDuration: 1)
		XCTAssertFalse(text(field).isEmpty, "the first sign offered is written")
		app.swipeDown()
		openSettings("typing")
		let row = app.descendants(matching: .any).matching(identifier: "slot:held").firstMatch
		reach(row)
		row.tap()
		let held = app.descendants(matching: .any).matching(identifier: "held-KeyT").firstMatch
		reach(held)
		picture("held-keys")
		held.tap()
		XCTAssertTrue(app.buttons["held-save"].waitForExistence(timeout: KeyboardUITests.patience))
		picture("held-key")
	}

	func testSortsTheLayouts() {
		let layouts = app.descendants(matching: .any).matching(identifier: "layouts").firstMatch
		reach(layouts)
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

	func testChangesAKey() {
		let layouts = app.descendants(matching: .any).matching(identifier: "layouts").firstMatch
		reach(layouts)
		layouts.tap()
		let keys = app.descendants(matching: .any).matching(identifier: "layout-keys").firstMatch
		XCTAssertTrue(keys.waitForExistence(timeout: KeyboardUITests.patience))
		keys.tap()
		let row = app.descendants(matching: .any).matching(identifier: "change-KeyA").firstMatch
		reach(row)
		picture("keys")
		row.tap()
		XCTAssertTrue(app.buttons["key-save"].waitForExistence(timeout: KeyboardUITests.patience))
		picture("key")
	}

	func testChangesTheLayout() {
		let layouts = app.descendants(matching: .any).matching(identifier: "layouts").firstMatch
		let choose = {
			self.reach(layouts)
			layouts.tap()
		}
		choose()
		open(app.searchFields.firstMatch, again: choose)
		picture("search")
		XCTAssertTrue(app.buttons["layout-ergopti"].waitForExistence(timeout: KeyboardUITests.patience))
	}

	/// The page of the Lab opens over the settings: it changes the layout in use into one of the user's, and gives it back
	/// to the list, where it can be managed.
	func testMakesALayoutInTheLab() {
		let layouts = app.descendants(matching: .any).matching(identifier: "layouts").firstMatch
		reach(layouts)
		layouts.tap()
		app.buttons["layout-add"].tap()
		// Its engine starts with it, and a busy Mac takes a while.
		XCTAssertTrue(app.webViews.textViews.firstMatch.waitForExistence(timeout: KeyboardUITests.patience), "the page does not open")
		picture("lab-import")
		app.buttons["page-back"].tap()
		let change = app.buttons["layout-change"]
		XCTAssertTrue(change.waitForExistence(timeout: KeyboardUITests.patience))
		change.tap()
		let use = app.webViews.buttons.matching(NSPredicate(format: "label IN {'Utiliser', 'Use'}")).firstMatch
		XCTAssertTrue(use.waitForExistence(timeout: KeyboardUITests.patience), "the page shows no layout")
		picture("lab-edit")
		reach(use)
		use.tap()
		let own = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'own-layout-'")).firstMatch
		XCTAssertTrue(own.waitForExistence(timeout: KeyboardUITests.patience), "the layout is not in the list")
		own.tap()
		let remove = app.buttons["Supprimer"].firstMatch
		XCTAssertTrue(remove.waitForExistence(timeout: KeyboardUITests.patience))
		picture("lab-manage")
		remove.tap()
		app.alerts.buttons["Supprimer"].tap()
		XCTAssertTrue(own.waitForNonExistence(timeout: KeyboardUITests.patience), "the layout stays in the list")
	}
}
