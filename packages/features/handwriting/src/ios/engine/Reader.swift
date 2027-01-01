// packages/features/handwriting/src/ios/engine/Reader.swift

import Foundation

/// Reads ink: the network tells the signs of each frame, then the words of the languages choose among what it saw. The
/// search and the figures of Reader.java, whose cases it replays.
public final class Reader {
	/// What one point of the score of a word gives, and what a word no language knows costs.
	private static let score = Float(Figures.Reader.score)
	private static let unknown = Float(Figures.Reader.unknown)
	/// What an accent left out costs, and a capital where none was expected.
	private static let bare = Float(Figures.Reader.bare)
	private static let capital = Float(Figures.Reader.capital)
	/// A word this much worse than the best one found is not looked for.
	private static let beam = Float(Figures.Reader.beam)
	private static let never = Float(Figures.Reader.never)
	private static let longest = Figures.Reader.longest
	private static let apostrophe = "’".utf16.first!
	private static let typed = "'".utf16.first!
	private static let space = " ".utf16.first!

	/// One way to read a word, and what it costs: the least is the likeliest.
	public struct Reading: Sendable {
		public let text: String
		public let cost: Float
		/// How many letters what is elided takes, its apostrophe included: 2 in « l’eau », else 0.
		public let elided: Int

		public init(text: String, cost: Float, elided: Int = 0) {
			self.text = text
			self.cost = cost
			self.elided = elided
		}
	}

	/// One word of the ink: its readings, the likeliest first, and where it stands.
	public struct Word: Sendable {
		public let readings: [Reading]
		/// Whether a space comes before it, and from where to where it goes, in the unit of the ink.
		public let apart: Bool
		public let left: Double
		public let right: Double

		public init(readings: [Reading], apart: Bool, left: Double, right: Double) {
			self.readings = readings
			self.apart = apart
			self.left = left
			self.right = right
		}
	}

	private let net: Net
	private let outputs: Int
	/// Where each sign is, and which ones may stand in a word or are digits.
	private let places: [UInt16: Int]
	private let worded: [Bool]
	private let digits: [Bool]

	/// The page being read: what each sign costs at each frame.
	private var costs: [Float] = []
	/// The part of it being read, and the least that the frames after each one cost.
	private var from = 0
	private var frames = 0
	private var rest: [Float] = []
	/// By depth, a row of `wide` numbers: what the letters so far cost when the last one, or nothing, is at each frame.
	private var on: [Float] = []
	private var off: [Float] = []
	private var wide = 0
	private static let rows = longest + Figures.Reader.spare
	private var path = [UInt16](repeating: 0, count: Reader.longest)
	private var found: [Reading] = []
	private var limit = Reader.never
	private var most = 1
	/// While what is elided is walked, the words that may follow it; then how many letters it took.
	private var words: (any Tree)?
	private var elided = 0

	/// - Parameter model: What train_handwriting.py wrote.
	public init(model: [UInt8]) throws {
		net = try Net(model)
		outputs = net.signs.count
		places = Dictionary(uniqueKeysWithValues: net.signs.enumerated().map { ($1, $0) })
		let scalars = net.signs.map { Unicode.Scalar($0)! }
		digits = scalars.map { $0.properties.generalCategory == .decimalNumber }
		worded = scalars.map {
			switch $0.properties.generalCategory {
			case .uppercaseLetter, .lowercaseLetter, .otherLetter, .nonspacingMark, .decimalNumber: true
			default: $0.value == UInt32(Reader.typed)
			}
		}
	}

	/// The words of this ink, from first to last.
	/// - Parameters:
	///   - least: The smallest height a small letter may have, in the unit of the ink.
	///   - most: How many readings of each word are wanted.
	public func read(_ ink: Ink, least: Double, most: Int, in trees: [any Tree]) -> [Word] {
		if ink.strokes.isEmpty { return [] }
		let all = Frames(ink.strokes, least: least)
		costs = net.read(all).map { -$0 }
		self.most = most
		let n = all.count
		var signs = [Int](repeating: 0, count: n)
		for t in 0..<n { for s in 1..<outputs where cost(t, s) < cost(t, signs[t]) { signs[t] = s } }
		var words: [Word] = []
		var start = 0
		// A space ends a word; so do its frames, which belong to none.
		for t in 0...n {
			if t < n, net.signs[signs[t]] != Reader.space { continue }
			let readings = word(signs, start, t, trees)
			if !readings.isEmpty {
				let part = all.xs[start..<t]
				words.append(Word(readings: readings, apart: !words.isEmpty, left: part.min()!, right: part.max()!))
			}
			start = t + 1
		}
		costs = []
		return words
	}

