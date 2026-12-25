package keyboard;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The offline correction of a finished word: the decisions of the shared dictionary engine
 * (packages/features/dictionary/src/common/engine/init.lua), with its dictionaries, its costs and its test vectors.
 * A word that exists is never touched; an accent is given back first, then one edit is tried, and a doubt changes nothing.
 */
final class Corrector {

	/** Why nothing is corrected, in the words of the shared vectors. */
	static final String SHORT = "too_short",
		KNOWN = "known_word",
		AMBIGUOUS = "ambiguous",
		NONE = "no_candidate",
		NOT_A_WORD = "not_a_word";
	private static final int LOWER = 0,
		TITLE = 1,
		UPPER = 2;

	/** The dictionary of one language. */
	static final class Book {

		final Map<String, Integer> frequent = new HashMap<String, Integer>();
		/** Every word, by its first two letters: one string per pair, searched as it is, takes far less memory than a set. */
		private final Map<String, String> lexicon = new HashMap<String, String>();
		private final Map<String, String> accents = new HashMap<String, String>();
		private String alphabet = "";
		private final boolean french;

		/** Reads the frequent words, and the file of all the words. */
		Book(String language, String often, String all) {
			french = language.equals("fr");
			for (String line : often.split("\n")) {
				int t = line.indexOf('\t');
				Integer z = Integer.valueOf(line.substring(0, t));
				for (String w : line.substring(t + 1).split(" ")) frequent.put(w, z);
			}
			Map<String, String> to = null;
			int i = 0;
			while (i < all.length()) {
				int e = all.indexOf('\n', i);
				if (e < 0) e = all.length();
				if (all.charAt(i) == '@') {
					String s = all.substring(i + 1, e);
					if (s.startsWith("alphabet ")) alphabet = s.substring(9);
					else if (s.equals("lexicon")) to = lexicon;
					else if (s.equals("accents")) to = accents;
					else throw new IllegalArgumentException("dictionary section " + s);
				} else {
					int t = all.indexOf('\t', i);
					String word = all.substring(t + 1, e);
					to.put(all.substring(i, t), to == lexicon ? " " + word + " " : word);
				}
				i = e + 1;
			}
		}

		private boolean has(String word) {
			String w = apart(word);
			String shard = lexicon.get(w.substring(0, Math.min(2, w.length())));
			return shard != null && shard.contains(" " + w + " ");
		}
	}

	/** What is written instead, or why nothing is. */
	static final class Answer {

		final String output, reason;

		Answer(String output, String reason) {
			this.output = output;
			this.reason = reason;
		}
	}

	private static final class Scored {

		String word;
		Book book;
		int score;
	}

	private final Map<Character, Character> lower = new HashMap<Character, Character>(),
		upper = new HashMap<Character, Character>();
	private final Map<Character, String> base = new HashMap<Character, String>();
	private final int shortest, shortestEdit, rarest, margin, adjacent, swapped, doubled, other;
	/** For each letter, those whose keys touch it on the layout in use. */
	volatile Map<Character, String> near = new HashMap<Character, String>();

	/** `charset`: a letter, its capital and its base per line; `rules`: the thresholds and costs. */
	Corrector(String charset, JSONObject rules) throws JSONException {
		for (String line : charset.split("\n")) {
			if (line.isEmpty() || line.startsWith("#")) continue;
			String[] p = line.split(" ");
			char small = p[0].charAt(0),
				big = p[1].charAt(0);
			lower.put(small, small);
			lower.put(big, small);
			upper.put(small, big);
			base.put(small, p[2]);
		}
		shortest = rules.getInt("min_word_length");
		shortestEdit = rules.getInt("min_edit_word_length");
		rarest = rules.getInt("min_candidate_zipf10");
		margin = rules.getInt("edit_margin_zipf10");
		adjacent = rules.getInt("cost_adjacent_substitution");
		swapped = rules.getInt("cost_transposition");
		doubled = rules.getInt("cost_doubled_letter");
		other = rules.getInt("cost_other_edit");
	}

