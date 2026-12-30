// packages/features/dictionary/src/android/engine/LearnedHost.java
package ergopti.dictionary;

import java.text.Normalizer;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;
import java.util.Map;

/**
 * What LearnedCore, generated from learned.lua, takes from the language. Each
 * function answers as the one of the same name in learned_host.lua. A letter
 * that charset.txt does not list (Greek, Cyrillic) follows Java here: a phone
 * learns the words of every alphabet.
 */
final class LearnedHost {
	private static final int MOST_DIGITS = 9;

	private static final Comparator<LearnedCore.Entry> BEST_FIRST = new Comparator<LearnedCore.Entry>() {
		@Override
		public int compare(LearnedCore.Entry a, LearnedCore.Entry b) {
			if (a.times != b.times) return b.times - a.times;
			if (a.day != b.day) return b.day - a.day;
			int byWord = a.word.compareTo(b.word);
			return byWord != 0 ? byWord : a.before.compareTo(b.before);
		}
	};

	private LearnedHost() {}

	// ======= Texts =======

	static int length(String text) {
		return text.length();
	}

	static String first(String text, int count) {
		return text.substring(0, Math.min(count, text.length()));
	}

	static String rest(String text, int count) {
		return text.substring(Math.min(count, text.length()));
	}

	static String lower(Letters letters, String text) {
		// Asked for each learned word at each letter: a text already in small letters is given back as it is.
		int same = 0;
		while (same < text.length() && small(letters, text.charAt(same)) == text.charAt(same)) same++;
		if (same == text.length()) return text;
		StringBuilder out = new StringBuilder(text.length()).append(text, 0, same);
		for (int i = same; i < text.length(); i++) out.append(small(letters, text.charAt(i)));
		return out.toString();
	}

	/** Letters.toLower() writes a straight apostrophe as a curly one; here only fold() does. */
	private static char small(Letters letters, char letter) {
		char small = letters.small(letter);
		return small == 0 ? Character.toLowerCase(letter) : small;
	}

	static String upper(Letters letters, String text) {
		StringBuilder out = new StringBuilder(letters.write(text, Letters.Shape.UPPER));
		for (int i = 0; i < out.length(); i++) {
			if (letters.small(text.charAt(i)) == 0) out.setCharAt(i, Character.toUpperCase(out.charAt(i)));
		}
		return out.toString();
	}

	private static String smaller(String letter) {
		return String.valueOf(Character.toLowerCase(letter.charAt(0)));
	}

	/** A letter charset.txt does not list, small and without its accent. */
	private static char bare(String letter) {
		return Normalizer.normalize(smaller(letter), Normalizer.Form.NFD).charAt(0);
	}

	static String fold(Letters letters, String text) {
		StringBuilder out = new StringBuilder(text.length());
		for (int i = 0; i < text.length(); i++) {
			String letter = text.substring(i, i + 1);
			String small = letters.toLower(letter);
			if (small == null) {
				out.append(bare(letter));
				continue;
			}
			String plain = letters.fold(small);
			// Letters has no plain form for an apostrophe.
			out.append(plain.isEmpty() ? small : plain);
		}
		return out.toString();
	}

	static boolean starts(String text, String start) {
		return text.startsWith(start);
	}

	static int find(String text, String piece) {
		return text.indexOf(piece) + 1;
	}

	static boolean hasAny(String text, String chars) {
		for (int i = 0; i < chars.length(); i++) if (text.indexOf(chars.charAt(i)) >= 0) return true;
		return false;
	}

	static String trimEnd(String text, String chars) {
		int end = text.length();
		while (end > 0 && chars.indexOf(text.charAt(end - 1)) >= 0) end--;
		return text.substring(0, end);
	}

	static String plainText(String text) {
		String plain = text.startsWith("\uFEFF") ? text.substring(1) : text;
		return plain
			.replace("\r", "")
			.replaceAll("[\\x00-\\x08\\x0B-\\x1F\\x7F\\xA0\\u2000-\\u200F\\u2028\\u2029\\u202F]", " ");
	}

	static List<String> split(String text, String separator) {
		List<String> parts = new ArrayList<String>();
		int from = 0;
		for (int at = text.indexOf(separator); at >= 0; at = text.indexOf(separator, from)) {
			parts.add(text.substring(from, at));
			from = at + separator.length();
		}
		parts.add(text.substring(from));
		return parts;
	}

	static String join(List<String> parts, String separator) {
		StringBuilder out = new StringBuilder();
		for (int i = 0; i < parts.size(); i++) out.append(i == 0 ? "" : separator).append(parts.get(i));
		return out.toString();
	}

	static String toText(int number) {
		return Integer.toString(number);
	}

	static int divide(int number, int by) {
		return number / by;
	}

	static int toNumber(String text) {
		if (text.isEmpty() || text.length() > MOST_DIGITS) return -1;
		for (int i = 0; i < text.length(); i++) if (text.charAt(i) < '0' || text.charAt(i) > '9') return -1;
		return Integer.parseInt(text);
	}

	// ======= Lists, counted from 1 =======

	static <T> T item(List<T> list, int at) {
		return list.get(at - 1);
	}

	static <T> void add(List<T> list, T item) {
		list.add(item);
	}

	static void addNew(List<String> list, String text) {
		if (!list.contains(text)) list.add(text);
	}

	static <T> void insert(List<T> list, int at, T item) {
		list.add(at - 1, item);
	}

	static <T> void removeAt(List<T> list, int at) {
		list.remove(at - 1);
	}

	static <T> List<T> values(Map<String, T> map) {
		return new ArrayList<T>(map.values());
	}

	static void sort(List<LearnedCore.Entry> entries) {
		Collections.sort(entries, BEST_FIRST);
	}
}
