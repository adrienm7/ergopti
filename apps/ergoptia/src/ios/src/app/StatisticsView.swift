// apps/ergoptia/src/ios/src/app/StatisticsView.swift

import KeyboardCore
import SwiftUI

/// The way to what was typed each day. Only the keyboard counts it: it tells the app when iOS lets it, with full access.
struct StatisticsRow: View {
	@EnvironmentObject private var model: AppModel

	var body: some View {
		NavigationLink("Voir les statistiques") { StatisticsView() }.accessibilityIdentifier("statistics")
	}
}

private struct StatisticsView: View {
	@EnvironmentObject private var model: AppModel

	var body: some View {
		let now = Date()
		List {
			if let statistics = model.typed {
				ForEach(model.statisticsRules.periods, id: \.days) { period in
					Section {
						ForEach(model.statisticsRules.lines(statistics.sum(days: period.days, until: now)), id: \.name) { line in
							ValueRow(title: line.name, value: line.value)
						}
					} header: {
						Text(period.name).aroundRows()
					}
				}
				Section {
					ForEach(model.statisticsRules.lines(Statistics.Day()), id: \.name) { line in
						VStack(alignment: .leading) {
							Text(line.name)
							Text(line.how).foregroundStyle(Color.beside)
						}
					}
				} header: {
					Text("Comment c’est compté").aroundRows()
				} footer: {
					Text("Ces nombres restent sur cet appareil : jamais le texte, ni rien d’un mot de passe. iOS ne signale au clavier que les champs de mot de passe. Le comptage, activé à l’origine, se désactive dans « Statistiques de frappe ».").aroundRows()
				}
			} else {
				Section {
					Text("iOS ne laisse le clavier donner ces chiffres à l’application qu’avec l’accès complet.")
				}
			}
		}
		.pageFrame()
		.navigationTitle("Statistiques")
		.onAppear { model.readStatistics() }
	}
}

extension AppModel {
	/// What the keyboard had counted when it last closed, nothing once the user erased it; nil when it could not tell.
	var typed: Statistics? {
		guard let counted else { return nil }
		return (settings.forgottenStatistics.map { $0 >= counted.date } ?? false) ? Statistics() : counted.statistics
	}

	/// Reads them again: the keyboard may have closed since, for instance over the field that tries it.
	func readStatistics() {
		do { counted = try Store.sharedStatistics() } catch { problem = "Statistiques non lues : \(error.localizedDescription)" }
	}

	/// Erases what the keyboard gave the app now, and asks it to erase its own file when it opens.
	func forgetStatistics() {
		settings.forgottenStatistics = Date()
		do { try Store.forgetSharedStatistics() } catch { problem = "Statistiques non effacées : \(error.localizedDescription)" }
	}
}
