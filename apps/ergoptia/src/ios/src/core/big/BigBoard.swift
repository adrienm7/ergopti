// apps/ergoptia/src/ios/src/core/big/BigBoard.swift

import ErgoptiDictionary
import Foundation

/// A rectangle of the screen, in points.
public struct Area: Sendable {
	public let left, top, width, height: Float

	public init(left: Float, top: Float, width: Float, height: Float) {
		(self.left, self.top, self.width, self.height) = (left, top, width, height)
	}

	public var middle: SIMD2<Float> { SIMD2(left + width / 2, top + height / 2) }
	/// The radius of a circle inside it.
	public var half: Float { min(width, height) / 2 }
}

/// A board of few big keys, each with a letter in its middle and others at its sides. It comes with a layout, whose codes
/// name a key and a side: « k3 » is the touch of the fourth key, « k3ne » its slide up and right. Everything that knows a
/// layout therefore knows a board. The data are those of the Android keyboard, and the rules those of Big.java.
public struct BigBoard: Decodable, Sendable {
	/// The sides as a layout names them, clockwise from the top.
	public static let sides = Tuning.Big.sides

	enum Shape: String, Decodable, Sendable {
		case rectangle, hexagon, disc, sector
	}

	/// How to draw the outline of a key. The angles are in radians, clockwise from the right as UIKit counts them.
	public enum Outline: Equatable, Sendable {
		case rectangle
		case lines([SIMD2<Float>])
		case disc(center: SIMD2<Float>, radius: Float)
		/// The outer arc goes from `from` over `wide`; the inner one comes back over `near`.
		case sector(center: SIMD2<Float>, outer: Float, inner: Float, from: Double, wide: Double, nearFrom: Double, near: Double)
	}

	/// A key, in columns and rows.
	private struct Place: Decodable, Sendable {
		let x, y, w, h: Float
		let does: String?
		let shape: Shape?
		/// Of a sector: where its middle points and how much of the circle it takes, in turns; and where it begins, in rows.
		let turn, share: Double?
		let inner: Float?
		/// The sides drawn only while a finger rests on the key, so that the others are found first.
		let seldom: [String]?
	}

	private enum CodingKeys: String, CodingKey {
		case columns, rows, row, most, split, guess, way, keys, data
	}

	/// The nearest side with a letter is meant, when it is at most this far from where the finger went, in eighths of a
	/// turn: a side without a letter gives its angle to its neighbors, but a slide the other way is only a touch that slipped.
	private static let near = Double(Tuning.Big.near)
	/// Where the letter of a side is written, from the middle of its key, as a share of half the key.
	private static let rim = Float(Tuning.Big.rim)
	private static let corner = Float(Tuning.Big.corner)
	private static let tight = Float(Tuning.Big.tight)
	/// Between two rows, a finger is this many times surer than between two columns.
	private static let upright = Float(Tuning.Big.upright)
	/// Half the space between two sectors, in columns.
	private static let gap = Float(Tuning.Big.gap)
	/// The share of the space bar that the key which changes the keyboard takes, where iOS shows none of its own.
	private static let globe = Float(Tuning.Big.globe)

	public let columns, rows: Float
	/// Where the keys of the right hand begin, or 0 when both hands share the keys.
	private let split: Float
	/// The height of a row and the most a column widens to, in points.
	public let row, most: Float
	/// Whether a touch means any letter of its key, and the word is found among the words.
	public let guesses: Bool
	/// What makes letters of its signals, or nil when each key writes.
	public let way: WayKind?
	/// What each signal means, for the ways that have signals.
	private(set) var signals: Signals?
	private let places: [Place]
	private let seldom: Set<String>

