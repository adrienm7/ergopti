// apps/ergoptia/src/ios/src/core/Backup.swift

import Foundation

/// All the settings and the imported layouts in one file, that the Android keyboard writes and reads too (Backup.java).
/// What one phone does not have is kept as it came, so that a file that goes to the other phone and back loses nothing.
/// The copied texts, the words learned and what is chosen over the keys stay on the phone, out of the file.
public struct Backup: Sendable {
	private static let format = 1
	/// How the names of the layouts of the user's own begin; no other may be in a file.
	public static let ownLayout = "own-"
	private static let ownLayoutName = "own-[a-z0-9-]*"

	/// Any value of JSON: a layout goes through as it is.
	fileprivate enum Json: Codable, Sendable {
		case text(String), number(Double), flag(Bool), list([Json]), object([String: Json]), nothing

		init(from decoder: Decoder) throws {
			let box = try decoder.singleValueContainer()
			if box.decodeNil() { self = .nothing } else if let flag = try? box.decode(Bool.self) { self = .flag(flag) } else if let number = try? box.decode(Double.self) {
				self = .number(number)
			} else if let text = try? box.decode(String.self) { self = .text(text) } else if let list = try? box.decode([Json].self) {
				self = .list(list)
			} else { self = .object(try box.decode([String: Json].self)) }
		}

		func encode(to encoder: Encoder) throws {
			var box = encoder.singleValueContainer()
			switch self {
			case .text(let text): try box.encode(text)
			case .number(let number): try box.encode(number)
			case .flag(let flag): try box.encode(flag)
			case .list(let list): try box.encode(list)
			case .object(let object): try box.encode(object)
			case .nothing: try box.encodeNil()
			}
		}
	}

	fileprivate struct File: Codable {
		var format: Int
		var booleans: [String: Bool]
		var numbers: [String: Int]
		var texts: [String: String]
		var layouts: [String: Json]
		/// The layers of the user: a file of a version before them has none.
		var layers: [String: String]?
	}

	/// What Android calls the settings that iOS names otherwise.
	private static let names = [
		"beforeFold": "edgeFold", "beforeOpen": "edgeOpen", "beforeWhole": "edgeWhole", "center": "centerOpen",
		"word_fr": "words_fr", "word_en": "words_en"
	]
	/// The rows of keys, whose equal widths are a switch of their own on Android.
	private static let rows = ["row": "Fold", "split_row": "Open", "whole_row": "Whole"]
	private static let even = "even,"
	/// What stays on this phone: the picture behind the keys is not in the file.
	private static let local = Set(["back"])
	private static let colors = Set(["cHot", "cBack", "cTop", "cKey", "cFn", "cText", "cEnter"])
	/// What Android calls a wide keyboard that is not cut, the layout, those used last, and the user's own hotstrings.
	private static let (whole, split, layout, recent, hotstrings, family) = ("whole", "split", "layout", "last", "mine", "family_")
	/// What begins the name of the keys changed in a layout, and that of the signs of their long press.
	private static let (ownKeys, held) = ("own_", "long_")
	/// The layer of every layout, and what begins the name of that of one.
	private static let (layer, layerOf) = ("layer", "layer_")

	/// What a file gives.
	public let settings: Settings
	/// The imported layouts, each as its file.
	public let layouts: [String: Data]
	/// How many settings this phone has no use for: they stay in the next file.
	public let left: Int

	// ======= Writing =======

