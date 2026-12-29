// apps/ergoptia/src/ios/src/app/HeldView.swift

import KeyboardCore
import SwiftUI

/// What a long press offers on each key of the layout; a tap changes it.
struct HeldView: View {
	@EnvironmentObject private var model: AppModel

	var body: some View {
		let id = model.settings.layout
		let own = model.settings.held(id)
		List {
			if let layout = try? Store.layout(id, model.settings) {
				Section {
					ForEach(Held.codes(layout), id: \.self) { code in
						let now = layout.value(code, []) ?? ""
						let usual = Held.usual(layout, code: code, now: now, accents: model.settings.letterAccents)
						NavigationLink {
							HeldKeyView(layout: id, code: code, name: layout.drawn(now), usual: Held.written(usual))
						} label: {
							let signs = (own[code].map(Held.parted) ?? usual).map(layout.drawn).joined(separator: " ")
							HStack {
								VStack(alignment: .leading) {
									Text(layout.drawn(now))
									Text(signs.isEmpty ? "Rien" : signs).foregroundStyle(Color.beside)
								}
								if own[code] != nil {
									Spacer()
									Image(systemName: "pencil").accessibilityLabel("Choisi")
								}
							}
						}
						.accessibilityIdentifier("held-\(code)")
					}
				} header: {
					Text("Ce qu’un appui long propose sur la disposition \(layout.name)").aroundRows()
				}
				if !own.isEmpty {
					Button("Remettre toutes les touches d’origine", role: .destructive) { model.settings.forgetHeld(of: id) }
				}
			}
		}
		.pageFrame()
		.navigationTitle("Touche par touche")
		.navigationBarTitleDisplayMode(.inline)
	}
}

/// The signs of one key.
private struct HeldKeyView: View {
	let layout, code, name: String
	/// What it offers until the user changes it.
	let usual: String
	@EnvironmentObject private var model: AppModel
	@Environment(\.dismiss) private var dismiss
	@State private var signs = ""

	var body: some View {
		List {
			Section {
				TextField("Par exemple é è ê", text: $signs).autocorrectionDisabled().textInputAutocapitalization(.never)
					.accessibilityLabel("Signes de l’appui long").accessibilityIdentifier("held-signs")
			} footer: {
				Text("""
					Jusqu’à \(Held.most) signes ou petits textes, séparés par une espace. Le premier est choisi si le doigt ne bouge pas.
					""").aroundRows()
			}
			Button("Enregistrer") {
				model.settings.hold(code, of: layout, signs)
				dismiss()
			}
			.accessibilityIdentifier("held-save")
			if model.settings.held(layout)[code] != nil {
				Button("D’origine", role: .destructive) {
					model.settings.hold(code, of: layout, nil)
					dismiss()
				}
			}
		}
		.pageFrame()
		.navigationTitle("Appui long sur « \(name) »")
		.navigationBarTitleDisplayMode(.inline)
		.onAppear { signs = model.settings.held(layout)[code] ?? usual }
	}
}
