// packages/features/dictionary/src/ios/engine/LearnedFile.swift

/// The file that carries the learned words from one device to another, the same on every system: one word per line with
/// how many times it was typed, and « !word » for a word never to offer. It is read whole before anything changes, and
/// its words are added to those known without taking any away.
public struct LearnedFile: Sendable, Equatable {
	/// Alone, or before a space: « #word » is no remark.
	private static let comment = "#"
	private static let neverMark: Character = "!"
	private static let byteOrderMark = "\u{FEFF}"
	private static let inside: Set<Unicode.Scalar> = ["'", "’", "-"]

	/// What every system shares of the file.
	public struct Limits: Sendable {
		/// What a file begins with, before its version.
		let header: String
		let version: Int
		/// The bytes of a file.
		let bytes: Int
		let shortest: Int
		let longest: Int
		/// The largest count a line may give.
		let mostTimes: Int
		/// The count of a line that gives none.
		let usualTimes: Int
		/// The most words never to offer that a device keeps.
		public let mostNever: Int

		public init(
			header: String, version: Int, bytes: Int, shortest: Int, longest: Int, mostTimes: Int, usualTimes: Int, mostNever: Int
		) {
			(self.header, self.version) = (header, version)
			(self.bytes, self.shortest, self.longest) = (bytes, shortest, longest)
			(self.mostTimes, self.usualTimes, self.mostNever) = (mostTimes, usualTimes, mostNever)
		}
	}

	/// Why a whole file is left alone.
	public enum Refusal: Error, Equatable, Sendable {
		case tooBig
		case notText
		/// It comes from a later version of the application.
		case newer
		/// No line is a word: how many are not.
		case empty(refused: Int)
	}

	/// The words, each with the largest count the file gives it.
	public private(set) var words: [String: Int] = [:]
	/// The words never to offer, by their keys.
	public private(set) var never: Set<String> = []
	/// How many lines are no word.
	public private(set) var refused = 0

	/// What two spellings of a word share: its small letters, and one sign for both apostrophes.
	public static func key(_ word: String) -> String { String(word.lowercased().map { $0 == "'" ? "’" : $0 }) }

	// ======= Reading =======

	public init(_ bytes: some Collection<UInt8>, _ limits: Limits) throws(Refusal) {
		guard bytes.count <= limits.bytes else { throw .tooBig }
		var text = String(decoding: bytes, as: UTF8.self)
		// What is not UTF-8 is read as another sign.
		guard text.utf8.elementsEqual(bytes) else { throw .notText }
		if text.hasPrefix(LearnedFile.byteOrderMark) { text.unicodeScalars.removeFirst() }
		// CR LF is one character of Swift, and a new line.
		let lines = text.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" }
		let isDated = lines.first?.hasPrefix(limits.header) ?? false
		if isDated, let first = lines.first {
			guard let version = Int(first.dropFirst(limits.header.count)), version <= limits.version else { throw .newer }
		}
		for line in lines where !line.allSatisfy(\.isWhitespace) && !LearnedFile.isComment(line) {
			take(line, isDated, limits)
		}
		words = words.filter { !never.contains(LearnedFile.key($0.key)) }
		if words.isEmpty && never.isEmpty { throw .empty(refused: refused) }
	}

	private mutating func take(_ line: Substring, _ isDated: Bool, _ limits: Limits) {
		let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
		let isNever = line.first == LearnedFile.neverMark
		let word = LearnedFile.trimmed(isNever ? fields[0].dropFirst() : fields[0])
		guard LearnedFile.isWord(word, limits) else {
			refused += 1
			return
		}
		if isNever {
			never.insert(LearnedFile.key(word))
			return
		}
		var times = limits.usualTimes
		if fields.count > 1 {
			if let given = LearnedFile.count(LearnedFile.trimmed(fields[1]), limits) { times = given } else if isDated {
				refused += 1
				return
			}
		}
		words[word] = max(times, words[word] ?? 0)
	}

