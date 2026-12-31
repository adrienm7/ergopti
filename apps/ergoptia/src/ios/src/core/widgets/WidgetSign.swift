// apps/ergoptia/src/ios/src/core/widgets/WidgetSign.swift

/// The symbols of iOS for the icons the shared data names.
enum WidgetSign {
	static let up = "arrowtriangle.up.fill"
	static let paused = "pause.circle"
	static let warning = "exclamationmark.triangle"
	static let copy = "doc.on.doc"
	static let done = "checkmark"

	private static let all = [
		"CHART": "chart.xyaxis.line", "FLAG": "flag.fill", "BOLT": "bolt.fill", "SPARK": "sparkles", "DONE": "checkmark.circle",
		"TYPE": "character.cursor.ibeam", "CLOCK": "clock", "SORT": "arrow.up.arrow.down", "GRID": "square.grid.2x2", "KEYS": "keyboard",
		"HANDS": "hand.raised", "DATES": "calendar", "WORLD": "globe.europe.africa", "SEARCH": "magnifyingglass", "BULB": "lightbulb",
		"GO": "play.fill", "EMOJI": "face.smiling", "HASH": "number", "PIN": "pin.fill", "EDIT": "square.and.pencil", "COLORS": "paintpalette",
		"VOICE": "mic.fill", "GLOBE": "globe", "BOOK": "book", "CLIPS": "doc.on.clipboard", "SETTINGS": "gearshape", "CARDS": "square.stack"
	]

	static func of(_ icon: String) -> String {
		guard let sign = all[icon] else { preconditionFailure("no symbol for \(icon)") }
		return sign
	}
}
