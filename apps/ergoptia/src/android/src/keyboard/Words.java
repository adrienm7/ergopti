package keyboard;

import android.icu.lang.UCharacter;
import android.icu.util.ULocale;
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

	/** Where the letter or digit that ends at `end` begins, with the accents and vowels written after it; `end` for none. */
	static int letterBefore(String text, int end) {
		int i = end;
		while (i > 0 && mark(text.codePointBefore(i))) i -= Character.charCount(text.codePointBefore(i));
		if (i == 0 || !Character.isLetterOrDigit(text.codePointBefore(i))) return end;
		return i - Character.charCount(text.codePointBefore(i));
	}

	/** Where the letter or digit that begins at `start` ends, with the accents and vowels written after it; `start` for none. */
	static int letterAfter(String text, int start) {
		if (start == text.length() || !Character.isLetterOrDigit(text.codePointAt(start))) return start;
		int i = start + Character.charCount(text.codePointAt(start));
		while (i < text.length() && mark(text.codePointAt(i))) i += Character.charCount(text.codePointAt(i));
		return i;
	}

	/** Where the sign that begins at `start` ends, with all the pieces of an emoji: joined ones, skin tones, both letters of a flag. */
	static int signAfter(String text, int start) {
		if (start == text.length()) return start;
		int c = text.codePointAt(start),
			i = start + Character.charCount(c);
		if (flag(c) && i < text.length() && flag(text.codePointAt(i))) return i + 2;
		while (i < text.length()) {
			c = text.codePointAt(i);
			boolean joined = text.charAt(i - 1) == JOINER;
			if (!joined && c != JOINER && !mark(c) && (c < FIRST_TONE || c > FIRST_TONE + 4)) break;
			i += Character.charCount(c);
		}
		return i;
	}

	private static boolean flag(int c) {
		return c >= 0x1f1e6 && c <= 0x1f1ff;
	}

	/** What ties several emojis into one, and the first of the five skin tones. */
	private static final char JOINER = '\u200d';
	private static final int FIRST_TONE = 0x1f3fb;

	/** Whether this sign is written on the letter before it. */
	private static boolean mark(int c) {
		int t = Character.getType(c);
		return t == Character.NON_SPACING_MARK || t == Character.COMBINING_SPACING_MARK || t == Character.ENCLOSING_MARK;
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

	// ----- Casing -----

	/** Capitals with the complete rules of Unicode: « straße » gives « STRASSE ». */
	static String capitals(String s) {
		return UCharacter.toUpperCase(ULocale.ROOT, s);
	}

	/** Small letters with the complete rules of Unicode: the sigma that ends a word is « ς ». */
	static String small(String s) {
		return UCharacter.toLowerCase(ULocale.ROOT, s);
	}

	/**
	 * A capital to each word, small letters after it. A word begins the text and follows a space or a dash; the signs before
	 * it leave it its capital, and an apostrophe inside it begins no other: « d’abord » has one capital, « jean-pierre » two.
	 */
	static String titled(String s) {
		String small = small(s);
		StringBuilder b = new StringBuilder();
		boolean waits = true;
		for (int i = 0, n; i < small.length(); i += n) {
			int c = small.codePointAt(i);
			n = Character.charCount(c);
			String x = small.substring(i, i + n);
			boolean opens = UCharacter.isUWhiteSpace(c) || Character.getType(c) == Character.DASH_PUNCTUATION,
				capital = waits && !opens && !sign(c);
			b.append(capital ? UCharacter.toTitleCase(ULocale.ROOT, x, null) : x);
			waits = opens || (waits && !capital);
		}
		return b.toString();
	}

	private static boolean sign(int c) {
		switch (Character.getType(c)) {
			case Character.CONNECTOR_PUNCTUATION:
			case Character.START_PUNCTUATION:
			case Character.END_PUNCTUATION:
			case Character.INITIAL_QUOTE_PUNCTUATION:
			case Character.FINAL_QUOTE_PUNCTUATION:
			case Character.OTHER_PUNCTUATION:
				return true;
			default:
				return false;
		}
	}

	/** The next case of a text: small letters, then a capital to each word, then capitals alone, and small again. */
	static String recased(String s) {
		String title = titled(s);
		if (s.equals(small(s))) return title;
		return s.equals(title) && !title.equals(capitals(s)) ? capitals(s) : small(s);
	}

	/** Where a place of a text is once its case is the next one, which may be longer: « ß » gives « SS ». */
	static int recased(String s, int at) {
		String next = recased(s),
			head = s.substring(0, at);
		return (next.equals(titled(s)) ? titled(head) : next.equals(capitals(s)) ? capitals(head) : small(head)).length();
	}

	/** A text in small letters without its accents. */
	static String fold(String s) {
		boolean plain = true;
		for (int i = 0; i < s.length(); i++) plain &= s.charAt(i) < 128;
		String l = s.toLowerCase(Locale.ROOT);
		return plain ? l : unmarked(Normalizer.normalize(l, Normalizer.Form.NFD)).replace("œ", "oe").replace("æ", "ae");
	}

	/** A text without the marks that stand on its letters. */
	private static String unmarked(String s) {
		StringBuilder b = new StringBuilder(s.length());
		for (int i = 0, c; i < s.length(); i += Character.charCount(c)) {
			c = s.codePointAt(i);
			int kind = Character.getType(c);
			if (
				kind != Character.NON_SPACING_MARK &&
				kind != Character.COMBINING_SPACING_MARK &&
				kind != Character.ENCLOSING_MARK
			) b.appendCodePoint(c);
		}
		return b.toString();
	}
}
