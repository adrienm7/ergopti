// packages/services/search/src/ios/engine/SearchWords.swift

/// How well a typed word answers a written one, as words.js does.
enum SearchWords {
	/// What a typed word and a written one have in common.
	struct Answer {
		let value: Double
		let kind: SearchResult.Kind
	}

	/// Letters changed, missing, added, or two that changed places; more than « most » when they are too far.
	static func distance(_ typed: Units, _ meant: Units, _ most: Int, _ near: [UInt16: Units]) -> Double {
		func swapCost(_ typed: UInt16, _ meant: UInt16) -> Double {
			if typed == meant { return 0 }
			return near[typed]?.contains(meant) == true ? SearchData.neighborCost : 1
		}
		var before: [Double] = []
		var last = (0...meant.count).map(Double.init)
		for row in 0..<typed.count {
			var line = [Double(row + 1)]
			var least = line[0]
			for at in 0..<meant.count {
				var cost = min(min(last[at + 1] + 1, line[at] + 1), last[at] + swapCost(typed[row], meant[at]))
				if row > 0, at > 0, typed[row] == meant[at - 1], typed[row - 1] == meant[at] { cost = min(cost, before[at - 1] + 1) }
				line.append(cost)
				least = min(least, cost)
			}
			if least > Double(most) { return Double(most + 1) }
			(before, last) = (last, line)
		}
		return last[meant.count]
	}

	private static func startValue(_ typed: SearchIndex.Typed, _ written: Units) -> Double {
		if typed.text.count < SearchData.startFrom, !typed.isLast { return 0 }
		let share = Double(typed.text.count) / Double(written.count)
		let value = typed.isLast ? SearchData.startLast : SearchData.start
		return value * (SearchData.startLeast + (1 - SearchData.startLeast) * share)
	}

	/// Whether a word holds another after its first letter.
	private static func holds(_ word: Units, _ part: Units) -> Bool {
		guard word.count > part.count else { return false }
		return (1...(word.count - part.count)).contains { word[$0...].starts(with: part) }
	}

	/// Slips aside; nil when they have nothing in common.
	static func match(_ typed: SearchIndex.Typed, _ written: SearchIndex.Word) -> Answer? {
		if typed.text == written.text { return Answer(value: 1, kind: .word) }
		if typed.stem == written.stem { return Answer(value: SearchData.stem, kind: .stem) }
		if written.text.starts(with: typed.text) {
			let value = startValue(typed, written.text)
			if value > 0 { return Answer(value: value, kind: .start) }
		}
		if typed.sound.count >= SearchData.soundFrom, typed.sound == written.sound {
			return Answer(value: SearchData.sound, kind: .slip)
		}
		// A word that begins so too is a beginning too short to count, not an inside.
		if typed.text.count >= SearchData.insideFrom, !written.text.starts(with: typed.text), holds(written.text, typed.text) {
			return Answer(value: SearchData.inside, kind: .start)
		}
		return nil
	}

	/// The same but for a slip, or nil.
	static func matchSlip(_ typed: SearchIndex.Typed, _ written: SearchIndex.Word, _ near: [UInt16: Units]) -> Answer? {
		let length = typed.text.count
		let most = length >= SearchData.twoSlipsFrom ? 2 : length >= SearchData.oneSlipFrom ? 1 : 0
		guard most > 0, abs(length - written.text.count) <= most else { return nil }
		let cost = distance(typed.text, written.text, most, near)
		return cost > Double(most) ? nil : Answer(value: SearchData.slip - SearchData.slipCost * cost, kind: .slip)
	}
}
