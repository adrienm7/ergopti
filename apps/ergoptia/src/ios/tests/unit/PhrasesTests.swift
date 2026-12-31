// apps/ergoptia/src/ios/tests/unit/PhrasesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// Which phrases become hotstrings: the cases both phones replay.
final class PhrasesTests: XCTestCase {
	private struct Vectors: Decodable {
		struct Text: Decodable {
			let text: String
			let phrase, same: String?
		}

		struct Refusal: Decodable {
			let before: Int
			let phrase: String
		}

		struct Typing: Decodable {
			let day: Int
			let phrase: String

			init(from decoder: Decoder) throws {
				var pair = try decoder.unkeyedContainer()
				(day, phrase) = (try pair.decode(Int.self), try pair.decode(String.self))
			}
		}

		struct Ledger: Decodable {
			let name: String
			let typed: [Typing]
			let refuse: Refusal?
			let proposed: [Int]
			let kept: Int
		}

		let phrases: [Text]
		let ledger: [Ledger]
	}

	private func phrases() throws -> Phrases { try Phrases(json: Data(Fixtures.text("phrases.json").utf8)) }

	private func vectors() throws -> Vectors {
		try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases/phrase_vectors.json")))
	}

	func testWhatCountsAsAPhrase() throws {
		let (phrases, cases) = (try phrases(), try vectors().phrases)
		XCTAssertFalse(cases.isEmpty)
		for one in cases {
			let found = phrases.phrase(endingIn: one.text)
			XCTAssertEqual(found, one.phrase, one.text)
			XCTAssertEqual(found.map(phrases.same), one.same, one.text)
		}
	}

	func testOneIsProposedWhenTheSharedCasesSay() throws {
		let (phrases, cases) = (try phrases(), try vectors().ledger)
		XCTAssertFalse(cases.isEmpty)
		for one in cases {
			var counts: [Phrases.Count] = []
			var proposed: [Int] = []
			for (index, typing) in one.typed.enumerated() {
				if let refusal = one.refuse, refusal.before == index + 1 { phrases.refuse(refusal.phrase, in: &counts, day: typing.day) }
				if phrases.typed(typing.phrase, in: &counts, day: typing.day, free: true) { proposed.append(index + 1) }
			}
			XCTAssertEqual(proposed, one.proposed, one.name)
			XCTAssertEqual(counts.count, one.kept, one.name)
		}
	}

	func testOneWaitsForTheAnswerToAnother() throws {
		let phrases = try phrases()
		var counts: [Phrases.Count] = []
		for _ in 0..<9 { XCTAssertFalse(phrases.typed("a", in: &counts, day: 1, free: false)) }
		XCTAssertTrue(phrases.typed("a", in: &counts, day: 1, free: true), "at its next typing")
	}

	func testTheOnesTypedLongAgoLeaveFirst() throws {
		let phrases = try phrases()
		var counts: [Phrases.Count] = []
		for index in 0..<250 { _ = phrases.typed(String(index), in: &counts, day: index / 10, free: true) }
		XCTAssertEqual(counts.count, 200)
		XCTAssertFalse(counts.contains { $0.print == "0" })
		XCTAssertTrue(counts.contains { $0.print == "249" })
	}

	func testATextTheKeysDidNotWriteDoesNotCount() throws {
		let phrases = try phrases()
		XCTAssertFalse(phrases.isByHand("Merci pour tout.", struck: 6))
		XCTAssertTrue(phrases.isByHand("Merci pour tout.", struck: 7))
	}
}
