// apps/ergoptia/src/ios/src/core/Toml.swift

/// A settings file as the computers write theirs, read and changed line by line: what nobody asked to change keeps its
/// bytes, comments included. A line that cannot be read is skipped and named, and costs that line only. The same rules as
/// Toml.java, held by the same cases.
struct Toml {
	enum Value: Hashable {
		case flag(Bool), whole(Int), real(Double), text(String), list([Value])
	}

	/// One value and where it stands.
	struct Entry {
		/// The names that lead to it, those of its table included.
		let path: [String]
		let value: Value
		/// The names written on its line.
		fileprivate let own: [String]
		fileprivate let start, valueStart, valueEnd: Int
		/// The line it is alone on, or its place in the inline table around it.
		fileprivate let around: Range<Int>
		fileprivate let inline: Int?
	}

	/// An inline table: { a = 1, b = 2 }.
	private struct Inline {
		let path: [String]
		var close = 0
		/// Where each member starts and ends, the spaces around it included.
		var members: [Range<Int>] = []
	}

	private struct Header {
		let path: [String]
		let end: Int
	}

	/// Thrown where a value or a name cannot be read.
	private struct Unread: Error {}

	private typealias Sign = Unicode.Scalar
	private static let mark: Sign = "\u{FEFF}"
	private static let inlineEnds = Set(",]}# \t\r\n".unicodeScalars)

	private(set) var entries: [Entry] = []
	/// The numbers of the lines that say nothing, from 1.
	private(set) var broken: [Int] = []
	private var headers: [Header] = []
	private var inlines: [Inline] = []
	private let signs: [Sign]
	private var at = 0

	var text: String { Self.string(signs[...]) }

	init(_ text: String) { self.init(Array(text.unicodeScalars)) }

	private init(_ signs: [Sign]) {
		self.signs = signs
		if signs.first == Self.mark { at = 1 }
		var table: [String]? = []
		var line = 1
		while at < signs.count {
			let start = at
			blanks()
			if !isEnded {
				do {
					if signs[at] == "[" { table = try header() } else if let table { try assignment(table, lineStart: start) } else { throw Unread() }
				} catch {
					at = start
					blanks()
					// The values below a table nobody can name would go to the table before it.
					if signs[at] == "[" { table = nil }
					broken.append(line)
					while at < signs.count, !isBreak(at) { at += 1 }
				}
			}
			comment()
			feed()
			line += (start..<at).filter { signs[$0] == "\n" || (signs[$0] == "\r" && !isPair($0)) }.count
		}
	}

	// ======= Reading =======

	private static func string(_ signs: ArraySlice<Sign>) -> String {
		var text = String.UnicodeScalarView()
		text.append(contentsOf: signs)
		return String(text)
	}

	private func isPair(_ index: Int) -> Bool { index + 1 < signs.count && signs[index] == "\r" && signs[index + 1] == "\n" }

	private func isBreak(_ index: Int) -> Bool { signs[index] == "\n" || signs[index] == "\r" }

	private func isBlank(_ sign: Sign) -> Bool { sign == " " || sign == "\t" }

	private mutating func blanks() { while at < signs.count, isBlank(signs[at]) { at += 1 } }

	private mutating func comment() {
		blanks()
		if at < signs.count, signs[at] == "#" { while at < signs.count, !isBreak(at) { at += 1 } }
	}

	private mutating func feed() {
		guard at < signs.count else { return }
		if isPair(at) { at += 1 }
		if isBreak(at) { at += 1 }
	}

	/// Whether nothing more than a comment stands on the line.
	private var isEnded: Bool { at >= signs.count || isBreak(at) || signs[at] == "#" }

	private mutating func takes(_ sign: Sign) -> Bool {
		guard at < signs.count, signs[at] == sign else { return false }
		at += 1
		return true
	}

	private mutating func need(_ sign: Sign) throws { if !takes(sign) { throw Unread() } }

	private func lineEnd(_ index: Int) -> Int { signs[index...].firstIndex { $0 == "\n" || $0 == "\r" } ?? signs.count }

	private func has(_ text: [Sign], _ index: Int) -> Bool { signs[index...].starts(with: text) }