	public init(from decoder: Decoder) throws {
		let box = try decoder.container(keyedBy: CodingKeys.self)
		columns = try box.decode(Float.self, forKey: .columns)
		rows = try box.decode(Float.self, forKey: .rows)
		row = try box.decode(Float.self, forKey: .row)
		most = try box.decode(Float.self, forKey: .most)
		split = try box.decodeIfPresent(Float.self, forKey: .split) ?? 0
		guesses = try box.decodeIfPresent(Bool.self, forKey: .guess) ?? false
		way = try box.decodeIfPresent(WayKind.self, forKey: .way)
		signals = try way.flatMap { try $0.read(box, .data) }
		let places = try box.decode([Place].self, forKey: .keys)
		self.places = places
		seldom = Set(places.enumerated().flatMap { key, place in (place.seldom ?? []).map { BigBoard.code(key) + $0 } })
		for does in places.compactMap(\.does) where KeyKind(rawValue: does) == nil {
			throw KeyboardDataError("no key does « \(does) »")
		}
	}

	/// Gives a board of braille the code its cells are read in; the others have what they need.
	mutating func read(_ code: () throws -> BrailleCode) rethrows {
		if way == .braille { signals = .braille(try code()) }
	}

	private static func code(_ key: Int) -> String { "k\(key)" }

	/// The number of the key a code names.
	private static func number(_ code: String) -> Int {
		guard let number = Int(code.dropFirst().prefix { $0.isASCII && $0.isNumber }) else { preconditionFailure("no key \(code)") }
		return number
	}

	// ======= Where the keys go =======

	/// Whether each hand has keys of its own.
	var isHalved: Bool { split > 0 }

	/// How wide a column is when the keys share this width: they stop growing on a wide screen.
	public func column(_ width: Float) -> Float { min(most, width / columns) }

	/// Every key where it stands.
	/// - Parameters:
	///   - gap: The columns between the two hands.
	///   - isMirrored: Whether the left hand holds it: everything is as in a mirror.
	///   - needsGlobe: Whether iOS shows no key of its own to change the keyboard: Apple then requires one.
	func keys(gap: Float, isMirrored: Bool, needsGlobe: Bool) -> [Key] {
		let isMirrored = isMirrored && !isHalved
		return places.enumerated().flatMap { number, place in
			let x = isMirrored ? columns - place.x - place.w : place.x + (isHalved && place.x >= split ? gap : 0)
			let kind = place.does.flatMap(KeyKind.init) ?? .character
			var key = Key(kind: kind, code: place.does == nil ? BigBoard.code(number) : nil, text: nil, x: x, y: place.y, width: place.w)
			key.height = place.h
			guard kind == .space, needsGlobe else { return [key] }
			var globe = Key(kind: .globe, code: nil, text: nil, x: x, y: place.y, width: place.w * BigBoard.globe)
			globe.height = place.h
			key.x += globe.width
			key.width -= globe.width
			return [globe, key]
		}
	}

	private func place(_ key: Key) -> Place? {
		key.kind == .character ? key.code.map { places[BigBoard.number($0)] } : nil
	}

	private func shape(_ place: Place?) -> Shape { place?.shape ?? .rectangle }

	/// Where a sector points, in radians from the top, clockwise.
	private func pointed(_ place: Place, _ isMirrored: Bool) -> Double { (isMirrored ? -1 : 1) * (place.turn ?? 0) * 2 * .pi }

	/// How many points a sector stays away from the middle of its circle.
	private func inner(_ place: Place, _ unit: SIMD2<Float>) -> Float { (place.inner ?? 0) * min(unit.x, unit.y) }

	/// Whether a letter is drawn only while a finger rests on its key.
	public func isSeldom(_ code: String) -> Bool { seldom.contains(code) }

	/// Whether a key leaves its letters less room than a rectangle or a hexagon does.
	public func isNarrow(_ key: Key) -> Bool { shape(place(key)) == .sector }

