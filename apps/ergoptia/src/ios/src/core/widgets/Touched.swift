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

	/// - Parameter saved: The settings as the app wrote them, nil before the first change.
	/// - Returns: The same after a touch, or nil when it changes no setting.
	public static func settings(_ saved: Data?, after link: WidgetLink) throws -> Data? {
		let read = try saved.map { try JSONSerialization.jsonObject(with: $0) } ?? [Name.values: [String: Any](), Name.families: [String: Any]()]
		// Read as empty, a damaged file would lose every choice of the user at the first touch.
		guard var file = read as? [String: Any], var values = file[Name.values] as? [String: Any] else {
			throw KeyboardDataError("the settings hold no values")
		}
		var turns = file[Name.turns] as? [String: Int] ?? [:]
		switch link {
		case .wear(let theme):
			values[Name.theme] = theme
			values[Name.accent] = nil
			file[Name.values] = values
			turns[Name.theme, default: 0] += 1
		case .type(let layout):
			let last = file[Name.recent] as? [String] ?? [file[Name.layout] as? String ?? usualLayout]
			file[Name.recent] = [layout] + last.filter { $0 != layout }.prefix(Tuning.Layouts.recent - 1)
			file[Name.layout] = layout
			turns[Name.layout, default: 0] += 1
		case .open, .copy: return nil
		}
		file[Name.turns] = turns
		return try JSONSerialization.data(withJSONObject: file)
	}
}
