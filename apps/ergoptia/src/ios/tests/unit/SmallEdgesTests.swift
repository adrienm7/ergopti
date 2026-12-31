// apps/ergoptia/src/ios/tests/unit/SmallEdgesTests.swift

import Foundation
import XCTest

@testable import ErgoptiDictionary
@testable import KeyboardCore

/// The small rules of the core at their limits: a setting that is damaged, a key alone in its row, a slide that never began,
/// colors that nothing reads on, a word the phone cannot count.
final class SmallEdgesTests: XCTestCase {
	private func catalog() throws -> SettingsCatalog { try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)) }

	// ======= Settings and files =======

	func testLongPressesThatCannotBeReadRefuseTheWholeFile() throws {
		func read(_ held: String) throws -> Settings {
			let texts = try String(decoding: JSONSerialization.data(withJSONObject: ["long_ergopti": held]), as: UTF8.self)
			let file = #"{"format":1,"booleans":{},"numbers":{},"layouts":{},"texts":\#(texts)}"#
			return try Backup(Data(file.utf8), usual: Fixtures.settings()) { $0 == "ergopti" }.settings
		}
		XCTAssertThrowsError(try read("{broken")) { XCTAssertEqual("\($0)", "appuis longs illisibles : long_ergopti") }
		XCTAssertEqual(try read(#"{"KeyA":"é è"}"#).held("ergopti"), ["KeyA": "é è"])
	}

	func testTheLongPressesOfEachLayoutAreApart() throws {
		var settings = try Fixtures.settings()
		settings.hold("KeyA", of: "ergopti", "é  è é")
		settings.hold("KeyB", of: "bepo", "ß")
		XCTAssertEqual(settings.held("ergopti"), ["KeyA": "é è"], "each sign once")
		settings.hold("KeyB", of: "bepo", nil)
		XCTAssertEqual(settings.held("bepo"), [:])
		XCTAssertEqual(settings.held("ergopti"), ["KeyA": "é è"], "the other layout keeps its own")
		settings.forgetHeld(of: "ergopti")
		XCTAssertEqual(settings.held("ergopti"), [:])
	}

	/// The value in force is listed, even when the page offers it elsewhere.
	func testAChoiceMadeElsewhereIsListed() throws {
		let row = try XCTUnwrap(catalog().pages.flatMap(\.rows).first { $0.id == "theme" })
		XCTAssertEqual(row.choices(with: .text("petrol")).count, row.choices.count)
		let more = row.choices(with: .text("paper"))
		XCTAssertEqual(more.count, row.choices.count + 1)
		XCTAssertEqual(more.last?.value, .text("paper"))
		XCTAssertEqual(more.last?.name, "Papier")
	}

	/// The keys changed of one layout, then of another: each is one change.
	func testTheChangedKeysAreCounted() throws {
		let catalog = try catalog()
		var before = try Settings(catalog)
		before.change("KeyA", of: "ergopti", to: ["a"])
		before.change("KeyB", of: "ergopti", to: ["b"])
		var after = before
		after.change("KeyA", of: "ergopti", to: ["é"])
		after.hold("KeyA", of: "bepo", "à")
		let changes = before.changes(to: after, catalog)
		XCTAssertEqual(changes.filter { $0.hasSuffix(" : 1 changement") }.count, 2, "\(changes)")
	}

	/// One letter changed, missing or added is forgiven; two are not.
	func testAMistakeInASearchIsForgiven() throws {
		let line = SettingsFinder.Line(id: "x", page: "p", title: "Page", name: "Zorblaxes utiles")
		let finder = SettingsFinder(try catalog(), others: [line])
		for asked in ["zorblax", "zorblix", "zorbax", "zorbllax", "zorbalx", "zorblax utilles", "zorblix utile"] {
			XCTAssertEqual(finder.find(asked).map(\.id), ["x"], asked)
		}
		for asked in ["zurblix", "zorblax inutile"] { XCTAssertEqual(finder.find(asked).map(\.id), [], asked) }
	}

	func testAGroupNamedWithoutItsPrefix() {
		XCTAssertEqual(SharedGroup.names(declared: "org.keys", others: ["group.org.keys.AB12", "group.other"]), ["org.keys", "group.org.keys.AB12"])
	}

	/// The keys stand under the hand that types, and the big keys turn with it.
	func testTheHandThatTypes() throws {
		var settings = try Fixtures.settings()
		settings["widthFold"] = .number(80)
		let row = try XCTUnwrap(catalog().pages.flatMap(\.rows).first { $0.id == "hand" })
		let values = try XCTUnwrap(row.values)
		let lefts = values.filter {
			settings["handFold"] = $0
			let sizes = Sizes(settings, .narrow, isLying: false)
			let keys = sizes.keys(in: 300, isPad: false)
			XCTAssertLessThan(keys.width, 300)
			XCTAssertEqual(sizes.isLeft, keys.left < (300 - keys.width) / 2 - 1, "\($0): \(keys)")
			return sizes.isLeft
		}
		XCTAssertEqual(lefts.count, 1)
		XCTAssertGreaterThan(values.count, 1)
	}

	// ======= Keys =======

	/// The empty place before Backspace parts it from the key at its left: at the edge there is none.
	func testBackspaceAtTheEdgeKeepsItsWidth() throws {
		func back(_ row: String) throws -> (with: Key, without: Key) {
			func key(_ gap: Int) throws -> Key {
				let model = try Fixtures.model(Field(), nil) {
					$0["row"] = .text(row)
					$0["backGap"] = .number(gap)
				}
				model.start(.text)
				return try XCTUnwrap(model.board.keys.last { $0.kind == .back })
			}
			return (try key(30), try key(0))
		}
		let edge = try back("even,back,space,enter")
		XCTAssertEqual(edge.with.x, 0)
		XCTAssertEqual(edge.with.width, edge.without.width)
		let inner = try back("even,space,back,enter")
		XCTAssertLessThan(inner.with.width, inner.without.width)
		XCTAssertGreaterThan(inner.with.x, inner.without.x)
	}

	/// A field of addresses gives keys to a Space that has room for them, and leaves a narrow one whole.
	func testANarrowSpaceIsLeftWhole() throws {
		func texts(_ row: String) throws -> Int {
			let model = try Fixtures.model(Field(), nil) { $0["row"] = .text(row) }
			model.start(.address)
			XCTAssertTrue(model.board.keys.contains { $0.kind == .space })
			return model.board.keys.filter { $0.text == "/" || $0.text == FieldKeys.end }.count
		}
		XCTAssertEqual(try texts("shift,space:4,enter"), 2)
		XCTAssertEqual(try texts("shift:4,space:1,enter:4"), 0)
	}

	/// A capital letter has capital accents, and a small one small accents.
	func testTheAccentsFollowTheCase() throws {
		let layout = try Fixtures.layout("ergopti")
		let accents = ["eéè"]
		let code = try XCTUnwrap(layout.rows.keys.first { layout.value($0, []) == "e" })
		let (small, large) = (
			Held.usual(layout, code: code, now: "e", accents: accents), Held.usual(layout, code: code, now: "E", accents: accents)
		)
		XCTAssertTrue(small.contains("é") && small.contains("è") && !small.contains("É"), "\(small)")
		XCTAssertTrue(large.contains("É") && large.contains("È") && !large.contains("é"), "\(large)")
	}

	// ======= A slide from Backspace =======

	func testASlideThatNeverBegan() throws {
		let field = Field()
		var eraser = Eraser(try Fixtures.settings())
		XCTAssertEqual(eraser.ends(), "")
		// The application changed the whole text after the finger landed: nothing the key took is known.
		eraser.lands("un mot")
		field.before = "autre chose"
		eraser.slides(1, in: field)
		XCTAssertEqual(field.before, "autre ")
		XCTAssertEqual(eraser.ends(), "chose")
		XCTAssertEqual(eraser.ends(), "")
	}

	// ======= Hotstrings =======

	/// Shift changes the signs of a trigger, wherever they stand, but not of one that holds too many.
	func testShiftedSignsInATrigger() throws {
		let hotstrings = Hotstrings()
		let auto = try XCTUnwrap(Fixtures.text("hotstrings/french_magickey.tsv").split(separator: "\n").first).split(separator: "\t")
		let flags = Hotstrings.Flags(rawValue: try XCTUnwrap(Int(auto[2])))
		hotstrings.add("ab'c", "xy", flags, priority: 0)
		hotstrings.add("z''''',", "no", flags, priority: 0)
		hotstrings.add("'ab", "xy", flags, priority: 0)
		func written(_ typed: String) -> String? { hotstrings.match(String(typed.dropLast()), String(typed.last!))?.insert }
		XCTAssertEqual(written("ab'c")?.hasPrefix("xy"), true)
		XCTAssertEqual(written("AB\u{202F}?C")?.hasPrefix("XY"), true)
		XCTAssertEqual(written("\u{202F}?ab")?.hasPrefix("Xy"), true, "Shift was held for its first sign")
		XCTAssertEqual(written("z''''',")?.hasPrefix("no"), true)
		XCTAssertNil(written("Z\u{202F}?\u{202F}?\u{202F}?\u{202F}?\u{202F}?\u{202F};"))
	}

	/// A letter right after the point that ended a hotstring: it was the name of a site, and what was typed comes back.
	func testASiteNameTakesItsHotstringBack() throws {
		let (field, hotstrings) = (Field(), Hotstrings())
		hotstrings.add("btw", "by the way", [], priority: 0)
		let typist = Typist(
			layout: try Fixtures.layout("ergopti"), hotstrings: hotstrings, spaces: try Fixtures.spaces(), rules: try Fixtures.rules(), words: nil, target: field)
		for letter in "btw." { typist.type(String(letter)) }
		XCTAssertEqual(field.before, "by the way.")
		typist.type("c")
		XCTAssertEqual(field.before, "btw.c")
	}

	// ======= Colors =======

	func testAColorThatIsNone() {
		for wrong in ["6cb6ff", "#6cb6f", "#zzzzzz", ""] {
			XCTAssertThrowsError(try JSONDecoder().decode([Tone].self, from: Data(#"["\#(wrong)"]"#.utf8))) {
				XCTAssertEqual("\($0)", "no color: \(wrong)")
			}
		}
		XCTAssertEqual(try JSONDecoder().decode([Tone].self, from: Data(##"["#ffffff"]"##.utf8)), [.white])
	}

	/// What is written on the background reads at both of its ends, whatever two colors the user chose for them.
	func testTheTextOnABackgroundOfTwoColors() throws {
		func palette(_ top: String, _ back: String) throws -> Palette {
			var settings = try Fixtures.settings()
			(settings["theme"], settings["cTop"], settings["cBack"]) = (.text("custom"), .text(top), .text(back))
			return Palette(settings, isDark: false, needsStrongEdge: false)
		}
		XCTAssertTrue(try palette("#000000", "#000000").isDark)
		XCTAssertFalse(try palette("#ffffff", "#ffffff").isDark)
		for (top, back) in [("#202020", "#303030"), ("#303030", "#101010"), ("#ffffff", "#dddddd"), ("#cccccc", "#ffffff"), ("#101010", "#4a4a4a")] {
			let palette = try palette(top, back)
			for ground in [palette.top, palette.back] {
				XCTAssertGreaterThanOrEqual(palette.inkOnBack.contrast(with: ground), Palette.textContrast - 0.01, "\(top) \(back)")
			}
		}
		// No shade reads on both: the best of black and white where it reads worst.
		for (top, back, best) in [("#ffffff", "#000000", nil), ("#ffffff", "#606060", Tone.black), ("#000000", "#999999", Tone.white)] as [(String, String, Tone?)] {
			let ink = try palette(top, back).inkOnBack
			XCTAssertTrue(ink == .black || ink == .white, "\(top) \(back): \(ink)")
			if let best { XCTAssertEqual(ink, best, "\(top) \(back)") }
		}
	}

	func testTwoLooksOfAKey() {
		var (a, b) = (KeyMotion.Look(), KeyMotion.Look())
		XCTAssertEqual(a, b)
		a.size = 0.9
		XCTAssertNotEqual(a, b)
		b.size = 0.9
		b.cover = 0.5
		XCTAssertNotEqual(a, b)
		a.cover = 0.5
		a.wave = (1, 2, 0.5)
		XCTAssertNotEqual(a, b)
		b.wave = (1, 2, 0.6)
		XCTAssertNotEqual(a, b)
		b.wave = (1, 2, 0.5)
		XCTAssertEqual(a, b)
	}

	func testAKeyFadesOrSendsAWave() throws {
		let key = Key(kind: .character, code: nil, text: nil, x: 1, y: 0, width: 1)
		func looks(_ kind: KeyMotion.Kind) throws -> (first: KeyMotion.Look, later: KeyMotion.Look) {
			var motion = KeyMotion(kind)
			motion.left(key, at: 0, isCalm: false)
			return (try XCTUnwrap(motion.look(key, at: 0)), try XCTUnwrap(motion.look(key, at: KeyMotion.lasts / 2)))
		}
		let fade = try looks(.fade)
		XCTAssertTrue(fade.first.cover > fade.later.cover && fade.later.cover > 0)
		XCTAssertEqual(fade.first.size, 1)
		let wave = try looks(.wave)
		let (near, far) = (try XCTUnwrap(wave.first.wave), try XCTUnwrap(wave.later.wave))
		XCTAssertEqual(near.distance, 0)
		XCTAssertTrue(far.distance > 0 && far.distance < KeyMotion.far)
		XCTAssertTrue(near.width > far.width && near.force > far.force)
	}

	// ======= Statistics =======

	func testHowLongIsSaid() throws {
		let rules = try StatisticsRules(json: Data(Fixtures.text("statistics.json").utf8))
		func said(_ milliseconds: Int) -> [String] {
			var day = Statistics.Day()
			day.time = milliseconds
			return rules.lines(day).map(\.value)
		}
		XCTAssertTrue(said(30_000).contains { $0.hasPrefix("< 1 min") })
		XCTAssertTrue(said(0).contains { $0.hasPrefix("0 min") })
		XCTAssertTrue(said(5 * 60_000).contains { $0.hasPrefix("5 min") })
		XCTAssertTrue(said(125 * 60_000).contains { $0.hasPrefix("2 h 5 min") })
	}

	/// What the keyboard wrote and then took back counts no more for the speed of the moment.
	func testTheSpeedOfTheMomentForgetsWhatWasReplaced() throws {
		var now = 1_700_000_000_000.0
		let counter = TypingCounter(Statistics(), rules: try StatisticsRules(json: Data(Fixtures.text("statistics.json").utf8))) { now }
		counter.listens = true
		counter.wrote(1, over: 0, by: .hotstring)
		XCTAssertEqual(counter.speed, 0, "one character has no speed")
		now += 1000
		counter.wrote(10, over: 0, by: .hotstring)
		now += 1000
		let before = counter.speed
		counter.wrote(1, over: 6, by: .hotstring)
		let after = counter.speed
		XCTAssertTrue(after > 0 && after < before, "\(after), \(before)")
		counter.wrote(0, over: 100, by: .hotstring)
		XCTAssertEqual(counter.speed, 0)
	}

	/// Without another clock, the keys are counted today.
	func testTheClockOfThePhone() throws {
		let counter = TypingCounter(Statistics(), rules: try StatisticsRules(json: Data(Fixtures.text("statistics.json").utf8)))
		counter.listens = true
		counter.key()
		XCTAssertEqual(counter.saved().sum(days: 1, until: Date()).keys, 1)
	}

	// ======= Learned words =======

	func testAWordAskedForBeforeAnyWasLearned() throws {
		let list = LearnedList(words: [], banned: [], wishes: ["zorblax": Wish(.known(times: 3, isKept: false))])
		XCTAssertEqual(list.words.map(\.id), ["zorblax"])
		XCTAssertEqual(list.words.first?.last, 1)
	}

	/// A line without a word is no line, and a count that means nothing is the usual one.
	func testTheCountsOfAFileOfWords() throws {
		let rules = try LearnedRules(charset: Fixtures.text("words/charset.txt"), rules: Fixtures.text("words/context.toml"))
		let read = rules.read("Zorblax\t12\n \t5\nplouf\nsplotch\t0\ngrumf\tdeux\nbroum\t1000000\nzorblax\t3\nx2y\n", added: 2)
		XCTAssertEqual(read.words, ["zorblax": 12, "plouf": 2, "splotch": 2, "grumf": 2, "broum": 2])
		XCTAssertEqual(read.left, 1)
	}

	func testADayThatCannotBeRead() {
		for line in ["day\tx\tmot\n", "day\t12\n"] {
			XCTAssertThrowsError(try Fixtures.words(learned: line), line) { XCTAssertEqual("\($0)", "learned words: malformed day") }
		}
		XCTAssertNoThrow(try Fixtures.words(learned: "day\t12\tmot\n"))
	}

	func testAPairOfACountryThatIsNone() throws {
		let toml = "[languages.xx]\nregions = [\"one aa\"]\nwritten_one = [\"alone\"]\nwritten_endings = []\n"
		XCTAssertThrowsError(try Region("xx", country: "aa", Rules(toml))) { XCTAssertEqual("\($0)", "context.toml: « alone »") }
		let good = try XCTUnwrap(Region("xx", country: "aa", Rules(toml.replacingOccurrences(of: "alone", with: "color colour"))))
		let letters = try Letters(Fixtures.text("words/charset.txt"))
		XCTAssertEqual(good.write("Color", letters), "Colour")
		XCTAssertEqual(good.write("цвет", letters), "цвет", "a sign that no word has")
	}
}
