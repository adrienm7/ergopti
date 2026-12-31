// apps/ergoptia/src/ios/src/app/HotstringsView.swift

import KeyboardCore
import SwiftUI

/// The hotstrings of the user, then the shipped families.
struct HotstringsView: View {
	@EnvironmentObject private var model: AppModel
	@State private var asked = ""
	/// The active ones, read once a search begins.
	@State private var active: Hotstrings?
	/// The place of the hotstring the editor shows; that after the last one for a new one.
	@State private var edited: Place?

	private struct Place: Identifiable { let id: Int }

	var body: some View {
		List {
			if asked.isEmpty { choices } else if let active { found(active) }
		}
		.pageFrame()
		.navigationTitle("Hotstrings")
		.sheet(item: $edited) { OwnEditor(place: $0.id) }
		.onDisappear { model.notice = nil }
		.searchable(text: $asked, prompt: Texts.Hotstrings.find)
		.onChange(of: asked) { asked in
			// Adding a line or turning off a family changes what the next search finds.
			if asked.isEmpty { return active = nil }
			if active != nil { return }
			active = Store.hotstrings(model.settings)
		}
	}

	private func found(_ active: Hotstrings) -> some View {
		let all = active.find(asked)
		let left = all.count - Hotstrings.mostFound
		return Section {
			ForEach(Array(all.prefix(Hotstrings.mostFound).enumerated()), id: \.offset) { line in
				ValueRow(title: line.element.trigger, value: line.element.output)
			}
		} header: {
			Text(Texts.Hotstrings.active.with("count", active.count)).aroundRows()
		} footer: {
			Text(all.isEmpty ? Texts.Hotstrings.none : left > 0 ? Texts.Hotstrings.others.with("count", left) : "").aroundRows()
		}
	}

	@ViewBuilder
	private var choices: some View {
		if let notice = model.notice { Section { Text(notice) } }
		Section {
			ForEach(Array(model.settings.hotstrings.enumerated()), id: \.offset) { place, own in
				Button { edited = Place(id: place) } label: { ValueRow(title: own.trigger, value: own.output) }
			}
			.onDelete { model.settings.hotstrings.remove(atOffsets: $0) }
			Button(Texts.Own.add) { edited = Place(id: model.settings.hotstrings.count) }.accessibilityIdentifier("own-add")
		} header: {
			Text(Texts.Own.title).aroundRows()
		} footer: {
			Text("\(Texts.Own.intro)\n\n\(Texts.Own.keyboardOnly)").aroundRows()
		}
		OwnFileRows()
		Section {
			ForEach(model.families) { family in
				Toggle(isOn: isOn(family)) {
					VStack(alignment: .leading) {
						Text(family.name)
						Text(family.hint).font(.caption).foregroundStyle(Color.beside)
					}
				}
			}
		} header: {
			Text("Hotstrings fournies").aroundRows()
		}
	}

	private func isOn(_ family: SettingsCatalog.Family) -> Binding<Bool> {
		.init(get: { model.settings.isOn(family) }, set: { model.settings.set(family: family.id, $0) })
	}
}
