// apps/ergoptia/src/ios/src/core/Layout.swift

import Foundation

/// Data of the app that cannot be read: the message says which and why.
public struct KeyboardDataError: Error, CustomStringConvertible {
	public let description: String

	public init(_ description: String) { self.description = description }
}

/// One file of the layout library: four levels per physical key, and the dead
/// keys. A value starting with U+0001 names a dead key.
public struct Layout: Sendable {
	/// What is held with a key.
	public struct Level: OptionSet, Hashable, Sendable {
		public let rawValue: Int

		public init(rawValue: Int) { self.rawValue = rawValue }

		public static let shift = Level(rawValue: 1)
		public static let altgr = Level(rawValue: 2)
	}

	private struct File: Decodable {
		let name: String
		let rows: [String: [String?]]
		let dead: [String: [String: String]]
		let board: BigBoard?
	}

	private static let deadMark: Character = "\u{1}"
	private static let levels = 4
	private static let space = "Space"
	/// The dead keys named after the one mark they add, whatever else a layout hangs on them.
	private static let marks = [
		"acute", "grave", "circumflex", "diaeresis", "tilde", "cedilla", "caron", "breve", "macron", "ogonek", "stroke",
		"above", "below", "greek", "currency"
	]
	/// From this many different marks a dead key is a layer of its own.
	private static let several = 3

	public let id: String
	public let name: String
	public private(set) var rows: [String: [String?]]
	private let dead: [String: [String: String]]
	/// The dead keys that open a whole layer rather than add one mark, as the « 1dk » of Ergo-L and others does.
	private let layers: Set<String>
	/// The big keys that this layout comes with, or nil for one that every usual board can take.
	public private(set) var big: BigBoard?
	/// Whether a key other than Space writes something with AltGr.
	public private(set) var hasAltgr: Bool

	public init(id: String, json: Data) throws { self.init(id: id, try JSONDecoder().decode(File.self, from: json)) }

	private init(id: String, _ file: File) {
		self.id = id
		name = file.name
		rows = file.rows.mapValues { values in (0..<Layout.levels).map { $0 < values.count ? values[$0] : nil } }
		dead = file.dead
		big = file.board
		layers = Set(file.dead.filter { name, table in Layout.isLayer(name, table) }.keys)
		hasAltgr = rows.contains { $0.key != Layout.space && $0.value[Level.altgr.rawValue] != nil }
	}

	// ======= Packed =======

	/// What stands between the values, the lists and the parts of a packed layout, and for a value that is missing (layout-pack.mjs).
	private static let (nothing, part, list, separator) = ("\u{1C}", UInt8(0x1D), UInt8(0x1E), UInt8(0x1F))
	private static let (newLine, tab) = (UInt8(ascii: "\n"), UInt8(ascii: "\t"))
	/// A last part, which few have: made for a keyboard without a key after the left Shift, which no phone has.
	private static let ansi = "ansi"

