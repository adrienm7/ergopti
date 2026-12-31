// apps/ergoptia/src/ios/src/core/Personal.swift

import Foundation

/// The layouts made from another one by a change. A layout of the library is never changed: the first change makes one of
/// the user's, which is used from then on, and the original stays in the list. The rules are those of Personal.java; both
/// replay personal_layouts_vectors.json.
public enum Personal {
	/// What the changes of the versions before become.
	public struct Moved {
		public let settings: Settings
		/// The files of the layouts to write, before the settings that name them.
		public let layouts: [String: Data]
	}

	private static let rows = "rows"
	/// How Android calls the layout of an application, in what iOS keeps for it.
	fileprivate static let byApp = ".layout"

	/// How the one made from a layout is called.
	/// - Parameter isTaken: Whether a layout of the user has this name.
	public static func name(_ original: String, isTaken: (String) -> Bool) -> String {
		let first = Texts.OwnLayouts.personal.with("name", original)
		guard isTaken(first) else { return first }
		return (2...).lazy.map { Texts.OwnLayouts.personalAgain.with("name", original).with("number", $0) }.first { !isTaken($0) }!
	}

	/// The keys that do not write what they do in the original.
	public static func changed(_ layout: Layout, from original: Layout) -> Set<String> {
		Set(layout.rows.keys).union(original.rows.keys).filter { layout.rows[$0] != original.rows[$0] }
	}

	/// The layout that follows a removed one: the one it was made from, or that of who never chose one.
	public static func back(from: String?, isThere: (String) -> Bool) -> String {
		from.flatMap { isThere($0) ? $0 : nil } ?? Settings.usualLayout
	}

	/// The file of a layout with a key changed.
	/// - Parameter values: What it writes, level by level.
	public static func file(_ json: Data, changing code: String, to values: [String?]?) throws -> Data {
		var layout = try OwnLayout.object(json)
		var keys = layout[rows] as? [String: Any]
		keys?[code] = values.map { $0.map { $0 as Any? ?? NSNull() } }
		layout[rows] = keys
		return try JSONSerialization.data(withJSONObject: layout, options: .sortedKeys)
	}

	/// The file of a layout with every key as another layout has it.
	public static func file(_ json: Data, asIn other: Layout) throws -> Data {
		var layout = try OwnLayout.object(json)
		layout[rows] = other.written[rows]
		return try JSONSerialization.data(withJSONObject: layout, options: .sortedKeys)
	}

	/// Makes the layouts of what the versions before changed over those of the library, and names them wherever they were used.
	/// - Parameters:
	///   - own: The files of the layouts of the user, by id.
	///   - names: Their names.
	///   - layout: Gives a layout as its file has it, or nil when there is none.
	/// - Returns: Nil when nothing was changed.
	public static func moved(
		_ settings: Settings, own: [String: Data], names: [String], least: Int, layout: (String) throws -> Layout?
	) throws -> Moved? {
		var (settings, files, names) = (settings, own, names)
		var written: [String: Data] = [:]
		let ids = settings.changedLayouts
		for id in ids {
			let keys = settings.ownKeys(id)
			guard let whole = try layout(id), whole.big == nil else { continue }
			if let file = own[id] {
				// The long presses of a layout of the user stand beside its file.
				guard !keys.isEmpty else { continue }
				written[id] = try keys.reduce(file) { try Personal.file($0, changing: $1.key, to: $1.value) }
				settings.forgetKeys(of: id)
				continue
			}
			let name = name(whole.name) { name in names.contains { $0.caseInsensitiveCompare(name) == .orderedSame } }
			let new = OwnLayout.free(name) { files[$0] != nil }
			let made = try OwnLayout(copy: whole.changed(keys), named: name, from: id, held: settings.held(id), least: least)
			(files[new], written[new]) = (made.json, made.json)
			names.append(name)
			settings.rename(layout: id, to: new)
		}
		return written.isEmpty ? nil : Moved(settings: settings, layouts: written)
	}
}

extension Settings {
	/// The layouts with a key or a long press changed over them.
	fileprivate var changedLayouts: [String] {
		let keys = (saved.ownKeys ?? [:]).filter { !$0.value.isEmpty }.keys
		return Set(keys).union((saved.held ?? [:]).filter { !$0.value.isEmpty }.keys).sorted()
	}

	/// Puts a layout in the place of another one wherever that one is named, with its long presses.
	fileprivate mutating func rename(layout id: String, to new: String) {
		hold(held(id), of: new)
		forgetHeld(of: id)
		forgetKeys(of: id)
		recentLayouts = recentLayouts.map { $0 == id ? new : $0 }
		if layout == id { saved.layout = new }
		for var keyboard in keyboards.all where hasKeyboards && keyboard.layout == id {
			keyboard.layout = new
			list?.change(keyboard)
		}
		saved.foreign = saved.foreign.map { all in
			Dictionary(uniqueKeysWithValues: all.map { name, value in
				(name, name.hasSuffix(Personal.byApp) && value == .text(id) ? .text(new) : value)
			})
		}
	}
}