	/// How far a point is from a key, 0 inside.
	/// - Parameters:
	///   - area: Where the key is drawn.
	///   - unit: The size of one column and one row, in points.
	func distance(_ key: Key, _ area: Area, unit: SIMD2<Float>, isMirrored: Bool, to point: SIMD2<Float>) -> Float {
		let away = point - area.middle
		let place = place(key)
		let half = area.half
		switch shape(place) {
		case .rectangle:
			let over = SIMD2(max(0, abs(away.x) - area.width / 2), max(0, abs(away.y) - area.height / 2))
			return Float(Stroke.length(over.x, BigBoard.upright * over.y))
		case .hexagon:
			// The two upright sides, then the four slanted ones, whatever the hexagon is stretched to.
			let slope = area.height / 4 / (area.width / 2)
			let reach = abs(away.y) + slope * abs(away.x) - area.height / 2
			return max(0, max(abs(away.x) - area.width / 2, reach / Float(Stroke.length(1, slope))))
		case .disc: return max(0, Float(Stroke.length(away.x, away.y)) - half)
		case .sector:
			let far = Float(Stroke.length(away.x, away.y))
			let off = (atan2(Double(away.x), Double(-away.y)) - pointed(place!, isMirrored)).remainder(dividingBy: 2 * .pi)
			let beside = max(0, abs(off) - .pi * (place!.share ?? 0))
			return Float(max(beside * Double(far), Double(max(inner(place!, unit) - far, far - half))))
		}
	}

	/// Half of what a key has around its middle.
	private func depth(_ place: Place, _ area: Area, _ unit: SIMD2<Float>) -> Float {
		shape(place) == .sector ? (area.half - inner(place, unit)) / 2 : area.half
	}

	/// Where the letter of the touch is written.
	public func middle(_ key: Key, _ area: Area, unit: SIMD2<Float>, isMirrored: Bool) -> SIMD2<Float> {
		guard let place = place(key), shape(place) == .sector else { return area.middle }
		let angle = pointed(place, isMirrored)
		let far = area.half - depth(place, area, unit)
		return area.middle + SIMD2(far * Float(sin(angle)), -far * Float(cos(angle)))
	}

	/// The place of a side in a key: where its letter is drawn, and where a screen reader finds it.
	public func spot(_ key: Key, _ side: Int, _ area: Area, unit: SIMD2<Float>, isMirrored: Bool) -> SIMD2<Float> {
		guard let place = place(key) else { return area.middle }
		let angle = Double(side) * 2 * .pi / Double(Stroke.sides)
		let toward = SIMD2(Float(sin(angle)), Float(-cos(angle)))
		let middle = middle(key, area, unit: unit, isMirrored: isMirrored)
		if shape(place) == .rectangle {
			// A corner is as near to the edges as a side is.
			func whole(_ share: Float) -> Float { (share * 2).rounded().sign(orZero: share) }
			return middle + SIMD2(whole(toward.x) * BigBoard.corner * area.width / 2, whole(toward.y) * BigBoard.rim * area.height / 2)
		}
		return middle + toward * (shape(place) == .sector ? BigBoard.tight : BigBoard.rim) * depth(place, area, unit)
	}

	/// The outline of a key.
	public func outline(_ key: Key, _ area: Area, unit: SIMD2<Float>, isMirrored: Bool) -> Outline {
		guard let place = place(key) else { return .rectangle }
		let (center, half) = (area.middle, area.half)
		switch shape(place) {
		case .rectangle: return .rectangle
		case .disc: return .disc(center: center, radius: half)
		case .hexagon:
			let (w, h) = (area.width / 2, area.height / 2)
			return .lines([(0, -h), (w, -h / 2), (w, h / 2), (0, h), (-w, h / 2), (-w, -h / 2)].map { center + SIMD2($0, $1) })
		case .sector:
			let gap = BigBoard.gap * unit.x
			let inner = inner(place, unit) + gap
			let share = 2 * .pi * (place.share ?? 0)
			let start = pointed(place, isMirrored) - .pi / 2 - share / 2
			// The gap between two sectors is as wide near the middle as at the rim.
			let (cut, thin) = (Double(gap / half), Double(gap / inner))
			return .sector(
				center: center, outer: half, inner: inner, from: start + cut, wide: share - 2 * cut, nearFrom: start + share - thin,
				near: 2 * thin - share)
		}
	}

