// apps/ergoptia/src/ios/src/app/HotstringsView.swift

import KeyboardCore
import SwiftUI

/// The hotstrings of the user, then the shipped families.
struct HotstringsView: View {
	/// How each family is called, in the order shown.
	private static let families = [
		("french_autocorrection", "Accents français", "etait → était"),
		("french_magickey", "Abréviations françaises avec ★", "bjr★ → bonjour"),
		("autocorrection", "Marques et sigles", "youtube → YouTube"),
		("magic_key", "Symboles et émojis avec ★", "Flèches, exposants, git"),
		("english_autocorrection", "Corrections anglaises", "recieve → receive"),
		("rolls", "Rolls", "Pensés pour Ergopti"),
		("sfbs_reduction", "Moins de doigts répétés", "Pensé pour Ergopti"),
		("distances_reduction.qu", "q suivi d’une voyelle", "qe → que"),
		("distances_reduction", "Moins de distance", "Pensé pour Ergopti"),
		("french_distancesreduction", "Suffixes français", "Pensés pour Ergopti")
	]

	@EnvironmentObject private var model: AppModel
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
				ForEach(HotstringsView.families.filter { model.families[$0.0] != nil }, id: \.0) { id, name, hint in
					Toggle(isOn: isOn(id)) {
						VStack(alignment: .leading) {
							Text(name)
							Text(hint).font(.caption).foregroundStyle(Color.beside)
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

	private func isOn(_ family: String) -> Binding<Bool> {
		.init(
			get: { model.settings.isOn(family: family, usual: model.families[family] ?? false) },
			set: { model.settings.set(family: family, $0) })
	}
}
