// apps/ergoptia/src/ios/src/app/LearnedView.swift

import KeyboardCore
import SwiftUI

/// The way to the words or the addresses the keyboard learned. Only the keyboard holds them: it tells the app which ones
/// they are when iOS lets it, with full access.
struct LearnedRow: View {
	let kind: SettingsCatalog.Kept
	@EnvironmentObject private var model: AppModel

	var body: some View {
		NavigationLink {
			LearnedView(kind: kind)
		} label: {
			ValueRow(title: kind.title, value: model.known(kind).map { "\($0.count)" } ?? "")
		}
		.accessibilityIdentifier("known-\(kind.rawValue)")
	}
}

private struct LearnedView: View {
	let kind: SettingsCatalog.Kept
	@EnvironmentObject private var model: AppModel
	@State private var search = ""

	var body: some View {
		let known = model.known(kind)
		let found = (known ?? []).filter { search.isEmpty || $0.localizedStandardContains(search) }
		List {
			Section {
				if known == nil {
					Text("iOS ne laisse le clavier donner cette liste à l’application qu’avec l’accès complet.")
				} else if found.isEmpty {
					Text(search.isEmpty ? "Rien pour l’instant." : "Rien ne correspond.")
				}
				ForEach(found, id: \.self) { Text($0) }
					.onDelete { places in for place in places { model.unlearn(found[place]) } }
			} footer: {
				Text("Dans le clavier, un appui long sur une suggestion propose aussi de l’oublier.").aroundRows()
			}
		}
		.pageFrame()
		.searchable(text: $search, prompt: "Chercher")
		.navigationTitle(kind.title)
	}
}

extension SettingsCatalog.Kept {
	fileprivate var title: String { self == .words ? "Mots appris" : "Adresses tapées" }
}

extension AppModel {
	/// What the keyboard knew when it last closed, without what the user asked to forget since; nil when it could not tell.
	func known(_ kind: SettingsCatalog.Kept) -> [String]? {
		guard let known else { return nil }
		let isForgotten = (kind == .words ? settings.forgotten : settings.forgottenAddresses).map { $0 >= known.date } ?? false
		let all = kind == .words ? known.known.words : known.known.addresses
		return isForgotten ? [] : all.filter { (settings.unlearned[$0] ?? .distantPast) < known.date }
	}

	/// Asks the keyboard to forget a word or an address when it opens.
	func unlearn(_ text: String) { settings.unlearned[text] = Date() }
}
