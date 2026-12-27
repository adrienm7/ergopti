// packages/features/dictionary/src/ios/engine/WordTree.swift

/// The words of a language by their letters, to look for the one a finger drew. The children of a node follow one
/// another, and end where those of the next begin. Written once when the app is built and mapped by the keyboard, which
/// then holds none of it in memory; the few words of the user make another one in memory.
public final class WordTree: Sendable {
	/// « EWT1 »: changes with the sections, so that a file of another version is refused.
	private static let format: Int32 = 0x3154_5745
	private static let head = 2 * MemoryLayout<Int32>.size
	/// The score of a word no text of the frequencies holds.
	private static let rare: UInt8 = 5

	private let file: WordFile
	/// Where the children of each node begin, one more than there are nodes.
	public nonisolated(unsafe) let children: UnsafeBufferPointer<Int32>
	public nonisolated(unsafe) let letters: UnsafeBufferPointer<UInt16>
	/// The score of the word that ends at each node, 0 for none, and the best one from there on.
	public nonisolated(unsafe) let scores: UnsafeBufferPointer<UInt8>
	public nonisolated(unsafe) let best: UnsafeBufferPointer<UInt8>

	/// - Parameter file: What `build` wrote.
	public init(_ file: WordFile) throws {
		let bytes = file.bytes
		guard bytes.count > WordTree.head, bytes.load(as: Int32.self) == WordTree.format else {
			throw WordDataError("a tree of words of another format")
		}
		let count = Int(bytes.load(fromByteOffset: MemoryLayout<Int32>.size, as: Int32.self))
		let sizes = [(count + 1) * MemoryLayout<Int32>.size, count * MemoryLayout<UInt16>.size, count, count]
		guard count > 0, bytes.count == WordTree.head + sizes.reduce(0, +) else {
			throw WordDataError("a tree of words cut short")
		}
		var from = WordTree.head
		func part<Element>(_ index: Int, _ type: Element.Type) -> UnsafeBufferPointer<Element> {
			defer { from += sizes[index] }
			return UnsafeRawBufferPointer(rebasing: bytes[from..<(from + sizes[index])]).bindMemory(to: type)
		}
		self.file = file
		children = part(0, Int32.self)
		letters = part(1, UInt16.self)
		scores = part(2, UInt8.self)
		best = part(3, UInt8.self)
	}

	/// Words that come from the user.
	/// - Parameter words: In lower case.
	public convenience init(_ words: some Sequence<Units>, score: UInt8) throws {
		try self.init(WordFile(WordTree.build(Set(words).map { ($0, score) })))
	}

	/// The bytes of every word of a language, with how often each is used.
	public static func build(_ vocabulary: Vocabulary) -> [UInt8] {
		var words: [(Units, UInt8)] = []
		vocabulary.each { text, score in
			let word = Units(text.utf16)
			words.append((word, max(1, UInt8(score), vocabulary.isListed(word) ? rare : 0)))
		}
		return build(words)
	}

	/// - Parameter words: Each once.
	private static func build(_ words: [(word: Units, score: UInt8)]) -> [UInt8] {
		let sorted = words.sorted { $0.word.lexicographicallyPrecedes($1.word) }
		var letters: Units = [0]
		var children: [Int32] = []
		var scores: [UInt8] = []
		// The words of each node and its depth, while the tree is made from its root down.
		var nodes: [(words: Range<Int>, depth: Int)] = [(0..<sorted.count, 0)]
		var node = 0
		while node < nodes.count {
			let (range, depth) = nodes[node]
			var i = range.lowerBound
			children.append(Int32(nodes.count))
			let ends = i < range.upperBound && sorted[i].word.count == depth
			scores.append(ends ? sorted[i].score : 0)
			if ends { i += 1 }
			while i < range.upperBound {
				let first = i
				let letter = sorted[i].word[depth]
				while i < range.upperBound, sorted[i].word[depth] == letter { i += 1 }
				letters.append(letter)
				nodes.append((first..<i, depth + 1))
			}
			node += 1
		}
		children.append(Int32(nodes.count))
		var best = scores
		for node in best.indices.reversed() {
			for child in children[node]..<children[node + 1] { best[node] = max(best[node], best[Int(child)]) }
		}
		func raw<Number: FixedWidthInteger>(_ numbers: [Number]) -> [UInt8] {
			numbers.flatMap { number in withUnsafeBytes(of: number.littleEndian, Array.init) }
		}
		return raw([format, Int32(nodes.count)]) + raw(children) + raw(letters) + scores + best
	}
}
