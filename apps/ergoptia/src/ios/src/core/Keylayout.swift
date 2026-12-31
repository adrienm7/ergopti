// apps/ergoptia/src/ios/src/core/Keylayout.swift

import Foundation
#if canImport(FoundationXML)
	import FoundationXML
#endif

/// Reads a layout the user brings: a .keylayout file of macOS, or the format of the library. The rules are those of the
/// Android keyboard, so that one file gives the same layout and the same name on both phones.
public enum LayoutFile {
	/// A layout with fewer keys than this could not write a word.
	private static let least = 20

	/// A layout in the format of the library.
	private struct Written: Encodable {
		let name: String
		let language: String
		let source: String
		var rows: [String: [String?]] = [:]
		var dead: [String: [String: String]] = [:]
	}

	/// - Returns: The name of the file to keep, and what to write in it.
	public static func read(_ file: Data) throws -> (id: String, json: Data) {
		let isJson = file.first { !" \t\r\n".utf8.contains($0) } == UInt8(ascii: "{")
		let json = isJson ? file : try JSONEncoder().encode(Keylayout.read(file))
		let layout: Layout
		do { layout = try Layout(id: "", json: json) } catch is DecodingError { throw KeyboardDataError("ce n’est pas une disposition") }
		guard layout.rows.count >= least else { throw KeyboardDataError("moins de \(least) touches lues") }
		return (id(layout.name), json)
	}

	/// The name of its file: that of the layout in plain letters, and a sign of its own when these do not say it all.
	static func id(_ name: String) -> String {
		let folded = String(String.UnicodeScalarView(
			name.decomposedStringWithCanonicalMapping.lowercased().unicodeScalars.filter { $0.properties.generalCategory != .nonspacingMark }))
		let plain = folded.replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
		let isWhole = plain.contains { $0 != "-" } && folded.unicodeScalars.allSatisfy { $0.isASCII || !$0.isLetterOrDigit }
		if isWhole { return Backup.ownLayout + plain }
		// The hash of Java, which Android names its file with.
		let sign = name.utf16.reduce(Int32(0)) { $0 &* 31 &+ Int32($1) }
		return "\(Backup.ownLayout)\(plain)-\(String(UInt32(bitPattern: sign), radix: 16))"
	}

	// ======= XML =======

	/// An element of the file.
	private final class Node {
		let name: String
		let attributes: [String: String]
		private(set) weak var parent: Node?
		private(set) var children: [Node] = []

		init(_ name: String, _ attributes: [String: String]) { (self.name, self.attributes) = (name, attributes) }

		func add(_ child: Node) {
			child.parent = self
			children.append(child)
		}

		/// Every element of this name below this one, in the order of the file.
		func all(_ name: String) -> [Node] { children.flatMap { ($0.name == name ? [$0] : []) + $0.all(name) } }

		/// An attribute, or nil when it is empty.
		subscript(_ attribute: String) -> String? { attributes[attribute].flatMap { $0.isEmpty ? nil : $0 } }

		func number(_ attribute: String) throws -> Int {
			guard let number = attributes[attribute].flatMap({ Int($0) }) else { throw KeyboardDataError("nombre attendu : \(attribute)") }
			return number
		}
	}

	private final class Reader: NSObject, XMLParserDelegate {
		/// A layout has five levels; far beyond, reading the file would fill the stack.
		private static let deepest = 32
		private var open: [Node] = []
		private(set) var root: Node?
		private(set) var isTooDeep = false

		func parser(
			_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]
		) {
			let node = Node(name, attributes)
			if let last = open.last { last.add(node) } else { root = node }
			open.append(node)
			if open.count > Reader.deepest {
				isTooDeep = true
				parser.abortParsing()
			}
		}

