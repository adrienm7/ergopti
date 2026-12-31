package ergopti.search;

import java.text.Normalizer;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/** Cuts a text into the words a search compares, as text.js does: the same cases hold both. */
public final class SearchText {

	private static final String LIGATURES = "œæßøłđıς";
	private static final String[] LETTERS = { "oe", "ae", "ss", "o", "l", "d", "i", "σ" };
	/** The signs of punctuation that people search for. */
	private static final String SIGNS = "@#%&*/";

	/** A word without case nor accents, and its place in the text. */
	static final class Token {

		final String text;
		final int start, end;

		Token(String text, int start, int end) {
			this.text = text;
			this.start = start;
			this.end = end;
		}
	}

	private SearchText() {}

	/** An accent of Latin, Greek or Cyrillic, a point of Hebrew, a vowel of Arabic, or the emoji selector. */
	private static boolean isMark(char c) {
		return (
			(c >= 0x300 && c <= 0x36f) ||
			(c >= 0x591 && c <= 0x5c7) ||
			(c >= 0x64b && c <= 0x65f) ||
			c == 0x670 ||
			c == 0xfe0f
		);
	}

	/** Kana and Han: no space stands between two words. */
	private static boolean isUnspaced(char c) {
		return (
			(c >= 0x3040 && c <= 0x30ff) ||
			(c >= 0x3400 && c <= 0x4dbf) ||
			(c >= 0x4e00 && c <= 0x9fff) ||
			(c >= 0xf900 && c <= 0xfaff)
		);
	}

	/** A text without case, accents nor ligatures. */
	public static String fold(String text) {
		String apart = Normalizer.normalize(text.toLowerCase(Locale.ROOT), Normalizer.Form.NFD);
		StringBuilder bare = new StringBuilder(apart.length());
		for (int i = 0; i < apart.length(); i++) if (!isMark(apart.charAt(i))) bare.append(apart.charAt(i));
		String joined = Normalizer.normalize(bare, Normalizer.Form.NFC);
		StringBuilder out = new StringBuilder(joined.length());
		for (int i = 0; i < joined.length(); i++) {
			int at = LIGATURES.indexOf(joined.charAt(i));
			if (at >= 0) out.append(LETTERS[at]);
			else out.append(joined.charAt(i));
		}
		return out.toString();
	}

	/** Whether a character belongs to a word: a letter, a digit or a mark. */
	private static boolean isWord(int c) {
		switch (Character.getType(c)) {
			case Character.UPPERCASE_LETTER:
			case Character.LOWERCASE_LETTER:
			case Character.TITLECASE_LETTER:
			case Character.MODIFIER_LETTER:
			case Character.OTHER_LETTER:
			case Character.DECIMAL_DIGIT_NUMBER:
			case Character.LETTER_NUMBER:
			case Character.OTHER_NUMBER:
			case Character.NON_SPACING_MARK:
			case Character.COMBINING_SPACING_MARK:
			case Character.ENCLOSING_MARK:
				return true;
			default:
				return false;
		}
	}

	private static boolean isSign(int c) {
		switch (Character.getType(c)) {
			case Character.MATH_SYMBOL:
			case Character.CURRENCY_SYMBOL:
			case Character.MODIFIER_SYMBOL:
			case Character.OTHER_SYMBOL:
				return true;
			default:
				return SIGNS.indexOf(c) >= 0;
		}
	}

	static List<Token> split(String text) {
		List<Token> words = new ArrayList<Token>();
		int at = 0;
		while (at < text.length()) {
			int c = text.codePointAt(at), next = at + Character.charCount(c);
			if (isWord(c)) {
				while (next < text.length() && isWord(text.codePointAt(next))) next += Character.charCount(text.codePointAt(next));
				addRun(words, text, at, next);
			} else if (isSign(c)) add(words, text, at, next);
			at = next;
		}
		return words;
	}

	private static void add(List<Token> words, String text, int start, int end) {
		String folded = fold(text.substring(start, end));
		if (!folded.isEmpty()) words.add(new Token(folded, start, end));
	}

	/** A run of letters: its parts without spaces are cut into pairs of characters. */
	private static void addRun(List<Token> words, String text, int start, int end) {
		int from = start;
		while (from < end) {
			boolean unspaced = isUnspaced(text.charAt(from));
			int to = from + 1;
			while (to < end && isUnspaced(text.charAt(to)) == unspaced) to++;
			if (!unspaced) add(words, text, from, to);
			else if (to == from + 1) words.add(new Token(text.substring(from, to), from, to));
			else for (int i = from; i + 1 < to; i++) words.add(new Token(text.substring(i, i + 2), i, i + 2));
			from = to;
		}
	}

	/** A word without its ending; a double letter left at the end becomes one. */
	static String stem(String word, Language language) {
		for (String ending : language.endings) {
			int left = word.length() - ending.length();
			if (left < language.root || !word.endsWith(ending)) continue;
			boolean doubled = left > 1 && word.charAt(left - 1) == word.charAt(left - 2);
			return word.substring(0, doubled ? left - 1 : left);
		}
		return word;
	}

	/** What a word sounds like, each double letter made one. */
	static String sound(String word, Language language) {
		String heard = word;
		for (int i = 0; i < language.sounds.length; i += 2) heard = heard.replace(language.sounds[i], language.sounds[i + 1]);
		StringBuilder out = new StringBuilder(heard.length());
		for (int i = 0; i < heard.length(); i++)
			if (i == 0 || heard.charAt(i) != heard.charAt(i - 1)) out.append(heard.charAt(i));
		return out.toString();
	}
}
