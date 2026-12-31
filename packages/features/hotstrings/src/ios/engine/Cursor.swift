// packages/features/hotstrings/src/ios/engine/Cursor.swift

typealias Scalars = [Unicode.Scalar]

extension Scalars {
	/// Whether it is a space for the computers (Lua's %s).
	static func isBlank(_ c: Unicode.Scalar) -> Bool { c == " " || ("\t"..."\r").contains(c) }

	init(_ text: some StringProtocol) { self = Array(text.unicodeScalars) }

	var text: String {
		var view = String.UnicodeScalarView()
		view.append(contentsOf: self)
		return String(view)
	}

	var trimmed: Scalars {
		guard let first = firstIndex(where: { !Scalars.isBlank($0) }),
			let last = lastIndex(where: { !Scalars.isBlank($0) })
		else { return [] }
		return Array(self[first...last])
	}

	func holds(_ asked: String, at place: Int) -> Bool {
		place <= count && self[place...].starts(with: asked.unicodeScalars)
	}
}

/// A place in a line of TOML, and the names and texts that begin there (basic_string.lua).
struct Cursor {
	private static let escapes: [Unicode.Scalar: Unicode.Scalar] = [
		"b": "\u{08}", "t": "\t", "n": "\n", "f": "\u{0C}", "r": "\r", "\"": "\"", "\\": "\\",
	]

	let line: Scalars
	var at: Int

	init(_ line: Scalars, _ at: Int = 0) {
		self.line = line
		self.at = at
	}

	/// The character here, or nil at the end.
	var now: Unicode.Scalar? { at < line.count ? line[at] : nil }
	var isQuoted: Bool { now == "\"" || now == "'" }

	mutating func space() {
		while let now, Scalars.isBlank(now) { at += 1 }
	}

	static func isNamed(_ c: Unicode.Scalar, dash: Bool = true) -> Bool {
		("a"..."z").contains(c) || ("A"..."Z").contains(c) || ("0"..."9").contains(c) || c == "_" || (dash && c == "-")
	}

	/// A name without quotes; empty when none begins here.
	mutating func name(dash: Bool = true) -> String {
		let from = at
		while let now, Cursor.isNamed(now, dash: dash) { at += 1 }
		return Array(line[from..<at]).text
	}

	/// What stands before the first of these characters.
	mutating func until(_ stops: Set<Unicode.Scalar>) -> String {
		let from = at
		while let now, !stops.contains(now) { at += 1 }
		return Array(line[from..<at]).trimmed.text
	}

	/// A text on one line; nil when it is malformed.
	mutating func oneLine() -> String? {
		let from = at
		guard let end = LineScan.after(line, at) else { return nil }
		at = end
		let body = Array(line[(from + 1)..<(end - 1)])
		return line[from] == "\"" ? Cursor.unescaped(body, several: false) : body.text
	}

	/// A text on one line or on several; nil when it is malformed.
	mutating func text() -> String? {
		guard let quote = LineScan.long(line, at) else { return oneLine() }
		let isBasic = now == "\""
		let from = at + 3
		var i = from
		while i < line.count, !line.holds(quote, at: i) { i += isBasic && line[i] == "\\" ? 2 : 1 }
		at = LineScan.closing(line, i)
		// Two quotes at most may end the text itself.
		guard i < line.count, at - i <= 5 else { return nil }
		var body = Array(line[from..<(at - 3)])
		if body.first == "\n" { body.removeFirst() }
		return isBasic ? Cursor.unescaped(body, several: true) : body.text
	}

	/// Passes this character when it stands here, and says whether it did.
	mutating func skips(_ c: Unicode.Scalar) -> Bool {
		guard now == c else { return false }
		at += 1
		return true
	}

	/// The name of the next value of a table, after its comma; empty at its end.
	mutating func member() -> String {
		space()
		_ = skips(",")
		space()
		return name()
	}

	/// A list of texts; nil when one is malformed.
	/// - Parameter whole: Whether anything else than a text, a comma or the end makes it malformed too.
	mutating func texts(whole: Bool) -> [String]? {
		var all: [String] = []
		at += 1
		space()
		while !skips("]") {
			if isQuoted {
				guard let text = text() else { return nil }
				all.append(text)
			} else if !skips(",") {
				return whole ? nil : all
			}
			space()
		}
		return all
	}

	/// Whether what stands here may follow a text of a table: a comma, its end, or the next name.
	var ends: Bool {
		var next = self
		next.space()
		if next.now == nil || next.now == "," || next.now == "}" { return true }
		if next.name(dash: false).isEmpty { return false }
		next.space()
		return next.now == "="
	}

	private static func unescaped(_ body: Scalars, several: Bool) -> String? {
		var plain: Scalars = []
		var i = 0
		while i < body.count {
			let c = body[i]
			i += 1
			if c != "\\" {
				if (c < " " && c != "\t" && !(several && c == "\n")) || c == "\u{7F}" { return nil }
				plain.append(c)
				continue
			}
			// A character always follows it: the end of the text was not looked for there.
			if let known = escapes[body[i]] {
				plain.append(known)
				i += 1
			} else if body[i] == "u" || body[i] == "U" {
				let end = i + (body[i] == "u" ? 5 : 9)
				guard end <= body.count, let scalar = hex(body[(i + 1)..<end]).flatMap(Unicode.Scalar.init) else { return nil }
				plain.append(scalar)
				i = end
			} else {
				// At the end of a line, it joins the next text to this one.
				var next = Cursor(body, i)
				next.space()
				guard several, body[i..<next.at].contains("\n") else { return nil }
				i = next.at
			}
		}
		return plain.text
	}

	/// The number these digits write.
	static func hex(_ digits: ArraySlice<Unicode.Scalar>) -> UInt32? {
		guard digits.allSatisfy({ $0.properties.isASCIIHexDigit }) else { return nil }
		return UInt32(Array(digits).text, radix: 16)
	}
}
