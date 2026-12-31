// apps/ergoptia/src/ios/src/app/FoundRows.swift

import KeyboardCore
import SwiftUI

/// The pages that are no page of the catalog, with the name each has in the menu.
enum Place: String {
	case layouts, keyboards, hotstrings, backup

	var title: String {
		switch self {
		case .layouts: return "Disposition utilisée"
		case .keyboards: return Texts.Keyboards.mine
		case .hotstrings: return "Hotstrings"
		case .backup: return Texts.Backup.title
		}
	}
}

/// What the search of the settings found: each line leads to its page, where it is shown.
struct FoundRows: View {
	let asked: String
	@EnvironmentObject private var model: AppModel

	var body: some View {
		let found = model.finder.find(asked)
		Section {
			ForEach(found) { line in
				let behind = model.finder.behind(line, model.settings)
				NavigationLink {
					page(behind ?? line)
				} label: {
					VStack(alignment: .leading) {
						Text(line.name)
						if !line.help.isEmpty { Text(line.help).font(.footnote).foregroundStyle(Color.beside) }
						Text(behind.map { "\(line.title) › selon « \($0.name) »" } ?? line.title).font(.footnote).foregroundStyle(Color.beside)
					}
				}
				.accessibilityIdentifier("found-\(line.id)")
			}
		} header: {
			Text(FoundRows.count(found.count)).aroundRows()
		}
	}

	private static func count(_ found: Int) -> String {
		switch found {
		case 0: return Texts.Finder.none
		case 1: return "1 réglage"
		default: return "\(found == SettingsFinder.most ? "Les " : "")\(found) réglages"
		}
	}

	@ViewBuilder
	private func page(_ line: SettingsFinder.Line) -> some View {
		switch Place(rawValue: line.page) {
		case .layouts: LayoutsView()
		case .keyboards: List { KeyboardsSection() }.navigationTitle(Place.keyboards.title)
		case .hotstrings: HotstringsView()
		case .backup: BackupView()
		case nil:
			if let page = model.catalog.pages.first(where: { $0.id == line.page }) { SettingsPageView(page: page, target: line.id) }
		}
	}
}

extension AppModel {
	/// The lines of the settings, with those the catalog leaves to pages of their own.
	static func finder(_ catalog: SettingsCatalog, _ families: [SettingsCatalog.Family]) -> SettingsFinder {
		func line(_ place: Place, _ id: String, _ name: String, _ help: String = "") -> SettingsFinder.Line {
			.init(id: id, page: place.rawValue, title: place.title, name: name, help: help)
		}
		let others = families.map { line(.hotstrings, "family-\($0.id)", $0.name, $0.hint) } + [
			line(.hotstrings, "hotstrings", "Mes hotstrings"), line(.layouts, Settings.layoutName, Place.layouts.title),
			line(.keyboards, Settings.keyboardsName, Place.keyboards.title, Texts.Keyboards.addHelp),
			line(.backup, "backup", Place.backup.title, Texts.Backup.fileHint),
			line(.backup, "reset", Texts.Backup.reset)
		] + [catalog.row(SystemBackup.row)].compactMap { $0 }.map { line(.backup, $0.id, $0.label, $0.help ?? "") } + catalog.profiles.map { line(.backup, "profile-\($0.id)", "Profil « \($0.name) »", $0.help) }
		return SettingsFinder(catalog, others: others)
	}
}
