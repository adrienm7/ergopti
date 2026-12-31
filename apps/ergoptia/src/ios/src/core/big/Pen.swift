// apps/ergoptia/src/ios/src/core/big/Pen.swift

import Foundation

/// The small network of one hidden layer that reads a drawn letter: its weights are those of pen.json, which pen-net.cjs
/// learned. They stay one byte each, so that it takes 16 KB.
struct PenNet: Decodable, Sendable {
	/// One scale for each output, then a byte for each weight.
	private struct Layer: Decodable, Sendable {
		private enum CodingKeys: String, CodingKey {
			case scales, bias, weights
		}

		let scales, bias: [Float]
		let weights: [Int8]

		init(from decoder: Decoder) throws {
			let box = try decoder.container(keyedBy: CodingKeys.self)
			scales = try box.decode([Float].self, forKey: .scales)
			bias = try box.decode([Float].self, forKey: .bias)
			weights = try box.decode(Data.self, forKey: .weights).map { Int8(bitPattern: $0) }
			guard scales.count == bias.count, !scales.isEmpty, weights.count % scales.count == 0 else {
				throw KeyboardDataError("a layer of the drawn letters has \(weights.count) weights for \(scales.count) outputs")
			}
		}

		/// The outputs, for inputs that are mostly 0.
		func through(_ inputs: [Float]) -> [Float] {
			var out = bias
			for (i, input) in inputs.enumerated() where input != 0 {
				let row = i * out.count
				for o in out.indices { out[o] += input * (Float(weights[row + o]) * scales[o]) }
			}
			return out
		}
	}

	let letters, digits: String
	private let first, second: Layer

	/// How much each letter, then each digit, looks like a drawing.
	func scores(_ drawing: [Float]) -> [Float] { second.through(first.through(drawing).map { max(0, $0) }) }
}

/// Letters drawn with a finger, one by one. A small network reads where the lines go on a grid laid over the letter, then
/// the letters likely there decide between those that look alike. Nothing drawn leaves this class (Pen.java).
final class Pen: Way {
	/// The two sets, as the board names them: letters, or digits once the key of the signs is on.
	private static let letters: Character = "~"
	private static let digits: Character = "#"
	/// What the letters likely there weigh beside the drawing, and the share of a letter no word has there: MeasurePen.java.
	private static let weight = Tuning.Pen.weight
	private static let unlikely = 1e-3
	/// What the bar shows of a letter not ended yet.
	private static let shown = Tuning.Pen.shown

	private let net: PenNet
	private let silence: Int
	private let pause: Pause
	/// The letters likely to come, asked when a letter begins: the bar shows the letter since.
	private let likely: () -> [String: Float]
	private weak var host: WayHost?
	private var strokes: [[SIMD2<Float>]] = []
	private var expected: [String: Float] = [:]
	private var set = Pen.letters
	private var wrong: Character?
	private var read: [Character] = []
	private var wrote: Character?

	/// - Parameter silence: How long the next stroke of a letter is waited for, in milliseconds.
	init(_ net: PenNet, silence: Int, pause: Pause, likely: @escaping () -> [String: Float], host: WayHost) {
		(self.net, self.silence, self.pause, self.likely, self.host) = (net, silence, pause, likely, host)
	}

	/// Whether what is drawn on this key is a letter.
	static func draws(_ value: String) -> Bool { Signal.isOne(value) && [letters, digits].contains(Signal.of(value).first) }

	static func drawn(_ signal: String) -> String { signal.first == digits ? "1 2 3" : "a b c" }

	static func spoken(_ signal: String) -> String { Texts.Pen.zone.with("what", signal.first == digits ? Texts.Signs.digit : Texts.Signs.letter) }

	/// A finger that lands: the letter goes on, or begins.
	func takes(_ signal: String) { begin(signal) }

	/// A finger that lifts, with where it went.
	func takes(_ signal: String, _ line: [SIMD2<Float>]) {
		begin(signal)
		strokes.append(line)
		read = reads()
		pause.wait(silence) { [weak self] in
			self?.end()
			self?.host?.ended()
		}
	}

	private func begin(_ signal: String) {
		pause.stop()
		// The key of the signs was pressed in the middle: what was drawn before is a letter of its own.
		if let now = signal.first, now != set {
			end()
			set = now
		}
		if strokes.isEmpty { expected = likely() }
	}

	/// Whether a letter waits for its next line, or for its end.
	var isOpen: Bool { !strokes.isEmpty }

