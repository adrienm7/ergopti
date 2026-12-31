// apps/ergoptia/src/ios/src/core/PhraseBook.swift

import Foundation

/// The phrases typed often, kept for the proposal to make hotstrings of them. One still being counted is a print and a
/// number, so the file says nothing of the text. Only the one proposed is kept as a text, closed, until the user answers.
public struct PhraseBook {
	/// What only the device can do: a print of a text, and a text closed then opened again.
	public struct Lock {
		let print: (Data) throws -> Data
		let close: (Data) throws -> Data
		let open: (Data) -> Data?

		public init(print: @escaping (Data) throws -> Data, close: @escaping (Data) throws -> Data, open: @escaping (Data) -> Data?) {
			(self.print, self.close, self.open) = (print, close, open)
		}
	}

	private struct Kept: Codable {
		var counts: [Phrases.Count] = []
		/// Closed.
		var proposed: Data?
	}

	private let rules: Phrases
	private let lock: Lock
	private let file: URL
	private var kept = Kept()
	/// The letters the keys wrote one by one since the last phrase ended.
	private var struck = 0
	/// The phrase that waits for an answer.
	public private(set) var proposed: String?

	/// - Throws: When the file is there and cannot be read: `forget` then begins again.
	public init(_ rules: Phrases, lock: Lock, file: URL) throws {
		(self.rules, self.lock, self.file) = (rules, lock, file)
		guard FileManager.default.fileExists(atPath: file.path) else { return }
		kept = try JSONDecoder().decode(Kept.self, from: Data(contentsOf: file))
		proposed = kept.proposed.flatMap(lock.open).map { String(decoding: $0, as: UTF8.self) }
		// The key is another one, as on a new device: that text can be read no more.
		if proposed == nil { kept.proposed = nil }
	}

	/// A key wrote this.
	public mutating func strike(_ text: String) {
		if text.count == 1, text.first?.isLetter == true { struck += 1 }
	}

	/// A phrase may end where this text does, its last sign included.
	///
	/// - Parameter written: What the hotstrings of the user write already.
	/// - Returns: Whether a phrase is now proposed.
	public mutating func end(_ text: String, written: [String], day: Int) throws -> Bool {
		defer { struck = 0 }
		guard let phrase = rules.phrase(endingIn: text), rules.isByHand(phrase, struck: struck) else { return false }
		let same = rules.same(phrase)
		// One answer at a time: another phrase goes on being counted, and is proposed at its next typing.
		guard proposed.map(rules.same) != same, !written.contains(where: { rules.same($0) == same }) else { return false }
		var next = kept
		let isProposed = rules.typed(try print(phrase), in: &next.counts, day: day, free: proposed == nil)
		if isProposed { next.proposed = try lock.close(Data(phrase.utf8)) }
		try keep(next)
		if isProposed { proposed = phrase }
		return isProposed
	}

	/// The user made a hotstring of it, or wants none: it is proposed no more.
	public mutating func answer(day: Int) throws {
		guard let phrase = proposed else { return }
		var next = kept
		next.proposed = nil
		rules.refuse(try print(phrase), in: &next.counts, day: day)
		try keep(next)
		proposed = nil
	}

	/// Nothing stays, neither the counts nor what was refused.
	public mutating func forget() throws {
		(kept, proposed, struck) = (Kept(), nil, 0)
		try Self.erase(file)
	}

	/// The same without a book, once the option is off.
	public static func erase(_ file: URL) throws {
		if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
	}

	private func print(_ phrase: String) throws -> String {
		try lock.print(Data(rules.same(phrase).utf8)).map { String($0, radix: 16) }.joined(separator: "-")
	}

	private mutating func keep(_ next: Kept) throws {
		try JSONEncoder().encode(next).write(to: file, options: .atomic)
		kept = next
	}
}
