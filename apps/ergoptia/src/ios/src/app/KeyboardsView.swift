// apps/ergoptia/src/ios/src/app/KeyboardsView.swift

import KeyboardCore
import SwiftUI

/// The keyboards of the user in the menu: with one, the line that adds another; from the second one on, the list.
struct KeyboardsSection: View {
	@EnvironmentObject private var model: AppModel
	@State private var isAdding = false

	var body: some View {
		Section {
			if model.settings.hasKeyboards {
				ForEach(model.settings.keyboards.all) { keyboard in
					NavigationLink { KeyboardView(id: keyboard.id) } label: { label(keyboard) }
						.accessibilityIdentifier("keyboard-\(keyboard.id)")
				}
				.onMove { places, to in
					guard let from = places.first else { return }
					let all = model.settings.keyboards
					model.change { $0.move(all.all[from].id, to: from < to ? to - 1 : to) }
				}
			}
			if !model.settings.keyboards.isFull(model.settings.keyboardRules) {
				Button(Texts.Keyboards.add) { isAdding = true }.accessibilityIdentifier("keyboard-add")
			}
		} header: {
			if model.settings.hasKeyboards { Text(Texts.Keyboards.mine).aroundRows() }
		} footer: {
			Text(model.settings.hasKeyboards ? Texts.Keyboards.how : Texts.Keyboards.addHelp).aroundRows()
		}
		.sheet(isPresented: $isAdding) {
			NavigationStack {
				NewKeyboard(languages: model.settings.keyboard.languages)
			}
		}
	}

	private func label(_ keyboard: OwnKeyboards.Keyboard) -> some View {
		HStack {
			VStack(alignment: .leading) {
				Text(keyboard.title(layout: model.name(ofLayout: keyboard.layout)))
				Text(model.told(keyboard)).font(.caption).foregroundStyle(Color.beside)
			}
			Spacer()
			if keyboard.id == model.settings.keyboard.id { Image(systemName: "checkmark").accessibilityLabel(Texts.Keyboards.used) }
		}
	}

	/// Everything that can be done to one of them.
	private struct KeyboardView: View {
		let id: String
		@EnvironmentObject private var model: AppModel
		@Environment(\.dismiss) private var dismiss

		private var keyboard: OwnKeyboards.Keyboard { model.settings.keyboards.keyboard(id) }

		private func binding<Value>(_ path: WritableKeyPath<OwnKeyboards.Keyboard, Value>) -> Binding<Value> {
			.init(
				get: { keyboard[keyPath: path] },
				set: { value in
					var one = keyboard
					one[keyPath: path] = value
					model.change { $0.change(one) }
				})
		}

		var body: some View {
			let all = model.settings.keyboards.all
			// Gone while it is being removed, or when the only one left went back to the settings of old.
			let place = all.firstIndex { $0.id == id }
			List {
				Section {
					if place != nil, model.settings.keyboard.id != id {
						Button(Texts.Keyboards.use) { model.change(now: id) }.accessibilityIdentifier("keyboard-use")
					}
					NavigationLink {
						LayoutChoice(layout: binding(\.layout))
					} label: {
						ValueRow(title: Texts.Keyboards.layout, value: model.name(ofLayout: keyboard.layout))
					}
					.accessibilityIdentifier("keyboard-layout")
				}
				LanguageRows(languages: binding(\.languages))
				Section {
					TextField(
						Texts.Keyboards.name,
						text: .init(get: { keyboard.name ?? "" }, set: { binding(\.name).wrappedValue = $0.isEmpty ? nil : $0 })
					)
					.accessibilityIdentifier("keyboard-name")
				} header: {
					Text(Texts.Keyboards.name).aroundRows()
				} footer: {
					Text(Texts.Keyboards.nameHelp).aroundRows()
				}
				Section {
					if let place, place > 0 { Button(Texts.Keyboards.up) { model.change { $0.move(id, to: place - 1) } } }
					if let place, place < all.count - 1 { Button(Texts.Keyboards.down) { model.change { $0.move(id, to: place + 1) } } }
					if !model.settings.keyboards.isFull(model.settings.keyboardRules) {
						Button(Texts.Keyboards.copy) { model.change { $0.copy(keyboard.id, model.settings.keyboardRules) } }
							.accessibilityIdentifier("keyboard-copy")
					}
					if place != nil, all.count > 1 {
						Button(Texts.Keyboards.remove, role: .destructive) {
							dismiss()
							var left = model.settings.keyboards
							// A second touch, while the page leaves, removes nothing more.
							guard left.all.count > 1, left.all.contains(where: { $0.id == id }) else { return }
							let now = left.remove(id, now: model.settings.keyboard.id)
							model.settings.keep(left, now: now)
						}
						.accessibilityIdentifier("keyboard-remove")
					}
				}
			}
			.pageFrame()
			.navigationTitle(keyboard.name ?? model.name(ofLayout: keyboard.layout))
		}
	}
}

/// One more keyboard: its layout first, then its languages.
private struct NewKeyboard: View {
	@EnvironmentObject private var model: AppModel
	@Environment(\.dismiss) private var dismiss
	@State private var layout: String?
	@State var languages: [String]

