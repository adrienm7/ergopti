// packages/features/dictionary/src/android/engine/Vocabulary.java
package ergopti.dictionary;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * One language: its dictionary (build-dictionaries.cjs) and its words in
 * context (build-word-context.cjs). Loading keeps the large parts as text and
 * reads a line when a word first asks for it.
 */
public final class Vocabulary {
	private static final int INDEX_BASE = 36;
	private static final String FORMAT = "1";

	/** The words that follow a context, with their score there, best first. */
	static final class Followers {
		final int[] words;
		final int[] scores;

		Followers(int[] words, int[] scores) {
			this.words = words;
			this.scores = scores;
		}

		/** The score of a word here, or -1. */
		int scoreOf(int word) {
			for (int i = 0; i < words.length; i++) if (words[i] == word) return scores[i];
			return -1;
		}
	}

	public final String language;
	private final Letters letters;
	private final Map<String, String> lexicon = new HashMap<String, String>();
	private final Map<String, String> accents = new HashMap<String, String>();
	private final Map<String, Integer> places = new HashMap<String, Integer>();
	private final Map<String, Object> pairs = new ConcurrentHashMap<String, Object>();
	private final Map<String, Object> triples = new ConcurrentHashMap<String, Object>();
	private final List<String> words = new ArrayList<String>();
	private final List<String> shown = new ArrayList<String>();
	private final List<Integer> alone = new ArrayList<Integer>();
	private int predicted;
	private int[] byFold;
	private int[] aloneByFold;
	private String[] folds;
	private String alphabet = "";

	/**
	 * @param dictionary The content of <language>.txt.
	 * @param context The content of context.txt.
	 */
	public Vocabulary(String dictionary, String context, Letters letters) {
		this.letters = letters;
		String named = readContext(context);
		language = readDictionary(dictionary);
		if (!language.equals(named)) {
			throw new IllegalArgumentException("the context of " + named + " beside the words of " + language);
		}
		sortByFold();
	}

	// ======= Reading =======

	private void place(String word, String display, int score) {
		if (places.containsKey(word)) return;
		places.put(word, words.size());
		words.add(word);
		shown.add(display);
		alone.add(score);
	}

	/** Calls back with each line of a section; answers the declared language. */
	private interface Line {
		void read(String section, String line);
	}

	private static String readSections(String text, Line reader) {
		String section = "";
		String language = null;
		int from = 0;
		while (from < text.length()) {
			int to = text.indexOf('\n', from);
			if (to < 0) to = text.length();
			char first = to > from ? text.charAt(from) : '#';
			// « # » followed by a tab is the context after a number, not a comment.
			boolean comment = first == '#' && !(to > from + 1 && (text.charAt(from + 1) == '\t'));
			if (first == '@') {
				String line = text.substring(from + 1, to);
				if (line.equals("end")) return language;
				if (line.startsWith("language ")) language = line.substring(9);
				else if (line.startsWith("format ") && !line.substring(7).equals(FORMAT)) {
					throw new IllegalArgumentException("word data of format " + line.substring(7));
				}
				section = line;
			} else if (!comment) reader.read(section, text.substring(from, to));
			from = to + 1;
		}
		throw new IllegalArgumentException("word data cut short: no @end");
	}

	private String readContext(String text) {
		String named = readSections(text, new Line() {
			@Override
			public void read(String section, String line) {
				if (section.equals("words")) {
					int colon = line.indexOf(':');
					int score = Integer.parseInt(line.substring(0, colon));
					for (String display : line.substring(colon + 1).split(" ")) {
						place(letters.toLower(display), display, score);
					}
					return;
				}
				int tab = line.indexOf('\t');
				(section.equals("pairs") ? pairs : triples).put(line.substring(0, tab), line.substring(tab + 1));
			}
		});
		predicted = words.size();
		return named;
	}

	private String readDictionary(String text) {
		return readSections(text, new Line() {
			@Override
			public void read(String section, String line) {
				if (section.startsWith("completions")) return;
				int tab = line.indexOf('\t');
				String head = line.substring(0, tab);
				String rest = line.substring(tab + 1);
				if (section.equals("frequent")) {
					int score = Integer.parseInt(head);
					for (String word : rest.split(" ")) place(word, word, score);
				} else if (section.equals("lexicon")) lexicon.put(head, " " + rest + " ");
				else if (section.equals("accents")) accents.put(head, rest);
			}
		});
	}

