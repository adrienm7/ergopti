// apps/ergoptia/src/ios/tests/unit/Eyes.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The eyes that see colors otherwise, from the shared data: what each makes of a color, and of two side by side.
enum Eyes: String, CaseIterable {
	case protanopia, deuteranopia, tritanopia, achromatopsia

	/// The shared matrices, and the cases that prove a copy of this reads them well.
	struct Shared: Decodable, Sendable {
		let eyes: [String: [Double]]
		let seen: [[String: Tone]]
		let contrasts: [Pair]
	}

	/// Two colors, and how each eye tells them apart.
	struct Pair: Decodable, Sendable {
		let a, b: Tone
		let protanopia, deuteranopia, tritanopia, achromatopsia: Double

		func told(by eye: Eyes) -> Double {
			switch eye {
			case .protanopia: protanopia
			case .deuteranopia: deuteranopia
			case .tritanopia: tritanopia
			case .achromatopsia: achromatopsia
			}
		}
	}

	static let shared: Shared = {
		let file = Fixtures.out.appendingPathComponent("cases/color_vision.json")
		do { return try JSONDecoder().decode(Shared.self, from: Data(contentsOf: file)) } catch { preconditionFailure("no eyes: \(error)") }
	}()

	private var matrix: [Double] { Eyes.shared.eyes[rawValue]! }

	/// What this eye makes of a color.
	func seen(_ tone: Tone) -> Tone {
		func linear(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
		func coded(_ x: Double) -> Double { x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1 / 2.4) - 0.055 }
		let light = [tone.red, tone.green, tone.blue].map(linear)
		let matrix = matrix
		func part(_ line: Int) -> Double {
			coded(min(1, max(0, (0..<3).reduce(0) { $0 + matrix[3 * line + $1] * light[$1] })))
		}
		return Tone(red: part(0), green: part(1), blue: part(2))
	}

	/// How this eye tells two colors apart: 3 is enough for a sign or an outline.
	func contrast(_ one: Tone, _ other: Tone) -> Double { seen(one).contrast(with: seen(other)) }
}

final class EyesTests: XCTestCase {
	func testTheSharedCases() throws {
		let shared = Eyes.shared
		XCTAssertFalse(shared.seen.isEmpty || shared.contrasts.isEmpty)
		for eye in Eyes.allCases {
			for one in shared.seen {
				let color = try XCTUnwrap(one["color"])
				XCTAssertEqual(eye.seen(color).hex, one[eye.rawValue]?.hex, "\(color.hex) \(eye)")
			}
			for two in shared.contrasts {
				XCTAssertEqual(eye.contrast(two.a, two.b), two.told(by: eye), accuracy: 0.01, "\(two.a.hex) \(two.b.hex) \(eye)")
			}
		}
	}
}
