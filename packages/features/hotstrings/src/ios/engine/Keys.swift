// packages/features/hotstrings/src/ios/engine/Keys.swift

/// The names of a TOML file (key_path.lua), and the lines that say nothing (damaged_line.lua).
enum Keys {
	/// The names of a path such as `_meta.sections."a name"`, or nil when it is none.
	static func path(_ text: Scalars) -> [String]? {
		var names: [String] = []
		var cursor = Cursor(text)
		repeat {
			cursor.space()
			let isQuoted = cursor.isQuoted
			guard let name = isQuoted ? cursor.oneLine() : cursor.name(), isQuoted || !name.isEmpty else { return nil }
			names.append(name)
			cursor.space()
			if cursor.now == nil { return names }
		} while cursor.skips(".")
		return nil
	}

	/// The path of a table header without its comment, or nil.
	static func header(_ line: Scalars) -> [String]? {
		var i = 1
		while i < line.count {
			if line[i] == "]" { return i == line.count - 1 ? path(Array(line[1..<i])) : nil }
			if line[i] == "\"" || line[i] == "'" {
				guard let after = LineScan.after(line, i) else { return nil }
				i = after
			} else {
				i += 1
			}
		}
		return nil
	}

	/// A section header without its comment, which an odd quote in its name hides; one that may end twice stays whole.
	static func beforeComment(_ line: Scalars) -> Scalars {
		var end: Int?
		for i in line.indices.dropFirst(2) where line.holds("]]", at: i) {
			var cursor = Cursor(line, i + 2)
			cursor.space()
			if cursor.now != "#" { continue }
			if end != nil { return line }
			end = i + 2
		}
		return end.map { Array(line[..<$0]) } ?? line
	}

	static func isBare(_ name: Scalars) -> Bool { !name.isEmpty && name.allSatisfy { Cursor.isNamed($0) } }

	/// Whether TOML knows such a number or date.
	static func isNumber(_ text: String) -> Bool {
		var rest = Scalars(text)
		let isSigned = rest.first == "+" || rest.first == "-"
		if isSigned { rest.removeFirst() }
		if ["inf", "nan"].contains(rest.text) { return true }
		guard let first = rest.first, ("0"..."9").contains(first) else { return false }
		// A date and its hour may stand apart.
		if !isSigned, rest.count > 11, rest[4] == "-", rest[10] == " " { rest.removeFirst(11) }
		return rest.allSatisfy { Cursor.isNamed($0) || $0 == "." || $0 == ":" || $0 == "+" }
	}

	/// Whether a line that gave nothing is damaged rather than something nobody reads.
	static func isDamaged(_ line: Scalars) -> Bool {
		guard let equals = LineScan.equals(line), path(Array(line[..<equals]).trimmed) != nil else { return true }
		var value = Array(line[(equals + 1)...])
		if let comment = LineScan.comment(value) { value.removeSubrange(comment...) }
		value = value.trimmed
		if let first = value.first, ["[", "{", "\"", "'"].contains(first) { return false }
		return !["true", "false"].contains(value.text) && !isNumber(value.text)
	}
}
