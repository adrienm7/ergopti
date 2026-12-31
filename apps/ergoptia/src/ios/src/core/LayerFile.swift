// apps/ergoptia/src/ios/src/core/LayerFile.swift

import Foundation

/// What a layer file may name: the systems, the modifiers, the keys and the actions (layer-vocabulary.cjs).
public struct LayerVocabulary: Decodable {
	struct Limit: Decodable {
		let id: String
		let platforms: [String]
		let reason: String
	}
	struct Count: Decodable {
		let min, max: Int
	}
	struct KeyName: Decodable {
		let code: String
		let typed: Bool
	}
	struct Action: Decodable {
		let id, group, reason: String
		let repeats: Bool
		let does: [String]
	}

	let version, digits: Int
	/// The name of the user's own file.
	public let file: String
	let platforms, order, primary: [String]
	let limited: [Limit]
	let count: Count
	/// Whether each key of the registry is one of the keyboard, by its code.
	let keys: [String: Bool]
	/// The keys of the registry, row by row.
	let codes: [String]
	let actions: [String: Action]

	private enum CodingKeys: String, CodingKey {
		case version, digits, file, platforms, order, primary, limited, count, keys, actions
	}

	public init(from decoder: Decoder) throws {
		let box = try decoder.container(keyedBy: CodingKeys.self)
		version = try box.decode(Int.self, forKey: .version)
		digits = try box.decode(Int.self, forKey: .digits)
		file = try box.decode(String.self, forKey: .file)
		platforms = try box.decode([String].self, forKey: .platforms)
		order = try box.decode([String].self, forKey: .order)
		primary = try box.decode([String].self, forKey: .primary)
		limited = try box.decode([Limit].self, forKey: .limited)
		count = try box.decode(Count.self, forKey: .count)
		let names = try box.decode([KeyName].self, forKey: .keys)
		codes = names.map(\.code)
		keys = Dictionary(uniqueKeysWithValues: names.map { ($0.code, $0.typed) })
		actions = Dictionary(uniqueKeysWithValues: try box.decode([Action].self, forKey: .actions).map { ($0.id, $0) })
	}

	/// - Parameter json: layer_vocabulary.json, which make-resources.mjs writes from the files of the computers.
	public init(json: Data) throws { self = try JSONDecoder().decode(LayerVocabulary.self, from: json) }

	/// The place of a system in what each action does.
	func place(_ platform: String) -> Int {
		guard let place = platforms.firstIndex(of: platform) else { preconditionFailure("no system \(platform)") }
		return place
	}
}

/// A layer file of the computers (layers.toml): what each physical key does while a layer is held. It reads the
/// same files and refuses the same ones as the loaders of the computers, which replay the same cases.
public struct LayerFile {
	/// What a key of a layer does.
	public struct Binding: Equatable {
		/// The action by its name, or nil for a count or for keys written as they are.
		public let action: String?
		/// How many times the next action runs, or 0.
		public let count: Int
		/// The keys to send, each « modifier+modifier+Key »; none for a count or for an action the system makes.
		public let chords: [String]
		/// The way every loader writes it: « keystroke:ctrl+End@repeat », « call:… », « repeat_count:3 » or « none ».
		public let form: String
	}

	private struct Failure: Error {
		let code, reason: String
	}

	private static let meta = "_meta", version = "schema_version", names = "layers", every = "all"
	static let keys = "keystroke:", phone = "phone:"
	private static let call = "call:", count = "repeat_count:", nothing = "none", primary = "primary"
	private static let type = "invalid_value_type", field = "unknown_field", absent = "unavailable_on_os"

	/// « code|layer|section|key|reason » for each thing refused, in the words every loader uses.
	public private(set) var errors: [String] = []
	public private(set) var layers: [String: [String: Binding]] = [:]
	private let words: LayerVocabulary
	/// The system whose entries the file is read for, by its place in the vocabulary.
	private let system: Int
	/// The tables as they were read, for the next file; nil when the text is no layer file.
	private var tables: LayerLines.Table? = LayerLines.Table()

	/// Whether changing a key may write the file again: one that no loader reads is left as it is.
	public var isWritable: Bool { tables != nil }