	/** The word in small letters, or null when it holds anything else than letters of the dictionaries. */
	private String small(String typed) {
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < typed.length(); i++) {
			Character c = lower.get(typed.charAt(i));
			if (c == null) return null;
			b.append(c.charValue());
		}
		return b.toString();
	}

	/** The casing of a word, or -1 when it is mixed. */
	private static int shape(String typed, String small) {
		int caps = 0;
		for (int i = 0; i < typed.length(); i++) if (typed.charAt(i) != small.charAt(i)) caps++;
		if (caps == 0) return LOWER;
		if (caps == 1 && typed.charAt(0) != small.charAt(0)) return TITLE;
		return caps == typed.length() ? UPPER : -1;
	}

	private String cased(String word, int shape) {
		if (shape == LOWER) return word;
		StringBuilder b = new StringBuilder(word);
		for (int i = 0; i < (shape == TITLE ? 1 : b.length()); i++) b.setCharAt(i, upper.get(b.charAt(i)));
		return b.toString();
	}

	private String fold(String word) {
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < word.length(); i++) b.append(base.get(word.charAt(i)));
		return b.toString();
	}

	private boolean touch(char a, char b) {
		String n = near.get(a);
		return n != null && n.indexOf(b) >= 0;
	}

	/** Every word one edit away, with the least cost to reach it. */
	private Map<String, Integer> edits(String w, String alphabet) {
		Map<String, Integer> r = new HashMap<String, Integer>();
		int n = w.length();
		for (int i = 0; i <= n; i++) {
			String head = w.substring(0, i),
				tail = w.substring(i);
			char before = i > 0 ? w.charAt(i - 1) : 0,
				c = i < n ? w.charAt(i) : 0,
				after = i + 1 < n ? w.charAt(i + 1) : 0;
			if (i < n) {
				String rest = w.substring(i + 1);
				add(
					r,
					head + rest,
					c == before || c == after ? doubled : touch(c, before) || touch(c, after) ? adjacent : other
				);
				if (after != 0 && after != c) add(r, head + after + c + w.substring(i + 2), swapped);
				for (int j = 0; j < alphabet.length(); j++) {
					char x = alphabet.charAt(j);
					if (x != c) add(r, head + x + rest, touch(c, x) || base.get(c).equals(base.get(x)) ? adjacent : other);
				}
			}
			for (int j = 0; j < alphabet.length(); j++) {
				char x = alphabet.charAt(j);
				add(r, head + x + tail, x == before || x == c ? doubled : other);
			}
		}
		return r;
	}

	private static String spelled(Scored s) {
		return spelled(s.word, s.book.french);
	}

	/** As the dictionaries write it: no ligature. */
	private static String apart(String word) {
		return word.replace("œ", "oe").replace("æ", "ae");
	}

	/** The dictionaries write « coeur »; French writes « cœur ». */
	static String spelled(String word, boolean french) {
		return french ? word.replace("oeu", "œu").replace("oeil", "œil") : word;
	}

	private static void add(Map<String, Integer> r, String w, int cost) {
		Integer had = r.get(w);
		if (had == null || cost < had) r.put(w, cost);
	}

	/** The last search: one key asks for the correction, then for the words nearby. */
	private String askedWord;
	private List<Book> askedBooks;
	private Map<Character, String> askedNear;
	private List<Scored> answer;

	private List<Scored> ranked(String w, List<Book> from) {
		if (!w.equals(askedWord) || from != askedBooks || near != askedNear) {
			answer = search(w, from);
			askedWord = w;
			askedBooks = from;
			askedNear = near;
		}
		return answer;
	}

	private List<Scored> search(String w, List<Book> from) {
		StringBuilder alphabet = new StringBuilder();
		for (Book b : from)
			for (int i = 0; i < b.alphabet.length(); i++) if (
				alphabet.indexOf("" + b.alphabet.charAt(i)) < 0
			) alphabet.append(b.alphabet.charAt(i));
		List<Scored> r = new ArrayList<Scored>();
		for (Map.Entry<String, Integer> e : edits(w, alphabet.toString()).entrySet()) {
			int best = -1;
			Book in = null;
			for (Book b : from) {
				Integer z = b.frequent.get(e.getKey());
				if (z != null && z > best) {
					best = z;
					in = b;
				}
			}
			if (best < rarest) continue;
			Scored s = new Scored();
			s.word = e.getKey();
			s.book = in;
			s.score = best - e.getValue();
			r.add(s);
		}
		Collections.sort(
			r,
			new Comparator<Scored>() {
				public int compare(Scored a, Scored b) {
					return a.score != b.score ? b.score - a.score : a.word.compareTo(b.word);
				}
			}
		);
		return r;
	}

	private String accented(String w, List<Book> from) {
		String key = fold(w),
			best = null;
		int most = -1;
		for (Book b : from) {
			String t = b.accents.get(key);
			if (t == null) continue;
			Integer z = b.frequent.get(t);
			if ((z == null ? 0 : z) > most) {
				best = spelled(t, b.french);
				most = z == null ? 0 : z;
			}
		}
		return best;
	}

	/** What replaces a finished word: `from` gives the corrections, and a word of `guards` is left as it is. */
	Answer correct(String typed, List<Book> from, List<Book> guards) {
		String w = small(typed);
		int shape = w == null ? -1 : shape(typed, w);
		if (shape < 0) return new Answer(null, NOT_A_WORD);
		w = apart(w);
		if (w.length() < shortest) return new Answer(null, SHORT);
		for (Book b : guards) if (b.has(w)) return new Answer(null, KNOWN);
		String accent = accented(w, from);
		if (accent != null) return new Answer(cased(accent, shape), null);
		if (w.length() < shortestEdit) return new Answer(null, NONE);
		List<Scored> l = ranked(w, from);
		if (l.isEmpty()) return new Answer(null, NONE);
		if (l.size() > 1 && l.get(0).score - l.get(1).score < margin) return new Answer(null, AMBIGUOUS);
		return new Answer(cased(spelled(l.get(0)), shape), null);
	}

	/** The nearest words to one that does not exist, the likeliest first, even when none is sure enough to be written. */
	List<String> near(String typed, List<Book> from, List<Book> guards, int max) {
		List<String> r = new ArrayList<String>();
		String w = small(typed);
		int shape = w == null ? -1 : shape(typed, w);
		if (shape < 0) return r;
		w = apart(w);
		if (w.length() < shortestEdit) return r;
		for (Book b : guards) if (b.has(w)) return r;
		for (Scored s : ranked(w, from)) if (r.size() < max) r.add(cased(spelled(s), shape));
		return r;
	}
}
