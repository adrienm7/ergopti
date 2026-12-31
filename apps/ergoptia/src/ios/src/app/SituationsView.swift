// apps/ergoptia/src/ios/src/app/SituationsView.swift

import KeyboardCore
import SwiftUI

extension AppModel {
	/// The name of the exception a page changes for a row, or nil while it shows the general values.
	func exception(_ row: SettingsCatalog.Row) -> String? {
		guard let situation, catalog.situations.rows.contains(row.id) else { return nil }
		return catalog.situations.key(situation, row.id)
	}

	/// The name under which the value a page shows is kept.
	func name(_ row: SettingsCatalog.Row) -> String { exception(row) ?? Settings.name(row, mode) }

	/// Whether the user changed what a page shows of a row.
	func isChanged(_ row: SettingsCatalog.Row) -> Bool { exception(row).map(settings.isChosen) ?? settings.isChanged(row) }
}

/// Every exception, by situation: a press opens its page there, the arrow gives the general value back. What iOS lacks says why.
struct SituationsView: View {
	let title: String
	@EnvironmentObject private var model: AppModel

	var body: some View {
		List {
			ForEach(model.catalog.situations.situations) { situation in
				let made = model.settings.exceptions(in: situation.id, model.catalog)
				// A situation without exception is one line, which leads to the first of them.
				if made.isEmpty {
					Section {
						NavigationLink { SituationPages(situation: situation.id) } label: {
							Named(title: situation.name, help: "\(situation.help)\n\(Texts.Situations.asUsual)")
						}
						.accessibilityIdentifier("add-\(situation.id)")
					}
				} else {
					Section {
						ForEach(made) { exception in
							NavigationLink {
								SettingsPageView(page: exception.page, target: exception.row.id).onAppear { model.situation = situation.id }
							} label: {
								ValueRow(title: exception.row.label, value: model.words(model.settings[exception.id], of: exception.row))
							}
						}
						NavigationLink(Texts.Situations.add) { SituationPages(situation: situation.id) }
							.accessibilityIdentifier("add-\(situation.id)")
					} header: {
						Text(situation.name).aroundRows()
					} footer: {
						Text(situation.help).aroundRows()
					}
				}
			}
			if !model.catalog.situations.lacks.isEmpty {
				Section {
					ForEach(model.catalog.situations.lacks) { MissingRow(title: $0.name, reason: $0.reason ?? "").accessibilityIdentifier($0.id) }
				}
			}
		}
		.pageFrame()
		.navigationTitle(title)
		.onAppear { model.situation = nil }
	}
}

/// The pages whose settings may have an exception, each opened for one situation.
private struct SituationPages: View {
	let situation: String
	@EnvironmentObject private var model: AppModel

	var body: some View {
		let offered = model.catalog.situations.pages
		List(model.catalog.pages.filter { offered.contains($0.id) }) { page in
			NavigationLink {
				SettingsPageView(page: page).onAppear { model.situation = situation }
			} label: {
				Named(title: page.title, help: page.help)
			}
		}
		.pageFrame()
		.navigationTitle(Texts.Situations.add)
	}
}

/// Says that a page is that of one situation, and gives the way back.
struct SituationHeader: View {
	let situation: String
	@EnvironmentObject private var model: AppModel

	var body: some View {
		Section {
			Button(Texts.Situations.leave) { model.situation = nil }.accessibilityIdentifier("situation-leave")
		} header: {
			Text(model.catalog.situations.situations.first { $0.id == situation }?.name ?? "").aroundRows()
		} footer: {
			Text(Texts.Situations.here).aroundRows()
		}
	}
}

/// The way to the same page for one situation.
struct OtherValues: View {
	@EnvironmentObject private var model: AppModel

	var body: some View {
		Section {
			Menu(Texts.Situations.other) {
				ForEach(model.catalog.situations.situations) { situation in
					Button(situation.name) { model.situation = situation.id }
				}
			}
			.accessibilityIdentifier("situation-other")
		}
	}
}
