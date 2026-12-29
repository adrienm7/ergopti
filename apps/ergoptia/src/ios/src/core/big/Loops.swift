// apps/ergoptia/src/ios/src/core/big/Loops.swift

import Foundation

/// Follows a finger around the circle where it rests. A loop leaves by one side, turns and comes back: its side and its
/// turn name what it writes. The finger may stay down, so one line holds many of them (Loop.java).
public struct Loop: Sendable {
	/// How the loops are counted: their sides, and how many of them the longest turn passes.
	public struct Ring: Equatable, Sendable {
		public let sides, most: Int

		/// How many turns each side has: none, and both ways.
		public var turns: Int { 2 * most + 1 }
		/// How wide a side is, in radians.
		var side: Double { 2 * .pi / Double(sides) }

		/// The turn of a loop, in sides, over 0 clockwise.
		func turn(_ loop: Int) -> Int { loop % turns - most }
		/// The side it leaves by, clockwise from the top.
		func start(_ loop: Int) -> Int { loop / turns }
	}

	/// A finger is back a little inside the circle, or trembling on its line would write.
	private static let back = 0.85
	/// A fast finger is followed in steps of this many radii.
	private static let step = 0.125

	private let ring: Ring
	private let center: SIMD2<Float>
	private let rest: Float
	private var at: SIMD2<Float>
	/// Whether it is out of the circle.
	public private(set) var isOut = false
	private var wrote = false
	/// Where it left and where it is, in radians from the top, clockwise; whole turns are counted.
	private var from = 0.0
	private var angle = 0.0

	/// - Parameters:
	///   - rest: The radius of the circle.
	///   - at: Where the finger fell.
	public init(_ ring: Ring, center: SIMD2<Float>, rest: Float, at: SIMD2<Float>) {
		(self.ring, self.center, self.rest, self.at) = (ring, center, rest, at)
		_ = follow()
	}

	/// The loops ended on the way to a point, each its place among the letters, or nil when it turned farther than any;
	/// empty for most points.
	public mutating func to(_ point: SIMD2<Float>) -> [Int?] {
		var ended: [Int?] = []
		let start = at
		let way = point - start
		let steps = max(1, Int((Stroke.length(way.x, way.y) / (Loop.step * Double(rest))).rounded(.up)))
		for i in 1...steps {
			at = start + way * Float(i) / Float(steps)
			let before = now
			if follow() {
				wrote = true
				ended.append(before)
			}
		}
		return ended
	}

	/// Whether this point ends a loop.
	private mutating func follow() -> Bool {
		let away = at - center
		let far = Stroke.length(away.x, away.y)
		if isOut, far < Loop.back * Double(rest) {
			isOut = false
			return true
		}
		if !isOut, far <= Double(rest) { return false }
		let here = atan2(Double(away.x), Double(-away.y))
		if isOut { angle += (here - angle).remainder(dividingBy: 2 * .pi) } else { (from, angle) = (here, here) }
		isOut = true
		return false
	}

	private func side(_ angle: Double) -> Int { Int((angle / ring.side + 0.5).rounded(.down)) }

	/// What the finger would write if it came back now, or nil: it rests, or turned farther than any letter.
	public var now: Int? {
		guard isOut else { return nil }
		let start = side(from)
		let turn = side(angle) - start
		if abs(turn) > ring.most { return nil }
		return (start % ring.sides + ring.sides) % ring.sides * ring.turns + turn + ring.most
	}

	/// Whether it wrote and is back: lifting it then ends a word.
	public var ends: Bool { wrote && !isOut }
}

/// Letters written by loops around a circle: Loop follows the finger, this knows what each loop writes (Loops.java).
final class Loops: Way {
	/// What the loops write, as both phones read it.
	struct Table: Decodable, Sendable {
		private let sides, most: Int
		private let letters, signs: [String]

		var ring: Loop.Ring { Loop.Ring(sides: sides, most: most) }

		/// What a loop on this key writes.
		func text(_ value: String, _ loop: Int) -> String { (Signal.of(value).first == Loops.letters ? letters : signs)[loop] }

		/// How each text is written, for who learns.
		var guide: [(text: String, how: String)] { letters.enumerated().map { ($1, how($0)) } }

		private func how(_ loop: Int) -> String {
			let turn = ring.turn(loop)
			let turned = turn == 0
				? "" : ", tourner \(Loops.turns[abs(turn) - 1]) \(turn > 0 ? "dans le sens des aiguilles d’une montre" : "dans l’autre sens")"
			return "sortir \(Loops.sides[ring.start(loop)])\(turned), revenir"
		}
	}

