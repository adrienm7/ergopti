package keyboard;

/** The capitals nobody asked for, and those Android forgets: it only looks for a dot and a space. */
final class Capitals {

	/** Where the user wrote a small letter although the keyboard had raised it, or null. */
	private String refused;
	/** Where the keyboard last raised the next letter, or null. */
	private String raised;

	/** Another field: what was refused there says nothing here. */
	void forget() {
		refused = raised = null;
	}

	/**
	 * Whether the next letter is a capital.
	 *
	 * @param before The line before the cursor.
	 * @param android What the application answered.
	 * @param sentences Whether the field wants a capital at the start of a sentence.
	 * @param shortened What a dot shortens, in lower case and without its last dot (Predictor.shortened).
	 */
	boolean opens(String before, boolean android, boolean sentences, String[] shortened) {
		boolean up =
			!before.equals(refused) && (android ? !midway(before, shortened) : sentences && quoted(before, shortened));
		raised = up ? before : null;
		return up;
	}

	/** A letter was typed: a small one where the keyboard had raised it stays small there. */
	void typed(String letter, String before) {
		if (!before.equals(raised) || !Character.isLetter(letter.codePointAt(0))) return;
		refused = letter.equals(Hotstrings.lower(letter)) ? before : null;
		raised = null;
	}

	/** Whether the dot before is not the end of a sentence: « etc. », « p. ex. », or dots that leave it open. */
	static boolean midway(String before, String[] shortened) {
		String text = trimmed(before);
		if (text.endsWith("…") || text.endsWith("...")) return true;
		if (!text.endsWith(".")) return false;
		String body = Hotstrings.lower(text.substring(0, text.length() - 1));
		if (ends(body, Shared.Typing.TITLES)) return false;
		return ends(body, shortened);
	}

	/** Whether a text ends with one of these, as a word of its own. */
	private static boolean ends(String body, String[] words) {
		for (String s : words) {
			int at = body.length() - s.length();
			if (body.endsWith(s) && (at == 0 || !Character.isLetterOrDigit(body.codePointBefore(at)))) return true;
		}
		return false;
	}

	/** Whether a quote has just been opened at the start of a sentence, where Android does not know the French one. */
	private static boolean quoted(String before, String[] shortened) {
		String text = trimmed(before);
		if (!text.endsWith("«")) return false;
		String rest = text.substring(0, text.length() - 1),
			left = trimmed(rest);
		return (
			left.isEmpty() ||
			(left.length() < rest.length() && ".!?:".indexOf(left.charAt(left.length() - 1)) >= 0 && !midway(left, shortened))
		);
	}

	private static String trimmed(String s) {
		int n = s.length();
		while (
				n > 0 && (Character.isWhitespace(s.charAt(n - 1)) || s.charAt(n - 1) == '\u00a0' || s.charAt(n - 1) == '\u202f')
			)
			n--;
		return s.substring(0, n);
	}
}