	private void sortByFold() {
		Integer[] order = new Integer[words.size()];
		final String[] plain = new String[words.size()];
		boolean[] used = new boolean[Character.MAX_VALUE];
		StringBuilder found = new StringBuilder();
		for (int i = 0; i < order.length; i++) {
			order[i] = i;
			plain[i] = letters.fold(words.get(i));
			for (char c : words.get(i).toCharArray()) used[c] = true;
		}
		for (char c : letters.all().toCharArray()) if (used[c]) found.append(c);
		alphabet = found.toString();
		Arrays.sort(order, new Comparator<Integer>() {
			@Override
			public int compare(Integer a, Integer b) {
				int folded = plain[a].compareTo(plain[b]);
				return folded != 0 ? folded : a - b;
			}
		});
		byFold = new int[order.length];
		folds = new String[order.length];
		aloneByFold = new int[order.length];
		for (int i = 0; i < order.length; i++) {
			byFold[i] = order[i];
			aloneByFold[i] = alone.get(order[i]);
			folds[i] = plain[order[i]];
		}
	}

	/** Two threads may both read a line the first time: they get the same answer. */
	private static Followers followers(Map<String, Object> table, String context) {
		Object found = table.get(context);
		if (found instanceof String) {
			int count = 0;
			String text = (String) found;
			for (int i = 0; i < text.length(); i++) if (text.charAt(i) == ' ' || text.charAt(i) == ':') count++;
			int[] ids = new int[count];
			int[] scores = new int[count];
			int next = 0;
			for (String group : text.split(";")) {
				int colon = group.indexOf(':');
				int score = Integer.parseInt(group.substring(0, colon));
				for (String id : group.substring(colon + 1).split(" ")) {
					ids[next] = Integer.parseInt(id, INDEX_BASE);
					scores[next++] = score;
				}
			}
			found = new Followers(ids, scores);
			table.put(context, found);
		}
		return (Followers) found;
	}

	// ======= Questions =======

	/** The words after one word, or null. */
	Followers after(String before) {
		return followers(pairs, before);
	}

	/** The words after two words, or null. */
	Followers after(String first, String second) {
		return first.isEmpty() ? null : followers(triples, first + " " + second);
	}

	/** The place of a lower-case word that may be offered or corrected to, or -1. */
	int placeOf(String word) {
		Integer place = places.get(word);
		return place == null ? -1 : place;
	}

	String word(int place) {
		return words.get(place);
	}

	/** The word with its own capitals. */
	String shown(int place) {
		return shown.get(place);
	}

	/** Its score without context. */
	int alone(int place) {
		return alone.get(place);
	}

	/** How many words, the most frequent first, the context data chose to predict. */
	int predictedCount() {
		return predicted;
	}

	/** The letters its words use. */
	String alphabet() {
		return alphabet;
	}

	/** Whether a lower-case word exists. */
	public boolean knows(String word) {
		if (places.containsKey(word)) return true;
		if (word.isEmpty()) return false;
		String shard = lexicon.get(word.substring(0, Math.min(2, word.length())));
		return shard != null && shard.contains(" " + word + " ");
	}

	/** The one accented word an unaccented spelling stands for, or null. */
	String accented(String fold) {
		return accents.get(fold);
	}

	/** The first position whose folded word is not before a prefix. */
	int firstFold(String prefix) {
		int low = 0;
		int high = folds.length;
		while (low < high) {
			int middle = (low + high) >>> 1;
			if (folds[middle].compareTo(prefix) < 0) low = middle + 1;
			else high = middle;
		}
		return low;
	}

	int foldCount() {
		return folds.length;
	}

	String fold(int position) {
		return folds[position];
	}

	/** The score without context of the word at a position. */
	int aloneAtFold(int position) {
		return aloneByFold[position];
	}

	int placeAtFold(int position) {
		return byFold[position];
	}
}