	/// The letters it looks like, the nearest first; nothing when no line was drawn.
	private func reads() -> [Character] {
		guard let drawing = PenDrawing.features(strokes) else { return [] }
		let scores = net.scores(drawing)
		let isLetter = set == Pen.letters
		let signs = Array(isLetter ? net.letters : net.digits)
		let from = isLetter ? 0 : net.letters.count
		let marks = signs.enumerated().map { i, sign -> (sign: Character, score: Double) in
			let chance = expected.isEmpty || !isLetter ? 0 : Pen.weight * log(Double(expected[String(sign)] ?? 0) + Pen.unlikely)
			return (sign, Double(scores[from + i]) + chance)
		}
		// Erased just before: it was read wrong, and would be again.
		return marks.filter { $0.sign != wrong }.enumerated().sorted {
			$0.element.score == $1.element.score ? $0.offset < $1.offset : $0.element.score > $1.element.score
		}.map(\.element.sign)
	}

	/// Backspace: the letter not ended goes at once; after a letter, that one is not read again for the same drawing.
	func back() -> Bool {
		if strokes.isEmpty {
			(wrong, wrote) = (wrote, nil)
			return false
		}
		clear()
		return true
	}

	func end() {
		pause.stop()
		if strokes.isEmpty {
			wrote = nil
			return
		}
		let text = read.first
		(strokes, read, wrong) = ([], [], nil)
		if let text { host?.wrote(String(text)) } else { host?.refused() }
		wrote = text ?? wrote
	}

	func clear() {
		pause.stop()
		(strokes, read, wrote, wrong) = ([], [], nil, nil)
	}

	var offers: [String] { read.prefix(Pen.shown).map(String.init) }
}

/// What the network reads of a drawing, as in pen-net.cjs: the lines on a grid, then what tells the whole.
enum PenDrawing {
	private static let grid = Tuning.Pen.grid
	private static let turns = Tuning.Pen.turns
	private static let cuts = Float(Tuning.Pen.cuts)
	private static let cells = grid * grid * turns
	private static let manyStrokes = Tuning.Pen.manyStrokes
	private static let long = Float(Tuning.Pen.long)
	private static let inside = Float(grid - 1) - 1e-6

	/// Nil when only a point was touched.
	static func features(_ strokes: [[SIMD2<Float>]]) -> [Float]? {
		let points = strokes.joined()
		guard let start = points.first else { return nil }
		let low = points.reduce(start) { pointwiseMin($0, $1) }
		let high = points.reduce(start) { pointwiseMax($0, $1) }
		let size = high - low
		let side = max(size.x, size.y)
		if side == 0 { return nil }
		let middle = (low + high) / 2
		func place(_ point: SIMD2<Float>) -> SIMD2<Float> { (point - middle) / side }
		var out = [Float](repeating: 0, count: cells)
		var total: Float = 0
		for stroke in strokes {
			for (one, two) in zip(stroke, stroke.dropFirst()) {
				let from = place(one)
				let way = place(two) - from
				let length = Float(Stroke.length(way.x, way.y))
				if length == 0 { continue }
				total += length
				let steps = Int((length * cuts).rounded(.up))
				let turn = Float((atan2(Double(way.y), Double(way.x)) / (2 * .pi) + 1) * Double(turns)).truncatingRemainder(dividingBy: Float(turns))
				for step in 0..<steps {
					lay(&out, from + 0.5 + way * ((Float(step) + 0.5) / Float(steps)), turn, length / Float(steps))
				}
			}
		}
		out = out.map { $0.squareRoot() }
		let (first, last) = (place(start), place(strokes.last!.last!))
		return out + [
			first.x, first.y, last.x, last.y, size.x / side - 0.5, size.y / side - 0.5,
			Float(min(strokes.count, manyStrokes)) / Float(manyStrokes), min(total, long) / long
		]
	}

	/// Lays one step of a line on the four cells around it and on the two directions near its own.
	private static func lay(_ out: inout [Float], _ at: SIMD2<Float>, _ turn: Float, _ length: Float) {
		let column = min(max(at.x * Float(grid) - 0.5, 0), inside)
		let row = min(max(at.y * Float(grid) - 0.5, 0), inside)
		let (left, top, first) = (Int(column), Int(row), Int(turn) % turns)
		let beyond = turn - Float(Int(turn))
		for (down, vertical) in [(0, 1 - row + Float(top)), (1, row - Float(top))] {
			for (across, horizontal) in [(0, 1 - column + Float(left)), (1, column - Float(left))] {
				let cell = ((top + down) * grid + left + across) * turns
				let share = length * horizontal * vertical
				out[cell + first] += share * (1 - beyond)
				out[cell + (first + 1) % turns] += share * beyond
			}
		}
	}
}