	/// - Parameter layouts: The imported layouts, each as its file.
	public static func write(_ settings: Settings, layouts: [String: Data]) throws -> Data {
		let saved = settings.saved
		var file = File(format: format, booleans: [:], numbers: [:], texts: [:], layouts: [:])
		for (name, value) in saved.foreign ?? [:] { file.put(value, name) }
		for (id, value) in saved.values where !local.contains(id) {
			if let screen = rows[id], case .text(let row) = value {
				let isEven = row.hasPrefix(even)
				file.booleans["even\(screen)"] = isEven
				file.texts["row\(screen)"] = isEven ? String(row.dropFirst(even.count)) : row
			} else if colors.contains(id), case .text(let hex) = value {
				if let color = Int(hex.dropFirst(), radix: 16) { file.numbers[id] = Int(Int32(bitPattern: 0xFF00_0000 | UInt32(color))) }
			} else if id == split, case .flag(let isSplit) = value {
				file.booleans[whole] = !isSplit
			} else {
				file.put(value, names[id] ?? id)
			}
		}
		for (id, isOn) in saved.families { file.booleans[family + id] = isOn }
		func json<Keys: Encodable>(_ keys: Keys) throws -> String {
			let encoder = JSONEncoder()
			encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
			return String(decoding: try encoder.encode(keys), as: UTF8.self)
		}
		for (id, keys) in saved.ownKeys ?? [:] where !keys.isEmpty { file.texts[ownKeys + id] = try json(keys) }
		for (id, keys) in saved.held ?? [:] where !keys.isEmpty { file.texts[held + id] = try json(keys) }
		for (id, chosen) in saved.layers ?? [:] { file.texts[id == Settings.everywhere ? layer : layerOf + id] = chosen }
		file.layers = settings.ownLayers
		file.texts[layout] = settings.layout
		if let last = saved.recent { file.texts[recent] = last.joined(separator: ",") }
		if let own = saved.hotstrings {
			file.texts[hotstrings] = lines(own)
		}
		file.layouts = try layouts.mapValues { try JSONDecoder().decode(Json.self, from: $0) }
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
		return try encoder.encode(file)
	}

	// ======= Reading =======

	/// Reads a file whole before anything is changed.
	/// - Parameters:
	///   - usual: The settings before, whose choices the file replaces: what counts them stays.
	///   - known: Whether this phone has a layout of this name.
	///   - reads: Whether a text is a file of a layer.
	public init(_ data: Data, usual: Settings, known: (String) -> Bool, reads: (String) -> Bool) throws {
		guard let file = try? JSONDecoder().decode(File.self, from: data) else {
			throw KeyboardDataError("ce fichier n’est pas une sauvegarde du clavier")
		}
		guard file.format == Backup.format else { throw KeyboardDataError("cette sauvegarde vient d’une version plus récente") }
		layouts = try Dictionary(uniqueKeysWithValues: file.layouts.map { id, layout in
			let isOwn = id.range(of: "^\(Backup.ownLayoutName)$", options: .regularExpression) != nil
			guard isOwn else { throw KeyboardDataError("nom de disposition refusé : \(id)") }
			let json = try JSONEncoder().encode(layout)
			_ = try Layout(id: id, json: json)
			return (id, json)
		})
		for (id, layer) in file.layers ?? [:] where !Settings.isOwn(layer: id) || !reads(layer) { throw KeyboardDataError("couche refusée : \(id)") }
		var (settings, foreign) = (usual, [String: SettingsCatalog.Value]())
		settings.reset()
		let chosen = file.texts[Backup.layout] ?? Settings.usualLayout
		guard known(chosen) || layouts[chosen] != nil else { throw KeyboardDataError("disposition absente : \(chosen)") }
		settings.layout = chosen
		settings.ownLayers = file.layers ?? [:]
		let values = file.booleans.mapValues { SettingsCatalog.Value.flag($0) }.merging(file.numbers.mapValues { .number($0) }) { a, _ in a }
			.merging(file.texts.mapValues { .text($0) }) { a, _ in a }
		for (name, value) in values where name != Backup.layout && !Backup.local.contains(name) {
			switch (name, value) {
			case (Backup.recent, .text(let last)): settings.recentLayouts = last.split(separator: ",").map(String.init)
			case (Backup.hotstrings, .text(let lines)): settings.hotstrings = Backup.hotstrings(lines)
			case (Backup.layer, .text(let id)): settings.choose(layer: id, for: Settings.everywhere)
			case (_, .text(let id)) where name.hasPrefix(Backup.layerOf): settings.choose(layer: id, for: String(name.dropFirst(Backup.layerOf.count)))
			case (Backup.whole, .flag(let isWhole)): settings[Backup.split] = .flag(!isWhole)
			case (_, .text(let json)) where name.hasPrefix(Backup.ownKeys):
				guard let keys = try? JSONDecoder().decode(Layout.Changes.self, from: Data(json.utf8)) else {
					throw KeyboardDataError("touches changées illisibles : \(name)")
				}
				for (code, values) in keys { settings.change(code, of: String(name.dropFirst(Backup.ownKeys.count)), to: values) }
			case (_, .text(let json)) where name.hasPrefix(Backup.held):
				guard let keys = try? JSONDecoder().decode([String: String].self, from: Data(json.utf8)) else {
					throw KeyboardDataError("appuis longs illisibles : \(name)")
				}
				for (code, signs) in keys { settings.hold(code, of: String(name.dropFirst(Backup.held.count)), signs) }
			case (_, .flag(let isOn)) where name.hasPrefix(Backup.family):
				settings.set(family: String(name.dropFirst(Backup.family.count)), isOn)
			case (_, .number(let color)) where Backup.colors.contains(name):
				settings[name] = .text(String(format: "#%06x", UInt32(truncatingIfNeeded: color) & 0xFF_FFFF))
			default:
				if name.hasPrefix("even"), file.texts["row\(name.dropFirst(4))"] != nil { continue }
				if let own = Backup.own(name, value, isEven: { file.booleans["even\($0)"] ?? true }), settings.accepts(own.value, for: own.id) {
					settings[own.id] = own.value
				} else {
					foreign[name] = value
				}
			}
		}
		settings.saved.foreign = foreign.isEmpty ? nil : foreign
		self.settings = settings
		left = foreign.count
	}

