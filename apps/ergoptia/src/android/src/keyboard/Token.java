package keyboard;

/**
 * What stands between two spaces and is no word: the name of a site or of a file, a path, a user, a subject. Nothing in it
 * is corrected and no hotstring opens there.
 */
final class Token {

	private Token() {}

	/** Whether this is such a name, as far as it is typed. */
	static boolean named(String token) {
		if (token.length() > 1 && (token.charAt(0) == '#' || token.charAt(0) == '@' || token.charAt(0) == '/')) return true;
		for (int i = 1; i < token.length(); i++) {
			char c = token.charAt(i);
			if (c == '\\' || c == '_' || (c == '/' && token.charAt(i - 1) == '/')) return true;
			if (
				c == '.' &&
				i + 1 < token.length() &&
				reopens(token.substring(i + 1, i + 2)) &&
				Character.isLetterOrDigit(token.charAt(i - 1))
			) return true;
		}
		return false;
	}

	/**
	 * Whether the sign that has just ended a word was a part of a name after all: a letter follows it at once, as in
	 * « monsite.fr », « rapport.pdf » or « prenom.nom@ ».
	 */
	static boolean goesOn(String sign, String key) {
		return (
			(sign.equals(".") && reopens(key)) || (sign.equals(":") && key.equals("/")) || (sign.equals("?") && reopens(key))
		);
	}

	private static boolean reopens(String key) {
		return !key.isEmpty() && Character.isLetterOrDigit(key.codePointAt(0));
	}
}
