// apps/ergoptia/src/ios/tests/unit/PhraseWatchTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The phrases typed often, from the keys to the hotstring made of one.
final class PhraseWatchTests: XCTestCase {
	private static let phrase = "nous verrons cela demain matin"
	private let field = Field()
	private var folder = URL(fileURLWithPath: "")
	private var failures = 0

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
	}

	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func watch(written: [String] = [], isBroken: Bool = false) throws -> PhraseWatch {
		struct NoKey: Error {}
		let turn = { (data: Data) throws -> Data in
			if isBroken { throw NoKey() }
			return Data(data.map { $0 ^ 0xA5 })
		}
		let rules = try Phrases(json: Data(Fixtures.text("phrases.json").utf8))
		let lock = PhraseBook.Lock(print: turn, close: turn) { try? turn($0) }
		let book = try PhraseBook(rules, lock: lock, file: folder.appendingPathComponent("phrases.json"))
		return PhraseWatch(rules, book, written: written) { _ in self.failures += 1 }
	}

	private func model(_ watch: PhraseWatch, isPaused: Bool = false) throws -> KeyboardModel {
		let model = try Fixtures.model(field, nil) { $0["paused"] = .flag(isPaused) }
		model.typist.phrases = watch
		model.start(.text)
		return model
	}

	private func write(_ text: String, _ model: KeyboardModel, times: Int = 1) {
		for _ in 0..<times { for scalar in text.unicodeScalars { model.typist.type(String(scalar)) } }
	}

	private func isPhrase(_ text: String?) -> Bool { text?.lowercased().hasPrefix(Self.phrase) == true }

	func testTheFifthTypingIsProposedInTheBar() throws {
		let watch = try watch()
		let model = try model(watch)
		write(Self.phrase + ". ", model, times: 4)
		XCTAssertTrue(watch.tips.isEmpty)
		write(Self.phrase + ". ", model)
		XCTAssertTrue(isPhrase(watch.proposed), watch.proposed ?? "none")
		XCTAssertEqual(watch.tips.map(\.kind), [.phrase(.make), .phrase(.refuse), .phrase(.never)])
		XCTAssertTrue(watch.tips[0].label.contains("nous verrons"), watch.tips[0].label)
		XCTAssertTrue(watch.tips[0].label.contains("…"), "cut for the bar")
		watch.answer()
		XCTAssertTrue(watch.tips.isEmpty)
		write(Self.phrase + ". ", model, times: 6)
		XCTAssertNil(watch.proposed, "refused for good")
	}

	func testALineTwoSpacesAndAMessageSentEndAPhraseToo() throws {
		let ends: [(PhraseWatch, KeyboardModel) -> Void] = [
			{ _, model in model.typist.enter() },
			{ _, model in self.write("  ", model) },
			{ watch, _ in
				// The button of the application empties the field.
				self.field.before = ""
				watch.fieldChanged(isEmpty: true)
				watch.fieldChanged(isEmpty: true)
			},
		]
		for (place, end) in ends.enumerated() {
			let watch = try watch()
			let model = try model(watch)
			for _ in 1...5 {
				write(Self.phrase, model)
				watch.fieldChanged(isEmpty: false)
				end(watch, model)
			}
			XCTAssertTrue(isPhrase(watch.proposed), "end \(place): \(watch.proposed ?? "none")")
			watch.answer()
			try FileManager.default.removeItem(at: folder.appendingPathComponent("phrases.json"))
		}
	}

	func testAnApplicationThatShowsNothingAfterTheLine() throws {
		final class Sent: TextTarget {
			var before = ""
			let after = ""
			let selected: String? = nil
			func insert(_ text: String) { before = text == "\n" ? "" : before + text }
			func deleteBackward() { before.removeLast() }
			func move(_ characters: Int) {}
		}
		let (sent, watch) = (Sent(), try watch())
		let typist = Typist(
			layout: try Fixtures.layout("ergopti"), hotstrings: Hotstrings(), spaces: try Fixtures.spaces(), rules: try Fixtures.rules(), words: nil,
			target: sent)
		(typist.phrases, watch.listens) = (watch, true)
		for _ in 1...5 {
			for scalar in Self.phrase.unicodeScalars { typist.type(String(scalar)) }
			typist.enter()
		}
		XCTAssertTrue(isPhrase(watch.proposed))
	}

	func testWhereNothingIsCounted() throws {
		let watch = try watch()
		let model = try model(watch)
		var code = FieldManners()
		code.isCode = true
		for (field, manners) in [(.text, code), (.mail, FieldManners()), (.address, FieldManners()), (.search, FieldManners())] as [(FieldKind, FieldManners)] {
			model.start(field, manners)
			write(Self.phrase + ". ", model, times: 6)
			watch.fieldChanged(isEmpty: true)
		}
		model.start(.text)
		watch.isSecret = true
		write(Self.phrase + ". ", model, times: 6)
		watch.isSecret = false
		write(Self.phrase, model)
		model.start(.text)
		watch.fieldChanged(isEmpty: true)
		write(Self.phrase + ". ", try self.model(watch, isPaused: true), times: 6)
		XCTAssertNil(watch.proposed)
		XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("phrases.json").path), "not even a number")
	}

	func testAPhraseThatCannotBeKeptStopsNoKey() throws {
		let watch = try watch(isBroken: true)
		let model = try model(watch)
		write(Self.phrase + ".", model)
		XCTAssertEqual(failures, 1)
		XCTAssertTrue(field.before.hasSuffix("."))
		watch.answer()
		XCTAssertEqual(failures, 1, "nothing to answer")
	}

	func testAnAnswerThatCannotBeKeptIsSaid() throws {
		let watch = try watch()
		write(Self.phrase + ". ", try model(watch), times: 5)
		try FileManager.default.removeItem(at: folder)
		watch.answer()
		XCTAssertEqual(failures, 1)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
	}

	func testTheBarWhileTheAbbreviationIsTyped() {
		func label(_ typed: String) -> String { PhraseWatch.tips(naming: "à demain", typed)[1].label }
		XCTAssertEqual(PhraseWatch.tips(naming: "à demain", "").map(\.kind), [.phrase(.cancel), .phrase(.keep)])
		XCTAssertEqual(label(" "), Texts.Phrases.name)
		XCTAssertEqual(label("a = b"), Texts.Phrases.unnamed)
		XCTAssertEqual(label("ad "), "ad★ → à demain")
		XCTAssertEqual(PhraseWatch.trigger(" ad"), "ad★")
		XCTAssertNil(PhraseWatch.trigger("  "))
	}

	// ======= The hotstring made of it =======

	private func made(_ owns: [(String, String, Double)]) -> MadeHotstrings {
		var made = MadeHotstrings()
		for (trigger, output, date) in owns { made.add(.init(trigger: trigger, output: output), at: Date(timeIntervalSince1970: date)) }
		return made
	}

	func testOneOfTheSameAbbreviationGivesItsPlace() {
		var made = made([("a★", "un", 1), ("b★", "deux", 2), ("a★", "trois", 3)])
		XCTAssertEqual(made.owns.map(\.output), ["deux", "trois"])
		XCTAssertEqual(made.trigger(writing: "deux"), "b★")
		XCTAssertNil(made.trigger(writing: "un"))
		made.remove("b★")
		XCTAssertEqual(made.owns.map(\.trigger), ["a★"])
	}

	func testTheAppTakesThemOnceAndForGood() throws {
		var settings = try Fixtures.settings()
		settings.hotstrings = [.init(trigger: "a★", output: "avant"), .init(trigger: "z★", output: "reste")]
		let made = made([("a★", "un", 1), ("b★", "deux", 2)])
		var typed = settings
		typed.follow(made)
		XCTAssertEqual(typed.hotstrings.map(\.output), ["reste", "un", "deux"], "the keyboard writes them at once")
		XCTAssertEqual(typed.left(made), made)
		settings.take(made)
		XCTAssertEqual(settings.hotstrings, typed.hotstrings)
		XCTAssertEqual(settings.left(made), MadeHotstrings())
		settings.hotstrings.removeAll()
		settings.take(made)
		settings.follow(made)
		XCTAssertTrue(settings.hotstrings.isEmpty, "one removed in the app does not come back")
		let more = self.made([("c★", "quatre", 4)])
		settings.take(more)
		XCTAssertEqual(settings.hotstrings.map(\.trigger), ["c★"])
	}

	func testNoneOfThemOutlivesNewSettings() throws {
		let made = made([("a★", "un", 1)])
		var settings = try Fixtures.settings()
		settings.reset()
		XCTAssertEqual(settings.left(made), MadeHotstrings())
		var other = try Fixtures.settings()
		other.replace(by: try Fixtures.settings())
		XCTAssertEqual(other.left(made), MadeHotstrings())
	}
}
