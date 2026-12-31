// apps/ergoptia/src/ios/src/app/OwnEditor.swift

import KeyboardCore
import SwiftUI

/// Adds a hotstring of the user, or changes one.
struct OwnEditor: View {
	/// Where it stands in the list; after the last one for a new one.
	let place: Int
	@EnvironmentObject private var model: AppModel
	@Environment(\.dismiss) private var dismiss
	@State private var trigger = ""
	@State private var output = ""
	@State private var isFinal = false

	private var isNew: Bool { !model.settings.hotstrings.indices.contains(place) }

	/// What it was, nothing for a new one.
	private var before: Settings.Own { isNew ? .init(trigger: "", output: "") : model.settings.hotstrings[place] }

	var body: some View {
		let own = before.changed(trigger: trigger, output: output, isFinal: isFinal)
		NavigationStack {
			List {
				Section {
					TextField(Texts.Own.trigger, text: $trigger).textInputAutocapitalization(.never).autocorrectionDisabled()
						.accessibilityIdentifier("own-trigger")
					TextField(Texts.Own.output, text: $output, axis: .vertical).accessibilityIdentifier("own-output")
				}
				Section { Toggle(Texts.Own.final, isOn: $isFinal).accessibilityIdentifier("own-final") } footer: {
					Text(Texts.Own.finalHint).aroundRows()
				}
				if !isNew {
					Button("Supprimer", role: .destructive) {
						dismiss()
						model.settings.hotstrings.remove(at: place)
					}
				}
			}
			.navigationTitle(isNew ? Texts.Own.new : Texts.Own.change)
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
				ToolbarItem(placement: .confirmationAction) {
					Button("Enregistrer") {
						guard let own else { return }
						if isNew { model.settings.hotstrings.append(own) } else { model.settings.hotstrings[place] = own }
						dismiss()
					}
					.disabled(own == nil)
					.accessibilityIdentifier("own-save")
				}
			}
		}
		.onAppear { (trigger, output, isFinal) = (before.trigger, before.output, before.isFinal) }
	}
}