	private mutating func header() throws -> [String] {
		try need("[")
		let isList = takes("[")
		let path = try names()
		try need("]")
		if isList { try need("]") }
		blanks()
		guard isEnded else { throw Unread() }
		// A list of tables: its values are read, and nothing new is written there.
		if !isList { headers.append(Header(path: path, end: lineEnd(at))) }
		return path
	}

	private mutating func names() throws -> [String] {
		var names: [String] = []
		repeat {
			blanks()
			names.append(try name())
			blanks()
		} while takes(".")
		return names
	}

	private mutating func name() throws -> String {
		if at < signs.count, signs[at] == "\"" || signs[at] == "'" { return try line() }
		let start = at
		while at < signs.count, Self.isBare(signs[at]) { at += 1 }
		guard at > start else { throw Unread() }
		return Self.string(signs[start..<at])
	}

	private static func isBare(_ sign: Sign) -> Bool {
		switch sign {
		case "a"..."z", "A"..."Z", "0"..."9", "_", "-": return true
		default: return false
		}
	}

	private mutating func assignment(_ table: [String], lineStart: Int) throws {
		let (kept, tables, start) = (entries.count, inlines.count, at)
		do {
			let own = try names()
			try need("=")
			blanks()
			let valueStart = at
			let value = try value(table + own, deep: 0)
			let valueEnd = at
			blanks()
			guard isEnded else { throw Unread() }
			var end = lineEnd(at)
			if end < signs.count { end += isPair(end) ? 2 : 1 }
			if let value {
				entries.append(
					Entry(
						path: table + own, value: value, own: own, start: start, valueStart: valueStart, valueEnd: valueEnd, around: lineStart..<end, inline: nil))
			}
		} catch {
			entries.removeSubrange(kept...)
			inlines.removeSubrange(tables...)
			throw error
		}
	}

	/// The value there; nil for an inline table, whose values are entries of their own.
	private mutating func value(_ path: [String], deep: Int) throws -> Value? {
		guard at < signs.count, deep <= ConfigNames.File.deepest else { throw Unread() }
		let sign = signs[at]
		switch sign {
		case "{":
			try inline(path, deep: deep)
			return nil
		case "[": return try list(path, deep: deep)
		case "\"", "'": return .text(has([sign, sign, sign], at) ? try lines(sign) : try line())
		default:
			let start = at
			while at < signs.count, !Self.inlineEnds.contains(signs[at]) { at += 1 }
			return try Self.plain(Self.string(signs[start..<at]))
		}
	}

	private static func plain(_ text: String) throws -> Value {
		if text == "true" { return .flag(true) }
		if text == "false" { return .flag(false) }
		guard !text.hasPrefix("_"), !text.hasSuffix("_"), !text.contains("__") else { throw Unread() }
		let number = text.filter { $0 != "_" }
		for (begins, radix) in [("0x", 16), ("0o", 8), ("0b", 2)] where number.hasPrefix(begins) {
			let digits = number.dropFirst(begins.count)
			guard digits.first?.isHexDigit ?? false, let whole = Int(digits, radix: radix) else { throw Unread() }
			return .whole(whole)
		}
		let unsigned = number.first == "-" || number.first == "+" ? number.dropFirst() : number[...]
		let digits = unsigned.prefix { $0.isASCII && $0.isNumber }
		guard !digits.isEmpty, digits == "0" || digits.first != "0" else { throw Unread() }
		if digits.count == unsigned.count {
			guard let whole = Int(number) else { throw Unread() }
			return .whole(whole)
		}
		// Swift reads more than a file may hold: « 1. », « nan », a number in base 16.
		var rest = unsigned.dropFirst(digits.count)
		if rest.first == "." {
			let part = rest.dropFirst().prefix { $0.isASCII && $0.isNumber }
			guard !part.isEmpty else { throw Unread() }
			rest = rest.dropFirst(part.count + 1)
		}
		if let exponent = rest.first {
			var power = rest.dropFirst()
			if power.first == "-" || power.first == "+" { power = power.dropFirst() }
			guard exponent == "e" || exponent == "E", !power.isEmpty, power.allSatisfy({ $0.isASCII && $0.isNumber }) else { throw Unread() }
		}
		guard let real = Double(number) else { throw Unread() }
		return .real(real)
	}