	/// Reads a file for one of the systems of the vocabulary; nil is a file that is not there.
	public init(_ text: String?, platform: String, words: LayerVocabulary) {
		self.init(platform, words)
		guard let text else { return }
		if let lines = try? LayerLines(text, digits: words.digits) {
			open(lines.all)
		} else {
			refuse("toml_invalid")
			tables = nil
		}
	}

	/// Reads the same tables from an object, as a layout that carries its own layer holds them.
	/// - Throws: when the data is no JSON object.
	public init(json: Data, platform: String, words: LayerVocabulary) throws {
		self.init(platform, words)
		let all = LayerLines.Table()
		all.values = try JSONDecoder().decode([String: LayerLines.Value].self, from: json)
		open(all)
	}

	private init(_ platform: String, _ words: LayerVocabulary) {
		self.words = words
		system = words.place(platform)
	}

	private mutating func open(_ all: LayerLines.Table) {
		if all.values.isEmpty { return }
		tables = nil
		guard case .table(let head)? = all.values[Self.meta], let written = head.values[Self.version] else {
			return refuse("schema_version_missing")
		}
		guard case .number(Double(words.version)) = written else { return refuse("schema_version_unsupported") }
		for key in head.values.keys where key != Self.version { refuse(Self.field, section: Self.meta, key: key) }
		for key in all.values.keys where key != Self.meta && key != Self.names { refuse(Self.field, key: key) }
		guard let found = all.values[Self.names] else {
			tables = all
			return
		}
		guard case .table(let table) = found else { return refuse(Self.type, key: Self.names) }
		tables = all
		for (id, value) in table.values { read(id, value) }
	}

	private mutating func refuse(_ code: String, _ layer: String = "", section: String = "", key: String = "", reason: String = "") {
		errors.append([code, layer, section, key, reason].joined(separator: "|"))
	}

	private mutating func read(_ id: String, _ value: LayerLines.Value) {
		guard Self.isName(id) else { return refuse("invalid_layer_id", id) }
		guard case .table(let layer) = value else { return refuse(Self.type, id) }
		var sections: [String: [String: LayerLines.Value]] = [:]
		for (section, value) in layer.values {
			guard section == Self.every || words.platforms.contains(section) else {
				refuse("unknown_layer_section", id, section: section)
				continue
			}
			guard case .table(let table) = value else {
				refuse(Self.type, id, section: section)
				continue
			}
			sections[section] = table.values
			for (key, value) in table.values {
				guard words.keys[key] != nil else {
					refuse("unknown_key", id, section: section, key: key)
					continue
				}
				// Read even for another system: a mistake there is said on every one.
				if let wrong = check(value) { refuse(wrong, id, section: section, key: key) }
			}
		}
		var keys: [String: Binding] = [:]
		let own = words.platforms[system], mine = sections[own] ?? [:]
		// The entry of the system replaces the one of all, even refused: it never falls back in silence.
		let taken = (sections[Self.every] ?? [:]).filter { mine[$0.key] == nil }
		for (section, table) in [(Self.every, taken), (own, mine)] {
			for case (let key, .text(let what)) in table where words.keys[key] != nil && check(.text(what)) == nil {
				do throws(Failure) {
					keys[key] = try binding(what)
				} catch {
					refuse(error.code, id, section: section, key: key, reason: error.reason)
				}
			}
		}
		layers[id] = keys
	}

	/// The file with other keys, written as the layer editor of the computers writes it.
	/// - Parameters:
	///   - keys: What each key does from now on; nil gives it its usual work back. A change holds for the system read
	///     here and leaves the others as they were.
	///   - heading: The lines that say what the file is, those of navigation.json.
	/// - Returns: nil for a file that is not one.
	public func changed(_ layer: String, _ keys: [String: String?], heading: [String]) -> String? {
		guard let tables else { return nil }
		var all: [String: [String: [String: LayerLines.Value]]] = [:]
		for (id, value) in inside(tables.values[Self.names]) { all[id] = inside(value).compactMapValues(within) }
		var sections = all[layer] ?? [:]
		let own = words.platforms[system]
		for (key, value) in keys {
			sections[own]?[key] = nil
			let shared = sections[Self.every]?[key]
			if let value {
				if case .text(value)? = shared { continue }
				sections[own, default: [:]][key] = .text(value)
			} else if let shared {
				sections[Self.every]?[key] = nil
				for other in words.platforms where other != own && sections[other]?[key] == nil { sections[other, default: [:]][key] = shared }
			}
		}
		all[layer] = sections
		return written(all, about: inside(tables.values[Self.meta]), layer, heading)
	}

