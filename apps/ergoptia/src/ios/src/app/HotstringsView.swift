// apps/ergoptia/src/ios/src/app/HotstringsView.swift

import KeyboardCore
import SwiftUI

/// The hotstrings of the user, then the shipped families.
struct HotstringsView: View {
	@EnvironmentObject private var model: AppModel
	@EnvironmentObject private var downloads: LanguageDownloads
	@State private var trigger = ""
	@State private var output = ""
	@State private var asked = ""
	/// The active ones, read once a search begins.
	@State private var active: Hotstrings?

	private var isSound: Bool {
		!trigger.isEmpty && !output.isEmpty && !trigger.contains(where: \.isWhitespace)
	}

	var body: some View {
		List {
			if asked.isEmpty { choices } else if let active { found(active) }
		}
		.pageFrame()
		.navigationTitle("Hotstrings")
		.searchable(text: $asked, prompt: Texts.Hotstrings.find)
		.onChange(of: asked) { asked in
			// Adding a line or turning off a family changes what the next search finds.
			if asked.isEmpty { return active = nil }
			if active != nil { return }
			do { active = try Store.hotstrings(model.settings) } catch { model.problem = error.localizedDescription }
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
		Section {
			ForEach(model.settings.hotstrings, id: \.self) { ValueRow(title: $0.trigger, value: $0.output) }
				.onDelete { model.settings.hotstrings.remove(atOffsets: $0) }
			TextField("Abréviation, par exemple adr", text: $trigger).textInputAutocapitalization(.never)
				.autocorrectionDisabled()
			TextField("Texte complet", text: $output, axis: .vertical)
			Button("Ajouter") {
				model.settings.hotstrings.removeAll { $0.trigger == trigger }
				model.settings.hotstrings.append(.init(trigger: trigger, output: output))
				(trigger, output) = ("", "")
			}
			.disabled(!isSound)
		} header: {
			Text("Mes hotstrings").aroundRows()
		} footer: {
			Text("Une abréviation, puis Espace ou une ponctuation, écrit le texte complet. Finie par ★, elle part tout de suite.").aroundRows()
		}
		Section {
			ForEach(model.families) { family in
				Toggle(isOn: isOn(family)) {
					VStack(alignment: .leading) {
						Text(family.name)
						Text(family.hint).font(.caption).foregroundStyle(Color.beside)
						if model.settings.isOn(family), let status = family.language.flatMap({ downloads.status("hotstrings.\($0)") }) {
							Text(status).font(.caption).foregroundStyle(Color.beside)
						}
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
