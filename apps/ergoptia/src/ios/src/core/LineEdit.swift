// apps/ergoptia/src/ios/src/core/LineEdit.swift

/// What moves, copies or opens the line at the cursor, from the text around it, as far as the app shows it.
/// The names are those of gestures.json.
enum LineEdit: String, CaseIterable {
	case up = "moveup"
	case down = "movedown"
	case copyUp = "copyup"
	case copyDown = "copydown"
	case below

	/// Moves the cursor, removes characters before it, writes there, then moves again.
	struct Steps: Equatable {
		let to, removed: Int
		let written: String
		let then: Int
	}

	/// What it does between two texts, or nil when no line is there for it.
	func steps(before: String, after: String) -> Steps? {
		let above = before.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
		let under = after.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
		let right = under[0].count, line = String(above[above.count - 1]) + under[0]
		switch self {
		case .below: return Steps(to: right, removed: 0, written: "\n", then: 0)
		case .copyDown: return Steps(to: right, removed: 0, written: "\n" + line, then: -right)
		case .copyUp: return Steps(to: right, removed: 0, written: "\n" + line, then: -(right + 1 + line.count))
		case .up:
			guard above.count > 1 else { return nil }
			let other = above[above.count - 2]
			let gone = other.count + 1 + line.count
			return Steps(to: right, removed: gone, written: line + "\n" + other, then: -(right + 1 + other.count))
		case .down:
			guard under.count > 1 else { return nil }
			let gone = line.count + 1 + under[1].count
			return Steps(to: right + 1 + under[1].count, removed: gone, written: under[1] + "\n" + line, then: -right)
		}
	}

	/// Does it in a field.
	/// - Returns: Whether there was a line to change.
	func run(in target: TextTarget) -> Bool {
		guard let steps = steps(before: target.before, after: target.after) else { return false }
		if steps.to > 0 { target.move(steps.to) }
		for _ in 0..<steps.removed { target.deleteBackward() }
		target.insert(steps.written)
		if steps.then != 0 { target.move(steps.then) }
		return true
	}
}
