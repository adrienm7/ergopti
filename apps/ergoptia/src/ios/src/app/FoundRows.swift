// apps/ergoptia/src/ios/src/app/FoundRows.swift

import KeyboardCore
import SwiftUI

/// What the search of the settings found: each line leads to its page, where it is shown.
struct FoundRows: View {
	let asked: String
	@EnvironmentObject private var model: AppModel

	var body: some View {
		let exact = model.finder.find(asked)
		let found = exact.isEmpty ? model.finder.maybe(asked) : exact
		Section {
			ForEach(Array(found.enumerated()), id: \.offset) { _, line in
				let behind = model.finder.behind(line, model.settings)
				if let reason = line.reason {
					MissingRow(title: line.name, reason: reason).accessibilityIdentifier("found-\(line.id)")
				} else if behind == nil, let row = model.catalog.row(line.id), row.type == .switch {
					HStack {
						Toggle(isOn: isOn(row)) { Named(title: line.name, help: line.place) }.accessibilityIdentifier("found-\(line.id)")
						// The arrow of the list alone: the switch keeps its own room.
						NavigationLink { page(line) } label: { EmptyView() }.fixedSize()
							.accessibilityLabel(Texts.Finder.open.with("page", line.title))
					}
				} else {
					NavigationLink { page(behind ?? line) } label: {
						Named(title: line.name, help: behind.map { "\(line.title) › selon « \($0.name) »" } ?? line.place)
					}
					.accessibilityIdentifier("found-\(line.id)")
				}
			}
		} header: {
			Text(exact.isEmpty && !found.isEmpty ? Texts.Finder.maybe : FoundRows.count(found.count)).aroundRows()
		}
	}

	private static func count(_ found: Int) -> String {
		switch found {
		case 0: return Texts.Finder.none
		case 1: return "1 réglage"
		default: return "\(found == SettingsFinder.most ? "Les " : "")\(found) réglages"
		}
	}

	private func isOn(_ row: SettingsCatalog.Row) -> Binding<Bool> {
		let id = Settings.name(row, model.mode)
		return .init(get: { model.settings.flag(id) }, set: { model.settings[id] = .flag($0) })
	}

	@ViewBuilder
	private func page(_ line: SettingsFinder.Line) -> some View {
		if line.id == Settings.layoutName {
			LayoutsView()
		} else if let page = model.catalog.pages.first(where: { $0.id == line.page }) {
			PageView(page: page, target: line.id)
		}
	}
}

extension AppModel {
	/// The lines of the settings, with those that the pages drawn by code hold.
	static func finder(_ catalog: SettingsCatalog, _ families: [SettingsCatalog.Family]) -> SettingsFinder {
		func line(_ page: String, _ id: String, _ name: String, _ help: String = "") -> SettingsFinder.Line {
			.init(id: id, page: page, title: catalog.pages.first { $0.id == page }?.title ?? "", name: name, help: help)
		}
		let used = catalog.row("slot:layout").map { [line("layouts", Settings.layoutName, $0.label)] } ?? []
		return SettingsFinder(
			catalog,
			others: used + families.map { line("hotstrings", "family-\($0.id)", $0.name, $0.hint) }
				+ catalog.profiles.map { line("backup", "profile-\($0.id)", "Profil « \($0.name) »", $0.help) })
	}
}
