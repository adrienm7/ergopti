// apps/ergoptia/src/ios/tests/unit/InUseTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The keyboards of the user in the settings, over the keys and in a backup.
final class InUseTests: XCTestCase {
	private func usual() throws -> Settings { try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))) }

	/// AZERTY in French and German, then QWERTY in English.
	private func two() throws -> Settings {
		var settings = try usual()
		settings.layout = "azerty"
		settings["word_en"] = .flag(false)
		var all = settings.keyboards
		all.change(try XCTUnwrap(changed(all.all[0], ["fr", "de"])))
		all.add(layout: "qwerty", languages: ["en"], settings.keyboardRules)
		settings.keep(all, now: "k1")
		return settings
	}

	private func changed(_ one: OwnKeyboards.Keyboard, _ languages: [String]) -> OwnKeyboards.Keyboard {
		var one = one
		one.languages = languages
		return one
	}

	private func again(_ settings: Settings) throws -> Settings {
		try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)), json: settings.encoded())
	}

	// ======= In the settings =======

	func testOneKeyboardIsTheSettingsOfBefore() throws {
		var settings = try usual()
		settings.layout = "bepo"
		settings["word_en"] = .flag(false)
		XCTAssertFalse(settings.hasKeyboards)
		XCTAssertEqual(settings.keyboard, .init(id: "k1", layout: "bepo", languages: ["fr"]))
		let before = try settings.encoded()
		settings.keep(settings.keyboards, now: "k1")
		XCTAssertFalse(settings.hasKeyboards)
		XCTAssertNil(settings.saved.keyboards)
		XCTAssertEqual(try again(settings).keyboard.languages, ["fr"])
		XCTAssertFalse(before.isEmpty)
	}

	func testTheListTellsTheLayoutAndTheLanguages() throws {
		var settings = try two()
		XCTAssertEqual(settings.layout, "azerty")
		XCTAssertEqual([settings.flag("word_fr"), settings.flag("word_en")], [true, false])
		settings.keep(settings.keyboards, now: "k2")
		XCTAssertEqual(settings.layout, "qwerty")
		XCTAssertEqual([settings.flag("word_fr"), settings.flag("word_en")], [false, true])
		XCTAssertEqual(settings.recentLayouts.first, "qwerty")
		let read = try again(settings)
		XCTAssertEqual(read, settings)
		XCTAssertEqual(read.keyboard.id, "k2")
		XCTAssertEqual(read.keyboards.all.map(\.languages), [["fr", "de"], ["en"]])
	}

	func testBackToOneKeyboardKeepsItsLayoutAndItsLanguages() throws {
		var settings = try two()
		var all = settings.keyboards
		let now = all.remove("k1", now: "k1")
		settings.keep(all, now: now)
		XCTAssertFalse(settings.hasKeyboards)
		XCTAssertEqual(settings.layout, "qwerty")
		XCTAssertEqual([settings.flag("word_fr"), settings.flag("word_en")], [false, true])
	}

	/// German has no words here: only the list can say that it is typed.
	func testOneKeyboardOfALanguageWithoutWordsKeepsItsList() throws {
		var settings = try two()
		var all = settings.keyboards
		settings.keep({ _ = all.remove("k2", now: "k1"); return all }(), now: "k1")
		XCTAssertTrue(settings.hasKeyboards)
		XCTAssertEqual(settings.keyboard.languages, ["fr", "de"])
	}

	func testAnotherLayoutGoesToTheKeyboardInUse() throws {
		var settings = try two()
		settings.layout = "bepo"
		XCTAssertEqual(settings.keyboards.all.map(\.layout), ["bepo", "qwerty"])
		XCTAssertEqual(settings.keyboard.languages, ["fr", "de"])
	}

	func testADamagedListLeavesTheLayoutInUse() throws {
		var settings = try two()
		settings.saved.keyboards = "[{\"id\":\"k1\"}]"
		let read = try again(settings)
		XCTAssertFalse(read.hasKeyboards)
		XCTAssertEqual(read.layout, "azerty")
	}

	func testOnlyAListHidesTheLanguagesOfBefore() throws {
		let catalog = try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))
		let rows = catalog.pages.flatMap(\.rows)
		let (french, told) = (try XCTUnwrap(rows.first { $0.id == "word_fr" }), try XCTUnwrap(rows.first { $0.id == "keyboardTold" }))
		XCTAssertEqual([try usual().shows(french), try usual().shows(told)], [true, false])
		XCTAssertEqual([try two().shows(french), try two().shows(told)], [false, true])
	}

	func testWithoutAListNoKeyboardIsTaken() throws {
		var settings = try usual()
		settings.take(keyboard: "k2")
		XCTAssertFalse(settings.hasKeyboards)
		XCTAssertTrue(settings.keyboardActions.isEmpty)
		XCTAssertFalse(Settings.goesToKeyboard(.flag(true)))
	}

	func testResetForgetsTheList() throws {
		var settings = try two()
		settings.reset()
		XCTAssertFalse(settings.hasKeyboards)
		XCTAssertEqual(settings.layout, Settings.usualLayout)
		XCTAssertNil(try again(settings).saved.keyboards)
	}

	// ======= Over the keys =======

	func testWhatIsChosenOverTheKeysLastsUntilTheAppChangesIt() throws {
		var (app, choices) = (try two(), Settings.Choices())
		var keys = app
		keys.choose(.text("k2"), for: "keyboard", in: &choices)
		XCTAssertEqual(keys.layout, "qwerty")
		keys.choose(.text("bepo"), for: "layout", in: &choices)
		XCTAssertEqual(keys.keyboards.all.map(\.layout), ["azerty", "bepo"])
		func opened() -> Settings {
			var settings = app
			settings.follow(choices)
			return settings
		}
		XCTAssertEqual([opened().keyboard.id, opened().layout], ["k2", "bepo"])
		// The app names a keyboard: the one in use over the keys stays in use.
		var all = app.keyboards
		var one = all.all[0]
		one.name = "Maison"
		all.change(one)
		app.keep(all, now: "k1")
		XCTAssertEqual([opened().keyboard.id, opened().layout], ["k2", "qwerty"])
		app.keep(app.keyboards, now: "k2")
		app.keep(app.keyboards, now: "k1")
		XCTAssertEqual(opened().keyboard.name, "Maison")
	}

	func testAKeyboardThatIsGoneIsNotFollowed() throws {
		var (app, choices) = (try two(), Settings.Choices())
		var keys = app
		keys.choose(.text("k2"), for: "keyboard", in: &choices)
		var all = app.keyboards
		app.keep({ _ = all.remove("k2", now: "k1"); return all }(), now: "k1")
		app.follow(choices)
		XCTAssertEqual(app.keyboard.id, "k1")
		app.reset()
		app.follow(choices)
		XCTAssertFalse(app.hasKeyboards)
	}

	// ======= Actions =======

	func testAnActionMayGoToOneKeyboard() throws {
		var settings = try two()
		XCTAssertEqual(settings.keyboardActions.map(\.value), [.text("keyboard=k1"), .text("keyboard=k2")])
		settings["gesture_2_up"] = settings.keyboardActions[1].value
		XCTAssertEqual(try again(settings).text("gesture_2_up"), "keyboard=k2")
		XCTAssertFalse(settings.accepts(.text("keyboard="), for: "gesture_2_up"))
		XCTAssertFalse(settings.accepts(.text("keyboard=k2"), for: "themeNight"))
	}

	func testTheActionsAskTheScreen() throws {
		let (one, several) = (try model(usual()), try model(two()))
		XCTAssertEqual(several.act("nextkeyboard", time: 0), .ownKeyboard(1))
		XCTAssertEqual(several.act("prevkeyboard", time: 0), .ownKeyboard(-1))
		XCTAssertEqual(several.act("keyboard=k2", time: 0), .givenKeyboard("k2"))
		XCTAssertEqual(several.press(Key(kind: .nextOwn), time: 0), .ownKeyboard(1))
		XCTAssertNil(several.act("keyboards", time: 0))
		XCTAssertEqual(several.page, .keyboards)
		several.listKeyboards()
		XCTAssertEqual(several.page, .letters)
		// With one keyboard, there are only layouts to choose from.
		one.listKeyboards()
		XCTAssertEqual(one.page, .layouts)
	}

	func testTheKeyboardIsToldToWhoHasSeveral() throws {
		XCTAssertNil(try model(usual()).title)
		XCTAssertNil(try model(usual()).said)
		let several = try model(two())
		XCTAssertEqual(several.title?.whole, "\(several.typist.layout.name) · FR DE")
		XCTAssertEqual(several.title?.short, several.typist.layout.name)
		XCTAssertEqual(several.said, "\(several.typist.layout.name), \(LayoutList.name(ofLanguage: "fr")), \(LayoutList.name(ofLanguage: "de"))")
	}

	private let field = Field()

	private func model(_ settings: Settings) throws -> KeyboardModel { try Fixtures.model(field, nil) { $0 = settings } }

	func testAnotherKeyboardWritesInItsLanguages() throws {
		let settings = try two()
		let keys = try Fixtures.model(field, Fixtures.words(offered: ["fr"])) { $0 = settings }
		keys.start(.text)
		for letter in "etait" { keys.typist.type(String(letter)) }
		var choices = Settings.Choices()
		keys.choose(.text("k2"), for: "keyboard", in: &choices)
		keys.use(try Fixtures.layout("qwerty"), try Fixtures.words(offered: ["en"]), try Fixtures.hotstrings(["english_magickey"]))
		XCTAssertEqual(field.before, "etait", "a word begun stays as it is")
		XCTAssertEqual(keys.title?.whole, "\(keys.typist.layout.name) · EN")
		keys.typist.type(" ")
		for letter in "teh" { keys.typist.type(String(letter)) }
		keys.typist.type(" ")
		XCTAssertTrue(field.before.hasSuffix("the "), field.before)
	}

	/// Long-press accents, hotstrings and the emojis a word names are those of the keyboard in use.
	func testWhatIsWrittenFollowsTheKeyboard() throws {
		XCTAssertEqual(try usual().letterAccents, try usual().everyoneAccents)
		XCTAssertNil(try usual().emojiNames)
		XCTAssertEqual(try usual().spoken, [])
		var settings = try two()
		XCTAssertEqual(settings.letterAccents.first, "aàâæäáãå")
		XCTAssertEqual(settings.emojiNames, [0, 2])
		func used() throws -> [String] { try Fixtures.families().filter(settings.isUsed).map(\.id) }
		XCTAssertTrue(try used().contains("french_magickey"))
		settings.take(keyboard: "k2")
		XCTAssertFalse(try used().contains("french_magickey"))
		XCTAssertTrue(try used().contains("magic_key"))
		XCTAssertEqual(settings.emojiNames, [1])
		XCTAssertEqual(settings.spoken, ["en"])
		var one = settings.keyboard
		one.languages = ["de"]
		settings.keep({ var all = settings.keyboards; all.change(one); return all }(), now: "k2")
		XCTAssertEqual(settings.letterAccents.first, "aäàâæáãå")
	}

	// ======= Above the space bar =======

	func testAFingerChoosesAboveTheSpaceBar() throws {
		var settings = try two()
		XCTAssertNil(AboveSpace(try usual(), middle: 200, key: 50))
		var above = try XCTUnwrap(AboveSpace(settings, middle: 200, key: 50))
		XCTAssertEqual(above.above.shown.map(\.id), ["k2", "k1"])
		XCTAssertEqual(above.count, 2)
		XCTAssertEqual(above.row(0).bottom, 170, accuracy: 0.001)
		XCTAssertEqual(above.row(1).bottom, above.row(0).top, accuracy: 0.001)
		XCTAssertFalse(above.move(to: 195))
		XCTAssertFalse(above.hasLeft)
		XCTAssertTrue(above.move(to: 160))
		XCTAssertEqual(above.chosen?.id, "k2")
		XCTAssertFalse(above.move(to: 150))
		XCTAssertTrue(above.move(to: 0))
		XCTAssertEqual(above.chosen?.id, "k1")
		// Back on the space bar, the finger changed its mind.
		XCTAssertTrue(above.move(to: 200))
		XCTAssertNil(above.chosen)
		XCTAssertTrue(above.hasLeft)
		// On a low keyboard, the last row leads to all of them.
		var all = settings.keyboards
		for _ in 0..<3 { all.copy("k1", settings.keyboardRules) }
		settings.keep(all, now: "k1")
		above = try XCTUnwrap(AboveSpace(settings, middle: 170, key: 50))
		XCTAssertEqual(above.count, 3)
		_ = above.move(to: 0)
		XCTAssertNil(above.chosen)
		XCTAssertEqual(above.place, 2)
	}

	// ======= Backup =======

	func testABackupKeepsTheKeyboards() throws {
		var settings = try two()
		settings.keep(settings.keyboards, now: "k2")
		let file = try Backup.write(settings, layouts: [:])
		let read = try Backup(file, usual: usual()) { _ in true }.settings
		XCTAssertEqual(read.keyboards, settings.keyboards)
		XCTAssertEqual(read.keyboard.id, "k2")
		XCTAssertEqual(read.layout, "qwerty")
		XCTAssertThrowsError(try Backup(file, usual: usual()) { $0 != "azerty" })
		// A file that does not say which one is in use gives the first.
		var object = try XCTUnwrap(JSONSerialization.jsonObject(with: file) as? [String: Any])
		for (name, value) in object {
			guard var values = value as? [String: Any], values["keyboard"] != nil else { continue }
			values["keyboard"] = nil
			object[name] = values
		}
		object["keyboard"] = nil
		let unsaid = try Backup(JSONSerialization.data(withJSONObject: object), usual: usual()) { _ in true }.settings
		XCTAssertEqual(unsaid.keyboard.id, "k1")
		let damaged = String(decoding: file, as: UTF8.self).replacingOccurrences(of: "\\\"k2\\\"", with: "\\\"k1\\\"")
		XCTAssertThrowsError(try Backup(Data(damaged.utf8), usual: usual()) { _ in true })
	}
}
