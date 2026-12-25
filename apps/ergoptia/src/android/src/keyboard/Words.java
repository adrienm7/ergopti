package keyboard;

import java.text.Normalizer;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** The frequent words of a language: ends the word being typed, and gives its accents back. */
final class Words {

	private static final class Word {

		String fold, text;
		int rank;
	}

	/** What may follow a beginning: for each letter, how likely it is among the frequent words, from 0 to 1. */
	Map<Character, Float> next(String typed) {
		Map<Character, Float> r = new HashMap<Character, Float>();
		String f = fold(typed);
		Word key = new Word();
		key.fold = f;
		int i = Collections.binarySearch(all, key, ORDER);
		if (i < 0) i = -i - 1;
		while (i > 0 && all.get(i - 1).fold.equals(f)) i--;
		float sum = 0;
		for (; i < all.size() && all.get(i).fold.startsWith(f); i++) {
			Word w = all.get(i);
			if (w.fold.length() == f.length()) continue;
			char c = w.fold.charAt(f.length());
			float much = 1f / (w.rank + RANK),
				had = r.containsKey(c) ? r.get(c) : 0;
			r.put(c, had + much);
			sum += much;
		}
		for (Map.Entry<Character, Float> e : r.entrySet()) e.setValue(e.getValue() / sum);
		return r;
	}

	/** Word frequencies fall as one over the rank (Zipf); this keeps the very first words from weighing alone. */
	private static final int RANK = 10;
	private final List<Word> all = new ArrayList<Word>();

	static String fold(String s) {
		boolean plain = true;
		for (int i = 0; i < s.length(); i++) plain &= s.charAt(i) < 128;
		String l = s.toLowerCase(java.util.Locale.ROOT);
		return plain
			? l
			: Normalizer.normalize(l, Normalizer.Form.NFD).replaceAll("\\p{M}", "").replace("œ", "oe").replace("æ", "ae");
	}

	/** One line per frequency, the most frequent first: the frequency, a tab, then words separated by spaces. */
	Words(String language, String text) {
		int rank = 0;
		for (String line : text.split("\n"))
			for (String w : line.substring(line.indexOf('\t') + 1).split(" ")) {
				Word x = new Word();
				x.text = Corrector.spelled(w, language.equals("fr"));
				x.fold = fold(w);
				x.rank = rank++;
				all.add(x);
			}
		Collections.sort(all, ORDER);
	}

	private static final Comparator<Word> ORDER = new Comparator<Word>() {
		public int compare(Word a, Word b) {
			return a.fold.compareTo(b.fold);
		}
	};

	/** The part of `typed` a word is looked up for: after the last apostrophe or hyphen. */
	static String tail(String typed) {
		int i = typed.length();
		while (i > 0 && Character.isLetter(typed.charAt(i - 1))) i--;
		return typed.substring(i);
	}

	/** Whether this is a word of the list, accents counted. */
	boolean has(String typed) {
		Word key = new Word();
		key.fold = fold(typed);
		int i = Collections.binarySearch(all, key, ORDER);
		if (i < 0) return false;
		while (i > 0 && all.get(i - 1).fold.equals(key.fold)) i--;
		String l = typed.toLowerCase(java.util.Locale.ROOT);
		for (; i < all.size() && all.get(i).fold.equals(key.fold); i++) if (all.get(i).text.equals(l)) return true;
		return false;
	}

	/** Up to `max` words beginning with `typed`, accents aside, the most frequent first, in its casing. */
	List<String> suggest(String typed, int max) {
		List<String> r = new ArrayList<String>();
		if (typed.length() < 2) return r;
		Word key = new Word();
		key.fold = fold(typed);
		int i = Collections.binarySearch(all, key, ORDER);
		if (i < 0) i = -i - 1;
		while (i > 0 && all.get(i - 1).fold.equals(key.fold)) i--;
		Word[] best = new Word[max];
		boolean known = false;
		for (; i < all.size() && all.get(i).fold.startsWith(key.fold); i++) {
			Word w = all.get(i);
			if (w.text.equals(typed.toLowerCase(java.util.Locale.ROOT))) {
				known = true;
				continue;
			}
			for (int j = 0; j < max; j++) if (best[j] == null || w.rank < best[j].rank) {
				System.arraycopy(best, j, best, j + 1, max - 1 - j);
				best[j] = w;
				break;
			}
		}
		boolean up = typed.length() > 1 && typed.equals(Hotstrings.upper(typed)),
			title = Character.isUpperCase(typed.charAt(0));
		for (Word w : best) if (w != null) r.add(up ? Hotstrings.upper(w.text) : title ? Hotstrings.title(w.text) : w.text);
		return r;
	}
}
