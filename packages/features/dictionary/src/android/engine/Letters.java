// packages/features/dictionary/src/android/engine/Letters.java
package ergopti.dictionary;

import java.util.Arrays;

/**
 * The letters a word may hold, with their capital and their unaccented form
 * (charset.txt, the source every driver reads).
 */
public final class Letters {
	/** How a word is written: all lower case, a capital first, or all capitals. */
	public enum Shape { LOWER, TITLE, UPPER, MIXED }

	public static final char APOSTROPHE = '’';

	/** By letter: its capital, its small letter and its unaccented form; nothing for what is no letter. */
	private final char[] upper;
	private final char[] lower;
	private final String[] base;
	private final int[] index;
	private final String all;

	/** @param text The content of charset.txt. */
	public Letters(String text) {
		StringBuilder letters = new StringBuilder();
		int last = APOSTROPHE;
		for (int i = 0; i < text.length(); i++) last = Math.max(last, text.charAt(i));
		upper = new char[last + 1];
		lower = new char[last + 1];
		base = new String[last + 1];
		index = new int[last + 1];
		Arrays.fill(index, -1);
		for (String line : text.split("\n")) {
			if (line.isEmpty() || line.startsWith("#")) continue;
			String[] fields = line.split(" ");
			if (fields.length != 3 || fields[0].length() != 1 || fields[1].length() != 1) {
				throw new IllegalArgumentException("charset.txt: malformed line « " + line + " »");
			}
			char small = fields[0].charAt(0);
			char capital = fields[1].charAt(0);
			upper[small] = capital;
			lower[capital] = small;
			base[small] = fields[2];
			index[small] = letters.length();
			letters.append(small);
		}
		all = letters.toString();
	}

	/** Every lower-case letter. */
	public String all() {
		return all;
	}

	/** The place of a lower-case letter in all(), or -1. */
	int indexOf(char letter) {
		return letter < index.length ? index[letter] : -1;
	}

	private String baseOf(char c) {
		return c < base.length ? base[c] : null;
	}

	/** The small letter of one letter, or 0 for what is no letter here; a straight apostrophe stays one. */
	char small(char c) {
		return c == '\'' || c == APOSTROPHE || baseOf(c) != null ? c : isCapital(c) ? lower[c] : 0;
	}

	/** Whether this is a capital with a small letter of its own. */
	private boolean isCapital(char c) {
		return c < lower.length && lower[c] != 0;
	}

	/** The word in lower case, or null when it holds something else than letters and apostrophes. */
	public String toLower(String word) {
		StringBuilder out = null;
		for (int i = 0; i < word.length(); i++) {
			char c = word.charAt(i);
			char small = c == '\'' || c == APOSTROPHE ? APOSTROPHE : baseOf(c) != null ? c : isCapital(c) ? lower[c] : 0;
			if (small == 0) return null;
			if (out == null && small != c) out = new StringBuilder(word.length()).append(word, 0, i);
			if (out != null) out.append(small);
		}
		return out == null ? word : out.toString();
	}

	/** A lower-case word without its accents and apostrophes. */
	public String fold(String word) {
		StringBuilder out = null;
		for (int i = 0; i < word.length(); i++) {
			String plain = baseOf(word.charAt(i));
			boolean same = plain != null && plain.length() == 1 && plain.charAt(0) == word.charAt(i);
			if (out == null && !same) out = new StringBuilder(word.length() + 1).append(word, 0, i);
			if (out != null && plain != null) out.append(plain);
		}
		return out == null ? word : out.toString();
	}

	/** Whether two lower-case letters differ by their accent only. */
	public boolean sameBase(char a, char b) {
		String plain = baseOf(a);
		return plain != null && plain.equals(baseOf(b));
	}

	/** An accent typed on purpose is kept; one left out is forgiven. */
	public boolean keepsAccents(String typed, String word) {
		for (int i = 0; i < typed.length() && i < word.length(); i++) {
			char asked = typed.charAt(i);
			char given = word.charAt(i);
			if (asked == given) continue;
			if (isAccented(asked)) return false;
			if (!sameBase(asked, given)) return true;
		}
		return true;
	}

	/** Whether a lower-case letter carries an accent. */
	public boolean isAccented(char letter) {
		String plain = baseOf(letter);
		return plain != null && !(plain.length() == 1 && plain.charAt(0) == letter);
	}

	/** Whether a lower-case word holds an accented letter. */
	boolean hasAccent(String word) {
		for (int i = 0; i < word.length(); i++) if (isAccented(word.charAt(i))) return true;
		return false;
	}

	/** How a word is written. A single capital is a first capital. */
	public Shape shape(String word) {
		int capitals = 0;
		int letters = 0;
		for (int i = 0; i < word.length(); i++) {
			char c = word.charAt(i);
			if (isCapital(c)) capitals++;
			if (isCapital(c) || baseOf(c) != null) letters++;
		}
		if (capitals == 0) return Shape.LOWER;
		if (capitals == 1 && isCapital(word.charAt(0))) return Shape.TITLE;
		return capitals == letters ? Shape.UPPER : Shape.MIXED;
	}

	/** Writes a word the way another was typed; a word that has its own capitals keeps them. */
	public String write(String word, Shape shape) {
		if (shape == Shape.UPPER) {
			StringBuilder out = new StringBuilder(word.length());
			for (int i = 0; i < word.length(); i++) out.append(capital(word.charAt(i)));
			return out.toString();
		}
		if (shape != Shape.TITLE || word.isEmpty()) return word;
		return capital(word.charAt(0)) + word.substring(1);
	}

	private char capital(char c) {
		return c < upper.length && upper[c] != 0 ? upper[c] : c;
	}
}
