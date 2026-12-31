// apps/ergoptia/src/ios/src/app/FoundRows.swift

import KeyboardCore
import SwiftUI

/// The pages that are no page of the catalog, with the name each has in the menu.
enum Place: String {
	case layouts, hotstrings, backup

	var title: String {
		switch self {
		case .layouts: return "Disposition utilisée"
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
		let found = model.search?.find(asked) ?? []
		let sure = found.filter(\.isSure)
		Group {
			if model.search != nil {
				rows(sure, FoundRows.count(sure.count, of: found.count))
				if sure.count < found.count {
					rows(found.filter { !$0.isSure }, sure.isEmpty ? Texts.Finder.unsure : Texts.Finder.maybe)
				}
			}
		}
		.task { await model.getReadyToSearch() }
		.onChange(of: said(found, sure)) { UIAccessibility.post(notification: .announcement, argument: $0) }
	}

	/// What a screen reader says once the letters stop: how many there are.
	private func said(_ found: [SettingsFinder.Found], _ sure: [SettingsFinder.Found]) -> String {
		if model.search == nil { return "" }
		return sure.isEmpty && !found.isEmpty ? Texts.Finder.unsure : FoundRows.count(sure.count, of: found.count) ?? ""
	}

	/// A name whose parts that answer are bold and underlined: a color alone would not be seen by all.
	private static func marked(_ found: SettingsFinder.Found) -> AttributedString {
		var text = AttributedString(found.line.name)
		for mark in found.marks {
			let range = NSRange(location: mark.lowerBound, length: mark.count)
			guard let part = Range(range, in: found.line.name), let marked = Range(part, in: text) else { continue }
			text[marked].swiftUI.font = .body.bold()
			text[marked].swiftUI.underlineStyle = .single
		}
		return text
	}

	private func rows(_ found: [SettingsFinder.Found], _ title: String?) -> some View {
		Section {
			ForEach(found) { one in
				let line = one.line
				let behind = model.finder.behind(line, model.settings)
				NavigationLink {
					page(behind ?? line)
				} label: {
					VStack(alignment: .leading) {
						Text(FoundRows.marked(one))
						if !line.help.isEmpty { Text(line.help).font(.footnote).foregroundStyle(Color.beside) }
						Text(behind.map { "\(line.title) › selon « \($0.name) »" } ?? line.title).font(.footnote).foregroundStyle(Color.beside)
					}
				}
				.accessibilityIdentifier("found-\(line.id)")
			}
		} header: {
			if let title { Text(title).aroundRows() }
		}
	}

	/// - Returns: Nothing when only guesses were found: their own title says so.
	private static func count(_ sure: Int, of all: Int) -> String? {
		switch sure {
		case 0: return all == 0 ? Texts.Finder.none : nil
		case 1: return "1 réglage"
		default: return "\(sure == SettingsFinder.most ? "Les " : "")\(sure) réglages"
		}
	}

	@ViewBuilder
	private func page(_ line: SettingsFinder.Line) -> some View {
		switch Place(rawValue: line.page) {
		case .layouts: LayoutsView()
		case .hotstrings: HotstringsView()
		case .backup: BackupView()
		case nil:
			if let page = model.catalog.pages.first(where: { $0.id == line.page }) { SettingsPageView(page: page, target: line.id) }
		}
	}
}

extension AppModel {
	/// Reads what people call the settings, off the main thread, the first time something is looked for with this layout.
	func getReadyToSearch() async {
		guard searchLayout != settings.layout else { return }
		let (finder, id) = (finder, settings.layout)
		do {
			let (called, near) = (try Store.settingsNames(), try Store.typed(settings).near)
			search = await Task.detached { finder.ready(called: called, near: near) }.value
			searchLayout = id
		} catch {
			fatalError("the app cannot read its data: \(error)")
		}
	}

	/// The lines of the settings, with those the catalog leaves to pages of their own.
	static func finder(_ catalog: SettingsCatalog, _ families: [SettingsCatalog.Family]) -> SettingsFinder {
		func line(_ place: Place, _ id: String, _ name: String, _ help: String = "") -> SettingsFinder.Line {
			.init(id: id, page: place.rawValue, title: place.title, name: name, help: help)
		}
		let others = families.map { line(.hotstrings, "family-\($0.id)", $0.name, $0.hint) } + [
			line(.hotstrings, "hotstrings", "Mes hotstrings"), line(.layouts, Settings.layoutName, Place.layouts.title),
			line(.backup, "backup", Place.backup.title, Texts.Backup.fileHint),
			line(.backup, "reset", Texts.Backup.reset)
		] + catalog.profiles.map { line(.backup, "profile-\($0.id)", "Profil « \($0.name) »", $0.help) }
		return SettingsFinder(catalog, others: others)
	}
}