	/// The two sets, as the board names them: letters, or digits and signs once their key is on.
	private static let letters: Character = "@"
	private static let signs: Character = "%"
	/// After the set: a finger that lifts, a loop that is no letter, and the first of the loops.
	private static let lifted: Character = "."
	private static let lost: Character = "?"
	private static let first = Unicode.Scalar("A").value
	private static let sides = [
		"en haut", "en haut à droite", "en bas à droite", "en bas", "en bas à gauche", "en haut à gauche"
	]
	private static let turns = ["d’un secteur", "de deux secteurs", "de trois secteurs"]

	private let table: Table
	private let isSpaced: Bool
	private weak var host: WayHost?

	/// - Parameter isSpaced: Whether lifting the finger after a letter writes a space.
	init(_ table: Table, isSpaced: Bool, host: WayHost) { (self.table, self.isSpaced, self.host) = (table, isSpaced, host) }

	/// Whether loops are drawn on this key.
	static func draws(_ value: String) -> Bool { Signal.isOne(value) && [letters, signs].contains(Signal.of(value).first) }

	/// The value of a loop that ended on this key, or of one that is no letter.
	static func ended(_ value: String, _ loop: Int?) -> String {
		value + String(loop.map { Character(Unicode.Scalar(first + UInt32($0))!) } ?? lost)
	}

	static func lifted(_ value: String) -> String { value + String(lifted) }

	static func spoken(_ value: String) -> String {
		"Cercle d’où une boucle écrit " + (Signal.of(value).first == letters ? "une lettre" : "un chiffre ou un signe")
	}

	func takes(_ signal: String) {
		// A screen reader pressed the area, which draws nothing.
		guard signal.count > 1, let sign = signal.unicodeScalars.last else { return }
		switch Character(sign) {
		case Loops.lifted: if isSpaced { host?.wrote(" ") }
		case Loops.lost: host?.refused()
		default: host?.wrote(table.text(Signal.value(signal), Int(sign.value - Loops.first)))
		}
	}

	func back() -> Bool { false }
	func end() {}
	func clear() {}
	var offers: [String] { [] }
}

/// Where the area of the loops shows each letter: in a side, the one in the middle goes straight out and back; the farther
/// one stands, on the right or on the left, the longer that turn is (LoopFace.java).
public struct LoopFace: Sendable {
	/// How far the letters stand by the length of their turn, and how high they are, as shares of half the area.
	private static let far: [Float] = [0.5, 0.64, 0.79, 0.92]
	private static let size: [Float] = [0.17, 0.15, 0.135, 0.125]
	/// How far aside each turn moves its letter, in radians.
	private static let aside = 8 * Double.pi / 180
	/// The size of the letter chosen, and the radius of what rings it, as shares of half the area.
	private static let chosen: Float = 0.36
	private static let ring: Float = 0.1

	/// A letter of the area.
	public struct Letter: Sendable {
		public let text: String
		public let at: SIMD2<Float>
		public let size: Float
		/// Whether its loop goes straight out and back.
		public let isStraight: Bool
	}

	public let center: SIMD2<Float>
	public let rest: Float
	private let half: Float
	private let table: Loops.Table

	init(_ table: Loops.Table, center: SIMD2<Float>, half: Float, rest: Float) {
		(self.table, self.center, self.half, self.rest) = (table, center, half, rest)
	}

	public var ring: Loop.Ring { table.ring }
	public var chosenSize: Float { LoopFace.chosen * half }
	public var ringRadius: Float { LoopFace.ring * half }

	private func point(_ angle: Double, _ far: Float) -> SIMD2<Float> {
		center + SIMD2(far * Float(sin(angle)), -far * Float(cos(angle)))
	}

	/// The lines between the sides.
	public var lines: [(from: SIMD2<Float>, to: SIMD2<Float>)] {
		(0..<ring.sides).map { side in
			let angle = (Double(side) + 0.5) * ring.side
			return (point(angle, rest), point(angle, half))
		}
	}

	/// The letter of a loop on a key.
	public func letter(_ value: String, _ loop: Int, isCapital: Bool) -> Letter {
		let turn = ring.turn(loop)
		let angle = Double(ring.start(loop)) * ring.side + Double(turn) * LoopFace.aside
		let text = table.text(value, loop)
		return Letter(
			text: isCapital ? Casing.upper(text) : text, at: point(angle, LoopFace.far[abs(turn)] * half),
			size: LoopFace.size[abs(turn)] * half, isStraight: turn == 0)
	}

	/// Every letter of a key.
	public func letters(_ value: String, isCapital: Bool) -> [Letter] {
		(0..<ring.sides * ring.turns).map { letter(value, $0, isCapital: isCapital) }
	}
}
