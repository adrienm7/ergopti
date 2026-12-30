// apps/ergoptia/src/ios/src/core/MacLayout.swift

import Foundation

/// A macOS .keylayout file as every system reads it: the canonical form of the shared reader (keylayout.lua, schema 1), tag
/// by tag as the shared one does, so that the same file gives the same keys on a phone and on a computer, or is refused by
/// both. The first of two elements with one name wins, but for the base of a map and a repeated modifierMap.
struct MacLayout {
	/// The modifiers of a map, whatever their side: those that must be held, and those that may.
	struct Held {
		var required: Set<String> = []
		var optional: Set<String> = []

		/// Whether exactly these are the ones held.
		func fits(_ pressed: Set<String>) -> Bool { required.isSubset(of: pressed) && pressed.isSubset(of: required.union(optional)) }
	}

	/// A map chosen by any of these modifiers.
	final class Select {
		let index: Int
		fileprivate(set) var modifiers: [Held] = []

		fileprivate init(_ index: Int) { self.index = index }
	}

	private final class Modifiers {
		let usual: Int
		var selects: [Select] = []

		init(_ usual: Int) { self.usual = usual }
	}

	/// What a key writes, or the action it runs: one of the two.
	struct Key {
		let output: String?
		let action: String?
	}

	final class KeyMap {
		/// The map that has the keys this one lacks.
		fileprivate(set) var base: (set: String, index: Int)?
		fileprivate(set) var keys: [Int: Key] = [:]
	}

	/// What an action writes in one state, and the state it leaves; nil for either it does not do.
	struct When {
		let output: String?
		let next: String?
	}

	/// What an action does in each state.
	final class Action {
		fileprivate(set) var whens: [String: When] = [:]
	}

	/// The state where no dead key waits.
	static let neutral = "none"

	private(set) var name = ""
	private(set) var mapSet = ""
	private(set) var defaultIndex = 0
	private(set) var selects: [Select] = []
	private(set) var sets: [String: [Int: KeyMap]] = [:]
	private(set) var actions: [String: Action] = [:]
	/// The names of the actions as they come: of two that a dead key changes from the same sign, the last one counts.
	private(set) var order: [String] = []
	private(set) var terminators: [String: String] = [:]

	// ======= What a conversion asks =======

	/// The map that these modifiers choose.
	func map(_ pressed: Set<String>) -> Int {
		selects.first { $0.modifiers.contains { $0.fits(pressed) } }?.index ?? defaultIndex
	}

	/// The key of a map, or of those it borrows from; two that borrow from each other end at the deepest.
	func key(_ index: Int, _ code: Int) -> Key? {
		var place = (set: mapSet, index: index)
		for _ in 0..<Tuning.MacLayout.deepest {
			guard let map = sets[place.set]?[place.index] else { return nil }
			if let key = map.keys[code] { return key }
			guard let base = map.base else { return nil }
			place = base
		}
		return nil
	}

	// ======= Tags =======

	private static func wrong(_ why: String) -> KeyboardDataError { KeyboardDataError("Fichier illisible : \(why)") }

	/// A pattern of the shared reader; a sign that joins the one before it is its own here, as everywhere.
	private struct Form {
		private let form: Regex<AnyRegexOutput>

		init(_ pattern: String) { form = try! Regex(pattern).matchingSemantics(.unicodeScalar) }

		/// What stands at the very start of a text: where it ends, and its parts.
		func start(_ text: Substring) -> (end: String.Index, parts: [Substring?])? {
			(try? form.prefixMatch(in: text)).map { ($0.range.upperBound, $0.output.map(\.substring)) }
		}

		func all(_ text: String) -> [(range: Range<String.Index>, parts: [Substring?])] {
			text.matches(of: form).map { ($0.range, $0.output.map(\.substring)) }
		}
	}

	/// The patterns of one reading.
	private struct Forms {
		let name = Form(Tuning.MacLayout.name)
		let attribute = Form(Tuning.MacLayout.attribute)
		let end = Form(Tuning.MacLayout.end)
		let known = Form(Tuning.MacLayout.known)
		let entity = Form(Tuning.MacLayout.entity)
		let number = Form(Tuning.MacLayout.number)
	}