	private func within(_ value: LayerLines.Value?) -> [String: LayerLines.Value]? {
		guard case .table(let table)? = value else { return nil }
		return table.values
	}

	private func inside(_ value: LayerLines.Value?) -> [String: LayerLines.Value] { within(value) ?? [:] }

	private func written(
		_ all: [String: [String: [String: LayerLines.Value]]], about: [String: LayerLines.Value], _ first: String, _ heading: [String]
	) -> String {
		var lines = heading.map { "# " + $0 } + ["", "[\(Self.meta)]", "\(Self.version) = \(words.version)"]
		// What the file says of itself, its name for one, stays.
		for (key, value) in about.sorted(by: { $0.key < $1.key }) where key != Self.version && within(value) == nil {
			lines += value.line(key)
		}
		// The layer a held key opens comes first.
		for (id, sections) in Self.ordered(all, [first]) {
			for (name, keys) in Self.ordered(sections, [Self.every] + words.platforms) where !keys.isEmpty {
				lines += ["", "[\(Self.names).\(id).\(name)]"] + Self.ordered(keys, words.codes).flatMap { $1.line($0) }
			}
		}
		return lines.joined(separator: "\n") + "\n"
	}

	/// What has a name in the order of a list, then the others by name.
	private static func ordered<Named>(_ all: [String: Named], _ order: [String]) -> [(String, Named)] {
		order.compactMap { name in all[name].map { (name, $0) } } + all.filter { !order.contains($0.key) }.sorted { $0.key < $1.key }.map { ($0, $1) }
	}

	/// Why no system could read a value, or nil.
	private func check(_ value: LayerLines.Value) -> String? {
		guard case .text(let what) = value else { return Self.type }
		if what.hasPrefix(Self.count) {
			let digits = what.dropFirst(Self.count.count)
			let isWritten = !digits.isEmpty && digits.utf8.allSatisfy { (48...57).contains($0) }
			guard isWritten, let times = Int(digits), (words.count.min...words.count.max).contains(times) else {
				return "invalid_parameter"
			}
			return nil
		}
		if what.hasPrefix(Self.keys) { return areChords(what.dropFirst(Self.keys.count)) ? nil : "invalid_keystroke" }
		return words.actions[what] == nil && !what.hasPrefix(Self.phone) ? "unknown_action" : nil
	}

	private func areChords(_ text: Substring) -> Bool {
		text.split(separator: ",", omittingEmptySubsequences: false).allSatisfy { chord in
			let parts = chord.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
			let modifiers = parts.dropLast()
			return words.keys[parts[parts.count - 1]] == true && Set(modifiers).count == modifiers.count
				&& modifiers.allSatisfy { $0 == Self.primary || words.order.contains($0) }
		}
	}

	/// What a checked value does on the system.
	private func binding(_ what: String) throws(Failure) -> Binding {
		if what.hasPrefix(Self.count) {
			let times = Int(what.dropFirst(Self.count.count))!
			return Binding(action: nil, count: times, chords: [], form: Self.count + String(times))
		}
		if what.hasPrefix(Self.keys) {
			let chords = try chords(what.dropFirst(Self.keys.count))
			return Binding(action: nil, count: 0, chords: chords, form: Self.keys + chords.joined(separator: ","))
		}
		// An action only the phones have: a computer leaves the key alone and says so.
		if what.hasPrefix(Self.phone) { return Binding(action: what, count: 0, chords: [], form: what) }
		guard let action = words.actions[what] else { preconditionFailure("no action \(what)") }
		let does = action.does[system], again = action.repeats ? "@repeat" : ""
		if does.isEmpty { throw Failure(code: Self.absent, reason: action.reason) }
		if does == Self.nothing { return Binding(action: what, count: 0, chords: [], form: does) }
		if does.hasPrefix(Self.call) { return Binding(action: what, count: 0, chords: [], form: does + again) }
		let chords = try chords(does.dropFirst(Self.keys.count))
		return Binding(action: what, count: 0, chords: chords, form: Self.keys + chords.joined(separator: ",") + again)
	}

