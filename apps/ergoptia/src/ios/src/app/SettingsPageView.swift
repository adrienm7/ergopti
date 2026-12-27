// apps/ergoptia/src/ios/src/app/SettingsPageView.swift

import KeyboardCore
import SwiftUI

/// One page of settings, drawn from its description: a new row of data/settings.toml needs no code here.
struct SettingsPageView: View {
	private static let longestInMenu = 24

	let page: SettingsCatalog.Page
	@EnvironmentObject private var model: AppModel

	var body: some View {
		List {
			ForEach(page.rows.filter(model.settings.shows)) { row in
				Section {
					control(row)
				} footer: {
					if let help = row.help { Text(help).aroundRows() }
				}
			}
		}
		.pageFrame()
		.navigationTitle(page.title)
	}

	@ViewBuilder
	private func control(_ row: SettingsCatalog.Row) -> some View {
		switch row.type {
		case .switch:
			Toggle(row.label, isOn: .init(get: { model.settings.flag(row.id) }, set: { model.settings[row.id] = .flag($0) }))
		case .choice:
			// A menu cuts long names in its row: those get a page, where each is read whole.
			if (row.names ?? []).contains(where: { $0.count > SettingsPageView.longestInMenu }) {
				picker(row).pickerStyle(.navigationLink)
			} else {
				picker(row).pickerStyle(.menu)
			}
		case .slider:
			VStack(alignment: .leading) {
				ValueRow(title: row.label, value: "\(model.settings.number(row.id))\(row.unit ?? "")")
				Slider(value: number(row), in: Double(row.min ?? 0)...Double(row.max ?? 0), step: Double(row.step ?? 1)) {
					Text(row.label)
				}
			}
		case .text:
			LabeledContent(row.label) {
				TextField(row.label, text: text(row)).autocorrectionDisabled().textInputAutocapitalization(.never)
					.multilineTextAlignment(.trailing)
			}
		}
	}

	private func picker(_ row: SettingsCatalog.Row) -> some View {
		Picker(row.label, selection: .init(get: { model.settings[row.id] }, set: { model.settings[row.id] = $0 })) {
			ForEach(Array(zip(row.values ?? [], row.names ?? [])), id: \.0) { value, name in Text(name).tag(value) }
		}
	}

	private func text(_ row: SettingsCatalog.Row) -> Binding<String> {
		.init(get: { model.settings.text(row.id) }, set: { model.settings[row.id] = .text($0) })
	}

	private func number(_ row: SettingsCatalog.Row) -> Binding<Double> {
		.init(get: { Double(model.settings.number(row.id)) }, set: { model.settings[row.id] = .number(Int($0.rounded())) })
	}
}
