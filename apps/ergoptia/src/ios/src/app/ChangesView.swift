// apps/ergoptia/src/ios/src/app/ChangesView.swift

import KeyboardCore
import SwiftUI

/// Every setting that is no longer that of the start, under the page it stands on: a press leads there, the arrow puts it back.
struct ChangesView: View {
	let title: String
	@EnvironmentObject private var model: AppModel

	var body: some View {
		let changes = model.settings.changes(in: model.catalog)
		List {
			Section {} footer: { Text(changes.isEmpty ? Texts.Settings.changesNone : Texts.Settings.changesHint).aroundRows() }
			ForEach(model.catalog.pages) { page in
				let rows = changes.filter { $0.page.id == page.id }.map(\.row)
				if !rows.isEmpty {
					Section {
						ForEach(rows) { row in
							HStack {
								NavigationLink { SettingsPageView(page: page, target: row.id) } label: { ValueRow(title: row.label, value: model.value(of: row)) }
								OriginButton(row: row)
							}
						}
					} header: {
						Text(page.title).aroundRows()
					}
				}
			}
		}
		.pageFrame()
		.navigationTitle(title)
	}
}

/// What the keyboard keeps and what may leave the device: this page alone says it.
struct PrivacyView: View {
	let title: String

	var body: some View {
		List {
			Section {
				ForEach([Texts.Privacy.ios, Texts.Privacy.iosAccess, Texts.Privacy.iosErase], id: \.self) { Text($0) }
			}
			Section { Text(Bundle.version).textSelection(.enabled) } header: { Text(Texts.Privacy.version).aroundRows() }
		}
		.pageFrame()
		.navigationTitle(title)
	}
}

extension AppModel {
	/// The value in force of a row, in the words of its page.
	func value(of row: SettingsCatalog.Row) -> String { words(settings[Settings.name(row, mode)], of: row) }

	/// A value of a row, in the words of its page.
	func words(_ now: SettingsCatalog.Value, of row: SettingsCatalog.Row) -> String {
		switch now {
		case .flag(let isOn): return isOn ? Texts.Settings.on : Texts.Settings.off
		case .number(let number) where row.type == .slider: return "\(number)\(row.unit ?? "")"
		default: return row.choices(with: now).first { $0.value == now }?.name ?? ""
		}
	}
}
