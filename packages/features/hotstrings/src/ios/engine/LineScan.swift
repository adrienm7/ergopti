// packages/features/hotstrings/src/ios/engine/LineScan.swift

/// What stays open from one line of a TOML file to the next: a list, a table or a long text (record_scanner.lua).
struct LineScan {
	private var depth = 0
	/// The three quotes that close the long text.
	private var quote: String?
	/// Where the comment of the last line begins.
	private(set) var comment: Int?

	/// Reads one more line; whether its value goes on after it.
	mutating func over(_ line: Scalars, from start: Int) -> Bool {
		comment = nil
		var at = start
		while at < line.count {
			let c = line[at]
			if let quote {
				if c == "\\", quote.hasPrefix("\"") {
					at += 2
				} else if line.holds(quote, at: at) {
					at = LineScan.closing(line, at)
					self.quote = nil
				} else {
					at += 1
				}
			} else if c == "#" {
				comment = at
				break
			} else if let long = LineScan.long(line, at) {
				quote = long
				at += 3
			} else if c == "\"" || c == "'" {
				guard let after = LineScan.after(line, at) else { break }
				at = after
			} else {
				if c == "[" || c == "{" { depth += 1 } else if c == "]" || c == "}" { depth = max(0, depth - 1) }
				at += 1
			}
		}
		return depth > 0 || quote != nil
	}

	/// The line last read, without its comment.
	func code(_ line: Scalars) -> Scalars { comment.map { Array(line[..<$0]) } ?? line }

	/// The three quotes that open a long text here.
	static func long(_ line: Scalars, _ at: Int) -> String? { ["\"\"\"", "'''"].first { line.holds($0, at: at) } }

	/// After the last quote of those that close a long text: it may end with one or two of its own.
	static func closing(_ line: Scalars, _ at: Int) -> Int {
		var end = at + 3
		while end < line.count, line[end] == line[at] { end += 1 }
		return end
	}

	/// After the text on one line that opens at `at`; nil when nothing closes it.
	static func after(_ line: Scalars, _ at: Int) -> Int? {
		var i = at + 1
		while i < line.count {
			if line[i] == line[at] { return i + 1 }
			i += line[i] == "\\" && line[at] == "\"" ? 2 : 1
		}
		return nil
	}

	/// Where the comment of a whole line begins.
	static func comment(_ line: Scalars) -> Int? {
		var scan = LineScan()
		_ = scan.over(line, from: 0)
		return scan.comment
	}

	/// Where the first equals sign out of a quoted name stands.
	static func equals(_ line: Scalars) -> Int? {
		var quote: Unicode.Scalar?
		var i = 0
		while i < line.count {
			let c = line[i]
			if c == "\\", quote == "\"" { i += 1 } else if quote != nil { quote = c == quote ? nil : quote } else if c == "\"" || c == "'" {
				quote = c
			} else if c == "=" { return i }
			i += 1
		}
		return nil
	}
}
