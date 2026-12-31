// apps/ergoptia/src/ios/tests/unit/EraserTests.swift

import XCTest

@testable import KeyboardCore

/// Backspace held, and the finger that slides from it: the cases of EraserTest.java.
final class EraserTests: XCTestCase {
	private let field = Field()

	private func model(_ change: (inout Settings) -> Void = { _ in }) throws -> KeyboardModel {
		let model = try Fixtures.model(field, Fixtures.words(), change)
		model.start(.text)
		return model
	}

	/// The finger lands: the key takes its first letter.
	private func land(_ text: String, _ model: KeyboardModel) {
		field.before = text
		model.landOnBack()
		_ = model.press(Key(kind: .back), time: 0)
	}

	/// To the left a word more at each step, to the right they come back, the first letter too.
	func testSlides() throws {
		let model = try model()
		land("il fait très beau", model)
		XCTAssertEqual(field.before, "il fait très bea")
		for (words, expected) in [
			(1, "il fait très "), (3, "il "), (2, "il fait "), (9, ""), (1, "il fait très "), (0, "il fait très beau"), (2, "il fait ")
		] {
			model.eraseWords(words)
			XCTAssertEqual(field.before, expected, "\(words)")
		}
		model.endErasing()
		// One step for Undo, whatever the finger did.
		model.typist.undo()
		XCTAssertEqual(field.before, "il fait très beau")
		model.typist.undo()
		XCTAssertEqual(field.before, "il fait très beau", "and only once")
	}

	/// Once something else is written, Undo does not bring back what a slide removed.
	func testUndoForgetsASlideOnceTheTextWentOn() throws {
		let model = try model()
		land("il fait beau", model)
		model.eraseWords(1)
		model.endErasing()
		model.typist.type("x")
		model.typist.undo()
		XCTAssertEqual(field.before, "il fait x")
		land("il fait beau", model)
		model.eraseWords(1)
		model.endErasing()
		model.typist.back()
		XCTAssertEqual(field.before, "il fait", "Backspace erases, and gives nothing back")
	}

	/// Emojis, lines and signs come back as they were.
	func testWhateverIsThere() throws {
		let model = try model()
		for text in ["un\ndeux trois 😀", "ligne\n", "eh bien…", "a", "l’été, enfin !", "👩‍👩‍👧 famille"] {
			land(text, model)
			for words in 1..<9 { model.eraseWords(words) }
			XCTAssertEqual(field.before, "", text)
			model.eraseWords(0)
			model.endErasing()
			XCTAssertEqual(field.before, text)
		}
	}

	/// The letters a held key took before the slide come back with it.
	func testAHeldKeyThenASlide() throws {
		let model = try model()
		land("il fait très beau", model)
		for _ in 0..<5 { _ = model.press(Key(kind: .back), time: 0) }
		XCTAssertEqual(field.before, "il fait trè")
		model.eraseWords(1)
		XCTAssertEqual(field.before, "il fait très ")
		model.eraseWords(0)
		XCTAssertEqual(field.before, "il fait très beau")
	}

	/// An application that shows a line at a time: the words of the line above go too.
	func testATextShownInParts() throws {
		final class Part: TextTarget {
			var text = "un deux\ntrois quatre"
			var before: String { text.split(separator: "\n", omittingEmptySubsequences: false).last.map { $0.isEmpty ? text : String($0) } ?? "" }
			let after = ""
			let selected: String? = nil
			func insert(_ new: String) { text += new }
			func deleteBackward() { _ = text.popLast() }
			func move(_ characters: Int) {}
		}
		let part = Part()
		var eraser = Eraser(try Fixtures.settings())
		eraser.lands(part.before)
		eraser.slides(3, in: part)
		XCTAssertEqual(part.text, "un ")
		eraser.slides(1, in: part)
		XCTAssertEqual(part.text, "un deux\ntrois ")
		eraser.slides(0, in: part)
		XCTAssertEqual(part.text, "un deux\ntrois quatre")
		XCTAssertEqual(eraser.ends(), "")
	}

	private struct Held: Decodable {
		struct Case: Decodable {
			let name: String
			let settings: [String: SettingsCatalog.Value]
			let shown: Bool
			let held, gone: Int
		}

		let word: String
		let cases: [Case]
	}

	/// Backspace held in a long text, then released: the cases both phones answer (erase_vectors.json).
	func testHeld() throws {
		let all = try JSONDecoder().decode(Held.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases/erase_vectors.json")))
		XCTAssertGreaterThan(all.cases.count, 10)
		for item in all.cases {
			let target = Hidden(isShown: item.shown)
			let model = try Fixtures.model(target, nil) { settings in for (id, value) in item.settings { settings[id] = value } }
			model.start(.text)
			target.text = String(repeating: all.word, count: 100)
			let eraser = model.eraser
			_ = model.press(Key(kind: .back), time: 0)
			// The loop of KeyboardView.repeatKey, with a clock of its own.
			var (held, times) = (Eraser.first, 0)
			while held * 1000 <= Double(item.held) {
				let takesWord = eraser.takesWord(.back, held: held)
				let tookWord = takesWord && model.typist.hasLine
				_ = model.press(Key(kind: takesWord ? .word : .back), time: held)
				times += 1
				held += eraser.wait(.back, after: times, held: held, tookWord: tookWord)
			}
			XCTAssertEqual(1000 - target.text.count, item.gone, item.name)
		}
	}

	/// The words and the pace are those of Backspace alone.
	func testAnArrowGoesOnByLetters() throws {
		var settings = try Fixtures.settings()
		let usual = Eraser(settings)
		XCTAssertFalse(usual.takesWord(.left, held: 9))
		settings["backSpeed"] = .number(200)
		XCTAssertEqual(
			Eraser(settings).wait(.left, after: 1, held: 1, tookWord: false), usual.wait(.left, after: 1, held: 1, tookWord: false))
	}
}
