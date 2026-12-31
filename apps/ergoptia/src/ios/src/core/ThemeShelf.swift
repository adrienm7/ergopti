// apps/ergoptia/src/ios/src/core/ThemeShelf.swift

/// The themes a page shows: those of one group, the first ones of each, or all those whose name holds what is sought.
public struct ThemeShelf: Sendable {
	/// What the page is asked to show.
	public enum Kind: Hashable, Sendable {
		case all, liked, last
		case group(String)
	}

	public struct Section: Identifiable, Sendable {
		public let id: Kind
		public let name: String
		public let themes: [Palette.Ready]
		/// How many the group holds when only its first ones are here, else nil.
		public let whole: Int?
	}

	/// A button that chooses what shows.
	public struct Chip: Identifiable, Sendable {
		public let id: Kind
		public let name: String
	}

	/// The chips, in their order: a list of the user's own has one once it holds a theme, or while it is on.
	public let chips: [Chip]
	public let sections: [Section]

	/// - Parameter across: How many themes stand side by side.
	public init(_ catalog: SettingsCatalog, _ settings: Settings, show kind: Kind, sought: String, across: Int) {
		func own(_ names: [String]) -> [Palette.Ready] { names.compactMap { settings.ready[$0] } }
		let lists = [
			Section(id: .liked, name: Texts.Themes.liked, themes: own(settings.likedThemes), whole: nil),
			Section(id: .last, name: Texts.Themes.last, themes: own(settings.lastThemes), whole: nil)
		]
		let groups = catalog.themeGroups.map { group in
			Section(id: .group(group.id), name: group.name, themes: catalog.readyThemes.filter { $0.group == group.id }, whole: nil)
		}
		chips =
			[Chip(id: .all, name: Texts.Themes.all)]
			+ (lists.filter { !$0.themes.isEmpty || $0.id == kind } + groups).map { Chip(id: $0.id, name: $0.name) }
		let asked = SettingsFinder.plain(sought)
		let shown: [Section]
		if !asked.isEmpty {
			shown = groups.map { group in
				Section(id: group.id, name: group.name, themes: group.themes.filter { SettingsFinder.plain($0.name).contains(asked) }, whole: nil)
			}
		} else if kind == .all {
			// Those worn last have their chip: the page begins with what the user chose to keep.
			shown = ([lists[0]] + groups).map { all in
				guard all.themes.count > across else { return all }
				return Section(id: all.id, name: all.name, themes: Array(all.themes.prefix(across)), whole: all.themes.count)
			}
		} else {
			shown = (lists + groups).filter { $0.id == kind }
		}
		sections = shown.filter { !$0.themes.isEmpty }
	}
}