	private mutating func list(_ path: [String], deep: Int) throws -> Value {
		try need("[")
		var values: [Value] = []
		let kept = entries.count
		while true {
			between()
			if takes("]") { break }
			if let value = try value(path, deep: deep + 1) { values.append(value) }
			between()
			if takes(",") { continue }
			try need("]")
			break
		}
		// A table inside a list is nothing a name leads to.
		entries.removeSubrange(kept...)
		return .list(values)
	}

	/// The spaces, the ends of lines and the comments between the values of a list.
	private mutating func between() {
		var before = -1
		while before != at {
			before = at
			comment()
			feed()
		}
	}

	private mutating func inline(_ path: [String], deep: Int) throws {
		try need("{")
		let index = inlines.count
		inlines.append(Inline(path: path))
		while true {
			let member = at
			blanks()
			if inlines[index].members.isEmpty, takes("}") { break }
			let start = at
			let own = try names()
			try need("=")
			blanks()
			let valueStart = at
			let value = try value(path + own, deep: deep + 1)
			let valueEnd = at
			blanks()
			inlines[index].members.append(member..<valueEnd)
			if let value {
				entries.append(
					Entry(
						path: path + own, value: value, own: own, start: start, valueStart: valueStart, valueEnd: valueEnd, around: member..<at, inline: index))
			}
			if takes(",") { continue }
			try need("}")
			break
		}
		inlines[index].close = at - 1
	}

	/// A text on one line.
	private mutating func line() throws -> String {
		let quote = signs[at]
		at += 1
		var text = String.UnicodeScalarView()
		while at < signs.count, !isBreak(at) {
			let sign = signs[at]
			at += 1
			if sign == quote { return String(text) }
			text.append(sign == "\\" && quote == "\"" ? try escaped() : sign)
		}
		throw Unread()
	}

	/// A text on several lines, whose first end of line does not count.
	private mutating func lines(_ quote: Sign) throws -> String {
		let end = [quote, quote, quote]
		at += end.count
		feed()
		var text = String.UnicodeScalarView()
		while at < signs.count {
			if has(end, at) {
				at += end.count
				// Up to two quotes may stand before the three that close.
				while takes(quote) { text.append(quote) }
				return String(text)
			}
			let sign = signs[at]
			at += 1
			if sign != "\\" || quote != "\"" {
				text.append(sign)
			} else if at < signs.count, isBlank(signs[at]) || isBreak(at) {
				blanks()
				guard at >= signs.count || isBreak(at) else { throw Unread() }
				while at < signs.count, isBlank(signs[at]) || isBreak(at) { at += 1 }
			} else {
				text.append(try escaped())
			}
		}
		throw Unread()
	}

	private static let escapes: [Sign: Sign] = ["b": "\u{8}", "t": "\t", "n": "\n", "f": "\u{C}", "r": "\r", "\"": "\"", "\\": "\\"]
	private static let escaping = Dictionary(uniqueKeysWithValues: escapes.map { ($1, $0) })
	/// How many digits follow \u and \U.
	private static let codes: [Sign: Int] = ["u": 4, "U": 8]

	private mutating func escaped() throws -> Sign {
		guard at < signs.count else { throw Unread() }
		let sign = signs[at]
		at += 1
		if let known = Self.escapes[sign] { return known }
		guard let count = Self.codes[sign], at + count <= signs.count else { throw Unread() }
		let digits = Self.string(signs[at..<at + count])
		at += count
		guard digits.allSatisfy({ $0.isASCII && $0.isHexDigit }), let code = UInt32(digits, radix: 16), let written = Sign(code) else { throw Unread() }
		return written
	}

	// ======= Writing =======

	subscript(path: [String]) -> Value? { entry(path)?.value }

	/// The names of a place written with dots.
	static func path(_ dotted: String) -> [String] { dotted.components(separatedBy: ".") }

	private func entry(_ path: [String]) -> Entry? { entries.last { $0.path == path } }

