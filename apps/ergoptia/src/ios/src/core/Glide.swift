// apps/ergoptia/src/ios/src/core/Glide.swift

import ErgoptiDictionary

/// Which word a finger drew over the keys, on any layout. Each key of a word must lie near the trace, in order, and the
/// trace near the lines between them; what the words share at their beginning is computed once. Distances are in key
/// widths. The search and the figures of Glide.java, which were set on the public traces of FUTO: see the page on swipe
/// typing of the touch-keyboard package.
final class Glide {
	typealias Point = SIMD2<Float>

	struct Found: Equatable {
		let word: Units
		let cost: Float
	}

	/// The points a trace is cut into, at equal distances.
	private static let points = 32
	/// Twice the square of how far a finger passes from a key, strays from the line between two, starts and ends.
	private static let key: Float = 2 * 0.6 * 0.6
	private static let line: Float = 2 * 0.75 * 0.75
	private static let end: Float = 2 * 0.6 * 0.6
	/// What a key width of trace that a word does not explain costs, and what a point of the score of a word gives.
	private static let excess: Float = 0.5
	private static let score: Float = 0.12
	/// A word this much worse than the best one found is not looked for.
	private static let beam: Float = 8
	private static let never: Float = 1e18
	/// Below this square, two keys are one place for the finger.
	private static let same: Float = 1e-6
	/// Longer words are not drawn.
	private static let longest = 32

	/// Where the keys of a letter are: its own, and that of the letter without its accent when it is another.
	private struct Place {
		var own: Point?
		var bare: Point?
	}

	private let trace: [Point]
	private let total: Float
	private let step: Float
	private let most: Int
	private var places: [Place]
	/// A row for each letter: what the word costs so far when its last key is at each point.
	private var costs = [Float](repeating: Glide.never, count: (Glide.longest + 1) * Glide.points)
	private var path = Units(repeating: 0, count: Glide.longest)
	private var found: [Found] = []
	private var limit = Glide.never

	/// - Parameters:
	///   - trace: Where the finger went, two points at least.
	///   - keys: The middle of the key that writes each letter.
	///   - most: How many words are wanted.
	private init(_ trace: [Point], _ keys: [UInt16: Point], _ letters: Letters, most: Int) {
		(self.trace, total) = Glide.cut(trace)
		step = total / Float(Glide.points - 1)
		self.most = most
		places = [Place](repeating: Place(), count: Int(letters.all.max() ?? 0) + 1)
		for letter in letters.all {
			let plain = letters.fold([letter]).first.map(UInt16.init)
			places[Int(letter)] = Place(own: keys[letter], bare: plain == letter ? nil : plain.flatMap { keys[$0] })
		}
	}

	/// The words this trace may be, the likeliest first.
	static func find(
		_ trace: [Point], keys: [UInt16: Point], letters: Letters, most: Int, in trees: [WordTree]
	) -> [Found] {
		let glide = Glide(trace, keys, letters, most: most)
		for tree in trees {
			for child in Int(tree.children[0])..<Int(tree.children[1]) {
				let place = glide.place(tree.letters[child])
				if let own = place.own { glide.begin(tree, child, own) }
				if let bare = place.bare { glide.begin(tree, child, bare) }
			}
		}
		return Array(glide.sorted().prefix(most))
	}

	/// A sign that is no letter, like an apostrophe, has no key.
	private func place(_ letter: UInt16) -> Place { Int(letter) < places.count ? places[Int(letter)] : Place() }

	private func sorted() -> [Found] { found.sorted { $0.cost < $1.cost } }

	private static func near(_ point: Point, _ key: Point, _ wide: Float) -> Float {
		let away = point - key
		return (away * away).sum() / wide
	}

	private func begin(_ tree: WordTree, _ node: Int, _ key: Point) {
		for i in 0..<Glide.points { costs[i] = Glide.never }
		costs[0] = Glide.near(trace[0], key, Glide.end)
		path[0] = tree.letters[node]
		walk(tree, node, key, 1, 0)
	}

