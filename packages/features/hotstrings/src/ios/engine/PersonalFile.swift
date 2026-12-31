// packages/features/hotstrings/src/ios/engine/PersonalFile.swift

/// The hotstrings a computer keeps in a TOML file, as reader.lua reads them: a line it leaves out alone is left out here,
/// and a file it refuses is refused whole. Both replay hotstring_reader_vectors.json and phone_exchange.cases.json.
public struct PersonalFile {
	/// A value written beside the text of a hotstring.
	enum Value: Equatable {
		case text(String), texts([String]), flag(Bool), table
		/// Anything else, as it is written.
		case raw(String)

		/// Whether it is one the computers read.
		var isKnown: Bool { if case .raw(let text) = self { return Keys.isNumber(text) } else { return true } }

		/// A whole number of the range of priorities; any other is none, so that it never wins over every hotstring.
		func priority(most: Int) -> Int? {
			guard case .raw(let text) = self else { return nil }
			var digits = text.hasPrefix("+") ? text.dropFirst() : Substring(text)
			let radix = ["0x": 16, "0o": 8, "0b": 2][String(digits.prefix(2))] ?? 10
			if radix != 10 { digits = digits.dropFirst(2) }
			guard digits.first?.isHexDigit == true, let n = Int(digits.filter { $0 != "_" }, radix: radix) else { return nil }
			return n <= most ? n : nil
		}
	}

	/// One hotstring as the file spells it.
	struct Row {
		let trigger, output: String
		let values: [String: Value]
		/// Its own priority, else that of its section, else that of the file, else that of what the user wrote.
		var priority = 0

		func `is`(_ name: String) -> Bool { values[name] == .flag(true) }
	}

	/// Why a file is refused whole.
	public struct Damaged: Error {
		public let line: Int
	}

	/// A line left out alone.
	private struct Skipped: Error {}

	/// The highest priority the schema of the files knows.
	private static let (meta, sectionsKey, orderKey, priorityKey) = ("_meta", "sections", "sections_order", "priority")
	/// A line of the short form, « abbreviation = text »: a word, then its end, and nothing follows.
	private static let short: [String: Value] = ["is_word": .flag(true), "final_result": .flag(true)]

	/// The names of the sections, in the order the file asks for.
	private(set) var sections: [String] = []
	/// The hotstrings, section after section.
	private(set) var rows: [Row] = []
	/// The numbers of the lines that say nothing readable.
	private(set) var unreadable: [Int] = []

	/// The names each section uses, hotstrings or not: none may come twice.
	private(set) var claimed: [String: Set<String>] = [:]
	/// The number of the last line each section writes.
	private(set) var ends: [String: Int] = [:]

	private var found: [String: [Row]] = [:]
	private var priorities: [String: Int] = [:]
	private var whole: Int?
	/// The highest priority the schema of the files knows.
	private let most: Int
	/// The line being read, and the first one of its value.
	private var (line, first) = (0, 0)
	/// What the last header opened: a path of the file's own words, or a section of hotstrings.
	private var path: [String] = []
	private var section: String?

	/// - Parameters:
	///   - usual: The priority of a hotstring that says none.
	///   - most: The highest priority.
	/// - Throws: `Damaged` when the file is not whole: nothing of it may be used.
	init(_ text: String, usual: Int, most: Int) throws {
		self.most = most
		var names: [String] = []
		try read(Scalars(text), &names)
		var seen = Set<String>()
		let all = (sections + names).filter { seen.insert($0).inserted }.compactMap { name in found[name].map { (name, $0) } }
		sections = all.map(\.0)
		for (name, found) in all {
			for var row in found {
				row.priority = row.values[PersonalFile.priorityKey]?.priority(most: most) ?? priorities[name] ?? whole ?? usual
				rows.append(row)
			}
		}
	}

	private var damaged: Damaged { Damaged(line: first) }