	/// How iOS calls a setting of Android, and what it holds here; nil when that name is of another setting here.
	/// - Parameter isEven: Whether the keys of the row of a mode are of equal widths, a switch of its own on Android.
	static func own(_ name: String, _ value: SettingsCatalog.Value, isEven: (String) -> Bool = { _ in true }) -> (id: String, value: SettingsCatalog.Value)? {
		if let (id, screen) = rows.first(where: { name == "row\($0.value)" }), case .text(let row) = value {
			return (id, .text((isEven(screen) ? even : "") + row))
		}
		if let id = names.first(where: { $0.value == name })?.key { return (id, value) }
		return names[name] == nil ? (name, value) : nil
	}

	static func lines(_ own: [Settings.Own]) -> String {
		own.map { "\($0.trigger) = \($0.output.replacingOccurrences(of: "\n", with: "\\n"))\n" }.joined()
	}

	/// One « abréviation = texte » per line, like Mine.java; both replay own_vectors.json. The sign with its spaces ends the
	/// abbreviation, which may hold one: « => ».
	static func hotstrings(_ lines: String) -> [Settings.Own] {
		lines.split(separator: "\n").compactMap { line in
			guard let sign = line.range(of: " = ") ?? line.range(of: "=") else { return nil }
			let trigger = line[..<sign.lowerBound].trimmingCharacters(in: .whitespaces)
			let output = line[sign.upperBound...].trimmingCharacters(in: .whitespaces)
			return trigger.isEmpty || output.isEmpty
				? nil : .init(trigger: trigger, output: output.replacingOccurrences(of: "\\n", with: "\n"))
		}
	}
}

extension Backup.File {
	fileprivate mutating func put(_ value: SettingsCatalog.Value, _ name: String) {
		switch value {
		case .flag(let flag): booleans[name] = flag
		case .number(let number): numbers[name] = number
		case .text(let text): texts[name] = text
		}
	}
}
