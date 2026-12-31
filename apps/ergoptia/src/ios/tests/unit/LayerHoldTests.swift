// apps/ergoptia/src/ios/tests/unit/LayerHoldTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// A key held to open a layer, by the cases Android replays too (LayerHoldTest.java).
final class LayerHoldTests: XCTestCase {
	private struct Cases: Decodable {
		struct Event: Decodable {
			let at: Int
			let what: [String]

			init(from decoder: Decoder) throws {
				var box = try decoder.unkeyedContainer()
				at = try box.decode(Int.self)
				what = try box.decode(String.self).split(separator: " ").map(String.init)
			}
		}
		struct Case: Decodable {
			let name: String
			let events: [Event]
			let does: [String]
		}
		let delay, overlap: Int
		let cases: [Case]
	}

	func testTheSharedCases() throws {
		let url = Fixtures.out.appendingPathComponent("cases/layer_hold_vectors.json")
		let all = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: url))
		XCTAssertGreaterThanOrEqual(all.cases.count, 13)
		for item in all.cases {
			var does: [String] = []
			func note(_ steps: [LayerHold<String>.Step], _ now: Int) {
				does += steps.map { step in
					switch step {
					case .opens: return "\(now) opens"
					case .acts(let finger): return "\(now) acts \(finger)"
					case .closes: return "\(now) closes"
					case .taps: return "\(now) taps"
					case .types(let finger): return "\(now) types \(finger)"
					}
				}
			}
			var hold = LayerHold<String>(at: item.events[0].at, delay: all.delay, overlap: all.overlap)
			for event in item.events.dropFirst() {
				// The clock of the keyboard, between what the fingers do.
				while let next = hold.next, next < event.at { note(hold.pass(next), next) }
				switch event.what[0] {
				case "slide": note(hold.slide(event.at), event.at)
				case "land": note(hold.land(event.what[1], event.at).steps, event.at)
				case "lift": note(hold.lift(event.what[1], event.at), event.at)
				default: note(hold.end(event.at), event.at)
				}
			}
			XCTAssertEqual(does, item.does, item.name)
			XCTAssertNil(hold.next, item.name)
		}
	}
}
