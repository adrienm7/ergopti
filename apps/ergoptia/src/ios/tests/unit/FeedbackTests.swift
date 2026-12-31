// apps/ergoptia/src/ios/tests/unit/FeedbackTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What the hand and the ear are given: the cases that both phones answer (feedback_vectors.json).
final class FeedbackTests: XCTestCase {
	private struct Cases: Decodable {
		struct Choice: Decodable {
			let choices: [String: String]
			let event, usually, gives: String
		}
		struct Moment: Decodable {
			let event: String
			let at: Int
			let isGiven: Bool

			init(from decoder: Decoder) throws {
				var fields = try decoder.unkeyedContainer()
				(event, at, isGiven) = (try fields.decode(String.self), try fields.decode(Int.self), try fields.decode(Bool.self))
			}
		}
		struct Meeting: Decodable {
			let why: String
			let events: [Moment]
		}
		struct Written: Decodable {
			let text: String
			let name: String?
			let strokes: [[Int]]?
		}
		struct Tapped: Decodable {
			let down, up: [Int]
			let force: Int
			let strokes: [[Int]]
		}
		struct Tap: Decodable {
			let at: Int
			let weight: Rhythm.Weight

			init(from decoder: Decoder) throws {
				var fields = try decoder.unkeyedContainer()
				(at, weight) = (try fields.decode(Int.self), try fields.decode(Rhythm.Weight.self))
			}
		}
		struct Taps: Decodable {
			let strokes: [[Int]]
			let overall: Int
			let taps: [Tap]
		}
		struct Climb: Decodable {
			let why: String
			let events: [String]
			let steps: [Int]
		}

		struct Heard: Decodable {
			let voice, role: String
			let take, samples: Int
			let heard: [[Int]]
		}
		let known: [String]
		let choices: [Choice]
		let meetings: [Meeting]
		let written: [Written]
		let tapped: [Tapped]
		let taps: [Taps]
		let voices: [Heard]
		let climbs: [Climb]
	}

	private func cases() throws -> Cases {
		try JSONDecoder().decode(Cases.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases/feedback_vectors.json")))
	}

	private func catalog() throws -> FeedbackCatalog { try FeedbackCatalog(json: Data(Fixtures.text("feedback.json").utf8)) }

	private func strokes(_ all: [[Int]]) -> [Rhythm.Stroke] { all.map(Rhythm.Stroke.init) }

	func testWhatAnEventGives() throws {
		let (all, catalog) = (try cases(), try catalog())
		XCTAssertGreaterThan(all.choices.count, 8)
		for item in all.choices {
			let text = String(decoding: try JSONEncoder().encode(item.choices), as: UTF8.self)
			let given = try FeedbackChoices(text).of(
				catalog.events[catalog.rank(item.event)], usually: item.usually, exists: { all.known.contains($0) })
			XCTAssertEqual(given, item.gives, "\(item)")
		}
	}

	func testWhatMattersMostWins() throws {
		let (all, catalog) = (try cases(), try catalog())
		XCTAssertGreaterThan(all.meetings.count, 5)
		for item in all.meetings {
			var meeting = FeedbackMeeting()
			for moment in item.events {
				let rank = catalog.rank(moment.event)
				let taken = meeting.takes(rank, isKey: catalog.events[rank].isKey, now: moment.at, window: catalog.meets.window)
				XCTAssertEqual(taken, moment.isGiven, "\(item.why): \(moment.event) at \(moment.at)")
			}
		}
	}

	func testAVibrationOfTheUser() throws {
		let (all, limits) = (try cases(), try catalog().limits)
		XCTAssertGreaterThan(all.written.count, 10)
		for item in all.written {
			let read = Rhythm(item.text, limits: limits)
			XCTAssertEqual(read, item.strokes.map { Rhythm(name: item.name!, strokes: strokes($0)) }, item.text)
			if let read { XCTAssertEqual(Rhythm(read.written, limits: limits), read) }
		}
		for item in all.tapped {
			XCTAssertEqual(
				Rhythm.tapped(down: item.down, up: item.up, force: item.force, limits: limits), strokes(item.strokes), "\(item)")
		}
	}

	func testTheTapsOfAVibration() throws {
		let (all, catalog) = (try cases(), try catalog())
		XCTAssertGreaterThan(all.taps.count, 3)
		for item in all.taps {
			XCTAssertEqual(
				Rhythm(name: "", strokes: strokes(item.strokes)).taps(overall: item.overall, catalog).map { "\($0.at) \($0.weight)" },
				item.taps.map { "\($0.at) \($0.weight)" }, "\(item)")
		}
	}

	/// The same samples as Android, to one part in a thousand.
	func testVoicesSoundAlike() throws {
		let (all, catalog) = (try cases(), try catalog())
		XCTAssertGreaterThan(all.voices.count, 4)
		for item in all.voices {
			let voice = try XCTUnwrap(catalog.voices.first { $0.id == item.voice })
			let timbre = Timbre(voice: voice, rules: catalog.synthesis, roles: catalog.roles)
			let samples = timbre.made(item.role, take: item.take)
			XCTAssertEqual(samples.count, item.samples, item.voice)
			for point in item.heard {
				XCTAssertEqual(samples[point[0]] * Float(Int16.max), Float(point[1]), accuracy: Float(Int16.max) / 1000, "\(item.voice) \(point)")
			}
		}
	}

	func testTheWordClimbs() throws {
		let all = try cases()
		XCTAssertGreaterThan(all.climbs.count, 2)
		for item in all.climbs {
			var step = 0
			for (event, expected) in zip(item.events, item.steps) {
				XCTAssertEqual(step, expected, "\(item.why): \(event)")
				step = Timbre.climbed(step, event)
			}
		}
	}

	func testChoicesAreKeptShort() throws {
		var choices = try FeedbackChoices("{}")
		XCTAssertEqual(choices["letter"], FeedbackChoices.group)
		XCTAssertEqual(choices["group_words"], FeedbackChoices.usual)
		choices["letter"] = "tick"
		choices["enter"] = FeedbackChoices.none
		choices["letter"] = FeedbackChoices.group
		XCTAssertEqual(choices.text, "{\"enter\":\"none\"}")
	}

	/// A recipe that does not say how narrow its band is has the usual one, as on Android.
	func testABandIsUsual() throws {
		let catalog = try catalog()
		func made(_ narrow: String) throws -> [Float] {
			let recipe = "{\"id\":\"a\",\"name\":\"A\",\"family\":\"b\",\"parts\":[{\"fades\":9,\"level\":0.5,\"band\":900\(narrow)}]}"
			let voice = try JSONDecoder().decode(SoundRecipe.self, from: Data(recipe.utf8))
			return Timbre(voice: voice, rules: catalog.synthesis, roles: catalog.roles).made(catalog.roles[0].id, take: 0)
		}
		XCTAssertEqual(try made(""), try made(",\"narrow\":1"))
		XCTAssertNotEqual(try made(""), try made(",\"narrow\":4"))
	}

	func testARhythmLastsWithoutItsLastPause() {
		XCTAssertEqual(Rhythm(name: "", strokes: strokes([[20, 30, 90], [20, 50, 90]])).lasts, 70)
		XCTAssertEqual(Rhythm(name: "", strokes: []).lasts, 0)
	}
}