	private func cost(_ frame: Int, _ sign: Int) -> Float { costs[frame * outputs + sign] }

	/// The likeliest first; of two as likely, the first by its letters, as Java compares them.
	private static func before(_ a: Reading, _ b: Reading) -> Bool {
		a.cost != b.cost ? a.cost < b.cost : a.text.utf16.lexicographicallyPrecedes(b.text.utf16)
	}

	/// The readings of what stands between two spaces: its letters by the words, its digits and signs as they are.
	private func word(_ signs: [Int], _ start: Int, _ end: Int, _ trees: [any Tree]) -> [Reading] {
		var readings: [Reading]?
		var t = start
		while t < end {
			while t < end, signs[t] == 0 { t += 1 }
			if t == end { break }
			let first = t
			var last = t
			var count = (letters: 0, digits: 0)
			let isWord = worded[signs[t]]
			while t < end {
				if signs[t] != 0 {
					if worded[signs[t]] != isWord { break }
					last = t
					if digits[signs[t]] { count.digits += 1 } else { count.letters += 1 }
				}
				t += 1
			}
			let part = part(
				signs, first, isWord ? max(last + 1, t) : last + 1, isWord && count.letters >= count.digits, trees)
			readings = readings.map { joined($0, part) } ?? part
		}
		return readings ?? []
	}

	private func joined(_ a: [Reading], _ b: [Reading]) -> [Reading] {
		let all = a.flatMap { x in b.map { Reading(text: x.text + $0.text, cost: x.cost + $0.cost) } }
		return Array(all.sorted(by: Reader.before).prefix(most))
	}

	private func part(
		_ signs: [Int], _ start: Int, _ end: Int, _ words: Bool, _ trees: [any Tree]
	) -> [Reading] {
		var units: [UInt16] = []
		var cost: Float = 0
		var before = 0
		for t in start..<end {
			cost += self.cost(t, signs[t])
			if signs[t] != before, signs[t] != 0 { units.append(net.signs[signs[t]]) }
			before = signs[t]
		}
		let whole = String(decoding: units, as: UTF16.self).precomposedStringWithCanonicalMapping
		let seen = String(decoding: whole.utf16.map { $0 == Reader.typed ? Reader.apostrophe : $0 }, as: UTF16.self)
		found = []
		if !words { return [Reading(text: seen, cost: cost)] }
		limit = Reader.never
		keep(seen, cost + Reader.unknown)
		look(start, end, trees)
		let all = found.sorted(by: Reader.before).prefix(2 * most).map { $0.text == seen ? $0 : written($0) }
		var once: [Reading] = []
		for one in all.sorted(by: Reader.before) where once.count < most && !once.contains(where: { $0.text == one.text }) {
			once.append(one)
		}
		return once
	}

	/// Looks for the words in these frames.
	private func look(_ start: Int, _ end: Int, _ trees: [any Tree]) {
		from = start
		frames = end - start
		rest = [Float](repeating: 0, count: frames + 1)
		for t in stride(from: frames - 1, through: 0, by: -1) {
			var least = Reader.never
			for s in 0..<outputs { least = min(least, cost(from + t, s)) }
			rest[t] = rest[t + 1] + least
		}
		if wide < frames + 1 {
			wide = frames + 1
			on = [Float](repeating: 0, count: Reader.rows * wide)
			off = on
		}
		for t in 0...frames { on[t] = Reader.never }
		off[0] = 0
		for t in 0..<frames { off[t + 1] = off[t] + cost(from + t, 0) }
		for tree in trees {
			walk(tree, 0, 0, 0)
			guard let heads = tree.heads else { continue }
			words = tree
			walk(heads, 0, 0, 0)
			words = nil
		}
	}

	/// - Parameters:
	///   - deep: How many letters so far, whose costs are in the row of that number.
	///   - last: The sign that ended them, 0 when another may follow without a pause.
	private func walk(_ tree: some Tree, _ node: Int, _ deep: Int, _ last: Int) {
		let score = tree.score(node)
		if score > 0, let following = words {
			words = nil
			elided = deep
			walk(following, 0, deep, last)
			elided = 0
			words = following
			return
		}
		if score > 0 {
			keep(
				String(decoding: path[..<deep], as: UTF16.self),
				ended(deep) - Reader.score * Float(score))
		}
		if deep == Reader.longest { return }
		for child in tree.children(node)..<tree.children(node + 1) {
			let letter = tree.letter(child)
			guard let sign = add(letter, deep, last, either: true),
				bound(deep + 1) - Reader.score * Float(tree.best(child)) <= limit
			else { continue }
			path[deep] = letter
			walk(tree, child, deep + 1, sign)
		}
	}

