// apps/ergoptia/src/ios/src/core/TipWidths.swift

/// How wide the offers of the bar are, for the first ones to be always seen.
public enum TipWidths {
	/// How many offers are never pushed out of the bar by a long one.
	public static let seen = 3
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

	/// The width of each offer.
	/// - Parameters:
	///   - width: That of the bar, its margins left out.
	///   - gap: What stands between two offers.
	///   - fills: Whether several offers share what they leave.
	public static func all(_ natural: [Double], width: Double, gap: Double, fills: Bool) -> [Double] {
		func gaps(_ count: Int) -> Double { gap * Double(max(0, count - 1)) }
		var widths = natural
		if let most = most(natural, room: width - gaps(min(natural.count, seen))) {
			for i in widths.indices.prefix(seen) { widths[i] = min(widths[i], most) }
		}
		let spare = width - gaps(widths.count) - widths.reduce(0, +)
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
