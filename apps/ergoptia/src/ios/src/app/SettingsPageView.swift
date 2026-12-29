// apps/ergoptia/src/ios/src/app/SettingsPageView.swift

import KeyboardCore
import SwiftUI

/// One page of settings, drawn from its description: a new row of data/settings.toml needs no code here.
struct SettingsPageView: View {
	private static let longestInMenu = 24

	let page: SettingsCatalog.Page
	@EnvironmentObject private var model: AppModel
	@State private var asksToForget = false

	private var hasModes: Bool { page.rows.contains { $0.perMode == true || $0.perScreen == true } }
	/// The name under which the mode shown keeps a row.
	private func id(_ row: SettingsCatalog.Row) -> String { Settings.name(row, model.mode) }

	var body: some View {
		List {
			if hasModes {
				Section {
					Picker("Écran", selection: $model.mode) { ForEach(Mode.allCases, id: \.self) { Text($0.title).tag($0) } }
						.pickerStyle(.segmented).accessibilityIdentifier("mode")
				} footer: {
					Text("Un iPad, ou un iPhone couché, est un écran large : en deux mains ou fusionné.").aroundRows()
				}
			}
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
			Toggle(row.label, isOn: .init(get: { model.settings.flag(id(row)) }, set: { model.settings[id(row)] = .flag($0) }))
		case .choice:
			// A menu cuts long names: those get a page, and the row shows the one chosen under its title, whole.
			if (row.names ?? []).contains(where: { $0.count > SettingsPageView.longestInMenu }) {
				NavigationLink {
					ChoicePage(row: row, id: id(row))
				} label: {
					VStack(alignment: .leading) {
						Text(row.label)
						Text(name(row)).foregroundStyle(Color.beside).fixedSize(horizontal: false, vertical: true)
					}
				}
			} else {
				Picker(row.label, selection: .init(get: { model.settings[id(row)] }, set: { model.settings[id(row)] = $0 })) {
					ForEach(row.choices(with: model.settings[id(row)]), id: \.value) { Text($0.name).tag($0.value) }
				}
			}
		case .slider:
			VStack(alignment: .leading) {
				ValueRow(title: row.label, value: "\(model.settings.number(id(row)))\(row.unit ?? "")")
				Slider(value: number(row), in: Double(row.min ?? 0)...Double(row.max ?? 0), step: Double(row.step ?? 1)) {
					Text(row.label)
				}
				.accessibilityIdentifier(row.id)
			}
		case .action:
			if let restored = row.restores {
				Button(row.label) { for id in restored { model.settings.restore(id, model.mode) } }
					.accessibilityIdentifier(row.id)
			} else {
				Button(row.label, role: .destructive) { asksToForget = true }
					.confirmationDialog("\(row.label) ?", isPresented: $asksToForget, titleVisibility: .visible) {
						Button("Tout oublier", role: .destructive) {
							switch row.forgets {
							case .addresses: model.settings.forgottenAddresses = Date()
							case .copies: model.settings.forgottenCopies = Date()
							default: model.settings.forgotten = Date()
							}
						}
						Button("Annuler", role: .cancel) {}
					}
			}
		case .text:
			LabeledContent(row.label) {
				TextField(row.label, text: text(row)).autocorrectionDisabled().textInputAutocapitalization(.never)
					.multilineTextAlignment(.trailing)
			}
		case .row: NavigationLink { RowView(row: row) } label: { Text(row.label) }.accessibilityIdentifier(row.id)
		case .color: ColorRow(row: row)
		case .slot: slot(row)
		}
	}

	/// What only code can draw.
	@ViewBuilder
	private func slot(_ row: SettingsCatalog.Row) -> some View {
		switch row.id {
		case "slot:accents": AccentGrid()
		case "slot:ownColors": SetGrid()
		case "slot:background": PictureRow()
		case "slot:readyThemes": ReadyThemes()
		case "slot:shareTheme": ShareTheme()
		case "slot:learned": LearnedRow(kind: .words)
		case "slot:addresses": LearnedRow(kind: .addresses)
		default: preconditionFailure("nothing draws \(row.id)")
		}
	}

	/// How the choice in force is called.
	private func name(_ row: SettingsCatalog.Row) -> String {
		let value = model.settings[id(row)]
		return row.choices(with: value).first { $0.value == value }?.name ?? ""
	}

	private func text(_ row: SettingsCatalog.Row) -> Binding<String> {
		.init(get: { model.settings.text(id(row)) }, set: { model.settings[id(row)] = .text($0) })
	}

	private func number(_ row: SettingsCatalog.Row) -> Binding<Double> {
		.init(get: { Double(model.settings.number(id(row))) }, set: { model.settings[id(row)] = .number(Int($0.rounded())) })
	}
}

/// The choices of one setting, each on as many lines as its name takes.
private struct ChoicePage: View {
	let row: SettingsCatalog.Row
	let id: String
	@EnvironmentObject private var model: AppModel

	var body: some View {
		List(row.choices(with: model.settings[id]), id: \.value) { choice in
			let isChosen = model.settings[id] == choice.value
			Button {
				model.settings[id] = choice.value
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
