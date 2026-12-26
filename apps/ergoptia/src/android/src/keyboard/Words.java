package keyboard;

import java.text.Normalizer;
import java.util.Locale;

/** What every search and comparison of words here shares. */
final class Words {

	private Words() {}

	/**
	 * What to select next around a selection: the word at the cursor, else its sentence, else everything. A step that
	 * would change nothing leaves room for the next one.
	 */
	static int[] grow(String text, int start, int end) {
		int a = start,
			b = end;
		while (a > 0 && inside(text, a - 1)) a--;
		while (b < text.length() && inside(text, b)) b++;
		if (b > a && (a < start || b > end)) return new int[] { a, b };
		while (a > 0 && !ends(text, a - 1)) a--;
		while (a < start && Character.isWhitespace(text.charAt(a))) a++;
		// The sign that ends the sentence belongs to it, the new line does not.
		boolean whole = end > start && ends(text, end - 1);
		while (!whole && b < text.length() && !ends(text, b)) b++;
		if (!whole && b < text.length() && text.charAt(b) != '\n') b++;
		if (a < start || b > end) return new int[] { a, b };
		return new int[] { 0, text.length() };
	}

	private static boolean inside(String text, int i) {
		char c = text.charAt(i);
		return Character.isLetterOrDigit(c) || Character.isSurrogate(c) || c == '-' || c == '_';
	}

	/** Whether a sentence ends at this character: a stop followed by a space, or a new line. */
	private static boolean ends(String text, int i) {
		char c = text.charAt(i);
		return (
			c == '\n' || (".!?…".indexOf(c) >= 0 && (i + 1 == text.length() || Character.isWhitespace(text.charAt(i + 1))))
		);
	}

	/** A text in small letters without its accents. */
	static String fold(String s) {
		boolean plain = true;
		for (int i = 0; i < s.length(); i++) plain &= s.charAt(i) < 128;
		String l = s.toLowerCase(Locale.ROOT);
		return plain
			? l
			: Normalizer.normalize(l, Normalizer.Form.NFD).replaceAll("\\p{M}", "").replace("œ", "oe").replace("æ", "ae");
	}
}
