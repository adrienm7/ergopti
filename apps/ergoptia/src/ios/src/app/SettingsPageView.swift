// apps/ergoptia/src/ios/src/app/SettingsPageView.swift

import KeyboardCore
import SwiftUI

/// One page of settings, drawn from its description: a new row of data/settings.toml needs no code here.
struct SettingsPageView: View {
	private static let longestInMenu = 24

	let page: SettingsCatalog.Page
	@EnvironmentObject private var model: AppModel
	@State private var asksToForget = false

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
			// A menu cuts long names: those get a page, and the row shows the one chosen under its title, whole.
			if (row.names ?? []).contains(where: { $0.count > SettingsPageView.longestInMenu }) {
				NavigationLink {
					ChoicePage(row: row)
				} label: {
					VStack(alignment: .leading) {
						Text(row.label)
						Text(name(row)).foregroundStyle(Color.beside).fixedSize(horizontal: false, vertical: true)
					}
				}
			} else {
				Picker(row.label, selection: .init(get: { model.settings[row.id] }, set: { model.settings[row.id] = $0 })) {
					ForEach(row.choices, id: \.value) { Text($0.name).tag($0.value) }
				}
			}
		case .slider:
			VStack(alignment: .leading) {
				ValueRow(title: row.label, value: "\(model.settings.number(row.id))\(row.unit ?? "")")
				Slider(value: number(row), in: Double(row.min ?? 0)...Double(row.max ?? 0), step: Double(row.step ?? 1)) {
					Text(row.label)
				}
				.accessibilityIdentifier(row.id)
			}
		case .action:
			if let restored = row.restores {
				Button(row.label) { for id in restored { model.settings.restore(id) } }
					.accessibilityIdentifier(row.id)
			} else {
				Button(row.label, role: .destructive) { asksToForget = true }
					.confirmationDialog("\(row.label) ?", isPresented: $asksToForget, titleVisibility: .visible) {
						Button("Tout oublier", role: .destructive) { model.settings.forgotten = Date() }
						Button("Annuler", role: .cancel) {}
					}
			}
		case .text:
			LabeledContent(row.label) {
				TextField(row.label, text: text(row)).autocorrectionDisabled().textInputAutocapitalization(.never)
					.multilineTextAlignment(.trailing)
			}
		}
	}

	/// How the choice in force is called.
	private func name(_ row: SettingsCatalog.Row) -> String {
		row.choices.first { $0.value == model.settings[row.id] }?.name ?? ""
	}

	private func text(_ row: SettingsCatalog.Row) -> Binding<String> {
		.init(get: { model.settings.text(row.id) }, set: { model.settings[row.id] = .text($0) })
	}

	private func number(_ row: SettingsCatalog.Row) -> Binding<Double> {
		.init(get: { Double(model.settings.number(row.id)) }, set: { model.settings[row.id] = .number(Int($0.rounded())) })
	}
}

/// The choices of one setting, each on as many lines as its name takes.
private struct ChoicePage: View {
	let row: SettingsCatalog.Row
	@EnvironmentObject private var model: AppModel

	var body: some View {
		List(row.choices, id: \.value) { choice in
			let isChosen = model.settings[row.id] == choice.value
			Button {
				model.settings[row.id] = choice.value
			} label: {
				HStack {
					Text(choice.name).foregroundStyle(Color.primary)
					Spacer()
					if isChosen { Image(systemName: "checkmark") }
				}
			}
			.accessibilityAddTraits(isChosen ? .isSelected : [])
		}
		.pageFrame()
		.navigationTitle(row.label)
		.navigationBarTitleDisplayMode(.inline)
	}
}
