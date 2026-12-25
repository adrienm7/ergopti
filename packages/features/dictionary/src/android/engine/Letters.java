// packages/features/dictionary/src/android/engine/Letters.java
package ergopti.dictionary;

import java.util.HashMap;
import java.util.Map;

/**
 * The letters a word may hold, with their capital and their unaccented form
 * (charset.txt, the source every driver reads).
 */
public final class Letters {
	/** How a word is written: all lower case, a capital first, or all capitals. */
	public enum Shape { LOWER, TITLE, UPPER, MIXED }

	public static final char APOSTROPHE = '’';

	private final Map<Character, Character> upper = new HashMap<Character, Character>();
	private final Map<Character, Character> lower = new HashMap<Character, Character>();
	private final Map<Character, String> base = new HashMap<Character, String>();
	private final String all;

	/** @param text The content of charset.txt. */
	public Letters(String text) {
		StringBuilder letters = new StringBuilder();
		for (String line : text.split("\n")) {
			if (line.isEmpty() || line.startsWith("#")) continue;
			String[] fields = line.split(" ");
			if (fields.length != 3 || fields[0].length() != 1 || fields[1].length() != 1) {
				throw new IllegalArgumentException("charset.txt: malformed line « " + line + " »");
			}
			char small = fields[0].charAt(0);
			char capital = fields[1].charAt(0);
			upper.put(small, capital);
			lower.put(capital, small);
			base.put(small, fields[2]);
			letters.append(small);
		}
		all = letters.toString();
	}

	/** Every lower-case letter. */
	public String all() {
		return all;
	}

	/** The word in lower case, or null when it holds something else than letters and apostrophes. */
	public String toLower(String word) {
		StringBuilder out = new StringBuilder(word.length());
		for (int i = 0; i < word.length(); i++) {
			char c = word.charAt(i);
			if (c == '\'' || c == APOSTROPHE) out.append(APOSTROPHE);
			else if (base.containsKey(c)) out.append(c);
			else if (lower.containsKey(c)) out.append(lower.get(c).charValue());
			else return null;
		}
		return out.toString();
	}

	/** A lower-case word without its accents and apostrophes. */
	public String fold(String word) {
		StringBuilder out = new StringBuilder(word.length());
		for (int i = 0; i < word.length(); i++) {
			String plain = base.get(word.charAt(i));
			if (plain != null) out.append(plain);
		}
		return out.toString();
	}

	/** Whether two lower-case letters differ by their accent only. */
	public boolean sameBase(char a, char b) {
		String plain = base.get(a);
		return plain != null && plain.equals(base.get(b));
	}

	/** Whether a lower-case letter carries an accent. */
	public boolean isAccented(char letter) {
		String plain = base.get(letter);
		return plain != null && !(plain.length() == 1 && plain.charAt(0) == letter);
	}

	/** How a word is written. A single capital is a first capital. */
	public Shape shape(String word) {
		int capitals = 0;
		int letters = 0;
		for (int i = 0; i < word.length(); i++) {
			char c = word.charAt(i);
			if (lower.containsKey(c)) capitals++;
			if (lower.containsKey(c) || base.containsKey(c)) letters++;
		}
		if (capitals == 0) return Shape.LOWER;
		if (capitals == 1 && lower.containsKey(word.charAt(0))) return Shape.TITLE;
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
		Character found = upper.get(c);
		return found == null ? c : found;
	}
}
