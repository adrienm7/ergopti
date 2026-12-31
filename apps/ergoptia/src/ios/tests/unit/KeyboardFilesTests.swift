// apps/ergoptia/src/ios/tests/unit/KeyboardFilesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The files of the user as the app and the keyboard share them: what one writes the other reads, what is damaged is set
/// aside by the one that may write it, and what the user asked to forget is gone.
final class KeyboardFilesTests: XCTestCase {
	/// What was said of the files, from any thread.
	private final class Log: @unchecked Sendable { var lines: [String] = [] }
	/// What each program was asked of the backups, and the choice it noted.
	private final class Backups: @unchecked Sendable {
		var noted: Bool?
		var taken: [String] = []
	}

	private var folder: URL!
	private let log = Log()
	private let backups = Backups()
	private let own = "own-a-moi"

	private var app: KeyboardFiles { files("app", isKeyboard: false) }
	private var keyboard: KeyboardFiles { files("keyboard", isKeyboard: true) }
	private var settings: Settings { get throws { try Fixtures.settings() } }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		for name in ["shared", "app", "keyboard"] {
			try FileManager.default.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
		}
	}

	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func files(_ name: String, isKeyboard: Bool) -> KeyboardFiles {
		KeyboardFiles(
			carried: Carried(folder: Fixtures.resources), shared: folder.appendingPathComponent("shared"), own: folder.appendingPathComponent(name),
			isKeyboard: isKeyboard, backups: phone
		) { [log] what, why in log.lines.append(why == nil ? what : "\(what): why") }
	}

	private var phone: SystemBackup.Phone {
		.init(
			noted: { [backups] in backups.noted }, note: { [backups] in backups.noted = $0 },
			take: { [backups] in backups.taken.append("\($0) \($1.lastPathComponent) \($2)") })
	}

	private func damage(_ path: String) throws { try Data("{".utf8).write(to: folder.appendingPathComponent(path)) }

	private func names(_ path: String) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent(path).path).sorted() }

	/// Makes a file as old as asked.
	private func write(_ path: String, at date: Date) throws {
		try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: folder.appendingPathComponent(path).path)
	}

	private var catalog: SettingsCatalog { get throws { try app.carried.catalog() } }

	/// A layout of the library under the name of an imported one.
	private func importOne() throws { try app.save(layouts: [own: app.carried.data("layouts/\(Settings.usualLayout).json")]) }

	// ======= Settings =======

	/// The app sees to the folder it shares, which the keyboard may only read; the private copies never leave the phone.
	func testTheBackupsTakeWhatTheUserWantsThere() throws {
		try app.save(settings)
		XCTAssertEqual(backups.taken, ["own app true", "apart apart false", "group shared true"])
		XCTAssertEqual(backups.noted, true)
		backups.taken = []
		var none = try settings
		none[SystemBackup.row] = .flag(false)
		keyboard.followBackups(none)
		XCTAssertEqual(backups.taken, ["own keyboard false", "apart apart false"])
		XCTAssertEqual(backups.noted, false)
		XCTAssertTrue(try keyboard.settings(catalog).flag(SystemBackup.row), "what is saved goes before what was noted")
	}

	func testWithoutASharedFolderTheAppAsksForItsOwnOnce() throws {
		let own = folder.appendingPathComponent("app")
		KeyboardFiles(carried: app.carried, shared: own, own: own, isKeyboard: false, backups: phone) { _, _ in }.followBackups(try settings)
		XCTAssertEqual(backups.taken, ["own app true", "apart apart false"])
	}

	/// On a new phone nothing else came back.
	func testTheChoiceNotedIsFoundAgainWithoutSettings() throws {
		backups.noted = false
		XCTAssertFalse(try app.settings(catalog).flag(SystemBackup.row))
	}

	func testTheKeyboardReadsWhatTheAppWrote() throws {
		XCTAssertNil(keyboard.settingsDate)
		XCTAssertEqual(try keyboard.settings(catalog), try settings, "the first ones")
		var changed = try settings
		changed["lettersBack"] = .flag(!changed.flag("lettersBack"))
		try app.save(changed)
		XCTAssertEqual(try keyboard.settings(catalog), changed)
		XCTAssertNotNil(keyboard.settingsDate)
		XCTAssertNil(try app.previous(catalog))
		try app.save(previous: changed)
		XCTAssertEqual(try app.previous(catalog), changed)
		XCTAssertTrue(log.lines.isEmpty)
	}

	func testOnlyTheAppSetsDamagedSettingsAside() throws {
		try damage("shared/settings.json")
		XCTAssertEqual(try keyboard.settings(catalog), try settings)
		XCTAssertFalse(keyboard.hasDamagedSettings, "the keyboard may only read them")
		XCTAssertEqual(try names("shared"), ["settings.json"])
		XCTAssertEqual(try app.settings(catalog), try settings)
		XCTAssertTrue(app.hasDamagedSettings)
		XCTAssertEqual(try names("shared"), ["settings.json.damaged"])
		XCTAssertEqual(
			log.lines, ["settings.json cannot be read, now where it was: why", "settings.json cannot be read, now settings.json.damaged: why"])
	}

	func testThePictureIsKeptThenRemoved() throws {
		XCTAssertNil(keyboard.pictureDate)
		try app.save(picture: Data([1, 2]))
		XCTAssertEqual(try Data(contentsOf: keyboard.pictureFile), Data([1, 2]))
		XCTAssertNotNil(keyboard.pictureDate)
		try app.save(picture: nil)
		XCTAssertFalse(FileManager.default.fileExists(atPath: keyboard.pictureFile.path))
		XCTAssertNoThrow(try app.save(picture: nil), "there is none any more")
	}

	func testWhatIsChosenOverTheKeysStays() throws {
		var (now, choices) = (try settings, keyboard.choices())
		let usual = now.flag("lettersBack")
		now.choose(.flag(!usual), for: "lettersBack", in: &choices)
		try keyboard.save(choices)
		var again = try settings
		again.follow(keyboard.choices())
		XCTAssertEqual(again.flag("lettersBack"), !usual)
	}

	// ======= Layouts =======

	func testAnImportedLayoutIsListedReadAndRemoved() throws {
		let library = try app.layouts()
		XCTAssertTrue(library.contains { $0.id == Settings.usualLayout })
		XCTAssertTrue(try app.importedLayouts().isEmpty)
		try importOne()
		try Data().write(to: folder.appendingPathComponent("shared/layouts/notes.txt"))
		XCTAssertEqual(try app.importedLayouts().keys.sorted(), [own])
		let last = try XCTUnwrap(try app.layouts().last)
		XCTAssertEqual(try app.layouts().count, library.count + 1)
		XCTAssertEqual([last.id, last.language, last.source], [own, "fr", "Importée"])
		var chosen = try settings
		chosen.layout = own
		XCTAssertEqual(try keyboard.typed(chosen).id, own)
		try app.remove(layout: own)
		XCTAssertEqual(try app.layouts().count, library.count)
	}

	/// Nobody is left without a keyboard because a file is gone or damaged.
	func testTheUsualLayoutStandsInForOneThatCannotBeRead() throws {
		XCTAssertEqual(try keyboard.layout(own).id, Settings.usualLayout)
		XCTAssertEqual(log.lines, ["the imported layout cannot be read, the usual one stands in for it"])
		try importOne()
		try damage("shared/layouts/\(own).json")
		XCTAssertEqual(try keyboard.layout(own).id, Settings.usualLayout)
		XCTAssertEqual(try names("shared/layouts"), ["\(own).json"], "the keyboard may only read it")
		XCTAssertFalse(try app.layouts().contains { $0.id == own })
		XCTAssertEqual(try names("shared/layouts"), ["\(own).json.damaged"])
		var chosen = try settings
		chosen.layout = "gone"
		log.lines = []
		XCTAssertEqual(try keyboard.typed(chosen).id, Settings.usualLayout)
		XCTAssertEqual(log.lines, ["the layout gone cannot be read: why"])
	}

	func testTheKeysTheUserChangedAreInTheLayout() throws {
		XCTAssertEqual(try keyboard.layout(Settings.usualLayout, settings).id, Settings.usualLayout)
		XCTAssertFalse(KeyboardFiles.isOwn(Settings.usualLayout))
		XCTAssertTrue(KeyboardFiles.isOwn(own))
	}

	// ======= Words and addresses =======

	private func learned(_ change: (inout Settings) -> Void = { _ in }) throws -> [String] {
		var now = try settings
		change(&now)
		return try keyboard.words(now, phone: ["fr-FR"]).known.words.map(\.word).sorted()
	}

	func testTheKeyboardDoesWhatWasAskedOfItsWords() throws {
		let words = try keyboard.words(settings, phone: ["fr-FR"])
		for text in ["zorblax", "zorblax", "ergoptix"] { words.learn(text) }
		try keyboard.save(learned: words.learned)
		XCTAssertEqual(try learned(), ["ergoptix", "zorblax"])
		XCTAssertNil(keyboard.wishesDate)
		try app.save(["zorblax": Wish(.forgotten, date: Date() + 60), "zoé@exemple.fr": Wish(.forgotten, date: Date() + 60)])
		XCTAssertNotNil(keyboard.wishesDate)
		XCTAssertEqual(try learned(), ["ergoptix"])
		try app.save(["zorblax": Wish(.forgotten, date: Date() - 60)])
		XCTAssertEqual(try learned(), ["ergoptix", "zorblax"], "typed again since")
		XCTAssertEqual(try learned { $0.forgotten = Date() - 60 }, ["ergoptix", "zorblax"], "written since")
		XCTAssertEqual(try learned { $0.forgotten = Date() + 60 }, [])
		XCTAssertEqual(try names("keyboard"), [], "the file is gone too")
	}

	func testDamagedWordsAreToldAndForgottenWithTheOthers() throws {
		try Data("x\t".utf8).write(to: folder.appendingPathComponent("keyboard/learned.tsv"))
		XCTAssertFalse(keyboard.hasDamagedWords)
		XCTAssertEqual(try learned(), [])
		XCTAssertTrue(keyboard.hasDamagedWords)
		XCTAssertEqual(try learned { $0.forgotten = Date() + 60 }, [])
		XCTAssertFalse(keyboard.hasDamagedWords)
	}

	/// A folder that takes no change: the keyboard goes on, and the reason is told.
	func testWhatCannotBeForgottenIsTold() throws {
		try XCTSkipIf(getuid() == 0, "root writes anywhere")
		let place = folder.appendingPathComponent("keyboard")
		try keyboard.save(learned: "9\t1\tzorblax\n")
		try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: place.path)
		defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: place.path) }
		keyboard.forget(place.appendingPathComponent("learned.tsv"), asked: Date() + 60)
		XCTAssertEqual(log.lines, ["learned.tsv is not forgotten: why"])
	}

	func testAddressesAreForgottenOneByOneOrAllAtOnce() throws {
		var addresses = try keyboard.addresses(settings)
		for address in ["zoé@exemple.fr", "a@b.fr"] { addresses.learn(address) }
		try keyboard.save(addresses)
		XCTAssertEqual(try keyboard.addresses(settings).all, ["a@b.fr", "zoé@exemple.fr"])
		try app.save(["a@b.fr": Wish(.forgotten, date: Date() + 60), "zorblax": Wish(.forgotten, date: Date() + 60)])
		XCTAssertEqual(try keyboard.addresses(settings).all, ["zoé@exemple.fr"])
		var now = try settings
		now.forgottenAddresses = Date() + 60
		XCTAssertEqual(try keyboard.addresses(now).all, [])
	}

	func testTheAppIsToldWhatTheKeyboardKnows() throws {
		XCTAssertNil(app.known())
		let word = LearnedWord(word: "zorblax", times: 2, last: 1, day: nil, isKept: false)
		try keyboard.save(LearnedBook.Known(words: [word], banned: ["vieux"], addresses: ["a@b.fr"], isDamaged: true))
		let date = Date(timeIntervalSince1970: 5000)
		try write("shared/known.json", at: date)
		let told = try XCTUnwrap(app.known())
		XCTAssertEqual(told.date, date)
		XCTAssertEqual(told.known.words, [word])
		XCTAssertEqual([told.known.banned, told.known.addresses], [["vieux"], ["a@b.fr"]])
		XCTAssertEqual(told.known.isDamaged, true)
		try damage("shared/known.json")
		XCTAssertNil(app.known())
		XCTAssertEqual(try names("shared"), ["known.json"], "the keyboard writes it again")
		XCTAssertNil(try app.learnedRules().refusal("zorblax"))
	}

	// ======= Fingers =======

	func testWhereTheFingersFallIsKeptUntilForgotten() throws {
		XCTAssertNil(try keyboard.touches(settings))
		let places = Data(#"{"a":{"touches":1,"keys":{}}}"#.utf8)
		try keyboard.save(touches: places)
		XCTAssertEqual(try keyboard.touches(settings), places)
		try keyboard.save(touches: Data(#"{"a":{"touches":-1,"keys":{}}}"#.utf8))
		XCTAssertNil(try keyboard.touches(settings), "no such count")
		XCTAssertEqual(try names("keyboard"), ["touches.json.damaged"])
		try keyboard.save(touches: places)
		var now = try settings
		now.forgottenTouches = Date() + 60
		XCTAssertNil(keyboard.touches(now))
		XCTAssertEqual(try names("keyboard"), [])
	}

	func testTheThumbsAreForgottenWithTheWords() throws {
		func saved(_ thumbs: Thumbs) throws -> Data { try JSONEncoder().encode(thumbs) }
		var thumbs = try keyboard.thumbs(settings)
		let none = try saved(thumbs)
		thumbs[true] = Turns("e t")
		let some = try saved(thumbs)
		XCTAssertNotEqual(some, none)
		try keyboard.save(thumbs)
		XCTAssertEqual(try saved(keyboard.thumbs(settings)), some)
		var now = try settings
		now.forgotten = Date() + 60
		XCTAssertEqual(try saved(keyboard.thumbs(now)), none)
	}

	// ======= Statistics =======

	func testTheAppGetsTheStatisticsOnlyWithFullAccess() throws {
		XCTAssertNil(app.sharedStatistics())
		var counted = try keyboard.statistics(settings)
		XCTAssertEqual(counted.days.count, 0)
		counted.days["2026-12-29"] = Statistics.Day()
		try keyboard.save(counted, isShared: false)
		XCTAssertNil(app.sharedStatistics())
		XCTAssertEqual(try keyboard.statistics(settings).days.keys.sorted(), ["2026-12-29"])
		try keyboard.save(counted, isShared: true)
		let date = Date(timeIntervalSince1970: 5000)
		try write("shared/statistics.json", at: date)
		let told = try XCTUnwrap(app.sharedStatistics())
		XCTAssertEqual(told.date, date)
		XCTAssertEqual(told.statistics.days.keys.sorted(), ["2026-12-29"])
		try app.forgetSharedStatistics()
		XCTAssertNil(app.sharedStatistics())
		XCTAssertNoThrow(try app.forgetSharedStatistics(), "there are none any more")
		var now = try settings
		now.forgottenStatistics = Date() + 60
		XCTAssertEqual(keyboard.statistics(now).days.count, 0)
	}

	// ======= Pages =======

	func testWhatThePagesRememberIsKept() throws {
		XCTAssertEqual(keyboard.emojiTones(), [:])
		XCTAssertEqual(keyboard.emojiUses(), [:])
		XCTAssertEqual(keyboard.heldUses(), HeldUses())
		var uses = HeldUses()
		uses.use("é")
		try keyboard.save(emojiTones: ["👍": "👍🏽"])
		try keyboard.save(emojiUses: ["👍": 2.5])
		try keyboard.save(uses)
		XCTAssertEqual(keyboard.emojiTones(), ["👍": "👍🏽"])
		XCTAssertEqual(keyboard.emojiUses(), ["👍": 2.5])
		XCTAssertEqual(keyboard.heldUses(), uses)
	}

	func testTheCarriedPagesAreRead() throws {
		let (texts, carried) = (try app.carried.emojiTexts(), app.carried)
		XCTAssertFalse(texts.usual.isEmpty)
		XCTAssertTrue(try keyboard.emojis().groups.allSatisfy { texts.titles[$0.name] != nil })
		XCTAssertNotNil(try carried.scores().value(Settings.usualLayout, .total, in: "fr"))
		XCTAssertFalse(try carried.statisticsRules().periods.isEmpty)
	}
}