	private struct Tag {
		let name: String
		let closes: Bool
		let isWhole: Bool
		let attributes: [String: String]
		let forms: Forms

		subscript(_ attribute: String) -> String? { attributes[attribute] }

		/// The identity of an element that must have one.
		func id() throws -> String {
			guard let id = self["id"] else { throw wrong("\(name) sans identifiant") }
			return id
		}

		func number(_ attribute: String) throws -> Int {
			// Too large, or the letters of a number that is not in base sixteen: no number.
			guard let text = self[attribute], let (end, parts) = forms.number.start(Substring(text)), end == text.endIndex,
				let number = Int(String(parts[1]! + parts[3]!), radix: parts[2] == nil ? 10 : 16)
			else { throw wrong("nombre attendu pour \(attribute) de \(name)") }
			return number
		}
	}

	/// A value of an attribute, its references read.
	private static func text(_ value: Substring, _ entity: Form) throws -> String {
		let value = String(value)
		guard value.utf8.contains(UInt8(ascii: "&")) else { return value }
		var (all, from) = ("", value.startIndex)
		for (range, parts) in entity.all(value) {
			let sign: String
			if let name = parts[3] {
				guard let named = Reader.entities[String(name)] else { continue }
				sign = named
			} else {
				let digits = parts[1] ?? parts[2]!
				guard let scalar = UInt32(digits, radix: parts[1] == nil ? 10 : 16).flatMap(Unicode.Scalar.init) else {
					throw wrong("caractère inconnu &#\(digits);")
				}
				sign = String(scalar)
			}
			all += value[from..<range.lowerBound] + sign
			from = range.upperBound
		}
		return all + value[from...]
	}

	private static func held(_ keys: String) throws -> Held {
		var held = Held()
		for token in keys.unicodeScalars.split(whereSeparator: { $0 == " " || (9...13).contains($0.value) }).map(String.init) {
			let isFree = token.hasSuffix("?")
			let one = isFree ? String(token.dropLast()) : token
			guard let modifier = Reader.modifiers[one] else { throw wrong("modificateur inconnu « \(one) »") }
			if isFree { held.optional.insert(modifier) } else { held.required.insert(modifier) }
		}
		return held
	}

	// ======= The file =======

	/// Goes through a file from tag to tag: however many levels it has, it never fills the stack.
	private struct Reader {
		static let entities = ["lt": "<", "gt": ">", "amp": "&", "quot": "\"", "apos": "'"]
		/// The modifiers whatever their side; « leftShift » does not exist, « shift » is it.
		static let modifiers: [String: String] = ["Shift", "Option", "Control"].reduce(into: ["command": "command", "caps": "caps"]) {
			for name in [$1.lowercased(), "right\($1)", "any\($1)"] { $0[name] = $1.lowercased() }
		}

		private let text: String
		private let forms = Forms()

		init(_ file: String) {
			// The comments go; one that is never closed stays.
			var (bare, rest) = ("", Substring(file))
			while let open = rest.range(of: "<!--"), let close = rest[open.upperBound...].range(of: "-->") {
				bare += rest[..<open.lowerBound]
				rest = rest[close.upperBound...]
			}
			text = bare + rest
		}

		/// The tag at the start of what is left and where it ends, or nil when what stands there is none.
		private func tag(_ rest: Substring) throws -> (tag: Tag, end: String.Index)? {
			guard let start = forms.name.start(rest) else { return nil }
			var (at, attributes) = (start.end, [String: String]())
			while let (from, parts) = forms.attribute.start(text[at...]) {
				guard let close = text.utf8[from...].firstIndex(of: parts[2]!.utf8.first!) else { break }
				attributes[String(parts[1]!)] = try MacLayout.text(text[from..<close], forms.entity)
				at = text.utf8.index(after: close)
			}
			guard let end = forms.end.start(text[at...]) else { return nil }
			let closes = rest.utf8.dropFirst().first == UInt8(ascii: "/")
			return (Tag(name: String(start.parts[1]!), closes: closes, isWhole: !end.parts[1]!.isEmpty, attributes: attributes, forms: forms), end.end)
		}

