// apps/ergoptia/src/ios/src/core/ConfigFile.swift

import Foundation

/// What a config.toml says to this phone. It is the file the computers write and Android too (ConfigFile.java): their names
/// where they have the same setting, a table of its own for the rest, and only what the user changed. The file is the
/// truth. What the keyboard reads when it opens is a copy the app makes of it, so opening parses nothing here.
public struct ConfigFile: Sendable {
	public static let name = "config.toml"
	private static let stamp = Toml.path(ConfigNames.File.stamp)
	/// Eight digits are a color with how much shows through: these are the first two of one that hides all.
	private static let opaque = "ff"

	/// What it gives, by the names of Android.
	let values: [String: SettingsCatalog.Value]
	/// The names this version does not have, or that hold something else here.
	public let unknown: [String]
	/// The lines that say nothing.
	public let broken: [Int]

	/// Whether this is no settings file at all.
	public var isNothing: Bool { values.isEmpty && unknown.isEmpty }

	/// - Parameters:
	///   - settings: Those of this phone, which say what each may hold.
	///   - families: The hotstring families this phone has.
	public init(_ text: String, _ settings: Settings, _ families: [SettingsCatalog.Family]) {
		self.init(Toml(text), settings, families)
	}

	private init(_ toml: Toml, _ settings: Settings, _ families: [SettingsCatalog.Family]) {
		let names = Backup.names(settings, families).filter(ConfigFile.holds)
		let places = Dictionary(uniqueKeysWithValues: names.map { (ConfigFile.path($0, settings.situations), $0) })
		var (values, unknown) = ([String: SettingsCatalog.Value](), [String]())
		for entry in toml.entries where entry.path != ConfigFile.stamp {
			if let name = places[entry.path], let value = ConfigFile.read(entry.value, name), Backup.accepts(value, name, settings) {
				values[name] = value
			} else {
				unknown.append(entry.path.joined(separator: "."))
			}
		}
		(self.values, self.unknown, broken) = (values, unknown, toml.broken)
	}

	// ======= Names =======

	/// Whether a setting is in the file: not what stays on this phone, nor what a computer keeps in a file of its own.
	static func holds(_ name: String) -> Bool {
		!Backup.isLocal(name) && !ConfigNames.Apart.names.contains(name) && !ConfigNames.Apart.begins.contains { name.hasPrefix($0) }
	}

	/// Where a setting stands in the file.
	static func path(_ name: String, _ situations: Situations) -> [String] {
		if let (situation, setting) = situations.parts(name) { return Toml.path(situations.table) + [situation, small(setting)] }
		if let at = ConfigNames.Desktop.ids.firstIndex(of: name) { return Toml.path(ConfigNames.Desktop.paths[at]) }
		if let at = ConfigNames.Groups.begins.firstIndex(where: { name.hasPrefix($0) }) {
			return Toml.path(ConfigNames.Groups.tables[at]) + [String(name.dropFirst(ConfigNames.Groups.begins[at].count))]
		}
		return [ConfigNames.File.table, small(name)]
	}

	/// backWords is back_words in a file.
	private static func small(_ name: String) -> String {
		var small = ""
		for sign in name {
			if sign.isUppercase, !small.isEmpty, small.last != "_" { small.append("_") }
			small += sign.lowercased()
		}
		return small
	}

	// ======= Values =======

	private static func read(_ value: Toml.Value, _ name: String) -> SettingsCatalog.Value? {
		switch value {
		case .flag(let flag): return .flag(flag)
		case .whole(let whole): return Int32(exactly: whole).map { .number(Int($0)) }
		case .text(let text) where Backup.isColor(name):
			let digits = text.lowercased().dropFirst()
			let rest = digits.dropFirst(opaque.count)
			return .text("#" + (digits.hasPrefix(opaque) && Tone(hex: String(rest)) != nil ? rest : digits))
		case .text(let text): return .text(text)
		case .real, .list: return nil
		}
	}

	private static func written(_ value: SettingsCatalog.Value) -> Toml.Value {
		switch value {
		case .flag(let flag): return .flag(flag)
		case .number(let number): return .whole(number)
		case .text(let text): return .text(text)
		}
	}

	// ======= Writing =======

	/// The file these settings make of the one before: a line nobody changed keeps its bytes, and what this version does not
	/// have stays there.
	public static func written(_ before: String, _ settings: Settings, _ families: [SettingsCatalog.Family]) throws -> String {
		var toml = Toml(before)
		if before.allSatisfy(\.isWhitespace) { toml = Toml("").with(stamp, .whole(ConfigNames.File.version)) }
		let now = try Backup.named(settings).filter { holds($0.key) && !Backup.isUsual($0.value, $0.key, settings, families) }
		for name in ConfigFile(toml, settings, families).values.keys.sorted() where now[name] == nil { toml = toml.with(path(name, settings.situations), nil) }
		for (name, value) in now.sorted(by: { $0.key < $1.key }) { toml = toml.with(path(name, settings.situations), written(value)) }
		return toml.text
	}
}

extension Settings {
	/// Takes the file that is the truth in the place of what was read of it before. What no file holds stays, and what was
	/// chosen over the keys ends only for a setting whose value is another one now.
	public mutating func read(_ file: ConfigFile) throws {
		let before = self
		let foreign = saved.foreign?.filter { !ConfigFile.holds($0.key) } ?? [:]
		(saved.values, saved.families, saved.layout, saved.recent) = ([:], [:], nil, nil)
		saved.foreign = foreign.isEmpty ? nil : foreign
		_ = try Backup.take(file.values, into: &self)
		saved.turns = before.saved.turns
		noteTurns(since: before)
	}
}
