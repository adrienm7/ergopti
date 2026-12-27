// packages/features/dictionary/src/ios/engine/Distant.swift

/// The words two mistakes away from the typed letters, or one mistake and their
/// accents. Trying every pair of mistakes would make a hundred thousand
/// spellings: the words are compared with the letters instead, and most of them
/// are out at once by their length and by the letters they do not share.
struct Distant {
	/// What the mistakes cost, one by one.
	struct Costs {
		let neighbour, doubled, swapped, missing, added: Int
	}

	private static let letters: ClosedRange<UInt8> = 0x61...0x7A

	let near: KeyNeighbours
	let costs: Costs

	/// The letters of a text without accents, one bit each.
	static func signature(_ text: some Sequence<UInt8>) -> UInt32 {
		text.reduce(0) { letters.contains($1) ? $0 | 1 << UInt32($1 - letters.lowerBound) : $0 }
	}

	/// The words of a vocabulary at most this many mistakes away, with what the mistakes cost together.
	/// - Parameter signatures: Those of its folded words, by position.
	func find(_ vocabulary: Vocabulary, _ signatures: [UInt32], _ typed: [UInt8], mistakes: Int) -> [Int: Int] {
		let most = mistakes * costs.missing
		let mine = Distant.signature(typed)
		let extra = typed.indices.map { self.extra(typed, $0) }
		var rows = [[Int]](repeating: [Int](repeating: 0, count: typed.count + 1), count: 3)
		var found: [Int: Int] = [:]
		for at in 0..<vocabulary.foldCount where (signatures[at] ^ mine).nonzeroBitCount <= 2 * mistakes {
			let fold = vocabulary.fold(at: at)
			if abs(fold.count - typed.count) > mistakes { continue }
			guard let cost = cost(fold, typed, extra, most, &rows) else { continue }
			let word = vocabulary.placeAtFold(at)
			found[word] = min(found[word] ?? cost, cost)
		}
		return found
	}

	private func touching(_ a: UInt8, _ b: UInt8?) -> Bool { b.map { near.touching(UInt16(a), UInt16($0)) } ?? false }

	/// What a letter too many costs.
	private func extra(_ typed: [UInt8], _ i: Int) -> Int {
		let before = i > 0 ? typed[i - 1] : nil
		let after = i + 1 < typed.count ? typed[i + 1] : nil
		if typed[i] == before || typed[i] == after { return costs.doubled }
		return touching(typed[i], before) || touching(typed[i], after) ? costs.neighbour : costs.added
	}

	/// What it costs to have typed these letters for a word, or nil when it is too far.
	private func cost(
		_ word: UnsafeBufferPointer<UInt8>, _ typed: [UInt8], _ extra: [Int], _ most: Int, _ rows: inout [[Int]]
	) -> Int? {
		var (before, last, row) = (0, 1, 2)
		rows[last][0] = 0
		for i in typed.indices { rows[last][i + 1] = rows[last][i] + extra[i] }
		for j in word.indices {
			let meant = word[j]
			let previous = j > 0 ? word[j - 1] : nil
			let isDouble = meant == previous || (j + 1 < word.count && meant == word[j + 1])
			let left = isDouble ? costs.doubled : costs.missing
			var least = rows[last][0] + left
			rows[row][0] = least
			for i in typed.indices {
				let c = typed[i]
				var best = min(rows[last][i + 1] + left, rows[row][i] + extra[i])
				if c == meant {
					best = min(best, rows[last][i])
				} else {
					if touching(c, meant) { best = min(best, rows[last][i] + costs.neighbour) }
					if i > 0, c == previous, typed[i - 1] == meant { best = min(best, rows[before][i - 1] + costs.swapped) }
				}
				rows[row][i + 1] = best
				least = min(least, best)
			}
			if least > most { return nil }
			(before, last, row) = (last, row, before)
		}
		let total = rows[last][typed.count]
		return total <= most ? total : nil
	}
}
