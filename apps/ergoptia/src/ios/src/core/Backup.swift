// apps/ergoptia/src/ios/src/core/Backup.swift

import Foundation

/// All the settings and the imported layouts in one file, that the Android keyboard writes and reads too (Backup.java).
/// What one phone does not have is kept as it came, so that a file that goes to the other phone and back loses nothing.
/// The copied texts, the words learned and what is chosen over the keys stay on the phone, out of the file.
public struct Backup: Sendable {
	/// A backup holds the settings file as it is; the first ones held a list of each kind of value.
	private static let (format, beforeConfig) = (ConfigNames.Backup.format, ConfigNames.Backup.beforeConfig)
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
		var config: String?
		/// Those of the first backups.
		var booleans: [String: Bool]?
		var numbers: [String: Int]?
		var texts: [String: String]
		var layouts: [String: Json]
	}

	/// What Android calls the settings that iOS names otherwise.
	private static let names = [
		"beforeFold": "edgeFold", "beforeOpen": "edgeOpen", "beforeWhole": "edgeWhole", "center": "centerOpen",
		"word_fr": "words_fr", "word_en": "words_en"
	]
	/// The rows of keys, whose equal widths are a switch of their own on Android.
	private static let rows = ["row": "Fold", "split_row": "Open", "whole_row": "Whole"]
	private static let (row, evenRow, even) = ("row", "even", "even,")
	/// What stays on this phone: the picture behind the keys is not in the file.
	private static let local = Set(["back"])
	private static let colors = Set(["cHot", "cBack", "cTop", "cKey", "cFn", "cText", "cEnter"])
	/// What Android calls a wide keyboard that is not cut, the layout, those used last, and the user's own hotstrings.
	private static let (whole, split, layout, recent, hotstrings, family) = ("whole", "split", "layout", "last", "mine", "family_")
	/// What begins the name of the keys changed in a layout, and that of the signs of their long press.
	private static let (ownKeys, held) = ("own_", "long_")

	/// What a file gives.
	public let settings: Settings
	/// The settings file that came, whose comments stay; nil when only its settings do.
	public let config: String?
	/// The imported layouts, each as its file.
	public let layouts: [String: Data]
	/// The settings this version does not have, or that hold something else here.
	public let left: [String]
	/// The lines of the settings file that say nothing.
	public let broken: [Int]

	// ======= Names =======

	/// Whether a setting stays on this phone: no file holds it, and none changes it.
	static func isLocal(_ name: String) -> Bool { local.contains(name) }

	static func isColor(_ name: String) -> Bool { colors.contains(name) }

	/// What Android calls the settings of this phone.
	static func names(_ settings: Settings, _ families: [SettingsCatalog.Family]) -> Set<String> {
		let own = settings.ids.flatMap { id -> [String] in
			if let screen = rows[id] { return [row + screen, evenRow + screen] }
			return [id == split ? whole : names[id] ?? id]
		}
		return Set(own + families.map { family + $0.id } + [layout, recent])
	}

	/// Every choice of the user, as Android names and holds it. A color is a text here: only the first backups had its number.
	static func named(_ settings: Settings) throws -> [String: SettingsCatalog.Value] {
		let saved = settings.saved
		var named = (saved.foreign ?? [:]).filter { !local.contains($0.key) }
		for (id, value) in saved.values where !local.contains(id) {
			if let screen = rows[id], case .text(let keys) = value {
				let isEven = keys.hasPrefix(even)
				named[evenRow + screen] = .flag(isEven)
				named[row + screen] = .text(isEven ? String(keys.dropFirst(even.count)) : keys)
			} else if id == split, case .flag(let isSplit) = value {
				named[whole] = .flag(!isSplit)
			} else {
				named[names[id] ?? id] = value
			}
		}
		for (id, isOn) in saved.families { named[family + id] = .flag(isOn) }
		func json<Keys: Encodable>(_ keys: Keys) throws -> SettingsCatalog.Value {
			let encoder = JSONEncoder()
			encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
			return .text(String(decoding: try encoder.encode(keys), as: UTF8.self))
		}
		for (id, keys) in saved.ownKeys ?? [:] where !keys.isEmpty { named[ownKeys + id] = try json(keys) }
		for (id, keys) in saved.held ?? [:] where !keys.isEmpty { named[held + id] = try json(keys) }
		if let chosen = saved.layout { named[layout] = .text(chosen) }
		if let last = saved.recent { named[recent] = .text(last.joined(separator: ",")) }
		if let own = saved.hotstrings {
			named[hotstrings] = .text(lines(own))
		}
		return named
	}

	/// Whether a choice says no more than what the setting has by itself. One that follows another says something even then.
	static func isUsual(_ value: SettingsCatalog.Value, _ name: String, _ settings: Settings, _ families: [SettingsCatalog.Family]) -> Bool {
		if name == layout { return value == .text(Settings.usualLayout) }
		if settings.isUsualThere(value, name) { return true }
		if name.hasPrefix(family) { return families.contains { family + $0.id == name && value == .flag($0.on) } }
		guard let (id, screen) = rows.first(where: { name == row + $0.value || name == evenRow + $0.value }), let keys = settings.usualText(id) else { return false }
		return value == (name == row + screen ? .text(withoutEven(keys)) : .flag(keys.hasPrefix(even)))
	}

	private static func withoutEven(_ keys: String) -> String { keys.hasPrefix(even) ? String(keys.dropFirst(even.count)) : keys }

	/// Whether this phone has a setting of this name that may hold this value.
	static func accepts(_ value: SettingsCatalog.Value, _ name: String, _ settings: Settings) -> Bool {
		switch value {
		case .text where name == layout || name == recent: return true
		case .flag where name == whole || name.hasPrefix(family) || rows.values.contains { name == evenRow + $0 }: return true
		default: return own(name, value).map { settings.accepts($0.value, for: $0.id) } ?? false
		}
	}

	// ======= Writing =======

	/// - Parameters:
	///   - config: The settings file of this phone, as `ConfigFile.written` makes it.
	///   - layouts: The imported layouts, each as its file.
	public static func write(_ settings: Settings, config: String, layouts: [String: Data]) throws -> Data {
		let apart = try named(settings).filter { !ConfigFile.holds($0.key) }
		let file = File(
			format: format, config: config, texts: apart.compactMapValues { if case .text(let text) = $0 { return text } else { return nil } },
			layouts: try layouts.mapValues { try JSONDecoder().decode(Json.self, from: $0) })
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
		return try encoder.encode(file)
	}

	// ======= Reading =======

	/// Reads a file whole before anything is changed: a backup, which says all there is, or a config.toml, which says what
	/// it changes.
	/// - Parameters:
	///   - usual: The settings before, whose choices the file replaces: what counts them stays.
	///   - families: The hotstring families this phone has.
	///   - known: Whether this phone has a layout of this name.
	public init(_ data: Data, usual: Settings, families: [SettingsCatalog.Family], known: (String) -> Bool) throws {
		let refused = KeyboardDataError(Texts.Backup.refused)
		guard let text = String(data: data, encoding: .utf8) else { throw refused }
		var (settings, file) = (usual, File(format: Backup.format, texts: [:], layouts: [:]))
		let isBackup = text.drop(while: \.isWhitespace).first == "{"
		if isBackup {
			guard let read = try? JSONDecoder().decode(File.self, from: data) else { throw refused }
			file = read
			settings.reset()
		}
		guard file.format <= Backup.format else { throw KeyboardDataError("cette sauvegarde vient d’une version plus récente") }
		guard !isBackup || file.format == Backup.beforeConfig || file.config != nil else { throw refused }
		layouts = try Dictionary(uniqueKeysWithValues: file.layouts.map { id, layout in
			let isOwn = id.range(of: "^\(Backup.ownLayoutName)$", options: .regularExpression) != nil
			guard isOwn else { throw KeyboardDataError("nom de disposition refusé : \(id)") }
			let json = try JSONEncoder().encode(layout)
			_ = try Layout(id: id, json: json)
			return (id, json)
		})
		let said = (isBackup ? file.config : text).map { ConfigFile($0, settings, families) }
		if let said, said.isNothing, !isBackup { throw refused }
		var values = said?.values ?? [:]
		values.merge((file.booleans ?? [:]).mapValues { .flag($0) }) { a, _ in a }
		values.merge((file.numbers ?? [:]).map { ($0, Backup.isColor($0) ? Backup.color($1) : .number($1)) }) { a, _ in a }
		values.merge(file.texts.mapValues { .text($0) }) { a, _ in a }
		if case .text(let chosen) = values[Backup.layout], !known(chosen), layouts[chosen] == nil { throw KeyboardDataError("disposition absente : \(chosen)") }
		let foreign = try Backup.take(values, into: &settings)
		settings.saved.foreign = foreign.isEmpty ? nil : foreign
		(self.settings, config, broken) = (settings, file.config, said?.broken ?? [])
		left = foreign.keys.sorted() + (said?.unknown ?? [])
	}

	/// A color as the first backups held it, with how much shows through in its first eight bits.
	private static func color(_ number: Int) -> SettingsCatalog.Value { .text(String(format: "#%06x", UInt32(truncatingIfNeeded: number) & 0xFF_FFFF)) }

	/// Gives the settings what Android calls so.
	/// - Returns: What this phone has no use for.
	static func take(_ values: [String: SettingsCatalog.Value], into settings: inout Settings) throws -> [String: SettingsCatalog.Value] {
		var foreign: [String: SettingsCatalog.Value] = [:]
		// The layout first: the list of those used last would lose its place to it.
		if case .text(let chosen) = values[layout] { settings.layout = chosen }
		for (name, value) in values where name != layout && !isLocal(name) {
			switch (name, value) {
			case (recent, .text(let last)): settings.recentLayouts = last.split(separator: ",").map(String.init)
			case (hotstrings, .text(let lines)): settings.hotstrings = Backup.hotstrings(lines)
			case (whole, .flag(let isWhole)): settings[split] = .flag(!isWhole)
			case (_, .text(let json)) where name.hasPrefix(ownKeys):
				guard let keys = try? JSONDecoder().decode(Layout.Changes.self, from: Data(json.utf8)) else {
					throw KeyboardDataError("touches changées illisibles : \(name)")
				}
				for (code, values) in keys { settings.change(code, of: String(name.dropFirst(ownKeys.count)), to: values) }
			case (_, .text(let json)) where name.hasPrefix(held):
				guard let keys = try? JSONDecoder().decode([String: String].self, from: Data(json.utf8)) else {
					throw KeyboardDataError("appuis longs illisibles : \(name)")
				}
				for (code, signs) in keys { settings.hold(code, of: String(name.dropFirst(held.count)), signs) }
			case (_, .flag(let isOn)) where name.hasPrefix(family): settings.set(family: String(name.dropFirst(family.count)), isOn)
			case (_, .flag(let isEven)) where name.hasPrefix(evenRow):
				let screen = String(name.dropFirst(evenRow.count))
				guard let id = rows.first(where: { $0.value == screen })?.key else {
					foreign[name] = value
					continue
				}
				// With its keys, it is read with them.
				if values[row + screen] == nil, let keys = settings.usualText(id) { settings[id] = .text((isEven ? even : "") + withoutEven(keys)) }
			default:
				let isEven = { (screen: String) in values[evenRow + screen].map { $0 == .flag(true) } }
				if let own = own(name, value, isEven: { isEven($0) ?? true }), settings.accepts(own.value, for: own.id) {
					settings[own.id] = own.value
				} else {
					foreign[name] = value
				}
			}
		}
		return foreign
	}

	/// How iOS calls a setting of Android, and what it holds here; nil when that name is of another setting here.
	/// - Parameter isEven: Whether the keys of the row of a mode are of equal widths, a switch of its own on Android.
	static func own(_ name: String, _ value: SettingsCatalog.Value, isEven: (String) -> Bool = { _ in true }) -> (id: String, value: SettingsCatalog.Value)? {
		if let (id, screen) = rows.first(where: { name == row + $0.value }), case .text(let keys) = value {
			return (id, .text((isEven(screen) ? even : "") + keys))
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
