// apps/ergoptia/src/ios/src/core/Aims.swift

import Foundation

/// Where this user touches each key, and the areas moved there; the drawing never moves. Only two numbers and a count are
/// kept for each key, never what was typed.
public final class Aims {
	/// The mean of the touches of a key, from its middle, in keys and in rows.
	struct Spot: Codable, Equatable {
		var count = 0
		var x: Float = 0
		var y: Float = 0

		mutating func add(_ dx: Float, _ dy: Float, memory: Int) {
			count = min(memory, count + 1)
			x += (dx - x) / Float(count)
			y += (dy - y) / Float(count)
		}
	}

	/// What is learned in one place: a layout, on one screen, for one hand or both.
	struct Place: Codable, Equatable {
		var touches = 0
		var keys: [String: Spot] = [:]
	}

	/// A touch that waits for the end of its word, which may tell that another key was meant.
	private struct Touch {
		var code: String
		let letter: String
		let x, y: Float
		var dx, dy: Float
	}

	private static let (shared, most, far) = (Float(Tuning.Turns.shared), Float(Tuning.Aims.most), Float(Tuning.Aims.far))
	private var places: [String: Place]
	private var name = ""
	private var listens = false
	private var pending: [Touch] = []
	/// How many touches the areas were computed from.
	private var measured = -1
	private var moved: [String: (x: Float, y: Float)] = [:]
	/// How far a key without a touch of its own moves.
	private var habit: (x: Float, y: Float) = (0, 0)
	/// Whether something was learned since this keyboard opened.
	public private(set) var hasLearned = false
	/// Changes with the areas.
	private(set) var turn = 0

	private var place: Place { places[name] ?? Place() }
	/// How many touches are known here.
	var touches: Int { place.touches }
	func spot(_ code: String) -> Spot? { place.keys[code] }

	/// - Parameter kept: What an earlier keyboard wrote, or nil.
	init(kept: Data?) throws {
		places = try kept.map { try JSONDecoder().decode([String: Place].self, from: $0) } ?? [:]
	}

	/// What a file holds, when it is whole: a mean of no touch at all would move a key nowhere.
	public static func checked(_ data: Data) throws -> Data {
		let places = try JSONDecoder().decode([String: Place].self, from: data)
		let isWhole = places.values.allSatisfy { place in
			place.touches >= 0 && place.keys.values.allSatisfy { $0.count > 0 && abs($0.x) < 2 && abs($0.y) < 2 }
		}
		guard isWhole else { throw KeyboardDataError("touches out of range") }
		return data
	}

	/// What to keep.
	public func encoded() throws -> Data { try JSONEncoder().encode(places) }

	/// The keyboard is now this one, in this place.
	func move(to name: String) {
		guard name != self.name else { return }
		settle()
		self.name = name
		measure()
	}

	/// Another field: whether it may be learned from. The areas only move here, never under the finger.
	func start(learns: Bool) {
		settle()
		listens = learns
		if measured != place.touches { measure() }
	}

	/// Whether the areas have moved.
	var isReady: Bool { place.touches >= Tuning.Turns.least }

	private func measure() {
		let place = place
		measured = place.touches
		if !moved.isEmpty || isReady { turn += 1 }
		(moved, habit) = ([:], (0, 0))
		let all = Float(place.keys.values.reduce(0) { $0 + $1.count })
		guard isReady, all > 0 else { return }
		let x = place.keys.values.reduce(0) { $0 + Float($1.count) * $1.x } / all
		let y = place.keys.values.reduce(0) { $0 + Float($1.count) * $1.y } / all
		func most(_ value: Float) -> Float { max(-Aims.most, min(Aims.most, value)) }
		// A key touched seldom moves as the keyboard as a whole does.
		habit = (most(x), most(y))
		moved = place.keys.mapValues {
			let (own, all) = (Float($0.count), Float($0.count) + Aims.shared)
			return (most((own * $0.x + Aims.shared * x) / all), most((own * $0.y + Aims.shared * y) / all))
		}
	}

	/// How far the area of a key moves, in keys and in rows; only the keys of the layout do.
	func shift(_ key: Key) -> (x: Float, y: Float) {
		guard !moved.isEmpty, key.kind == .character, let code = key.code else { return (0, 0) }
		return moved[code] ?? habit
	}

	// ======= Learning =======

	/// A finger wrote a letter with this key, at this place of the keyboard.
	func touch(_ key: Key, _ letter: String, x: Float, y: Float) {
		guard listens, let code = key.code else { return }
		if pending.count == Tuning.Turns.pending { settle() }
		pending.append(
			Touch(code: code, letter: Casing.lower(letter), x: x, y: y, dx: x - key.x - key.width / 2, dy: y - key.y - key.height / 2))
	}

	/// The last letter was erased: nobody knows which key that touch meant.
	func erase() { _ = pending.popLast() }

	/// The word is finished as it was typed.
	func settle() {
		for touch in pending where abs(touch.dx) < Aims.far && abs(touch.dy) < Aims.far {
			places[name, default: Place()].keys[touch.code, default: Spot()].add(touch.dx, touch.dy, memory: Tuning.Turns.memory)
			places[name]!.touches += 1
			hasLearned = true
		}
		pending = []
	}

	/// The word was corrected: a letter that became its neighbor was a touch of that neighbor.
	/// - Parameter keys: The key that writes each letter alone.
	func mend(_ typed: String, into good: String, keys: [String: Key]) {
		let (typed, good) = (typed.map { Casing.lower(String($0)) }, good.map { Casing.lower(String($0)) })
		var end = pending.count
		// The sign that ended the word may have been touched too.
		if let last = pending.last, last.letter != typed.last { end -= 1 }
		let from = end - typed.count
		if from >= 0, typed.count == good.count {
			for (i, letter) in typed.enumerated() {
				var touch = pending[from + i]
				if touch.letter != letter { break }
				guard good[i] != letter, let key = keys[good[i]] else { continue }
				let (dx, dy) = (touch.x - key.x - key.width / 2, touch.y - key.y - key.height / 2)
				// Further, the hand knew its key and the mind did not: letters swapped, an accent forgotten.
				guard abs(dx) < Aims.far, abs(dy) < Aims.far else { continue }
				(touch.code, touch.dx, touch.dy) = (key.code!, dx, dy)
				pending[from + i] = touch
			}
		}
		settle()
	}
}