	/// A damaged text refuses the file, but one between apostrophes only its line, as older files have them.
	private func malformed(_ line: Scalars, _ at: Int) -> Error {
		at < line.count && line[at] == "'" ? Skipped() : damaged
	}

	// ======= Lines =======

	private static func lines(_ text: Scalars) -> [Scalars] {
		var (lines, line) = ([Scalars](), Scalars())
		for (i, c) in text.enumerated() {
			if c == "\n", i > 0, text[i - 1] == "\r" { continue }
			if c == "\n" || c == "\r" {
				lines.append(line)
				line = []
			} else if i > 0 || c != "\u{FEFF}" {
				line.append(c)
			}
		}
		return lines + [line]
	}

	private mutating func read(_ text: Scalars, _ names: inout [String]) throws {
		var open = LineScan()
		var value: Scalars?
		for raw in PersonalFile.lines(text) {
			line += 1
			if let begun = value {
				let goesOn = open.over(raw, from: 0)
				let all = begun + ["\n"] + open.code(raw)
				value = goesOn ? all : nil
				if !goesOn { try content(all.trimmed) }
				continue
			}
			first = line
			let line = raw.trimmed
			if line.isEmpty || line[0] == "#" { continue }
			if line[0] == "[" {
				try header(line, &names)
				continue
			}
			if let equals = LineScan.equals(line), open.over(line, from: equals + 1) {
				if LineScan.comment(line).map({ $0 > equals }) ?? true {
					value = open.code(line)
					continue
				}
				// A sign in a comment assigns nothing, so nothing stays open.
				open = LineScan()
			}
			try content(line)
		}
		if value != nil { throw damaged }
	}

	private mutating func header(_ whole: Scalars, _ names: inout [String]) throws {
		var line = whole
		let isList = line.holds("[[", at: 0)
		func isNamed(_ line: Scalars) -> Bool { line.count >= 4 && isList && line.holds("]]", at: line.count - 2) }
		if let comment = LineScan.comment(line) { line = Array(line[..<comment]).trimmed } else if isList, !isNamed(line) {
			line = Keys.beforeComment(line)
		}
		(path, section) = ([], nil)
		let name: Scalars
		if isList {
			// The names of the sections are older than the paths of TOML: they are taken as they are.
			guard isNamed(line) else { throw damaged }
			name = Array(line[2..<(line.count - 2)])
		} else {
			guard let found = Keys.header(line) else { throw damaged }
			path = found
			name = Array(line[1..<(line.count - 1)])
			if path[0] == PersonalFile.meta || !Keys.isBare(name) { return }
		}
		section = name.text
		if found[name.text] == nil {
			found[name.text] = []
			names.append(name.text)
		}
		ends[name.text] = self.line
	}

	private mutating func content(_ line: Scalars) throws {
		if let section { ends[section] = self.line }
		do {
			let isSaid: Bool
			if let section {
				isSaid = try entry(line, in: section) || plain(line, in: section)
			} else {
				isSaid = path.first == PersonalFile.meta ? try about(line) : false
			}
			if !isSaid, Keys.isDamaged(line) { unreadable.append(first) }
		} catch is Skipped {
			unreadable.append(first)
		}
	}

	// ======= What the file says of itself =======

	private mutating func about(_ line: Scalars) throws -> Bool {
		if path.count == 1, let equals = LineScan.equals(line), Array(line[..<equals]).trimmed.text == PersonalFile.orderKey {
			var cursor = Cursor(line, equals + 1)
			cursor.space()
			if cursor.now == "[" {
				guard let names = cursor.texts(whole: false) else { throw damaged }
				sections += names
				return true
			}
		}
		guard let (name, value) = try pair(line) else { return false }
		if name == PersonalFile.priorityKey, let priority = value.priority(most: most) {
			if path.count == 1 { whole = priority }
			if path.count == 3, path[1] == PersonalFile.sectionsKey { priorities[path[2]] = priority }
		}
		return value.isKnown
	}