	/// A layout among others, « id, tab, layout » to a line; nil when it is not there.
	/// - Parameters:
	///   - other: The one to read in its place, while it is still to come.
	///   - lines: The file of them all, which iOS maps: only the line sought is read as a text.
	public init?(id: String, as other: String? = nil, among lines: Data) throws {
		guard let line = Layout.line(other ?? id, lines) else { return nil }
		// A board of big keys is JSON: it holds the places of its keys.
		if line.first == UInt8(ascii: "{") {
			try self.init(id: id, json: Data(line))
			return
		}
		func texts(_ list: Data) -> [String?] {
			list.split(separator: Layout.separator, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
				.map { $0 == Layout.nothing ? nil : $0 }
		}
		func lists(_ part: Data) -> [[String?]] { part.split(separator: Layout.list).map { texts($0) } }
		let parts = line.split(separator: Layout.part, omittingEmptySubsequences: false)
		guard parts.count == 4 || (parts.count == 5 && String(decoding: parts[4], as: UTF8.self) == Layout.ansi) else {
			throw KeyboardDataError("layout \(id): these are not the parts of a layout")
		}
		func named<Value>(_ lists: [[String?]], _ value: ([String?]) throws -> Value) throws -> [String: Value] {
			try lists.reduce(into: [:]) { all, list in
				guard let name = list.first ?? nil else { throw KeyboardDataError("layout \(id): a list without a name") }
				all[name] = try value(Array(list.dropFirst()))
			}
		}
		self.init(id: id, File(
			name: String(decoding: parts[0], as: UTF8.self),
			rows: try named(lists(parts[2])) { $0 },
			dead: try named(lists(parts[3])) { pairs in
				guard pairs.count.isMultiple(of: 2), !pairs.contains(nil) else { throw KeyboardDataError("layout \(id): a sign without its result") }
				let pairs = pairs.compactMap { $0 }
				return Dictionary(stride(from: 0, to: pairs.count, by: 2).map { (pairs[$0], pairs[$0 + 1]) }, uniquingKeysWith: { $1 })
			},
			board: nil))
	}

	/// What follows a name at the start of a line.
	private static func line(_ id: String, _ lines: Data) -> Data? {
		let start = Data(id.utf8) + [tab]
		var from = lines.startIndex
		while let found = lines.range(of: start, in: from..<lines.endIndex) {
			if found.lowerBound == lines.startIndex || lines[found.lowerBound - 1] == newLine {
				return lines[found.upperBound...].prefix { $0 != newLine }
			}
			from = found.upperBound
		}
		return nil
	}

	/// The keys the user changed in a layout: what each gives, level by level.
	public typealias Changes = [String: [String?]]

	/// The layout with some keys changed.
	public func changed(_ changes: Changes) -> Layout {
		var layout = self
		for (code, values) in changes {
			layout.rows[code] = (0..<Layout.levels).map { $0 < values.count ? values[$0] : nil }
			if code != Layout.space, layout.rows[code]?[Level.altgr.rawValue] != nil { layout.hasAltgr = true }
		}
		return layout
	}

	/// The layout with the code of braille the user chose, asked for by a board that writes with it.
	/// - Parameters:
	///   - id: The code.
	///   - file: Gives a file of the codes by its name.
	public func braille(_ id: String, file: (String) throws -> Data) throws -> Layout {
		var layout = self
		try layout.big?.read { try BrailleCode(id, file: file) }
		return layout
	}

	private static func isLayer(_ name: String, _ table: [String: String]) -> Bool {
		if marks.contains(where: name.contains) { return false }
		var found = Set<Unicode.Scalar>()
		for value in table.values {
			let parts = Array(value.decomposedStringWithCanonicalMapping.unicodeScalars)
			if parts.count == 2, parts[0].isLetter, parts[1].properties.generalCategory == .nonspacingMark {
				found.insert(parts[1])
			}
		}
		return found.count >= several
	}

	/// The name of the dead key a value stands for, or nil.
	public static func deadKey(_ value: String?) -> String? {
		value.flatMap { $0.first == deadMark ? String($0.dropFirst()) : nil }
	}

	private static func isLetter(_ value: String?) -> Bool {
		deadKey(value) != nil || (value?.unicodeScalars.first?.isLetter ?? false)
	}

	/// Whether a dead key opens a whole layer rather than adds one mark.
	func opensLayer(_ name: String) -> Bool { layers.contains(name) }

	/// Whether a small keyboard must find room for this key.
	func isWanted(_ code: String) -> Bool { Layout.isLetter(rows[code]?[0]) }

	func has(_ code: String) -> Bool { rows[code] != nil }

	/// What a key gives.
	public func value(_ code: String, _ level: Level) -> String? {
		guard let values = rows[code] else { return nil }
		if level == .shift, values[1] == nil, let plain = values[0], Layout.deadKey(plain) == nil { return Casing.upper(plain) }
		return values[level.rawValue]
	}

	/// How a value is drawn.
	public func drawn(_ value: String?) -> String {
		guard let value else { return "" }
		if let name = Layout.deadKey(value) {
			if layers.contains(name) { return Hotstrings.magic }
			let alone = dead[name]?[" "].map(Layout.trim) ?? ""
			return alone.isEmpty || Layout.deadKey(alone) != nil ? "◌" : alone
		}
		if value == " " { return "␣" }
		// A space no line may break at is drawn, with the sign the shared keyboards use.
		return String(Layout.trim(value).unicodeScalars.map { $0.isNoBreak ? "⍽" : Character($0) })
	}

	private static func trim(_ value: String) -> String { value.trimmingCharacters(in: CharacterSet(charactersIn: " \t\n\r")) }

	/// What a value becomes after a dead key, or nil when the dead key says nothing about it.
	public func value(_ value: String?, after deadKey: String?) -> String? {
		guard let value, let deadKey else { return nil }
		return dead[deadKey]?[value]
	}

	/// What a key writes after a dead key: their combination, else both signs one after the other.
	public func combined(_ value: String, after deadKey: String) -> String {
		if let combined = self.value(value, after: deadKey) { return combined }
		let alone = self.value(" ", after: deadKey) ?? ""
		return (Layout.deadKey(alone) == nil ? alone : "") + (Layout.deadKey(value) == nil ? value : "")
	}
}