		func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) { _ = open.popLast() }
	}

	// ======= Keys =======

	private struct Keylayout {
		private static let deadMark = "\u{1}"
		private static let mostHops = 8
		/// The keys of a Mac by their number.
		private static let codes: [Int: String] = {
			let text = """
				10 Backquote 18 Digit1 19 Digit2 20 Digit3 21 Digit4 23 Digit5 22 Digit6 26 Digit7 28 Digit8 25 Digit9 29 Digit0 27 Minus \
				24 Equal 12 KeyQ 13 KeyW 14 KeyE 15 KeyR 17 KeyT 16 KeyY 32 KeyU 34 KeyI 31 KeyO 35 KeyP 33 BracketLeft 30 BracketRight \
				0 KeyA 1 KeyS 2 KeyD 3 KeyF 5 KeyG 4 KeyH 38 KeyJ 40 KeyK 37 KeyL 41 Semicolon 39 Quote 42 Backslash 50 IntlBackslash \
				6 KeyZ 7 KeyX 8 KeyC 9 KeyV 11 KeyB 45 KeyN 46 KeyM 43 Comma 47 Period 44 Slash 49 Space
				"""
			let words = text.split(separator: " ")
			return Dictionary(uniqueKeysWithValues: stride(from: 0, to: words.count, by: 2).map { (Int(words[$0])!, String(words[$0 + 1])) })
		}()

		private var actions: [String: Node] = [:]
		private var sets: [String: [Int: (map: Node, keys: [Int: Node])]] = [:]

		/// The mark of UTF-16, in the order of either kind of processor: old Macs wrote the other one.
		private static func text(_ file: Data) throws -> String {
			let start = Array(file.prefix(2))
			let isWide = start == [0xFF, 0xFE] || start == [0xFE, 0xFF]
			guard let text = String(data: file, encoding: isWide ? .utf16 : .utf8) else { throw KeyboardDataError("fichier illisible") }
			var xml = text.replacingOccurrences(of: "\u{FEFF}", with: "")
			// Control characters are legal in these XML 1.1 files only, and type nothing here.
			for (form, with) in [
				(#"version="1\.1""#, #"version="1.0""#), ("(?s)<!DOCTYPE[^>]*>", ""), ("&#x0{0,3}(?:[01]?[0-9A-Fa-f]|7[Ff]);", ""),
				(#"encoding="[^"]*""#, #"encoding="UTF-8""#)
			] { xml = xml.replacingOccurrences(of: form, with: with, options: .regularExpression) }
			return xml
		}

		static func read(_ file: Data) throws -> Written {
			let (parser, reader) = (XMLParser(data: Data(try text(file).utf8)), Reader())
			parser.delegate = reader
			let isRead = parser.parse()
			if reader.isTooDeep { throw KeyboardDataError("fichier illisible : trop de niveaux") }
			guard isRead, let root = reader.root, root.name == "keyboard" else { throw KeyboardDataError("ce n’est pas une disposition .keylayout") }
			return try Keylayout(root).written(root)
		}

		private init(_ root: Node) throws {
			for action in root.all("action") { if let id = action["id"] { actions[id] = action } }
			for set in root.all("keyMapSet") {
				var maps: [Int: (map: Node, keys: [Int: Node])] = [:]
				for map in set.all("keyMap") {
					var keys: [Int: Node] = [:]
					for key in map.all("key") { keys[try key.number("code")] = key }
					maps[try map.number("index")] = (map, keys)
				}
				sets[set.attributes["id"] ?? ""] = maps
			}
		}

		private func written(_ root: Node) throws -> Written {
			guard let layout = root.all("layout").first else { throw KeyboardDataError("ce fichier ne contient aucune disposition") }
			let modifiers = root.all("modifierMap").last { $0.attributes["id"] == layout.attributes["modifiers"] }
			guard let modifiers else { throw KeyboardDataError("modificateurs absents du fichier") }
			let maps = try (0..<4).map { try Keylayout.map(modifiers, shift: $0 & 1 != 0, option: $0 & 2 != 0) }
			var written = Written(name: root["name"] ?? "Sans nom", language: "", source: "Importée")
			for (number, code) in Keylayout.codes {
				let values = try maps.map { try value(key(layout.attributes["mapSet"] ?? "", $0, number)) }
				if values.contains(where: { $0 != nil }) { written.rows[code] = values }
			}
			for action in actions.values {
				guard let base = value(action) else { continue }
				for when in action.all("when") {
					guard let state = when["state"], state != "none" else { continue }
					let out = when.attributes["output"] ?? when.attributes["next"].map { Keylayout.deadMark + $0 }
					if let out, !out.isEmpty { written.dead[state, default: [:]][base] = out }
				}
			}
			for when in root.all("terminators").flatMap({ $0.all("when") }) {
				guard let state = when["state"], let end = when["output"] else { continue }
				if written.dead[state]?[" "] == nil { written.dead[state, default: [:]][" "] = end }
			}
			return written
		}

		/// The key map that these modifiers select.
		private static func map(_ modifiers: Node, shift: Bool, option: Bool) throws -> Int {
			for select in modifiers.all("keyMapSelect") {
				for modifier in select.all("modifier") where fits(modifier.attributes["keys"] ?? "", shift: shift, option: option) {
					return try select.number("mapIndex")
				}
			}
			return try modifiers.number("defaultIndex")
		}

		private static func fits(_ keys: String, shift: Bool, option: Bool) -> Bool {
			var (hasShift, hasOption) = (false, false)
			for key in keys.lowercased().split(whereSeparator: \.isWhitespace) {
				let isFree = key.hasSuffix("?")
				if key.contains("shift") {
					hasShift = true
					if !isFree, !shift { return false }
				} else if key.contains("option") {
					hasOption = true
					if !isFree, !option { return false }
				} else if !isFree { return false }
			}
			return (hasShift || !shift) && (hasOption || !option)
		}

		/// A key of a map, or of the map it is made from.
		private func key(_ set: String, _ index: Int, _ code: Int) throws -> Node? {
			var (set, index) = (set, index)
			for _ in 0..<Keylayout.mostHops {
				guard let found = sets[set]?[index] else { return nil }
				if let key = found.keys[code] { return key }
				guard let base = found.map.attributes["baseMapSet"] else { return nil }
				(set, index) = (base, try found.map.number("baseIndex"))
			}
			return nil
		}

		private func value(_ key: Node?) -> String? {
			guard let key else { return nil }
			if key.attributes["output"] != nil { return key["output"] }
			let action = key.name == "action" ? key : key.attributes["action"].map { actions[$0] } ?? key.all("action").first
			guard let when = action?.all("when").first(where: { $0.attributes["state"] == "none" }) else { return nil }
			return when.attributes["next"].map { Keylayout.deadMark + $0 } ?? when["output"]
		}
	}
}
