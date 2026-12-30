package keyboard;

/**
 * The space written by itself after a hotstring of the magic key and after a suggestion: when it is, and what the next key
 * does with it. The text alone decides. The rule is the same on every system, which replays automatic_space_vectors.json.
 */
final class Apart {

	/** What opens, joins or leads an address: the word goes on. No-break spaces are spaces that are there. */
	private static final String GOES_ON = "([{«“‘¿¡'’-\u2010\u2011/\\@#_=\u00a0\u202f",
		/** The signs that stick to the word before them. */
		STICKS = ".,…)]}”’'-\u2010\u2011/",
		NO_BREAK = "\u00a0\u202f";

	/** The signs before which Canada leaves a space, then those before which French does: « Oui! », but « Oui : ». */
	static final String CANADIAN = String.join("", Shared.Typing.TIED_SIGNS),
		FRENCH = CANADIAN + String.join("", Shared.Typing.NARROW_SIGNS);

	private Apart() {}

	/**
	 * @param before The line up to the cursor, with what was just written.
	 * @param after What follows the cursor.
	 */
	static boolean wanted(String before, String after) {
		if (before.isEmpty()) return false;
		char last = before.charAt(before.length() - 1);
		if (Character.isWhitespace(last) || GOES_ON.indexOf(last) >= 0) return false;
		if (after.isEmpty() || after.charAt(0) == '\n') return true;
		char next = after.charAt(0);
		return !Character.isWhitespace(next) && (STICKS + FRENCH + NO_BREAK).indexOf(next) < 0;
	}

	/** The signs that are the eyes of a face, and those that end it. */
	private static final String EYES = ":;",
		FACES = ")(-DP";

	/** What to remember once `key` has taken the place of our space: the line it will make, or null. */
	static String faced(String before, String key) {
		return EYES.contains(key) ? before + key : null;
	}

	/** Whether this key makes a face of the sign that took our space. */
	static boolean faces(String faced, String before, String key) {
		return before.equals(faced) && FACES.contains(key);
	}

	/**
	 * Whether the key typed right after our space takes its place.
	 *
	 * @param apart The signs that the language of the text parts from the word: Predictor.apartIn.
	 */
	static boolean takes(String key, String before, String apart) {
		if (key.length() != 1) return false;
		char c = key.charAt(0);
		if (c == '"') return before.replace("\"", "").length() % 2 != before.length() % 2;
		return STICKS.indexOf(c) >= 0 || NO_BREAK.indexOf(c) >= 0 || (FRENCH.indexOf(c) >= 0 && apart.indexOf(c) < 0);
	}
}