	/// The chords with the modifiers of the system, in the order of the vocabulary.
	private func chords(_ text: Substring) throws(Failure) -> [String] {
		try text.split(separator: ",").map { chord throws(Failure) in
			let parts = chord.split(separator: "+").map(String.init)
			let modifiers = parts.dropLast().map { $0 == Self.primary ? words.primary[system] : $0 }
			let limit = words.limited.first { modifiers.contains($0.id) && !$0.platforms.contains(words.platforms[system]) }
			if let limit { throw Failure(code: Self.absent, reason: limit.reason) }
			return (words.order.filter(modifiers.contains) + parts.suffix(1)).joined(separator: "+")
		}
	}

	/// A name of a layer: small letters, digits and « _ », a letter first.
	static func isName(_ id: String) -> Bool {
		guard let first = id.utf8.first, (97...122).contains(first) else { return false }
		return id.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }
	}
}

/// The lines of a layer file: the part of TOML that every loader reads (layer_actions.toml, « File format »).
struct LayerLines {
	final class Table {
		var values: [String: Value] = [:]
		var isNamed = false
	}
	enum Value: Decodable {
		/// A list or nothing fits no field of a layer file: it is refused as the wrong kind.
		case table(Table), text(String), number(Double), flag(Bool), other

		/// The line that gives a name this value, as a file writes it; none for what no loader could read.
		func line(_ name: String) -> [String] {
			let written: String
			switch self {
			case .text(let text): written = LayerLines.quoted(text)
			case .number(let number): written = Int(exactly: number).map(String.init) ?? "\(number)"
			case .flag(let flag): written = "\(flag)"
			case .table, .other: return []
			}
			return [LayerLines.quoted(name) + " = " + written]
		}

		init(from decoder: Decoder) throws {
			let box = try decoder.singleValueContainer()
			if let flag = try? box.decode(Bool.self) {
				self = .flag(flag)
			} else if let number = try? box.decode(Double.self) {
				self = .number(number)
			} else if let text = try? box.decode(String.self) {
				self = .text(text)
			} else if let values = try? box.decode([String: Value].self) {
				let table = Table()
				table.values = values
				self = .table(table)
			} else {
				self = .other
			}
		}
	}
	/// Why the text is no layer file.
	private struct Refused: Error {
		let why: String
	}
	private typealias Sign = Unicode.Scalar

	let all = Table()
	private let digits: Int
	private var line: [Sign] = []
	private var at = 0

	init(_ text: String, digits: Int) throws {
		self.digits = digits
		var signs = ArraySlice(text.unicodeScalars)
		if signs.first == "\u{FEFF}" { signs = signs.dropFirst() }
		var table = all
		for raw in signs.split(separator: "\n", omittingEmptySubsequences: false) {
			line = Array(raw.last == "\r" ? raw.dropLast() : raw)
			at = 0
			if line.contains(where: { ($0.value < 0x20 && $0 != "\t") || $0.value == 0x7F }) {
				throw Refused(why: "a control character")
			}
			if isOver() { continue }
			if take("[") {
				table = try header()
				continue
			}
			let key = try key()
			skipBlanks()
			guard take("=") else { throw Refused(why: "no value") }
			skipBlanks()
			let value = try value()
			guard isOver() else { throw Refused(why: "more after the value") }
			guard table.values.updateValue(value, forKey: key) == nil else { throw Refused(why: "a key named twice") }
		}
	}

	/// A text between its signs, with those no line holds escaped.
	static func quoted(_ text: String) -> String {
		let signs = text.unicodeScalars.map { sign -> String in
			if sign == "\"" || sign == "\\" { return "\\" + String(sign) }
			guard sign.value < 0x20 || sign.value == 0x7F else { return String(sign) }
			let code = String(sign.value, radix: 16, uppercase: true)
			return "\\u" + String(repeating: "0", count: 4 - code.count) + code
		}
		return "\"" + signs.joined() + "\""
	}

