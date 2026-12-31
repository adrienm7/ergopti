// apps/ergoptia/src/ios/tests/unit/TriggersTests.swift

import Foundation
import XCTest

@testable import ErgoptiHotstrings
@testable import KeyboardCore

/// What an abbreviation meets and the ones proposed, as the editor of the computers and Android say.
final class TriggersTests: XCTestCase {
	private struct Cases: Decodable {
		struct Written: Decodable {
			let trigger: String
			let flags: Int
			var entry: Exchange.Entry { Exchange.Entry(trigger: trigger, output: "x", flags: flags) }
		}
		struct Analysis: Decodable {
			let id: String
			let candidate: Written
			let others: [Written]
			let taken, shorter, longer: [Int]?
		}
		struct Proposing: Decodable {
			let id, output, suffix: String
			let others: [Written]
			let triggers: [Triggers.Proposal]
		}
		let ends: String
		let limits: [String: Int]
		let analyses: [Analysis]
		let proposals: [Proposing]
	}

	private typealias Limits = Tuning.Proposals

	private func cases() throws -> (Cases, Triggers) {
		let cases = try JSONDecoder().decode(Cases.self, from: Fixtures.sharedCases("trigger_advice.cases.json"))
		return (
			cases,
			Triggers(
				ends: cases.ends, shortest: Limits.shortest, longest: Limits.longest, most: Limits.most, words: Limits.words)
		)
	}

	func testTheLimitsAreThoseOfTheComputers() throws {
		XCTAssertEqual(
			try cases().0.limits,
			["shortest": Limits.shortest, "longest": Limits.longest, "most": Limits.most, "words": Limits.words])
	}

	func testWhatAnAbbreviationMeets() throws {
		let (cases, triggers) = try cases()
		XCTAssertGreaterThan(cases.analyses.count, 25)
		for x in cases.analyses {
			let others = x.others.map(\.entry)
			let met = triggers.met(x.candidate.entry, among: others)
			XCTAssertEqual(met.taken, (x.taken ?? []).map { others[$0] }, x.id)
			XCTAssertEqual(met.shorter, (x.shorter ?? []).map { others[$0] }, x.id)
			XCTAssertEqual(met.longer, (x.longer ?? []).map { others[$0] }, x.id)
		}
	}

	func testWhatIsProposedForAText() throws {
		let (cases, triggers) = try cases()
		XCTAssertGreaterThan(cases.proposals.count, 10)
		for x in cases.proposals {
			XCTAssertEqual(
				triggers.proposals(for: x.output, suffix: x.suffix, among: x.others.map(\.entry)), x.triggers, x.id)
		}
	}

	func testAnEmptyOneTakesNothing() {
		let triggers = Triggers(ends: Hotstrings.endings, shortest: 2, longest: 5, most: 5, words: 4)
		XCTAssertEqual(
			triggers.proposals(for: "Hello", suffix: "", among: [Exchange.Entry(trigger: "", output: "x")]).first?.free, true)
	}
}
