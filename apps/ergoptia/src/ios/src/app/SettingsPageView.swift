// apps/ergoptia/src/ios/src/app/SettingsPageView.swift

import KeyboardCore
import SwiftUI

/// One page of settings, drawn from its description: a new row of the shared pages needs no code here.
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
	private func id(_ row: SettingsCatalog.Row) -> String { model.name(row) }
	/// Whether rows of this page may have an exception.
	private var hasSituations: Bool { model.catalog.situations.pages.contains(page.id) }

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
		let shown = page.rows.filter(model.settings.shows)
		let left = isWhole ? [] : shown.filter { model.settings.keepsBack($0, model.mode) }.map(\.id)
		return List {
			if hasSituations, let situation = model.situation { SituationHeader(situation: situation) } else { besides }
			if hasModes {
				Section {
					Picker("Écran", selection: $model.mode) { ForEach(Mode.allCases, id: \.self) { Text($0.title).tag($0) } }
						.pickerStyle(.segmented).accessibilityIdentifier("mode")
				} footer: {
					Text("Un iPad, ou un iPhone couché, est un écran large : en deux mains ou fusionné.").aroundRows()
				}
			}
			ForEach(page.sections) { section in
				let rows = section.rows.filter { model.settings.shows($0) && !left.contains($0.id) }
				if !rows.isEmpty {
					Section {
						ForEach(rows) { row in
							HStack {
								control(row)
								OriginButton(row: row)
							}
							.listRowBackground(isPointing && row.id == target ? Color.accentColor.opacity(SettingsPageView.pointedForce) : nil)
							.id(row.id)
						}
					} header: {
						Text(section.title).aroundRows()
					} footer: {
						if let help = section.help { Text(help).aroundRows() }
					}
				}
			}
			if !left.isEmpty {
				Section { Button(Texts.Settings.more.with("count", left.count)) { isWhole = true }.accessibilityIdentifier("more") }
			}
			if hasSituations, model.situation == nil { OtherValues() }
			if model.situation == nil, page.rows.contains(where: model.settings.isChanged) {
				Section {
					Button { model.askOrigin(of: page) } label: { Named(title: Texts.Settings.originPage, help: Texts.Settings.originPageHint) }
						.accessibilityIdentifier("origin-page")
				} header: {
					Text(Texts.Settings.originCard).aroundRows()
				}
			}
		}
		.pageFrame()
		.navigationTitle(page.title)
		.onAppear { if !hasSituations { model.situation = nil } }
	}

	/// The other pages of the same part, at the top of its first one: what is not on this page is one press away.
	@ViewBuilder
	private var besides: some View {
		if page.part == page.id, model.catalog.pages.contains(where: isBeside) {
			Section { ForEach(model.catalog.pages.filter(isBeside)) { PageLink(page: $0) } }
		}
	}

	private func isBeside(_ other: SettingsCatalog.Page) -> Bool { other.part == page.id && other.id != page.id }

	@ViewBuilder
	private func control(_ row: SettingsCatalog.Row) -> some View {
		switch row.type {
		case .switch:
			Toggle(isOn: .init(get: { model.settings.flag(id(row)) }, set: { model.settings[id(row)] = .flag($0) })) { named(row) }
				.accessibilityIdentifier(row.id)
		case .choice:
			// A menu cuts long names: those get a page, and the row shows the one chosen under its title, whole.
			if (row.names ?? []).contains(where: { $0.count > SettingsPageView.longestInMenu }) {
				NavigationLink {
					ChoicePage(row: row, id: id(row))
				} label: {
					VStack(alignment: .leading) {
						named(row)
						Text(name(row)).foregroundStyle(Color.beside).fixedSize(horizontal: false, vertical: true)
					}
				}
			} else {
				Picker(selection: .init(get: { model.settings[id(row)] }, set: { model.settings[id(row)] = $0 })) {
					ForEach(row.choices(with: model.settings[id(row)]), id: \.value) { Text($0.name).tag($0.value) }
				} label: {
					named(row)
				}
			}
		case .slider:
			VStack(alignment: .leading) {
				ValueRow(title: row.label, value: "\(model.settings.number(id(row)))\(row.unit ?? "")")
				Slider(value: number(row), in: Double(row.min ?? 0)...Double(row.max ?? 0), step: Double(row.step ?? 1)) {
					Text(row.label)
				}
				.accessibilityIdentifier(row.id)
				if let help = row.help { Text(help).font(.footnote).foregroundStyle(Color.beside).fixedSize(horizontal: false, vertical: true) }
			}
		case .action:
			if let restored = row.restores {
				Button { for id in restored { model.settings.restore(id, model.mode) } } label: { named(row) }
					.accessibilityIdentifier(row.id)
			} else {
				Button(role: .destructive) { asksToForget = true } label: { named(row) }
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
			LabeledContent {
				TextField(row.label, text: text(row)).autocorrectionDisabled().textInputAutocapitalization(.never)
					.multilineTextAlignment(.trailing)
			} label: {
				named(row)
			}
		case .row: NavigationLink { RowView(row: row) } label: { named(row) }.accessibilityIdentifier(row.id)
		case .color: ColorRow(row: row)
		case .slot: slot(row)
		case .link:
			NavigationLink {
				if let page = model.catalog.pages.first(where: { $0.id == row.page }) { PageView(page: page, target: row.to) }
			} label: {
				named(row)
			}
			.accessibilityIdentifier(row.id)
		case .missing: MissingRow(title: row.label, reason: row.reason ?? "").accessibilityIdentifier(row.id)
		}
	}

	private func named(_ row: SettingsCatalog.Row) -> Named {
		let elsewhere = model.situation == nil ? model.settings.elsewhere(row).map(\.name) : []
		let said = elsewhere.isEmpty ? nil : Texts.Situations.elsewhere.with("situations", elsewhere.joined(separator: " ; "))
		return Named(title: row.label, help: [row.help, said].compactMap { $0 }.joined(separator: "\n"))
	}

	/// What only code can draw.
	@ViewBuilder
	private func slot(_ row: SettingsCatalog.Row) -> some View {
		switch row.id {
		case "slot:accents": AccentGrid(title: row.label)
		case "slot:ownColors": SetGrid(title: row.label)
		case "slot:background": PictureRow()
		case "slot:readyThemes": ReadyThemes(title: row.label)
		case "slot:shareTheme": ShareTheme()
		case "slot:thisWidth": WidthPicture()
		case "slot:situations":
			NavigationLink { SituationsView(title: row.label) } label: { named(row) }.accessibilityIdentifier(row.id)
		case "slot:held":
			NavigationLink { HeldView() } label: { named(row) }.accessibilityIdentifier(row.id)
		case "slot:layout":
			NavigationLink { LayoutsView() } label: { ValueRow(title: row.label, value: model.layoutName) }.accessibilityIdentifier("layouts")
		case "slot:importLayout": AddLayoutButton(title: row.label)
		case "slot:keys":
			NavigationLink { KeysView(layout: model.settings.layout) } label: { named(row) }.accessibilityIdentifier("layout-keys")
		case "slot:rowModels":
			if let keys = model.catalog.row("row") { NavigationLink { RowView(row: keys) } label: { named(row) }.accessibilityIdentifier(row.id) }
		case "slot:learned": WordsRow(title: row.label)
		case "slot:addresses": AddressesRow(title: row.label)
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

/// A page of the menu, and what it holds. One iOS lacks says why instead of opening.
struct PageLink: View {
	let page: SettingsCatalog.Page

	var body: some View {
		if let reason = page.reason {
			MissingRow(title: page.title, reason: reason).accessibilityIdentifier("page-\(page.id)")
		} else {
			NavigationLink { PageView(page: page) } label: {
				Label { Named(title: page.title, help: page.help) } icon: { Image(systemName: page.symbol) }
			}
			.accessibilityIdentifier("page-\(page.id)")
		}
	}
}

/// What a page opens on: the drawing of its description, or the view that code gives it.
struct PageView: View {
	let page: SettingsCatalog.Page
	var target: String?

	var body: some View {
		if page.isCode == true { byCode } else { SettingsPageView(page: page, target: target) }
	}

	@ViewBuilder
	private var byCode: some View {
		switch page.id {
		case "words": WordsView(title: page.title)
		case "hotstrings": HotstringsView(title: page.title)
		case "privacy": PrivacyView(title: page.title)
		case "backup": BackupView(title: page.title)
		case "changes": ChangesView(title: page.title)
		default: preconditionFailure("nothing draws \(page.id)")
		}
	}
}
