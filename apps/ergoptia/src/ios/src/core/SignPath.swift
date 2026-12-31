// apps/ergoptia/src/ios/src/core/SignPath.swift

import Foundation

/// A sign as the shared data draws it (action_icons.json): lines in a square of 24, each letter followed by its numbers.
public struct SignPath: Equatable {
	/// The side of the square, and how thick its lines are.
	public static let side = Double(Tuning.Signs.side)
	public static let line = Tuning.Signs.line

	public enum Step: Equatable {
		case move(SIMD2<Double>)
		case line(SIMD2<Double>)
		case bend(SIMD2<Double>, to: SIMD2<Double>)
		case curve(SIMD2<Double>, SIMD2<Double>, to: SIMD2<Double>)
		case circle(center: SIMD2<Double>, radius: Double)
		case box(from: SIMD2<Double>, size: SIMD2<Double>, corner: Double)
		case close
	}

	public let steps: [Step]

	/// Nil for what is not a sign.
	public init?(_ text: String) {
		var steps: [Step] = []
		var at = SIMD2(0.0, 0.0)
		var rest = Substring(text)
		while let letter = rest.popFirst() {
			let words = rest.prefix { !$0.isLetter }
			rest = rest.dropFirst(words.count)
			let numbers = words.split(separator: " ").compactMap { Double($0) }
			func point(_ i: Int) -> SIMD2<Double> { SIMD2(numbers[i], numbers[i + 1]) }
			switch (letter, numbers.count) {
			case ("M", 2):
				at = point(0)
				steps.append(.move(at))
			case ("L", 2), ("H", 1), ("V", 1):
				at = letter == "L" ? point(0) : letter == "H" ? SIMD2(numbers[0], at.y) : SIMD2(at.x, numbers[0])
				steps.append(.line(at))
			case ("Q", 4):
				at = point(2)
				steps.append(.bend(point(0), to: at))
			case ("C", 6):
				at = point(4)
				steps.append(.curve(point(0), point(2), to: at))
			case ("O", 3): steps.append(.circle(center: point(0), radius: numbers[2]))
			case ("R", 5): steps.append(.box(from: point(0), size: point(2), corner: numbers[4]))
			case ("Z", 0): steps.append(.close)
			default: return nil
			}
		}
		self.steps = steps
	}
}

/// The sign of each action, the same on both phones.
public struct ActionSigns: Decodable {
	private struct Icon: Decodable {
		let id, path: String
	}

	private let signs: [String: SignPath]
	private let selects: Set<String>

	private enum CodingKeys: CodingKey { case icons, selects }

	public init(from decoder: Decoder) throws {
		let box = try decoder.container(keyedBy: CodingKeys.self)
		selects = Set(try box.decode([String].self, forKey: .selects))
		signs = try box.decode([Icon].self, forKey: .icons).reduce(into: [:]) { signs, icon in
			guard let sign = SignPath(icon.path) else {
				throw DecodingError.dataCorruptedError(forKey: .icons, in: box, debugDescription: "no sign: \(icon.id) \(icon.path)")
			}
			signs[icon.id] = sign
		}
	}

	public init(json: Data) throws { self = try JSONDecoder().decode(ActionSigns.self, from: json) }

	/// The sign of an action; nil for one the data has none for.
	public subscript(_ action: String) -> SignPath? { signs[action] }

	/// Whether it selects some text at once.
	public func selects(_ action: String) -> Bool { selects.contains(action) }
}