	/// The least that what follows may cost.
	private func bound(_ row: Int) -> Float {
		var least = Reader.never
		for t in 0...frames { least = min(least, min(on[row * wide + t], off[row * wide + t]) + rest[t]) }
		return least
	}

	/// What the letters of a row cost, all the frames read.
	private func ended(_ row: Int) -> Float { min(on[row * wide + frames], off[row * wide + frames]) }

	/// The sign of each letter, that of its capital and its accent, each found once.
	private var known: [UInt16: (sign: Int, capital: Int, mark: Int)?] = [:]

	private func signs(_ letter: UInt16) -> (sign: Int, capital: Int, mark: Int)? {
		if let found = known[letter] { return found }
		let unit = letter == Reader.apostrophe ? Reader.typed : letter
		var found: (sign: Int, capital: Int, mark: Int)?
		let parts = places[unit] != nil
			? [unit] : Array(String(decoding: [unit], as: UTF16.self).decomposedStringWithCanonicalMapping.utf16)
		if parts.count <= 2, let sign = places[parts[0]], let mark = parts.count == 2 ? places[parts[1]] : 0 {
			let capital = Array(String(decoding: [parts[0]], as: UTF16.self).uppercased().utf16)
			found = (sign, capital.count == 1 ? places[capital[0]] ?? sign : sign, mark)
		}
		known[letter] = .some(found)
		return found
	}

	/// Adds a letter after those of a row, in the next one; nil when the network has no such sign.
	/// - Parameter either: Whether its capital may stand for it.
	private func add(_ letter: UInt16, _ row: Int, _ last: Int, either: Bool) -> Int? {
		guard let (sign, capital, mark) = signs(letter) else { return nil }
		put(sign, either ? capital : sign, row, row + 1, last)
		if mark == 0 { return sign }
		// The accent is after its letter, or was not written at all.
		let apart = Reader.rows - 1
		put(mark, mark, row + 1, apart, sign)
		for t in 0...frames {
			let (to, other) = ((row + 1) * wide + t, apart * wide + t)
			on[to] = min(on[to] + Reader.bare, on[other])
			off[to] = min(off[to] + Reader.bare, off[other])
		}
		return 0
	}

	private func put(_ sign: Int, _ other: Int, _ row: Int, _ to: Int, _ last: Int) {
		let again = sign == last
		let (outputs, frames, wide) = (outputs, frames, wide)
		var at = from * outputs
		costs.withUnsafeBufferPointer { costs in
			on.withUnsafeMutableBufferPointer { on in
				off.withUnsafeMutableBufferPointer { off in
					let (before, here) = (row * wide, to * wide)
					on[here] = Reader.never
					off[here] = Reader.never
					for t in 1..<(frames + 1) {
						let begun = again ? off[before + t - 1] : min(off[before + t - 1], on[before + t - 1])
						on[here + t] = min(on[here + t - 1], begun) + min(costs[at + sign], costs[at + other])
						off[here + t] = min(off[here + t - 1], on[here + t - 1]) + costs[at]
						at += outputs
					}
				}
			}
		}
	}

	private func keep(_ word: String, _ cost: Float) {
		if cost >= limit { return }
		if let i = found.firstIndex(where: { $0.text == word }) {
			if found[i].cost <= cost { return }
			found.remove(at: i)
		}
		found.append(Reading(text: word, cost: cost, elided: elided))
		found.sort(by: Reader.before)
		if found.count > 2 * most { found.removeLast() }
		limit = min(limit, found[0].cost + Reader.beam)
		if found.count == 2 * most { limit = min(limit, found[found.count - 1].cost) }
	}

	/// The word as it was written: in small letters, with a capital, or all in capitals.
	private func written(_ one: Reading) -> Reading {
		let word = one.text
		let title = word.prefix(1).uppercased() + word.dropFirst()
		let upper = word.uppercased()
		let small = along(word, either: false)
		let big = along(title, either: false) + Reader.capital
		let all = word.count == 1 ? Reader.never : along(upper, either: false) + Reader.capital
		let least = min(small, big, all)
		// What the word itself gave, whatever its letters look like.
		let given = one.cost - along(word, either: true)
		return Reading(text: least == small ? word : least == big ? title : upper, cost: least + given, elided: one.elided)
	}

	private func along(_ word: String, either: Bool) -> Float {
		var last = 0
		var row = 0
		for unit in word.utf16 {
			guard let sign = add(unit, row, last, either: either) else { return Reader.never }
			last = sign
			row += 1
		}
		return ended(row)
	}
}
