// apps/ergoptia/src/ios/src/core/Over.swift

/// What stands small over a letter and a slide up writes: the digits on the first row, once their own row is given back
/// to the screen, and the common signs on the two others.
public enum Over {
	static let digits = "digitsOver"
	static let signs = "signsOver"

	/// What a slide on a letter writes.
	public enum Slide: String, Sendable { case over, shift, altgr }

	/// What stands over the keys of a board, by the code of each: a row of letters takes its signs from the left, in the
	/// order it is drawn, so that « ( » and « ) » stay side by side on every layout.
	static func of(_ keys: [Key], digits: Bool, signs: Bool) -> [String: String] {
		var over: [String: String] = [:]
		func fill(_ row: [String], _ signs: [String]) {
			// The last key of a long row goes where the user wants it, and would push the signs of the others aside.
			let codes = row.prefix(Tuning.Over.columns)
			let drawn = keys.filter { $0.kind == .character && $0.code.map(codes.contains) == true }.sorted { $0.x < $1.x }
			for (key, sign) in zip(drawn, signs) { if let code = key.code { over[code] = sign } }
		}
		if digits { fill(Board.upper, Tuning.Over.digits) }
		if signs {
			fill(Board.home, Tuning.Over.home)
			fill(Board.lower, Tuning.Over.lower)
		}
		return over
	}

	/// Whether a finger that may draw a word goes straight up from the first row instead: nothing is above it to spell.
	/// - Parameter trace: Where it went, in keys.
	static func rises(_ code: String, _ trace: [(x: Float, y: Float)]) -> Bool {
		guard Board.upper.contains(code), let start = trace.first, let end = trace.last else { return false }
		let (straight, rise) = (Float(Tuning.Over.straight), Float(Tuning.Over.rise))
		return end.y - start.y < -rise && trace.allSatisfy { abs($0.x - start.x) <= straight && $0.y - start.y <= rise }
	}

	/// The capital that a sign takes the place of moves down, where AltGr has nothing.
	static func slide(isUp: Bool, hasOver: Bool, hasAltgr: Bool) -> Slide {
		isUp ? (hasOver ? .over : .shift) : hasOver && !hasAltgr ? .shift : .altgr
	}
}