	// ======= Entries =======

	private mutating func claim(_ name: String, in section: String) throws {
		guard claimed[section, default: []].insert(name).inserted else { throw damaged }
	}

	private mutating func entry(_ line: Scalars, in section: String) throws -> Bool {
		let isListed = sections.contains(section)
		var cursor = Cursor(line)
		let trigger: String
		if cursor.isQuoted {
			guard let name = cursor.oneLine() else { throw malformed(line, 0) }
			trigger = name
		} else {
			trigger = isListed ? cursor.name() : ""
			if trigger.isEmpty { return false }
		}
		cursor.space()
		if cursor.now != "=" { throw malformed(line, 0) }
		cursor.at += 1
		cursor.space()
		let at = cursor.at
		let row: Row
		if isListed, cursor.isQuoted {
			guard let output = cursor.text() else { throw malformed(line, at) }
			cursor.space()
			if cursor.now != nil, cursor.now != "#" { throw malformed(line, at) }
			row = Row(trigger: trigger, output: output, values: PersonalFile.short)
		} else {
			if cursor.now != "{" { return false }
			var values = try members(&cursor, isEntry: true)
			let output = values.removeValue(forKey: "output")
			if output == nil, values["action"] == nil { return false }
			if case .text(let text) = output { row = Row(trigger: trigger, output: text, values: values) } else {
				row = Row(trigger: trigger, output: "", values: values)
			}
		}
		try claim(trigger, in: section)
		found[section]?.append(row)
		return true
	}

	/// A line of a section that is no hotstring; its name is taken all the same.
	private mutating func plain(_ line: Scalars, in section: String) throws -> Bool {
		guard let (name, value) = try pair(line) else { return false }
		try claim(name, in: section)
		return value.isKnown
	}

	/// « name = value », or nil when the line is none.
	private func pair(_ line: Scalars) throws -> (String, Value)? {
		var cursor = Cursor(line)
		let isQuoted = cursor.isQuoted
		guard let name = isQuoted ? cursor.oneLine() : cursor.name() else { throw malformed(line, 0) }
		if name.isEmpty { return nil }
		cursor.space()
		if cursor.now != "=" {
			if isQuoted { throw malformed(line, 0) }
			return nil
		}
		cursor.at += 1
		cursor.space()
		if cursor.now == "{" {
			_ = try members(&cursor, isEntry: false)
			return (name, .table)
		}
		return (name, try value(&cursor, [" ", "\t", "\n", "#"]))
	}

	/// The values of a table on its line. A name written twice refuses the file.
	private func members(_ cursor: inout Cursor, isEntry: Bool) throws -> [String: Value] {
		var all: [String: Value] = [:]
		cursor.at += 1
		var name = cursor.member()
		while !name.isEmpty {
			if all[name] != nil { throw damaged }
			cursor.space()
			if cursor.now != "=" { return all }
			cursor.at += 1
			cursor.space()
			let (at, isText) = (cursor.at, cursor.isQuoted)
			if cursor.now == "[" {
				guard let texts = cursor.texts(whole: true) else { throw damaged }
				all[name] = .texts(texts)
			} else {
				all[name] = try value(&cursor, [",", "}"])
			}
			// A text cut short by a stray quote would otherwise be kept, and what follows it lost.
			if isText, isEntry, !cursor.ends { throw malformed(cursor.line, at) }
			name = cursor.member()
		}
		return all
	}

	private func value(_ cursor: inout Cursor, _ stops: Set<Unicode.Scalar>) throws -> Value {
		let at = cursor.at
		if cursor.isQuoted {
			guard let text = cursor.text() else { throw malformed(cursor.line, at) }
			return .text(text)
		}
		let raw = cursor.until(stops)
		return raw == "true" ? .flag(true) : raw == "false" ? .flag(false) : .raw(raw)
	}
}
