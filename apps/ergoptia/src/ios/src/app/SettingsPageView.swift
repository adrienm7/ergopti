// apps/ergoptia/src/ios/src/app/SettingsPageView.swift

import KeyboardCore
import SwiftUI

/// One page of settings, drawn from its description: a new row of data/settings.toml needs no code here.
struct SettingsPageView: View {
	private static let longestInMenu = Tuning.Pages.longestInMenu
	/// How long a line found stays colored, in seconds.
	private static let pointed = Tuning.Pages.pointed
	/// How much of the accent colors it: the text stays readable over it.
	private static let pointedForce = Tuning.Pages.pointedForce

	let page: SettingsCatalog.Page
	/// The line to bring in sight, for who comes from the search.
	var target: String?
	@EnvironmentObject private var model: AppModel
	@State private var asksToForget = false
	/// Whether the lines most people never change are asked for.
	@State private var isWhole = false
	@State private var isPointing = false

	private var hasModes: Bool { page.rows.contains { $0.perMode == true || $0.perScreen == true } }
	/// The name under which the mode shown keeps a row.
	private func id(_ row: SettingsCatalog.Row) -> String { Settings.name(row, model.mode) }

	var body: some View {
		ScrollViewReader { scroll in
			list.onAppear {
				guard let target else { return }
				isWhole = isWhole || page.rows.contains { $0.id == target && $0.more == true }
				isPointing = true
				// The list first has to hold the line.
				DispatchQueue.main.async { withAnimation { scroll.scrollTo(target, anchor: .center) } }
				DispatchQueue.main.asyncAfter(deadline: .now() + SettingsPageView.pointed) { isPointing = false }
			}
		}
	}

	private var list: some View {
		let rows = page.rows.filter(model.settings.shows)
		let left = isWhole ? [] : rows.filter { model.settings.keepsBack($0, model.mode) }.map(\.id)
		return List {
			if hasModes {
				Section {
					Picker("Écran", selection: $model.mode) { ForEach(Mode.allCases, id: \.self) { Text($0.title).tag($0) } }
						.pickerStyle(.segmented).accessibilityIdentifier("mode")
				} footer: {
					Text("Un iPad, ou un iPhone couché, est un écran large : en deux mains ou fusionné.").aroundRows()
				}
			}
			ForEach(rows.filter { !left.contains($0.id) }) { row in
				Section {
					control(row)
				} footer: {
					if let help = row.help { Text(help).aroundRows() }
				}
				.listRowBackground(isPointing && row.id == target ? Color.accentColor.opacity(SettingsPageView.pointedForce) : nil)
				.id(row.id)
			}
			if !left.isEmpty {
				Section { Button(Texts.Settings.more.with("count", left.count)) { isWhole = true }.accessibilityIdentifier("more") }
			}
		}
		.pageFrame()
		.navigationTitle(page.title)
	}

	/// Another theme leaves the picture of the wallpaper with its colors.
	private func choose(_ value: SettingsCatalog.Value, _ row: SettingsCatalog.Row) {
		if row.id == "theme" { model.leaveWallpaper() }
		model.settings[id(row)] = value
	}

	@ViewBuilder
	private func control(_ row: SettingsCatalog.Row) -> some View {
		switch row.type {
		case .switch:
			Toggle(isOn: .init(get: { model.settings.flag(id(row)) }, set: { model.settings[id(row)] = .flag($0) })) {
				if let language = model.catalog.languages.first(where: { SettingsCatalog.writes($0) == row.id }) {
					VStack(alignment: .leading) {
						Text(row.label)
						LanguageStatus(language: language)
					}
				} else {
					Text(row.label)
				}
			}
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
				Picker(row.label, selection: .init(get: { model.settings[id(row)] }, set: { choose($0, row) })) {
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
						Button(row.forgets == .statistics ? "Tout effacer" : "Tout oublier", role: .destructive) {
							switch row.forgets {
							case .addresses: model.settings.forgottenAddresses = Date()
							case .touches: model.settings.forgottenTouches = Date()
							case .copies: model.settings.forgottenCopies = Date()
							case .statistics: model.forgetStatistics()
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
		case "slot:accents": AccentGrid(title: row.label)
		case "slot:ownColors": SetGrid(title: row.label)
		case "slot:background": PictureRow()
		case "slot:createTheme":
			WallpaperThemes()
			ThemeCreation(model.settings)
		case "slot:readyThemes": ReadyThemes()
		case "slot:shareTheme": ShareTheme()
		case "slot:held":
			NavigationLink { HeldView() } label: { Text(row.label) }.accessibilityIdentifier(row.id)
		case "slot:learned": WordsRow(title: row.label)
		case "slot:addresses": AddressesRow(title: row.label)
		case "slot:freshWords": FreshWordsRow()
		case "slot:stats": StatisticsRow(title: row.label)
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