		func each(_ take: (Tag) throws -> Void) throws {
			var at = text.startIndex
			while let next = text.utf8[at...].firstIndex(of: UInt8(ascii: "<")) {
				let rest = text[next...]
				if let (tag, end) = try tag(rest) {
					at = end
					try take(tag)
				} else if forms.known.start(rest) != nil {
					// Its keys would be lost without a word.
					let shown = String(rest.prefix(Tuning.MacLayout.shown))
					throw wrong(Texts.Layouts.wrongElement.replacingOccurrences(of: "{text}", with: shown))
				} else { at = text.utf8.index(after: next) }
			}
		}
	}

	/// The elements that stand open around the tag being read.
	private struct Around {
		var first: Tag?
		var all: [String: Modifiers] = [:]
		var modifiers: Modifiers?
		var select: Select?
		var set: String?
		var map: KeyMap?
		var action: Action?
		var isEnding = false

		mutating func close(_ name: String) {
			switch name {
			case "modifierMap": modifiers = nil
			case "keyMapSelect": select = nil
			case "keyMapSet": set = nil
			case "keyMap": map = nil
			case "action": action = nil
			case "terminators": isEnding = false
			default: break
			}
		}
	}

	/// Reads the text of a file, or says why it cannot be.
	init(_ file: String) throws {
		var around = Around()
		try Reader(file).each { tag in
			if tag.closes { around.close(tag.name) } else { try open(tag, &around) }
		}
		guard let first = around.first else { throw KeyboardDataError("Ce fichier ne contient aucune disposition") }
		mapSet = first["mapSet"] ?? ""
		guard sets[mapSet] != nil else { throw KeyboardDataError("Touches absentes du fichier") }
		guard let own = around.all[first["modifiers"] ?? ""] else { throw KeyboardDataError("Modificateurs absents du fichier") }
		(defaultIndex, selects) = (own.usual, own.selects)
	}

	private mutating func open(_ tag: Tag, _ around: inout Around) throws {
		switch tag.name {
		case "keyboard": name = tag["name"] ?? ""
		case "layout": if around.first == nil, tag["first"] == "0" { around.first = tag }
		case "modifierMap":
			let modifiers = Modifiers(tag["defaultIndex"] == nil ? 0 : try tag.number("defaultIndex"))
			around.all[try tag.id()] = modifiers
			around.modifiers = modifiers
		case "keyMapSelect":
			guard let modifiers = around.modifiers else { return }
			let select = Select(try tag.number("mapIndex"))
			modifiers.selects.append(select)
			around.select = select
		case "modifier": if let select = around.select { select.modifiers.append(try MacLayout.held(tag["keys"] ?? "")) }
		case "terminators": around.isEnding = true
		case "when": add(when: tag, around)
		default: try open(keys: tag, &around)
		}
	}

	private mutating func open(keys tag: Tag, _ around: inout Around) throws {
		switch tag.name {
		case "keyMapSet":
			let id = try tag.id()
			around.set = id
			if sets[id] == nil { sets[id] = [:] }
		case "keyMap":
			guard let set = around.set else { return }
			let index = try tag.number("index")
			let map = sets[set]?[index] ?? KeyMap()
			sets[set]?[index] = map
			if tag["baseIndex"] != nil { map.base = (tag["baseMapSet"] ?? set, try tag.number("baseIndex")) }
			around.map = tag.isWhole ? nil : map
		case "key":
			guard let map = around.map, around.set != nil else { return }
			let code = try tag.number("code")
			let key = Key(output: tag["output"], action: tag["output"] == nil ? tag["action"] : nil)
			if map.keys[code] == nil, key.output != nil || key.action != nil { map.keys[code] = key }
		case "action":
			let (id, action) = (try tag.id(), Action())
			// A second one of the same name says nothing.
			if actions[id] == nil {
				actions[id] = action
				order.append(id)
			}
			around.action = tag.isWhole ? nil : action
		default: break
		}
	}

	private mutating func add(when tag: Tag, _ around: Around) {
		if let action = around.action {
			let state = tag["state"] ?? MacLayout.neutral
			guard action.whens[state] == nil else { return }
			action.whens[state] = When(output: tag["output"].flatMap { $0.isEmpty ? nil : $0 }, next: tag["next"])
		} else if around.isEnding, let state = tag["state"], terminators[state] == nil { terminators[state] = tag["output"] ?? "" }
	}
}
