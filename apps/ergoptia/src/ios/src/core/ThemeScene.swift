// apps/ergoptia/src/ios/src/core/ThemeScene.swift

import Foundation

/// The picture of a theme, which is a text and no image: each line draws one thing (docs/themes.md of the touch-keyboard
/// package says the format). It is drawn once at the size of the keyboard, then kept.
public struct ThemeScene: Sendable {
	/// What a pencil draws with: a color, or a gradient along a line or from a center.
	public enum Paint: Equatable, Sendable {
		case color(Shade)
		case linear(SIMD2<Double>, SIMD2<Double>, [Stop])
		case radial(SIMD2<Double>, Double, [Stop])
	}

	/// A color and how opaque it is, from 0 to 1.
	public struct Shade: Equatable, Sendable {
		public let tone: Tone
		public let alpha: Double
	}

	/// A color of a gradient and where it stands, from 0 to 1.
	public struct Stop: Equatable, Sendable {
		public let place: Double
		public let shade: Shade
	}

	/// A step of a path.
	public enum Step: Equatable, Sendable {
		case move(SIMD2<Double>)
		case line(SIMD2<Double>)
		case quad(SIMD2<Double>, SIMD2<Double>)
		case cubic(SIMD2<Double>, SIMD2<Double>, SIMD2<Double>)
		case close
	}

	public struct Dot: Equatable, Sendable {
		public let center: SIMD2<Double>
		public let radius: Double
	}

	/// Where a symbol is drawn: its size, 1 being that it is written in, and its angle in degrees, clockwise.
	public struct Spot: Equatable, Sendable {
		public let point: SIMD2<Double>
		public let size, angle: Double
	}

	/// One thing to draw.
	public enum Mark: Equatable, Sendable {
		case paint(Paint)
		case all
		case fill([Step])
		case stroke(Double, [Step])
		case dots([Dot])
		/// A symbol at its places: it starts with the paint of now, and leaves it as it was.
		case symbol([Mark], [Spot])
	}

	/// Every picture is this wide in its own units.
	public static let width = Double(Tuning.Scene.width)
	/// That of the picture for a tall keyboard, then of the one for a wide keyboard.
	private static let heights = [700.0, 360.0]
	private static let separator = "\n\n"

	public let height: Double
	public let marks: [Mark]

	/// - Parameters:
	///   - text: The two pictures of the shared catalog.
	///   - size: The keyboard; one much wider than high takes the wide picture.
	public init(_ text: String, width: Double, height: Double) throws {
		let parts = text.components(separatedBy: ThemeScene.separator)
		guard parts.count == ThemeScene.heights.count else { throw KeyboardDataError("a scene has \(parts.count) pictures") }
		let which = width > height * Double(Tuning.Scene.wideFrom) ? 1 : 0
		self.height = ThemeScene.heights[which]
		var reader = Reader(lines: parts[which].split(separator: "\n"))
		marks = try reader.marks()
	}

	/// How much larger the picture is drawn, and where, to cover this size whole.
	public func covering(width: Double, height: Double) -> (scale: Double, left: Double, top: Double) {
		let scale = max(width / ThemeScene.width, height / self.height)
		return (scale, (width - ThemeScene.width * scale) / 2, (height - self.height * scale) / 2)
	}

	// ======= Reading =======

	private struct Reader {
		let lines: [Substring]
		private var next = 0
		private var symbols: [Substring: [Mark]] = [:]

		init(lines: [Substring]) { self.lines = lines }

		/// The marks up to the end of the symbol being read, or of the picture.
		mutating func marks(inSymbol: Bool = false) throws -> [Mark] {
			var marks: [Mark] = []
			while next < lines.count {
				let line = lines[next]
				next += 1
				let rest = line.dropFirst(2)
				switch line.first {
				case "E" where inSymbol: return marks
				case "D": symbols[rest] = try self.marks(inSymbol: true)
				case "U": marks.append(try symbol(rest))
				case "B": marks.append(.all)
				case "F": marks.append(.fill(try ThemeScene.path(rest)))
				case "S":
					let parts = rest.split(separator: " ", maxSplits: 1)
					marks.append(.stroke(try ThemeScene.number(parts[0]), try ThemeScene.path(parts[1])))
				case "O":
					let n = try ThemeScene.numbers(rest)
					marks.append(.dots(stride(from: 0, to: n.count, by: 3).map { Dot(center: SIMD2(n[$0], n[$0 + 1]), radius: n[$0 + 2]) }))
				default: marks.append(.paint(try ThemeScene.paint(line)))
				}
			}
			if inSymbol { throw KeyboardDataError("a symbol without end") }
			return marks
		}

		private func symbol(_ text: Substring) throws -> Mark {
			let parts = text.split(separator: " ", maxSplits: 1)
			guard let marks = symbols[parts[0]] else { throw KeyboardDataError("no symbol \(parts[0])") }
			let n = try ThemeScene.numbers(parts[1])
			return .symbol(
				marks,
				stride(from: 0, to: n.count, by: 4).map { Spot(point: SIMD2(n[$0], n[$0 + 1]), size: n[$0 + 2] / 100, angle: n[$0 + 3]) })
		}
	}

	private static func number(_ text: Substring) throws -> Double {
		guard let number = Double(text) else { throw KeyboardDataError("no number: \(text)") }
		return number
	}

	private static func numbers(_ text: Substring) throws -> [Double] { try text.split(separator: " ").map(number) }

	private static func shade(_ hex: Substring, _ percent: Substring) throws -> Shade {
		guard let tone = Tone(hex: String(hex)) else { throw KeyboardDataError("no color: \(hex)") }
		return Shade(tone: tone, alpha: try number(percent) / 100)
	}

	private static func paint(_ line: Substring) throws -> Paint {
		let words = line.split(separator: " ")
		func stops(from first: Int) throws -> [Stop] {
			try stride(from: first, to: words.count, by: 3).map {
				Stop(place: try number(words[$0]) / 100, shade: try shade(words[$0 + 1], words[$0 + 2]))
			}
		}
		func point(_ at: Int) throws -> SIMD2<Double> { SIMD2(try number(words[at]), try number(words[at + 1])) }
		switch words[0] {
		case "C": return .color(try shade(words[1], words[2]))
		case "L": return .linear(try point(1), try point(3), try stops(from: 5))
		case "R": return .radial(try point(1), try number(words[3]), try stops(from: 4))
		default: throw KeyboardDataError("no line of a scene: \(line.prefix(40))")
		}
	}

	/// A path of the letters M, L, Q, C and Z with absolute numbers.
	static func path(_ text: Substring) throws -> [Step] {
		var steps: [Step] = []
		var rest = text
		while let letter = rest.first {
			rest = rest.dropFirst()
			let end = rest.firstIndex { $0.isLetter } ?? rest.endIndex
			let n = try numbers(rest[..<end])
			rest = rest[end...]
			switch (letter, n.count) {
			case ("M", 2): steps.append(.move(SIMD2(n[0], n[1])))
			case ("L", 2): steps.append(.line(SIMD2(n[0], n[1])))
			case ("Q", 4): steps.append(.quad(SIMD2(n[0], n[1]), SIMD2(n[2], n[3])))
			case ("C", 6): steps.append(.cubic(SIMD2(n[0], n[1]), SIMD2(n[2], n[3]), SIMD2(n[4], n[5])))
			case ("Z", 0): steps.append(.close)
			default: throw KeyboardDataError("no step of a path: \(letter) with \(n.count) numbers")
			}
		}
		return steps
	}
}
