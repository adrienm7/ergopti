// packages/features/dictionary/src/ios/engine/Distant.swift

/// The words two mistakes away from the typed letters, or one mistake and their
/// accents. Trying every pair of mistakes would make a hundred thousand
/// spellings: the sorted words are walked instead, those that start the same
/// together, and a start already too far takes all its words away with it.
struct Distant {
	/// What the mistakes cost, one by one.
	struct Costs {
		let doubled, swapped, missing, added: Int
	}

	/// Added to the cost of each mistake: fewer mistakes win over cheaper ones, and the sum tells how many there are.
	private static let one = 1 << 10
	private static let far = 1 << 20
	private static let letters: ClosedRange<UInt8> = 0x61...0x7A

	private let doubled, swapped, missing, added: Int
	private let typed: [UInt8]
	private let mistakes: Int
	/// What each typed letter costs when it is one too many.
	private let extra: [Int]
	/// What it costs to have meant each letter, for each typed one.
	private let slips: [[Int]]

	/// - Parameters:
	///   - typed: The letters, without accents.
	///   - mistakes: How many a word may be away.
	///   - slip: What it costs to have hit a key for another beside it: the letter typed, the one meant, its position.
	///   - brushed: The same for a letter too many beside the one aimed at.
	init(
		_ typed: [UInt8], mistakes: Int, near: KeyNeighbours, costs: Costs, slip: (UInt8, UInt8, Int) -> Int,
		brushed: (UInt8, UInt8, Int) -> Int
	) {
		self.typed = typed
		self.mistakes = mistakes
		doubled = Distant.one + costs.doubled
		swapped = Distant.one + costs.swapped
		missing = Distant.one + costs.missing
		added = Distant.one + costs.added
		func touches(_ a: UInt8, _ b: UInt8) -> Bool { near.touching(UInt16(a), UInt16(b)) }
		let (twice, most) = (doubled, added)
		extra = typed.indices.map { i in
			let beside = [i > 0 ? typed[i - 1] : nil, i + 1 < typed.count ? typed[i + 1] : nil].compactMap { $0 }
			if beside.contains(typed[i]) { return twice }
			let slipped = beside.contains { touches(typed[i], $0) }
			return slipped ? min(most, Distant.one + beside.map { brushed(typed[i], $0, i) }.min()!) : most
		}
		slips = typed.enumerated().map { i, hit in
			Distant.letters.map { meant in
				hit == meant ? 0 : touches(hit, meant) ? Distant.one + slip(hit, meant, i) : Distant.far
			}
		}
	}

	/// The words of a vocabulary near enough, with what the mistakes cost together.
	func find(_ vocabulary: Vocabulary) -> [Int: Int] {
		let most = (mistakes + 1) * Distant.one - 1
		let longest = typed.count + mistakes
		var found: [Int: Int] = [:]
		// One row for each letter of the word compared: what it costs to have typed the first letters for its first ones.
		var rows = [[Int]](repeating: [Int](repeating: 0, count: typed.count + 1), count: longest + 1)
		for i in typed.indices { rows[0][i + 1] = rows[0][i] + extra[i] }
		var word = [UInt8](repeating: 0, count: longest)
		var shared = 0
		var at = 0
		while at < vocabulary.foldCount {
			let fold = vocabulary.fold(at: at)
			var depth = shared
			var isNear = true
			while isNear, depth < fold.count, depth < longest {
				word[depth] = fold[depth]
				isNear = fillRow(after: depth, word, &rows) <= most
				depth += 1
			}
			if isNear, fold.count <= longest {
				let cost = rows[fold.count][typed.count]
				if cost <= most, fold.count >= typed.count - mistakes {
					let place = vocabulary.placeAtFold(at)
					found[place] = min(found[place] ?? Distant.far, cost % Distant.one)
				}
				at += 1
			} else {
				at = vocabulary.endOfFolds(from: at, word[..<depth])
			}
			// The letters just compared that the next word starts with too are not compared again.
			shared = at < vocabulary.foldCount ? zip(vocabulary.fold(at: at), word[..<depth]).prefix { $0 == $1 }.count : 0
		}
		return found
	}

	/// Fills the row after one more letter of the word, and answers the least any longer word can cost: two letters
	/// swapped reach over a row.
	private func fillRow(after j: Int, _ word: [UInt8], _ rows: inout [[Int]]) -> Int {
		let meant = word[j]
		let previous = j > 0 ? word[j - 1] : nil
		let wasTwice = j > 1 && previous == word[j - 2]
		let left = meant == previous ? doubled : missing
		// No more letters may be missing or added than there are mistakes: the rest of the row is too far.
		let from = max(0, j - mistakes)
		let to = min(typed.count, j + 1 + mistakes)
		rows[j + 1][from] = from == 0 ? rows[j][0] + left : Distant.far
		var least = min(rows[j + 1][from], rows[j][from] + swapped)
		for i in from..<max(from, to) {
			// The last row stops one letter before this one.
			let above = i + 1 > j + mistakes ? Distant.far : rows[j][i + 1]
			var best = min(above + left, rows[j + 1][i] + extra[i])
			best = min(best, rows[j][i] + slips[i][Int(meant - Distant.letters.lowerBound)])
			if i > 0, typed[i] == previous, typed[i - 1] == meant, previous != meant {
				best = min(best, rows[j - 1][i - 1] + swapped)
				// « lycne » for « lycéen »: the letter written once is the one swapped.
				if wasTwice, i < j + mistakes { best = min(best, rows[j - 2][i - 1] + doubled + swapped) }
			}
			rows[j + 1][i + 1] = best
			least = min(least, best, above + swapped)
		}
		return least
	}
}