	var body: some View {
		List {
			Section {
				NavigationLink {
					LayoutChoice(layout: .init(get: { layout ?? "" }, set: { layout = $0 }))
				} label: {
					ValueRow(title: Texts.Keyboards.layout, value: layout.map(model.name(ofLayout:)) ?? "")
				}
				.accessibilityIdentifier("keyboard-layout")
			}
			LanguageRows(languages: $languages)
		}
		.pageFrame()
		.navigationTitle(Texts.Keyboards.add)
		.navigationBarTitleDisplayMode(.inline)
		.toolbar {
			ToolbarItem(placement: .cancellationAction) { Button(Texts.Keyboards.cancel) { dismiss() } }
			ToolbarItem(placement: .confirmationAction) {
				Button(Texts.Keyboards.keep) {
					if let layout { model.change { $0.add(layout: layout, languages: languages, model.settings.keyboardRules) } }
					dismiss()
				}
				.disabled(layout == nil).accessibilityIdentifier("keyboard-keep")
			}
		}
	}
}

/// The languages of a keyboard, the first one read aloud. Those this version does not know stay as they are.
private struct LanguageRows: View {
	@Binding var languages: [String]
	@EnvironmentObject private var model: AppModel

	var body: some View {
		Section {
			ForEach(model.settings.keyboardRules.languages.map(\.id), id: \.self) { code in
				Toggle(isOn: .init(get: { languages.contains(code) }, set: { languages = languages.filter { $0 != code } + ($0 ? [code] : []) })) {
					VStack(alignment: .leading) {
						Text(LayoutList.name(ofLanguage: code))
						if !model.settings.worded.contains(code) { Text(Texts.Keyboards.wordless).font(.caption).foregroundStyle(Color.beside) }
					}
				}
				.accessibilityIdentifier("language-\(code)")
			}
			if languages.count > 1 {
				Picker(
					Texts.Keyboards.main,
					selection: .init(get: { languages[0] }, set: { first in languages = [first] + languages.filter { $0 != first } })
				) { ForEach(languages, id: \.self) { Text(LayoutList.name(ofLanguage: $0)).tag($0) } }
			}
		} header: {
			Text(Texts.Keyboards.languagesTitle).aroundRows()
		} footer: {
			if languages.isEmpty { Text(Texts.Keyboards.noLanguage).aroundRows() }
		}
	}
}

/// Every layout, to give one to a keyboard.
private struct LayoutChoice: View {
	@Binding var layout: String
	@EnvironmentObject private var model: AppModel
	@Environment(\.dismiss) private var dismiss
	@State private var search = ""

	var body: some View {
		let found = LayoutList(
			model.layouts, scores: model.scores, recent: model.settings.recentLayouts, language: Locale.current.language.languageCode?.identifier
		).found(search, .all, .recent)
		List(found) { item in
			Button {
				layout = item.id
				dismiss()
			} label: {
				HStack {
					VStack(alignment: .leading) {
						Text(item.name).foregroundStyle(Color.primary)
						Text(LayoutList.name(ofLanguage: item.language)).font(.caption).foregroundStyle(Color.beside)
					}
					Spacer()
					if item.id == layout { Image(systemName: "checkmark") }
				}
			}
			.accessibilityAddTraits(item.id == layout ? .isSelected : [])
			.accessibilityIdentifier("choice-\(item.id)")
		}
		.pageFrame()
		.searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
		.navigationTitle(Texts.Keyboards.layout)
	}
}

extension AppModel {
	func name(ofLayout id: String) -> String { layouts.first { $0.id == id }?.name ?? id }

	/// Changes the list, and which keyboard is in use.
	func change(now: String? = nil, _ change: (inout OwnKeyboards) -> Void = { _ in }) {
		var all = settings.keyboards
		let now = now ?? settings.keyboard.id
		change(&all)
		settings.keep(all, now: now)
	}

	/// The choices of a row. An action may also go to one of the keyboards, there or gone.
	func choices(_ row: SettingsCatalog.Row, with value: SettingsCatalog.Value) -> [(value: SettingsCatalog.Value, name: String)] {
		let all = row.choices(with: value)
		guard row.isAction == true else { return all }
		let given = settings.keyboardActions.map { action in
			(action.value, Texts.Actions.givenKeyboard.with("keyboard", action.keyboard.title(layout: name(ofLayout: action.keyboard.layout))))
		}
		let isGone = !(all + given).contains { $0.0 == value }
		return all + given + (isGone ? [(value, Texts.Actions.givenKeyboard.with("keyboard", Texts.Keyboards.gone))] : [])
	}

	/// The languages of a keyboard in a line, then those without words.
	fileprivate func told(_ keyboard: OwnKeyboards.Keyboard) -> String {
		if keyboard.languages.isEmpty { return Texts.Keyboards.noLanguage }
		let wordless = keyboard.languages.filter { !settings.worded.contains($0) }.map { code in
			Texts.Keyboards.words.with("language", LayoutList.name(ofLanguage: code)).with("status", Texts.Keyboards.wordless)
		}
		return ([Settings.names(of: keyboard).joined(separator: ", ")] + wordless).joined(separator: "\n")
	}
}