	private mutating func header() throws -> Table {
		var table = all, isLast = false
		while !isLast {
			skipBlanks()
			let name = try bare()
			skipBlanks()
			isLast = take("]")
			guard isLast || take(".") else { throw Refused(why: "a header") }
			let next = table.values[name] ?? .table(Table())
			table.values[name] = next
			guard case .table(let inside) = next else { throw Refused(why: "a value is no table") }
			table = inside
		}
		guard !table.isNamed, isOver() else { throw Refused(why: "a table named twice") }
		table.isNamed = true
		return table
	}

	private mutating func skipBlanks() {
		while at < line.count, line[at] == " " || line[at] == "\t" { at += 1 }
	}

	/// Whether only blanks and a comment are left.
	private mutating func isOver() -> Bool {
		skipBlanks()
		return at == line.count || line[at] == "#"
	}

	private mutating func take(_ sign: Sign) -> Bool {
		guard at < line.count, line[at] == sign else { return false }
		at += 1
		return true
	}

	/// What stands from here up to the first sign that does not fit.
	private mutating func run(_ fits: (Sign) -> Bool) -> String {
		let from = at
		while at < line.count, fits(line[at]) { at += 1 }
		return Self.text(line[from..<at])
	}

	private static func text(_ signs: some Sequence<Sign>) -> String {
		var view = String.UnicodeScalarView()
		view.append(contentsOf: signs)
		return String(view)
	}

	private mutating func key() throws -> String {
		if take("\"") { return try quoted() }
		return take("'") ? try literal() : try bare()
	}

	private mutating func bare() throws -> String {
		let name = run { $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || $0 == "_" || $0 == "-") }
		if name.isEmpty { throw Refused(why: "no name") }
		return name
	}

	private mutating func literal() throws -> String {
		let text = run { $0 != "'" }
		guard take("'") else { throw Refused(why: "an open text") }
		return text
	}

	private mutating func quoted() throws -> String {
		var signs: [Sign] = []
		while at < line.count {
			let sign = line[at]
			at += 1
			if sign == "\"" { return Self.text(signs) }
			signs.append(sign == "\\" ? try escaped() : sign)
		}
		throw Refused(why: "an open text")
	}

	private static let plain: [Sign: Sign] = [
		"b": "\u{8}", "t": "\t", "n": "\n", "f": "\u{C}", "r": "\r", "\"": "\"", "\\": "\\"
	]

	private mutating func escaped() throws -> Sign {
		guard at < line.count else { throw Refused(why: "an escape") }
		let kind = line[at]
		at += 1
		if let sign = Self.plain[kind] { return sign }
		let width = kind == "u" ? 4 : kind == "U" ? 8 : 0
		guard width > 0, at + width <= line.count else { throw Refused(why: "an escape") }
		let digits = line[at..<at + width]
		at += width
		// A half of a pair and a number past the last sign are no scalar.
		guard digits.allSatisfy({ $0.properties.isASCIIHexDigit }), let code = UInt32(Self.text(digits), radix: 16), code > 0,
			let sign = Sign(code)
		else { throw Refused(why: "an escape") }
		return sign
	}

	/// A text, true, false or a number.
	private mutating func value() throws -> Value {
		if take("\"") { return .text(try quoted()) }
		if take("'") { return .text(try literal()) }
		let word = run { $0 != " " && $0 != "\t" && $0 != "#" }
		if word == "true" || word == "false" { return .flag(word == "true") }
		if Self.fits(word, "[+-]?(0|[1-9](_?[0-9])*)") {
			let number = word.replacingOccurrences(of: "_", with: "")
			guard number.drop(while: { $0 == "+" || $0 == "-" }).count <= digits else { throw Refused(why: "a number too long") }
			return .number(Double(number)!)
		}
		guard Self.fits(word, "[+-]?(0|[1-9][0-9]*)([.][0-9]+)?([eE][+-]?[0-9]+)?"), let value = Double(word) else {
			throw Refused(why: "no value")
		}
		return .number(value)
	}

	private static func fits(_ word: String, _ pattern: String) -> Bool {
		word.range(of: "\\A(?:\(pattern))\\z", options: .regularExpression) != nil
	}
}