	private static func isComment(_ line: Substring) -> Bool {
		let line = trimmed(line)
		return line == comment || line.hasPrefix(comment + " ")
	}

	private static func trimmed(_ text: Substring) -> String {
		String(text.drop(while: \.isWhitespace).reversed().drop(while: \.isWhitespace).reversed())
	}

	private static func count(_ text: String, _ limits: Limits) -> Int? {
		guard text.utf8.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }), let times = Int(text) else { return nil }
		return (1...limits.mostTimes).contains(times) ? times : nil
	}

	private static func isWord(_ word: String, _ limits: Limits) -> Bool {
		guard (limits.shortest...limits.longest).contains(word.utf16.count), let first = word.unicodeScalars.first else { return false }
		return first.properties.isAlphabetic && word.unicodeScalars.allSatisfy { $0.properties.isAlphabetic || inside.contains($0) }
	}

	/// The same words as a memory writes them: two spellings of one word become one, and a word it
	/// cannot keep is refused.
	/// - Parameter spelling: How the memory writes a word, or nil when it cannot keep it.
	public func kept(_ spelling: (String) -> String?) throws(Refusal) -> LearnedFile {
		var out = self
		(out.words, out.never) = ([:], [])
		for (word, times) in words {
			if let word = spelling(word) { out.words[word] = max(times, out.words[word] ?? 0) } else { out.refused += 1 }
		}
		for word in never { if let word = spelling(word) { out.never.insert(word) } else { out.refused += 1 } }
		if out.words.isEmpty && out.never.isEmpty { throw .empty(refused: out.refused) }
		return out
	}

	// ======= Merging =======

	/// What a device knows before the words of a file come.
	public struct Memory: Sendable {
		public var times: [String: Int]
		public var never: Set<String>
		/// How many more words it can keep, and more words never to offer.
		public var room: Int
		public var neverRoom: Int
		/// How many times a word is typed before it is offered.
		public var least: Int

		/// - Parameter never: Their keys.
		public init(times: [String: Int], never: Set<String>, room: Int, neverRoom: Int, least: Int) {
			(self.times, self.never, self.room, self.neverRoom, self.least) = (times, never, room, neverRoom, least)
		}
	}

	/// What a file changes, and what to say of it.
	public struct Change: Sendable, Equatable {
		/// The words to keep, each with its new count.
		public var times: [String: Int] = [:]
		public var never: Set<String> = []
		public var added = 0
		/// Those known, whose count grew.
		public var raised = 0
		/// Those that change nothing: what this device already says wins.
		public var known = 0
		public var refused = 0
		/// Those left out because the memory is full: it never forgets a word to make room.
		public var full = 0
	}

	public func change(_ memory: Memory) -> Change {
		var out = Change()
		out.refused = refused
		let offered = Set(memory.times.filter { $0.value >= memory.least }.keys.map(LearnedFile.key))
		for word in never.sorted() {
			if memory.never.contains(word) || offered.contains(word) { out.known += 1 } else if out.never.count < memory.neverRoom {
				out.never.insert(word)
			} else { out.full += 1 }
		}
		// The most typed first: they are those that take the last places.
		for (word, times) in words.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }) {
			if memory.never.contains(LearnedFile.key(word)) { out.known += 1 } else if let here = memory.times[word] {
				if times > here { (out.times[word], out.raised) = (times, out.raised + 1) } else { out.known += 1 }
			} else if out.added < memory.room { (out.times[word], out.added) = (times, out.added + 1) } else { out.full += 1 }
		}
		return out
	}

	// ======= Writing =======

	/// Every word kept, the most typed first, then the keys of those never to offer.
	public static func text(times: [String: Int], never: Set<String>, _ limits: Limits) -> String {
		let words = times.filter { !never.contains(key($0.key)) }.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
		return "\(limits.header)\(limits.version)\n" + words.map { "\($0.key)\t\($0.value)\n" }.joined()
			+ never.sorted().map { "\(neverMark)\($0)\n" }.joined()
	}
}
