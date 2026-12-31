// apps/ergoptia/src/ios/src/core/widgets/Touched.swift

import Foundation

/// The two settings a touch on a widget changes, in the file of the app: the widgets read none of the others, with all they
/// need, and leave them as they are.
public enum Touched {
	/// The names of the file (`Settings.Saved`).
	enum Name {
		static let values = "values"
		static let families = "families"
		static let turns = "turns"
		static let layout = "layout"
		static let recent = "recent"
		static let theme = "theme"
		/// The accent the user chose: a ready theme brings its own.
		static let accent = "cHot"
	}

	/// The layout of a phone where nobody chose one.
	static let usualLayout = "ergopti"
	/// How many layouts the settings remember.
	static let mostRecent = 10

	/// - Parameter saved: The settings as the app wrote them, nil before the first change.
	/// - Returns: The same after a touch, or nil when it changes no setting.
	public static func settings(_ saved: Data?, after link: WidgetLink) throws -> Data? {
		var file = try saved.map { try JSONSerialization.jsonObject(with: $0) as? [String: Any] ?? [:] } ?? [Name.values: [:], Name.families: [:]]
		var turns = file[Name.turns] as? [String: Int] ?? [:]
		switch link {
		case .wear(let theme):
			var values = file[Name.values] as? [String: Any] ?? [:]
			values[Name.theme] = theme
			values[Name.accent] = nil
			file[Name.values] = values
			turns[Name.theme, default: 0] += 1
		case .type(let layout):
			let last = file[Name.recent] as? [String] ?? [file[Name.layout] as? String ?? usualLayout]
			file[Name.recent] = [layout] + last.filter { $0 != layout }.prefix(mostRecent - 1)
			file[Name.layout] = layout
			turns[Name.layout, default: 0] += 1
		case .open, .copy: return nil
		}
		file[Name.turns] = turns
		return try JSONSerialization.data(withJSONObject: file)
	}
}
