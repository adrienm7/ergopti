// apps/ergoptia/src/ios/tests/unit/OpeningTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What the keyboard reads to open: iOS shows its own, until the field is left, when ours takes about three seconds.
final class OpeningTests: XCTestCase {
	private let carried = Carried(folder: Fixtures.resources)

	/// The shortest time of each work. They take turns, so that a busy moment slows them all.
	private func shortest(_ works: [() throws -> Void]) throws -> [Double] {
		var least = works.map { _ in Double.infinity }
		for _ in 0..<15 {
			for (at, work) in works.enumerated() {
				let started = ProcessInfo.processInfo.systemUptime
				try work()
				least[at] = min(least[at], ProcessInfo.processInfo.systemUptime - started)
			}
		}
		return least
	}

	/// What KeyboardViewController reads before its first drawing, for a user who changed nothing.
	private func open() throws -> (model: KeyboardModel, hotstrings: Hotstrings, field: Field) {
		let catalog = try carried.catalog()
		let settings = try Settings(catalog)
		let words = try carried.words(settings, catalog, phone: ["fr-FR"], served: Fixtures.served)
		let hotstrings = Hotstrings { [carried] in try! carried.fill($0, settings, served: Fixtures.served) }
		let field = Field()
		let typist = Typist(
			layout: try carried.layout(settings.layout, settings), hotstrings: hotstrings, spaces: try carried.spaces(),
			rules: try carried.rules(), words: words, wraps: try carried.wraps(), target: field)
		return (try KeyboardModel(settings: settings, typist: typist, boards: try carried.boards(), target: field), hotstrings, field)
	}

	/// Against the time to put the same hotstrings in a plain table: like ours it takes memory and hashes texts, so a
	/// computer that is slower, or busy with something else, slows both alike.
	func testReadsInItsBudget() throws {
		let texts = try Fixtures.usualLines()
		let settings = try Settings(carried.catalog())
		var count = 0
		let times = try shortest([
			{
				var table: [String: Int] = [:]
				for text in texts {
					for field in text.utf8.split(whereSeparator: { $0 == UInt8(ascii: "\n") || $0 == UInt8(ascii: "\t") }) {
						table[String(Substring(field)), default: 0] += 1
					}
				}
				count = table.count
			},
			{ _ = try self.open() },
			{ try self.carried.fill(Hotstrings(), settings, served: Fixtures.served) },
		])
		XCTAssertGreaterThan(count, 1000)
		let (first, rest) = (times[1] / times[0], times[2] / times[0])
		print("before the first drawing \(first), the hotstrings \(rest), times \(times[0] * 1000) ms")
		XCTAssertLessThan(first, 4.5, "read before the drawing, the hotstrings make it 6")
		XCTAssertLessThan(rest, 3.6, "cut character by character, they make it 4")
	}

	/// The keys are drawn with what the first drawing asks, even in a text begun, and the hotstrings are not read for it.
	func testIsDrawnBeforeItsHotstringsAreRead() throws {
		let (model, hotstrings, field) = try open()
		field.before = "aé"
		model.start(.text, FieldManners())
		_ = (model.tips(), model.typist.nextLetters())
		XCTAssertFalse(model.typist.isStarReady)
		XCTAssertFalse(hotstrings.isRead)
		hotstrings.read()
		XCTAssertTrue(hotstrings.isRead)
		XCTAssertGreaterThan(hotstrings.count, 1000)
	}

	/// A key pressed before they are read reads them: nothing typed quickly is lost.
	func testAKeyReadsTheHotstrings() throws {
		var filled = 0
		func late() -> Hotstrings {
			Hotstrings {
				filled += 1
				$0.add("abc★", "alphabet", [.wordStart, .immediate], priority: 1)
			}
		}
		XCTAssertEqual(late().match("abc", "★")?.insert, "alphabet")
		XCTAssertEqual(late().suggest("abc", max: 3).map(\.output), ["alphabet"])
		XCTAssertEqual(filled, 2)
		let one = late()
		one.read()
		one.read()
		XCTAssertEqual(filled, 3)
		XCTAssertEqual(one.count, 1)
	}

	/// The star and the bar say nothing of the hotstrings until they are read, then all of it.
	func testTheBarWaitsForTheHotstrings() throws {
		let field = Field()
		let late = Hotstrings { $0.add("abc★", "alphabet", [.wordStart, .immediate], priority: 1) }
		let typist = Typist(
			layout: try Fixtures.layout("ergopti"), hotstrings: late, spaces: try carried.spaces(), rules: try carried.rules(), words: nil,
			target: field)
		field.before = "abc"
		typist.startField()
		XCTAssertFalse(typist.isStarReady)
		XCTAssertEqual(typist.tips().map(\.label), [])
		late.read()
		XCTAssertTrue(typist.isStarReady)
		XCTAssertEqual(typist.tips().map(\.label), ["alphabet"])
	}

