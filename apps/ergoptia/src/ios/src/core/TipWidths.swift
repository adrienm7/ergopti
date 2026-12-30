// apps/ergoptia/src/ios/src/core/TipWidths.swift

/// How wide the offers of the bar are, for the first ones to be always seen.
public enum TipWidths {
	/// How many offers share the bar at most; those after them are reached by sliding.
	public static let seen = Tuning.Keyboard.shown
	/// How much wider than its text an offer may get.
	static let wider = 40.0

	/// The most width each of the first offers may take, or nil when they fit as they are.
	/// - Parameters:
	///   - natural: What each offer would take.
	///   - room: The width of the bar, its margins and gaps left out.
	public static func most(_ natural: [Double], room: Double) -> Double? {
		let first = natural.prefix(seen).sorted()
		if first.reduce(0, +) <= room { return nil }
		// The short ones keep their width, and the long ones share what is left.
		var left = room
		for (i, width) in first.dropLast().enumerated() {
			let share = left / Double(first.count - i)
			if width > share { return share }
			left -= width
		}
		return left
	}

	/// The widths of the offers seen at once, the first one the likeliest: the last ones are left out before that one is cut,
	/// or before one gets too narrow to be read. A first one too long for the whole bar is cut whatever the others do.
	/// - Parameters:
	///   - whole: The places of those that are never cut, as a code: half of one is no use.
	///   - width: That of the bar, its margins left out.
	///   - gap: What stands between two offers.
	public static func shared(_ natural: [Double], whole: Set<Int> = [], width: Double, gap: Double) -> [Double] {
		for count in stride(from: min(natural.count, seen), to: 1, by: -1) {
			let first = natural.prefix(count)
			let others = first.indices.filter { !whole.contains($0) }.map { natural[$0] }
			let room = width - gap * Double(count - 1) - (first.reduce(0, +) - others.reduce(0, +))
			if others.reduce(0, +) <= room { return Array(first) }
			guard let most = most(others, room: room), most >= Double(Tuning.Bar.leastOffer) else { continue }
			if whole.contains(0) || first[0] <= most || first[0] > width {
				return first.indices.map { whole.contains($0) ? natural[$0] : min(natural[$0], most) }
			}
		}
		return natural.prefix(1).map { min($0, width) }
	}

	/// The width of each offer, those that are reached by sliding among them.
	/// - Parameters:
	///   - whole: The places of those that are never cut.
	///   - width: That of the bar, its margins left out.
	///   - gap: What stands between two offers.
	///   - fills: Whether several offers share what they leave.
	public static func all(_ natural: [Double], whole: Set<Int> = [], width: Double, gap: Double, fills: Bool) -> [Double] {
		let first = shared(natural, whole: whole, width: width, gap: gap)
		let widths = first + natural.dropFirst(first.count).map { min($0, width) }
		let spare = width - gap * Double(max(0, widths.count - 1)) - widths.reduce(0, +)
		guard fills, widths.count > 1, spare > 0 else { return widths }
		let more = min(spare / Double(widths.count), wider)
		return widths.map { $0 + more }
	}

	/// Where the first offer begins in the bar: one alone may stand in its middle, as far as its place lets it.
	/// - Parameters:
	///   - from: Where the place of the offers begins in the bar.
	///   - place: The width of that place.
	///   - bar: The width of the whole bar.
	public static func start(of width: Double, from: Double, place: Double, bar: Double) -> Double {
		max(0, min((bar - width) / 2 - from, place - width))
	}
}

/// The name on a key, which gets smaller to fit.
public enum NameRoom {
	/// Whether it can still be read there; the key shows its sign when it cannot.
	/// - Parameters:
	///   - width: What the name takes at its usual size.
	///   - room: What the key has.
	public static func isRead(_ width: Double, in room: Double) -> Bool { room >= width * Tuning.Keyboard.nameLeast }
}
