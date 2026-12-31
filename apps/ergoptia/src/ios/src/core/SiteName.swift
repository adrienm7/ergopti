// apps/ergoptia/src/ios/src/core/SiteName.swift

import Foundation

/// What stands between two spaces and is no word: the name of a site or of a file, a path, a user, a subject (Token.java).
/// Nothing in it is corrected, and no hotstring opens there.
enum SiteName {
	private static let leads = Set("#@/".unicodeScalars)
	private static let inside = Set("\\_".unicodeScalars)

	/// Whether this is such a name, as far as it is typed.
	static func has(_ token: String) -> Bool {
		let signs = Array(token.unicodeScalars)
		if signs.count > 1, leads.contains(signs[0]) { return true }
		return signs.indices.dropFirst().contains { i in
			if inside.contains(signs[i]) || (signs[i] == "/" && signs[i - 1] == "/") { return true }
			return signs[i] == "." && i + 1 < signs.count && signs[i + 1].isLetterOrDigit && signs[i - 1].isLetterOrDigit
		}
	}

	/// Whether a text ends with a number in groups, as a phone number: two spaces after it are no period.
	static func endsInNumber(_ text: String) -> Bool {
		text.range(of: "[0-9][ \\u00a0\\u202f.-][0-9]{2,4}$", options: .regularExpression) != nil
	}

	/// Whether the sign that has just ended a word was a part of a name after all: a letter follows it at once, as in
	/// « monsite.fr », « rapport.pdf » or « prenom.nom@ ».
	static func goesOn(after sign: Unicode.Scalar, _ key: Unicode.Scalar) -> Bool {
		switch sign {
		case ".", "?": return key.isLetterOrDigit
		case ":": return key == "/"
		default: return false
		}
	}
}
