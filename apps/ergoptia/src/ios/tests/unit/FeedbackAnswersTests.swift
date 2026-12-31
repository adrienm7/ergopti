// apps/ergoptia/src/ios/tests/unit/FeedbackAnswersTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class FeedbackAnswersTests: XCTestCase {
	private func catalog() throws -> FeedbackCatalog { try FeedbackCatalog(json: Data(Fixtures.text("feedback.json").utf8)) }

	/// What a user who only turned the two switches on has.
	private func usual() throws -> FeedbackSettings {
		FeedbackSettings(
			vibrates: true, force: 40, length: 16, isApart: true, felt: try FeedbackChoices("{}"), heard: try FeedbackChoices("{}"),
			patterns: [:], sounds: true, voice: "android", volume: 50, pitch: 100, variation: 5, hasOwnSound: false)
	}

	/// The keyboard as it was: a light tap and the click of iOS for a key, a stronger tap for what opens.
	func testUntilTheUserChooses() throws {
		var answers = FeedbackAnswers(try catalog())
		let settings = try usual()
		XCTAssertEqual(
			answers.give("letter", now: 0, settings), .init(taps: [.init(at: 0, weight: .light, force: 0.4)], sound: .phone))
		XCTAssertEqual(answers.give("hold_opened", now: 400, settings), .init(taps: [.init(at: 0, weight: .medium, force: 0.56)], sound: nil))
		let made = answers.give("correction_made", now: 900, settings)
		XCTAssertEqual(made.taps.map(\.weight), [.light, .light], "a word that changed by itself is felt from the first day")
		XCTAssertNil(made.sound)
		XCTAssertEqual(answers.give("cursor_moved", now: 1400, settings), .init())
	}

	func testOffIsOff() throws {
		var answers = FeedbackAnswers(try catalog())
		var settings = try usual()
		(settings.vibrates, settings.sounds) = (false, false)
		XCTAssertEqual(answers.give("letter", now: 0, settings), .init())
		XCTAssertEqual(answers.wanted(settings), [])
	}

	/// A correction comes with the space that asked for it, and matters more than the next letter at the same moment.
	func testAnEventHasItsOwn() throws {
		var answers = FeedbackAnswers(try catalog())
		var settings = try usual()
		settings.felt["correction_made"] = "two_short"
		settings.heard["group_words"] = "bell"
		XCTAssertEqual(answers.give("space", now: 0, settings).sound, .phone)
		let made = answers.give("correction_made", now: 5, settings)
		XCTAssertEqual(made.taps.map(\.at), [0, 95])
		XCTAssertEqual(made.sound, .voice(id: "bell", role: "letter", take: 0))
		XCTAssertEqual(answers.give("letter", now: 40, settings), .init())
		settings.felt["letter"] = FeedbackChoices.none
		XCTAssertEqual(answers.give("letter", now: 400, settings).taps, [])
	}

	/// A vibration of the user's own, and a sound that is gone leaves its place to that of iOS.
	func testOwnOnes() throws {
		var answers = FeedbackAnswers(try catalog())
		var settings = try usual()
		settings.patterns = ["own_1": "20,30,90;20,0,90|Deux"]
		settings.felt[FeedbackChoices.all] = "own_1"
		settings.force = 100
		settings.voice = "own"
		XCTAssertEqual(
			answers.give("letter", now: 0, settings),
			.init(taps: [.init(at: 0, weight: .heavy, force: 0.9), .init(at: 50, weight: .heavy, force: 0.9)], sound: .phone))
		settings.hasOwnSound = true
		XCTAssertEqual(answers.give("letter", now: 200, settings).sound, .own)
		XCTAssertNil(answers.rhythm(named: "own_2", settings))
	}

	/// In a password nothing tells one key from another, and nothing else is said.
	func testAPassword() throws {
		var answers = FeedbackAnswers(try catalog())
		var settings = try usual()
		settings.voice = "word_scale"
		settings.isApart = true
		var given: Set<String> = []
		for (i, key) in ["letter", "letter", "space", "back", "enter", "shift", "sign"].enumerated() {
			given.insert("\(answers.give(key, at: Double(i) / 7, isSecret: true, now: i * 200, settings))")
		}
		XCTAssertEqual(given.count, 1, "\(given)")
		XCTAssertEqual(answers.give("correction_made", isSecret: true, now: 5000, settings), .init())
	}

	func testNotes() throws {
		var answers = FeedbackAnswers(try catalog())
		var settings = try usual()
		settings.voice = "piano"
		XCTAssertEqual(answers.give("letter", at: 0, now: 0, settings).sound, .voice(id: "piano", role: "letter", take: 0))
		XCTAssertEqual(answers.give("letter", at: 1, now: 200, settings).sound, .voice(id: "piano", role: "letter", take: 9))
		settings.voice = "word_scale"
		_ = answers.give("space", now: 400, settings)
		let climbed = ["letter", "letter", "back", "letter"].enumerated().map { answers.give($1, now: 600 + 200 * $0, settings).sound }
		XCTAssertEqual(climbed[0], .voice(id: "word_scale", role: "letter", take: 0))
		XCTAssertEqual(climbed[1], .voice(id: "word_scale", role: "letter", take: 1))
		XCTAssertEqual(climbed[3], .voice(id: "word_scale", role: "letter", take: 1))
	}

	/// The same take never comes twice in a row, and every one asked for was made ready.
	func testNeverTheSameTwice() throws {
		var answers = FeedbackAnswers(try catalog())
		var settings = try usual()
		settings.voice = "wood"
		settings.heard["enter"] = "bell"
		let ready = answers.wanted(settings)
		var before: FeedbackAnswers.Sound?
		for i in 0..<60 {
			let sound = answers.give(i % 7 == 0 ? "enter" : "letter", now: 200 * i, settings).sound
			XCTAssertNotEqual(sound, before)
			XCTAssertTrue(ready.contains(try XCTUnwrap(sound)))
			before = sound
		}
	}

	/// How many samples a second the file of a sound says it has.
	private func rate(_ file: Data) -> Int { file[24..<28].reversed().reduce(0) { $0 << 8 | Int($1) } }

	/// Each take is a little apart from the others, except a note, which stays in tune.
	func testThePitch() throws {
		let answers = FeedbackAnswers(try catalog())
		var settings = try usual()
		settings.variation = 0
		let usual = rate(answers.file("wood", "letter", take: 0, settings))
		settings.pitch = 200
		XCTAssertEqual(rate(answers.file("wood", "letter", take: 0, settings)), usual * 2)
		(settings.pitch, settings.variation) = (100, 10)
		let rates = (0..<4).map { rate(answers.file("wood", "letter", take: $0, settings)) }
		XCTAssertEqual(Set(rates).count, rates.count)
		XCTAssertTrue(rates.allSatisfy { abs($0 - usual) <= usual / 10 })
		XCTAssertEqual(rate(answers.file("piano", "letter", take: 3, settings)), usual)
	}
}