	// ======= What a gesture writes =======

	/// The code of a side of a key, as the finger sees it.
	public func side(_ key: Key, _ side: Int, isMirrored: Bool) -> String {
		(key.code ?? "") + BigBoard.sides[isMirrored ? (Stroke.sides - side) % Stroke.sides : side]
	}

	/// What a code writes on a level: the digits have no capitals.
	public func value(_ code: String, _ level: Layout.Level, in layout: Layout) -> String? {
		layout.value(code, level) ?? (level == [.shift, .altgr] ? layout.value(code, .altgr) : nil)
	}

	/// What a gesture means: the code of the key itself when no letter is on that side, else that of the side, with how far
	/// from it the finger went.
	func meant(
		_ key: Key, _ stroke: Stroke, _ level: Layout.Level, in layout: Layout, turns: Turns, isMirrored: Bool
	) -> (code: String, slid: (side: Int, away: Double)?) {
		guard let own = key.code, !stroke.staysOnKey else { return (key.code ?? "", nil) }
		var best: (code: String, slid: (side: Int, away: Double)?) = (own, nil)
		var least = BigBoard.near
		let way = stroke.side
		for side in 0..<Stroke.sides {
			let off = (way - Double(side)).remainder(dividingBy: Double(Stroke.sides))
			let turned = abs(off - turns.of(side))
			let code = self.side(key, side, isMirrored: isMirrored)
			if turned < least, value(code, level, in: layout) != nil { (least, best) = (turned, (code, (side, off))) }
		}
		return best
	}

	// ======= What the word engine reads =======

	/// The sides with letters are a quarter of a turn apart. Two slides to neighboring sides stand for the word engine as far
	/// apart as two keys side by side on a usual keyboard, being as easily taken one for the other. A big key is itself
	/// farther than any slide reaches, since nobody touches the wrong one that often.
	private static let out = Float(1 / 2.0.squareRoot())
	private static let apart = 2 * out + 1

	/// The letters, each as a key of its own where only the gestures that miss it by little come near.
	func neighbours(_ keys: [Key], in layout: Layout, isMirrored: Bool) -> [KeyNeighbours.Key] {
		keys.flatMap { key -> [KeyNeighbours.Key] in
			// No slide is taken for the space bar.
			if key.kind == .space {
				return [.init(letter: BigBoard.space, left: 0, top: BigBoard.apart, width: BigBoard.apart, height: 1)]
			}
			guard key.kind == .character, let own = key.code else { return [] }
			return (-1..<Stroke.sides).compactMap { side in
				let code = side < 0 ? own : self.side(key, side, isMirrored: isMirrored)
				guard let value = layout.value(code, []), value.utf16.count == 1, let letter = value.utf16.first else { return nil }
				let at = seat(own, side < 0 ? nil : Double(side))
				return .init(letter: letter, left: at.x - 0.5, top: at.y - 0.5, width: 1, height: 1)
			}
		}
	}

	private static let space = " ".utf16.first!

	private func seat(_ code: String, _ side: Double?) -> SIMD2<Float> {
		let middle = SIMD2(Float(BigBoard.number(code)) * BigBoard.apart, 0)
		guard let side else { return middle }
		let angle = side * 2 * .pi / Double(Stroke.sides)
		return middle + SIMD2(BigBoard.out * Float(sin(angle)), -BigBoard.out * Float(cos(angle)))
	}

	/// Where a gesture fell among those keys: between two sides when the finger went between them.
	func fell(_ code: String, _ stroke: Stroke) -> (x: Float, y: Float) {
		let at = seat(code, stroke.staysOnKey ? nil : stroke.side)
		return (at.x, at.y)
	}
}

extension Float {
	/// 1 or -1 as the other number is, or 0 when this one is.
	fileprivate func sign(orZero other: Float) -> Float { self == 0 ? 0 : other < 0 ? -1 : 1 }
}
