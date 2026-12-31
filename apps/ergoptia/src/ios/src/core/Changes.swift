// apps/ergoptia/src/ios/src/core/Changes.swift

/// What the user changed, row by row, and the way back to the value of the start.
extension Settings {
	/// A row whose value is no longer that of the start, and the page it stands on.
	public struct Change: Identifiable, Sendable {
		public let page: SettingsCatalog.Page
		public let row: SettingsCatalog.Row
		public var id: String { row.id }
	}

	/// The names under which a row is kept: one for each way of showing the keyboard, when each has its own.
	private func names(_ row: SettingsCatalog.Row) -> [String] {
		Set(Mode.allCases.map { Settings.name(row, $0) }).sorted()
	}

	/// Whether the user changed a row, whatever the way of showing the keyboard.
	public func isChanged(_ row: SettingsCatalog.Row) -> Bool { row.holdsValue && names(row).contains(where: isChosen) }

	/// The rows changed, in the order of the pages.
	public func changes(in catalog: SettingsCatalog) -> [Change] {
		catalog.pages.filter { $0.isHidden != true }.flatMap { page in page.rows.filter(isChanged).map { Change(page: page, row: $0) } }
	}

	/// Puts rows back as they were at first, for every way of showing the keyboard.
	public mutating func restore(_ rows: [SettingsCatalog.Row]) {
		for row in rows where row.holdsValue { for mode in Mode.allCases { restore(row.id, mode) } }
	}
}
