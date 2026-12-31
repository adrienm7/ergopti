// apps/ergoptia/src/ios/src/core/EmojiNames.swift

import Foundation

/// The words that name the emojis, in every language, each once and in order, then the places where it stands: emoji-names.mjs
/// writes them. A search looks its words up instead of reading the names of two thousand emojis, as on Android.
struct EmojiNames: Sendable {
	/// The places of an emoji: one for each language of its names, then its keywords, a bit of one byte for each.
	private static let slots = UInt8.bitWidth
	/// The keywords, among the slots of an emoji that `found` gives as bits.
	static let keywords: UInt8 = 1 << 7
	private static let more: UInt8 = 1 << 7

	private let words: Int
	/// The letters of all the words, and where each word begins.
	private var letters: [UInt8] = []
	private var starts: [Int]
	/// The places of all the words, and where those of each begin.
	private var places: [Int] = []
	private var at: [Int]
	/// How many words each name has.
	private var lengths: [UInt8]

	/// The bytes of the file, which says less than it should when it is cut.
	private struct Reader {
		let bytes: [UInt8]
		var next: Int

		mutating func byte() throws -> UInt8 {
			guard next < bytes.count else { throw KeyboardDataError("emoji names: cut short") }
			defer { next += 1 }
			return bytes[next]
		}

		mutating func large() throws -> Int { try (0..<4).reduce(0) { value, _ in value << 8 | Int(try byte()) } }

		/// A number in seven bits to a byte, the lowest first.
		mutating func small() throws -> Int {
			var (value, shift, last) = (0, 0, EmojiNames.more)
			while last & EmojiNames.more != 0 {
				last = try byte()
				value |= Int(last & (EmojiNames.more - 1)) << shift
				shift += 7
			}
			return value
		}
	}

	/// - Parameter count: How many emojis the list has, whose order the places follow.
	init(_ file: Data, count: Int) throws {
		let bytes = [UInt8](file)
		var head = Reader(bytes: bytes, next: 0)
		let emojis = try head.large()
		guard emojis == count else { throw KeyboardDataError("emoji names: \(emojis) for \(count) emojis") }
		words = try head.large()
		let (tails, counts, total) = (try head.large(), try head.large(), try head.large())
		let (high, tail) = (head.next, bytes.count - tails)
		let (shared, added, low) = (high + words, high + 2 * words, tail - words)
		guard added + words + counts <= low else { throw KeyboardDataError("emoji names: cut short") }
		var many = Reader(bytes: bytes, next: added + words)
		var gaps = Reader(bytes: bytes, next: added + words + counts)
		var own = tail
		(starts, at) = ([0], [0])
		starts.reserveCapacity(words + 1)
		at.reserveCapacity(words + 1)
		places.reserveCapacity(total)
		lengths = [UInt8](repeating: 0, count: count * EmojiNames.slots)
		for word in 0..<words {
			let before = word == 0 ? 0 : starts[word - 1]
			let (same, length) = (Int(bytes[shared + word]), Int(bytes[added + word]))
			guard before + same <= letters.count, own + length <= bytes.count else { throw KeyboardDataError("emoji names: cut short") }
			letters += Array(letters[before..<(before + same)])
			letters += bytes[own..<(own + length)]
			own += length
			starts.append(letters.count)
			var place = Int(bytes[high + word]) << 8 | Int(bytes[low + word])
			for i in 0..<(try many.small()) {
				if i > 0 { place += try gaps.small() }
				guard place < lengths.count else { throw KeyboardDataError("emoji names: a place of no emoji") }
				places.append(place)
				lengths[place] &+= 1
			}
			at.append(places.count)
		}
	}

	/// How a word stands next to these first letters: before, beginning so, or after.
	private func order(_ word: Int, _ start: [UInt8]) -> Int {
		let (from, end) = (starts[word], starts[word + 1])
		for i in start.indices {
			if from + i == end { return -1 }
			let apart = Int(letters[from + i]) - Int(start[i])
			if apart != 0 { return apart }
		}
		return 0
	}

	/// The first word that does not come before this one, or before all those that begin so.
	private func first(_ word: [UInt8], after: Bool) -> Int {
		var (low, high) = (0, words)
		while low < high {
			let middle = (low + high) / 2
			let order = order(middle, word)
			if order < 0 || (after && order == 0) { low = middle + 1 } else { high = middle }
		}
		return low
	}

	/// In which slots each emoji has this word, one bit for each; or a word that begins so.
	func found(_ word: String, isWhole: Bool) -> [Int: UInt8] {
		let text = Array(word.utf8)
		let from = first(text, after: false)
		var to = from
		if !isWhole {
			to = first(text, after: true)
		} else if from < words, starts[from + 1] - starts[from] == text.count, order(from, text) == 0 {
			to = from + 1
		}
		var found: [Int: UInt8] = [:]
		for place in places[at[from]..<at[to]] { found[place / EmojiNames.slots, default: 0] |= 1 << UInt8(place % EmojiNames.slots) }
		return found
	}

	/// How many words the shortest of these names of an emoji has; the most there is when they are only keywords.
	func length(_ emoji: Int, _ slots: UInt8) -> Int {
		(0..<(EmojiNames.slots - 1)).filter { slots & (1 << UInt8($0)) != 0 }.map { Int(lengths[emoji * EmojiNames.slots + $0]) }.min() ?? .max
	}
}
