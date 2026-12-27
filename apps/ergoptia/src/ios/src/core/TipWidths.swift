// apps/ergoptia/src/ios/src/core/TipWidths.swift

/// How wide the offers of the bar may be, for the first ones to be always seen.
public enum TipWidths {
	/// How many offers are never pushed out of the bar by a long one.
	public static let seen = 3

	/// The most width each of the first offers may take, or nil when they fit as they are.
	/// - Parameters:
	///   - natural: What each offer would take.
	///   - room: The width of the bar, its margins and gaps left out.
	public static func most(_ natural: [Double], room: Double) -> Double? {
		let first = natural.prefix(seen).sorted()
		if first.reduce(0, +) <= room { return nil }
		// The short ones keep their width, and the long ones share what is left.
		var left = room
		for (i, width) in first.enumerated() {
			let share = left / Double(first.count - i)
			if width > share { return share }
			left -= width
		}
		return nil
	}
}