	/// The hotstrings of the user win over those of the families, and those with a star do not wait for the end of the word.
	func testTheHotstringsOfTheUserComeFirst() throws {
		var settings = try Settings(carried.catalog())
		settings.hotstrings = [.init(trigger: "zzq★", output: "fini"), .init(trigger: "zzq", output: "mot")]
		let hotstrings = Hotstrings()
		try carried.fill(hotstrings, settings, served: Fixtures.served)
		XCTAssertEqual(hotstrings.match("zzq", "★")?.insert, "fini")
		XCTAssertEqual(hotstrings.match("zzq", " ")?.insert, "mot ")
	}

	/// A keyboard made again finds what the one before it read, unless the user chose something else since.
	func testWhatWasReadIsKeptForTheNextOpening() throws {
		let kept = Kept<Settings, Hotstrings>()
		var made = 0
		func open(_ settings: Settings) -> Hotstrings {
			kept.value(for: settings) {
				made += 1
				return Hotstrings()
			}
		}
		var settings = try Settings(carried.catalog())
		let first = open(settings)
		XCTAssertTrue(open(try Settings(carried.catalog())) === first)
		XCTAssertEqual(made, 1)
		settings.hotstrings = [.init(trigger: "zzq", output: "mot")]
		XCTAssertFalse(open(settings) === first)
		XCTAssertEqual(made, 2)
	}

	/// The words of a draw are only read for who draws.
	func testTheWordsToDrawAreReadWhenAsked() throws {
		for draws in [false, true] {
			var settings = try Settings(carried.catalog())
			settings["glideWords"] = .flag(draws)
			XCTAssertNotNil(try carried.words(settings, carried.catalog(), phone: [], served: Fixtures.served))
		}
	}

	/// The layout of the user's own file is read instead of one of the library.
	func testALayoutOfTheUser() throws {
		let settings = try Settings(carried.catalog())
		let own = try Layout(id: "own", json: Data(#"{"name":"À moi","rows":{"KeyA":["a","A"]},"dead":{}}"#.utf8))
		XCTAssertEqual(try carried.layout("own", settings, own: own).name, "À moi")
	}

	/// The cells of a layout of braille come from a file of their own.
	func testALayoutOfBrailleReadsItsCells() throws {
		XCTAssertNotNil(try carried.layout("board-braille", Settings(carried.catalog()), served: Fixtures.served).big)
	}

	/// What it read badly, by what it was.
	private final class Told: @unchecked Sendable {
		var what: [String] = []
	}

	/// A language still to come offers nothing, and the keys write with the usual layout: nothing is told, nothing stops.
	func testTheKeyboardWritesBeforeItsLanguagesCome() throws {
		let told = Told()
		let carried = Carried(folder: Fixtures.resources) { what, _ in told.what.append(what) }
		let settings = try Settings(carried.catalog())
		XCTAssertFalse(try carried.words(settings, carried.catalog(), phone: [], served: [:]).knows("bonjour"))
		let hotstrings = Hotstrings()
		try carried.fill(hotstrings, settings, served: [:])
		XCTAssertNil(hotstrings.match("bjr", "★"))
		XCTAssertGreaterThan(hotstrings.count, 0, "those of no language are in the application")
		XCTAssertEqual(try carried.layout("gallium", served: [:]).name, try carried.layout(Settings.usualLayout, served: [:]).name)
		XCTAssertEqual(told.what, [])
		XCTAssertThrowsError(try Carried(folder: Fixtures.ready).layout("gallium", served: [:]))
	}

	/// A file that cannot be read counts as still to come, and is told.
	func testADamagedLanguageStopsNothing() throws {
		let told = Told()
		let carried = Carried(folder: Fixtures.resources) { what, _ in told.what.append(what) }
		let settings = try Settings(carried.catalog())
		let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: folder) }
		let damaged = Dictionary(uniqueKeysWithValues: ["words.fr", "hotstrings.fr", Carried.allLayouts].map { ($0, folder) })
		XCTAssertFalse(try carried.words(settings, carried.catalog(), phone: [], served: damaged).knows("bonjour"))
		XCTAssertNoThrow(try carried.fill(Hotstrings(), settings, served: damaged))
		XCTAssertEqual(try carried.layout("gallium", served: damaged).name, try carried.layout(Settings.usualLayout, served: [:]).name)
		XCTAssertEqual(Set(told.what), ["words", "hotstrings", "layouts"])
	}

	/// The languages that came are read: their words, their hotstrings and the other layouts.
	func testTheLanguagesThatCameServe() throws {
		let settings = try Settings(carried.catalog())
		XCTAssertTrue(try carried.words(settings, carried.catalog(), phone: [], served: Fixtures.served).knows("bonjour"))
		let hotstrings = Hotstrings()
		try carried.fill(hotstrings, settings, served: Fixtures.served)
		XCTAssertEqual(hotstrings.match("bjr", "★")?.insert, "bonjour")
		XCTAssertEqual(try carried.layout("gallium", served: Fixtures.served).name, try Fixtures.layout("gallium").name)
	}
}
