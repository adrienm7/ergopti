// apps/ergoptia/src/ios/src/app/LayoutsView.swift

import KeyboardCore
import SwiftUI

/// Every layout of the library, to search by name or by language.
struct LayoutsView: View {
	@EnvironmentObject private var model: AppModel
	@State private var search = ""

	private var found: [Store.LayoutItem] {
		let sorted = model.layouts.sorted {
			let (a, b) = (rank($0), rank($1))
			return a != b ? a < b : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
		}
		return search.isEmpty
			? sorted
			: sorted.filter { $0.name.localizedStandardContains(search) || name(ofLanguage: $0.language).localizedStandardContains(search) }
	}

	/// « Français » for « fr »; a code iOS does not know stays as it is.
	private func name(ofLanguage code: String) -> String {
		let name = Locale.current.localizedString(forIdentifier: code) ?? code
		return name.prefix(1).localizedUppercase + name.dropFirst()
	}

	/// The one in use, then those of the language of the phone, then the others.
	private func rank(_ item: Store.LayoutItem) -> Int {
		if item.id == model.settings.layout { return 0 }
		return item.language == Locale.current.language.languageCode?.identifier ? 1 : 2
	}

	var body: some View {
		List(found) { item in
			Button {
				model.settings.layout = item.id
			} label: {
				HStack {
					VStack(alignment: .leading) {
						Text(item.name).foregroundStyle(Color.primary)
						Text([name(ofLanguage: item.language), item.source].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption)
							.foregroundStyle(Color.beside)
					}
					Spacer()
					if item.id == model.settings.layout { Image(systemName: "checkmark").accessibilityLabel("Utilisée") }
				}
			}
			.accessibilityIdentifier("layout-\(item.id)")
		}
		.pageFrame()
		.searchable(
			text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Chercher parmi \(model.layouts.count) dispositions"
		)
		.navigationTitle("Disposition")
	}
}
