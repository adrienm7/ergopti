// apps/ergoptia/src/ios/tests/unit/LearnedFileTests.swift

import ErgoptiDictionary
import Foundation
import XCTest

@testable import KeyboardCore

/// The stories every system replays about the file of the learned words (learned_vectors.json). « save » asks for the
/// file a computer keeps for itself, which iOS has none of.
final class LearnedFileTests: XCTestCase {
	private struct Stories: Decodable {
		struct Limits: Decodable { let times, shortest, longest, most_words: Int }
		struct Story: Decodable {
			struct Step: Decodable {
				let `do`, ask, value, before, word: String?
				let times: Int?
				let answer: [String]?
			}
			let name: String
			let steps: [Step]
		}
		let usual: Int
		let limits: Limits
		let stories: [Story]
	}

	/// The words of a story as a device keeps them: one never to offer keeps its count.
	private struct Device {
		var times: [String: Int] = [:]
		var never: Set<String> = []
	}

	/// The most a line may count, the same on every system.
	private static let mostTimes = Tuning.Learned.mostTimes
	private static let bytes = Tuning.Learned.importMostBytes

	/// A story writes a line break « / », a tab « → » and a carriage return « ␍ ».
	private static func file(_ value: String) -> Data {
		Data(value.replacingOccurrences(of: "/", with: "\n").replacingOccurrences(of: "→", with: "\t").replacingOccurrences(of: "␍", with: "\r").utf8)
	}

	private static func story(_ text: String) -> String {
		text.replacingOccurrences(of: "\n", with: "/").replacingOccurrences(of: "\t", with: "→")
	}

	private static func name(_ why: LearnedFile.Refusal) -> (String, Int) {
		switch why {
		case .tooBig: return ("too_big", 0)
		case .notText: return ("not_text", 0)
		case .newer: return ("newer", 0)
		case .empty(let refused): return ("empty", refused)
		}
	}

	func testTheSharedStories() throws {
		let shared = try JSONDecoder().decode(Stories.self, from: Fixtures.learnedCases())
		let most = shared.limits.most_words
		let limits = LearnedFile.Limits(
			header: Tuning.Learned.fileHeader, version: Tuning.Learned.fileVersion, bytes: Self.bytes, shortest: shared.limits.shortest, longest: shared.limits.longest, mostTimes: Self.mostTimes,
			usualTimes: shared.usual, mostNever: most)
		var asked = 0
		for story in shared.stories where story.steps.contains(where: { ["bring", "read", "text"].contains($0.ask) }) {
			var device = Device()
			for step in story.steps {
				let value = step.value ?? ""
				var found: [String]
				switch (step.do, step.ask) {
				case ("restore", _):
					if step.before ?? "" == "", let word = step.word { device.times[word] = step.times }
					continue
				case ("never", _):
					device.never.insert(LearnedFile.key(value))
					continue
				case ("allow", _):
					device.never.remove(LearnedFile.key(value))
					continue
				case (_, "ban"):
					if step.answer == ["true"] { device.never.insert(LearnedFile.key(value)) }
					continue
				case (_, "read"):
					do throws(LearnedFile.Refusal) {
						let file = try LearnedFile(Self.file(value), limits)
						found = ["", "\(file.words.count)", "\(file.never.count)", "\(file.refused)"]
					} catch {
						let (why, refused) = Self.name(error)
						found = [why, "0", "0", "\(refused)"]
					}
				case (_, "bring"):
					do throws(LearnedFile.Refusal) {
						let change = try LearnedFile(Self.file(value), limits).change(
							.init(times: device.times, never: device.never, room: most - device.times.count, neverRoom: most - device.never.count,
								least: shared.limits.times))
						device.times.merge(change.times) { $1 }
						device.never.formUnion(change.never)
						found = ["", change.added, change.raised, change.never.count, change.known, change.refused, change.full].map { "\($0)" }
					} catch {
						let (why, refused) = Self.name(error)
						found = [why, "0", "0", "0", "0", "\(refused)", "0"]
					}
				case (_, "text"): found = [Self.story(LearnedFile.text(times: device.times, never: device.never, limits))]
				case (_, "never"): found = device.never.sorted()
				default: continue
				}
				asked += 1
				XCTAssertEqual(found, step.answer, "\(story.name): \(step.ask ?? "") \(value)")
			}
		}
		XCTAssertGreaterThanOrEqual(asked, 10)
	}
}
