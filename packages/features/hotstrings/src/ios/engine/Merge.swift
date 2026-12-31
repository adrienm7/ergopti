// packages/features/hotstrings/src/ios/engine/Merge.swift

/// What a computer brings beside the hotstrings of a phone: nothing changes before each question has its answer.
public struct Merge: Sendable {
	/// What becomes of an abbreviation that both have.
	public enum Choice: String, CaseIterable, Sendable {
		/// The one of the phone stays.
		case keep
		/// The one of the computer takes its place.
		case replace
		/// Both go.
		case neither
	}

	/// The same abbreviation on both sides, not alike.
	public struct Clash: Sendable {
		public let mine, theirs: Exchange.Entry
	}

	private let mine: [Exchange.Entry]
	public private(set) var added: [Exchange.Entry] = []
	public private(set) var asked: [Clash] = []
	/// How many the phone already has as they are.
	public private(set) var same = 0

	public init(_ mine: [Exchange.Entry], _ theirs: [Exchange.Entry]) {
		self.mine = mine
		let first = Dictionary(mine.map { ($0.key, $0) }) { first, _ in first }
		for entry in theirs {
			guard let now = first[entry.key] else {
				added.append(entry)
				continue
			}
			if Array(now.output.utf8) == Array(entry.output.utf8), now.flags == entry.flags { same += 1 } else {
				asked.append(Clash(mine: now, theirs: entry))
			}
		}
	}

	/// What the phone has then.
	/// - Parameter answers: One for each question, in the same order.
	public func result(_ answers: [Choice]) -> [Exchange.Entry] {
		var taken: [[UInt8]: Exchange.Entry] = [:]
		var gone = Set<[UInt8]>()
		for (clash, answer) in zip(asked, answers) where answer != .keep {
			gone.insert(clash.mine.key)
			if answer == .replace { taken[clash.mine.key] = clash.theirs }
		}
		return mine.compactMap { gone.contains($0.key) ? taken.removeValue(forKey: $0.key) : $0 } + added
	}
}
