// apps/ergoptia/src/ios/src/app/HotstringsView.swift

import KeyboardCore
import SwiftUI

/// The hotstrings of the user, then the shipped families.
struct HotstringsView: View {
	@EnvironmentObject private var model: AppModel
	@EnvironmentObject private var downloads: LanguageDownloads
	@State private var trigger = ""
	@State private var output = ""

	private var isSound: Bool {
		!trigger.isEmpty && !output.isEmpty && !trigger.contains(where: \.isWhitespace)
	}

	var body: some View {
		List {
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
		.pageFrame()
		.navigationTitle("Hotstrings")
	}

	private func isOn(_ family: SettingsCatalog.Family) -> Binding<Bool> {
		.init(get: { model.settings.isOn(family) }, set: { model.settings.set(family: family.id, $0) })
	}
}
