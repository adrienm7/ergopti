// apps/ergoptia/src/ios/src/core/Over.swift

/// What stands small over a letter and a slide up writes: the digits on the first row, once their own row is given back
/// to the screen, and the common signs on the two others.
public enum Over {
	static let digits = "digitsOver"
	static let signs = "signsOver"

	/// What a slide on a letter writes.
	public enum Slide: String, Sendable { case over, shift, altgr }

	/// What stands over the key at this place, or nil.
	static func sign(_ code: String, digits: Bool, signs: Bool) -> String? {
		if let at = Tuning.Over.digitKeys.firstIndex(of: code) { return digits ? Tuning.Over.digits[at] : nil }
		guard signs, let at = Tuning.Over.signKeys.firstIndex(of: code) else { return nil }
		return Tuning.Over.signs[at]
	}

	/// Whether a finger that may draw a word goes straight up from the first row instead: nothing is above it to spell.
	/// - Parameter trace: Where it went, in keys.
	static func rises(_ code: String, _ trace: [(x: Float, y: Float)]) -> Bool {
		guard Tuning.Over.digitKeys.contains(code), let start = trace.first, let end = trace.last else { return false }
		let (straight, rise) = (Float(Tuning.Over.straight), Float(Tuning.Over.rise))
		return end.y - start.y < -rise && trace.allSatisfy { abs($0.x - start.x) <= straight && $0.y - start.y <= rise }
	}

	/// The capital that a sign takes the place of moves down, where AltGr has nothing.
	static func slide(isUp: Bool, hasOver: Bool, hasAltgr: Bool) -> Slide {
		isUp ? (hasOver ? .over : .shift) : hasOver && !hasAltgr ? .shift : .altgr
	}
}