	/// - Parameter length: That of the lines between the keys so far.
	private func walk(_ tree: WordTree, _ node: Int, _ key: Point, _ depth: Int, _ length: Float) {
		let row = (depth - 1) * Glide.points
		let score = tree.scores[node]
		if score > 0, depth > 1 {
			let cost = costs[row + Glide.points - 1] + Glide.near(trace[Glide.points - 1], key, Glide.end)
				+ Glide.excess * abs(total - length) - Glide.score * Float(score)
			if cost < limit { keep(Units(path[..<depth]), cost) }
		}
		if depth == Glide.longest { return }
		var least = Glide.never
		for i in row..<(row + Glide.points) { least = min(least, costs[i]) }
		for child in Int(tree.children[node])..<Int(tree.children[node + 1]) {
			if least - Glide.score * Float(tree.best[child]) > limit { continue }
			let place = place(tree.letters[child])
			path[depth] = tree.letters[child]
			if place.own == nil, place.bare == nil {
				copy(row)
				walk(tree, child, key, depth + 1, length)
				continue
			}
			if let own = place.own { line(tree, child, key, own, depth, length) }
			if let bare = place.bare { line(tree, child, key, bare, depth, length) }
		}
	}

	/// The next letter is where this one is.
	private func copy(_ row: Int) { for i in row..<(row + Glide.points) { costs[i + Glide.points] = costs[i] } }

	/// The finger goes from one key to another.
	private func line(_ tree: WordTree, _ node: Int, _ from: Point, _ to: Point, _ depth: Int, _ length: Float) {
		let row = (depth - 1) * Glide.points
		let way = to - from
		let square = (way * way).sum()
		// A letter doubled is one place for the finger.
		if square < Glide.same {
			copy(row)
			return walk(tree, node, to, depth + 1, length)
		}
		let most = limit + Glide.score * Float(tree.best[node])
		var (low, sum, isLikely) = (Glide.never, Float(0), false)
		for i in 0..<Glide.points {
			let point = trace[i] - from
			let along = max(0, min(1, (point * way).sum() / square))
			let away = point - along * way
			sum += (away * away).sum() / Glide.line * step
			low = min(low, costs[row + i] - sum)
			let cost = low + sum + Glide.near(trace[i], to, Glide.key)
			costs[row + Glide.points + i] = cost
			isLikely = isLikely || cost < most
		}
		if isLikely { walk(tree, node, to, depth + 1, length + square.squareRoot()) }
	}

	private func keep(_ word: Units, _ cost: Float) {
		if let known = found.firstIndex(where: { $0.word == word }) {
			if found[known].cost <= cost { return }
			found.remove(at: known)
		}
		found.append(Found(word: word, cost: cost))
		limit = min(limit, cost + Glide.beam)
		if found.count < 4 * most { return }
		found = Array(sorted().prefix(most))
		limit = min(limit, found[most - 1].cost)
	}

	/// The same trace with points at equal distances, and its length.
	private static func cut(_ trace: [Point]) -> ([Point], Float) {
		func distance(_ i: Int) -> Float {
			let way = trace[i] - trace[i - 1]
			return (way * way).sum().squareRoot()
		}
		let total = trace.indices.dropFirst().reduce(Float(0)) { $0 + distance($1) }
		let step = total / Float(points - 1)
		var out = [trace[0]]
		var gone: Float = 0
		for i in trace.indices.dropFirst() {
			let length = distance(i)
			while out.count < points, length > 0, gone + length >= Float(out.count) * step {
				out.append(trace[i - 1] + (Float(out.count) * step - gone) / length * (trace[i] - trace[i - 1]))
			}
			gone += length
		}
		while out.count < points { out.append(trace[trace.count - 1]) }
		return (out, total)
	}
}
