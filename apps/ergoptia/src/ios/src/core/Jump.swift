// apps/ergoptia/src/ios/src/core/Jump.swift

/// Where an action takes the cursor in what iOS shows of the text: on a long one it stops where that ends, and the next
/// press goes on from there. The names are those of gestures.json.
enum Jump: String {
	case start, end, paraprev, paranext, docstart, docend

	/// How many characters the cursor moves, less than none to the left.
	func characters(before: String, after: String) -> Int {
		func toStart(_ text: some BidirectionalCollection<Character>) -> Int { text.reversed().prefix { !$0.isNewline }.count }
		let toEnd = after.prefix { !$0.isNewline }.count
		switch self {
		case .start: return -toStart(before)
		case .end: return toEnd
		// From the start of a paragraph, to that of the one before.
		case .paraprev: return -(before.last?.isNewline == true ? 1 + toStart(before.dropLast()) : toStart(before))
		case .paranext: return min(after.count, toEnd + 1)
		case .docstart: return -before.count
		case .docend: return after.count
		}
	}
}