	/// The same file with this value there; nil takes it away.
	func with(_ path: [String], _ value: Value?) -> Toml {
		guard let value else {
			guard let entry = entry(path) else { return self }
			return without(entry).with(path, nil)
		}
		if let entry = entry(path) { return entry.value == value ? self : replaced(entry, value) }
		let table = Array(path.dropLast())
		let name = Self.written(path[path.count - 1]) + " = " + Self.written(value)
		if let header = headers.first(where: { $0.path == table }) { return afterLine(header.end, name) }
		if let inline = inlines.first(where: { $0.path == table }) {
			return changed(inline.close..<inline.close, (inline.members.isEmpty ? "" : ",") + name)
		}
		// Beside its neighbors, when they were written with their whole name.
		if let beside = entries.last(where: { $0.inline == nil && $0.own.count > 1 && $0.path.dropLast() == path.dropLast() }) {
			var end = beside.around.upperBound
			while end > beside.valueEnd, isBreak(end - 1) { end -= 1 }
			return afterLine(end, Self.written(Array(beside.own.dropLast())) + "." + name)
		}
		let isEmpty = signs.isEmpty || signs == [Self.mark]
		let gap = isEmpty ? "" : isBreak(signs.count - 1) ? "\n" : "\n\n"
		return changed(signs.count..<signs.count, gap + "[" + Self.written(table) + "]\n" + name + "\n")
	}

	private func changed(_ place: Range<Int>, _ text: String) -> Toml {
		Toml(Array(signs[..<place.lowerBound]) + Array(text.unicodeScalars) + Array(signs[place.upperBound...]))
	}

	private func afterLine(_ end: Int, _ line: String) -> Toml {
		// A file that ends one line as Windows does gets its new ones so.
		let isWindows = signs.indices.contains { isPair($0) }
		let feed = isWindows ? "\r\n" : end < signs.count ? String(signs[end]) : "\n"
		if end >= signs.count { return changed(end..<end, feed + line) }
		let next = end + (isPair(end) ? 2 : 1)
		return changed(next..<next, line + feed)
	}

	private func replaced(_ entry: Entry, _ value: Value) -> Toml {
		guard entry.inline == nil else { return changed(entry.valueStart..<entry.valueEnd, Self.written(value)) }
		let name = entry.own.count > 1 ? told(entry) : Self.written(entry.own)
		return changed(entry.start..<entry.valueEnd, name + " = " + Self.written(value))
	}

	/// The names of a line as they are written there.
	private func told(_ entry: Entry) -> String {
		var names = signs[entry.start..<entry.valueStart]
		names = names[..<(names.lastIndex(of: "=") ?? names.endIndex)]
		while let last = names.last, isBlank(last) { names.removeLast() }
		return Self.string(names)
	}

	private func without(_ entry: Entry) -> Toml {
		guard let index = entry.inline else { return changed(entry.around, "") }
		let inline = inlines[index]
		let place = inline.members.firstIndex { $0.lowerBound == entry.around.lowerBound } ?? 0
		if place + 1 < inline.members.count { return changed(entry.around.lowerBound..<inline.members[place + 1].lowerBound, "") }
		return place > 0 ? changed(inline.members[place - 1].upperBound..<entry.valueEnd, "") : changed(entry.around.lowerBound..<inline.close, "")
	}

	private static func written(_ names: [String]) -> String { names.map { written($0) }.joined(separator: ".") }

	private static func written(_ name: String) -> String {
		!name.isEmpty && name.unicodeScalars.allSatisfy { isBare($0) } ? name : quoted(name)
	}

	private static func written(_ value: Value) -> String {
		switch value {
		case .flag(let flag): return String(flag)
		case .whole(let whole): return String(whole)
		case .real(let real): return String(real)
		case .text(let text): return quoted(text)
		case .list(let list): return "[" + list.map { written($0) }.joined(separator: ", ") + "]"
		}
	}

	private static func quoted(_ text: String) -> String {
		var signs = String.UnicodeScalarView()
		for sign in text.unicodeScalars {
			if let known = escaping[sign] {
				signs.append(contentsOf: ["\\", known])
			} else if sign < " " || sign == "\u{7F}" {
				let code = String(sign.value, radix: 16, uppercase: true)
				signs.append(contentsOf: ("\\u" + String(repeating: "0", count: (codes["u"] ?? 0) - code.count) + code).unicodeScalars)
			} else {
				signs.append(sign)
			}
		}
		return "\"" + String(signs) + "\""
	}
}
