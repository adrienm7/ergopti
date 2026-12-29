// apps/ergoptia/src/ios/src/core/Cues.swift

/// What Enter does in a field, which the application says: nobody should send a message while asking for a new line.
/// iOS lets no keyboard write a new line where the application makes something else of it.
public enum EnterWork: String, CaseIterable, Sendable {
	case line = "Entrée"
	case search = "Rechercher"
	case send = "Envoyer"
	case open = "Ouvrir"
	case next = "Champ suivant"
	case done = "Terminer"
}

/// A language the keyboard has words of, in the order of Android, which gives each its color.
public struct Language: Equatable, Sendable {
	private static let all = [
		("fr", "Français"), ("en", "Anglais"), ("de", "Allemand"), ("es", "Espagnol"), ("it", "Italien"), ("pt", "Portugais"),
		("nl", "Néerlandais")
	]

	public let name: String
	/// Its hue, a share of the whole circle: as far from the others as can be.
	let hue: Double

	/// - Parameter code: That of its words, as « fr ».
	init(code: String) {
		guard let place = Language.all.firstIndex(where: { $0.0 == code }) else { preconditionFailure("no language \(code)") }
		(name, hue) = (Language.all[place].1, Double(place) / Double(Language.all.count))
	}
}
