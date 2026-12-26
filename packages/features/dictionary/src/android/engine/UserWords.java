// packages/features/dictionary/src/android/engine/UserWords.java
package ergopti.dictionary;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.TreeSet;

/**
 * What the user's own typing teaches: words and pairs of words, on this device
 * only. The caller decides where the text of save() is kept, and calls learn()
 * only in a field that allows it: never a password, never a private window.
 * Safe to read from one thread while another learns.
 */
public final class UserWords {
	private static final char SEPARATOR = ' ';
	/** Marks, at the end of a saved line, a word whose correction was taken back. */
	private static final String KEPT = "kept";
	private static final int DOUBLING_GAIN = 2;
	private static final int MAX_DOUBLINGS = 5;
	/** Sorts after every letter, to end a search by prefix. */
	private static final char LAST = '\uffff';

	private static final class Use {
		/** The word before, or null for a word alone. */
		final String before;
		final String word;
		int times;
		long last;
		/** Its correction was taken back. */
		boolean kept;

		Use(String before, String word) {
			this.before = before;
			this.word = word;
		}
	}

	/** The least used first, then the oldest; the words themselves settle the rest, so that no two are equal. */
	private static final Comparator<Use> LEAST_USED = new Comparator<Use>() {
		@Override
		public int compare(Use a, Use b) {
			if (a.times != b.times) return a.times < b.times ? -1 : 1;
			if (a.last != b.last) return a.last < b.last ? -1 : 1;
			if ((a.before == null) != (b.before == null)) return a.before == null ? -1 : 1;
			int byBefore = a.before == null ? 0 : a.before.compareTo(b.before);
			return byBefore != 0 ? byBefore : a.word.compareTo(b.word);
		}
	};

	private final Map<String, Use> words = new HashMap<String, Use>();
	/** The words by their folded spelling, a space and themselves, to find them by prefix. */
	private final TreeMap<String, String> byFold = new TreeMap<String, String>();
	private final Map<String, Map<String, Use>> pairs = new HashMap<String, Map<String, Use>>();
	/** Every word and pair, the first to forget first: a full memory forgets one at each word typed. */
	private final TreeSet<Use> byUse = new TreeSet<Use>(LEAST_USED);
	private final Letters letters;
	private final int maxEntries;
	private final int maxLength;
	private int minTimes;
	private int pairCount;
	private long clock;

	public UserWords(Letters letters, Rules rules) {
		this.letters = letters;
		minTimes = rules.number("learning.min_times");
		maxEntries = rules.number("learning.max_entries");
		maxLength = rules.number("learning.max_word_length");
	}

	/** How many times a word must be typed before it is offered; the user's choice. */
	public synchronized void setMinTimes(int times) {
		if (times < 1) throw new IllegalArgumentException("a word is typed at least once");
		minTimes = times;
	}

	private boolean isWord(String lower) {
		return lower != null && !lower.isEmpty() && lower.length() <= maxLength;
	}

	private String foldKey(String word) {
		return letters.fold(word) + SEPARATOR + word;
	}

	private void use(Use use, int least) {
		place(use, Math.max(use.times + 1, least), ++clock);
	}

	/** Changes what an entry is ordered by, out of the order and back into it. */
	private void place(Use use, int times, long last) {
		byUse.remove(use);
		use.times = times;
		use.last = last;
		byUse.add(use);
	}

	private Use wordUse(String word) {
		Use use = words.get(word);
		if (use == null) {
			use = new Use(null, word);
			words.put(word, use);
			byFold.put(foldKey(word), word);
		}
		return use;
	}

	private Use pairUse(String before, String word) {
		Map<String, Use> after = pairs.get(before);
		if (after == null) {
			after = new HashMap<String, Use>();
			pairs.put(before, after);
		}
		Use use = after.get(word);
		if (use == null) {
			use = new Use(before, word);
			after.put(word, use);
			pairCount++;
		}
		return use;
	}

	/** Remembers a finished word and the one before it. */
	public synchronized void learn(Context context, String word) {
		String lower = letters.toLower(word);
		if (!isWord(lower)) return;
		use(wordUse(lower), 0);
		boolean real = !context.second.equals(Context.START) && !context.second.equals(Context.BREAK);
		if (real && isWord(context.second)) use(pairUse(context.second, lower), 0);
		forgetLeastUsed();
	}

	/** The user took back the correction of a word: it is a word from now on. */
	public synchronized void keep(String word) {
		String lower = letters.toLower(word);
		if (!isWord(lower)) return;
		Use use = wordUse(lower);
		use(use, minTimes);
		use.kept = true;
	}

	/** Whether the user took back the correction of this very spelling. */
	public synchronized boolean isKept(String lower) {
		Use use = words.get(lower);
		return use != null && use.kept;
	}

	private void forgetLeastUsed() {
		while (words.size() + pairCount > maxEntries) {
			Use least = byUse.first();
			if (least.before == null) dropWord(least.word);
			else dropPair(least.before, least.word);
		}
	}

	private void dropWord(String word) {
		Use use = words.remove(word);
		if (use == null) return;
		byUse.remove(use);
		byFold.remove(foldKey(word));
	}

	private void dropPair(String before, String word) {
		Map<String, Use> after = pairs.get(before);
		Use use = after == null ? null : after.remove(word);
		if (use == null) return;
		byUse.remove(use);
		pairCount--;
		if (after.isEmpty()) pairs.remove(before);
	}

	/** Forgets a word and every pair it is in. */
	public synchronized void forget(String word) {
		String lower = letters.toLower(word);
		if (lower == null) return;
		dropWord(lower);
		Map<String, Use> followed = pairs.remove(lower);
		if (followed != null) {
			pairCount -= followed.size();
			for (Use use : followed.values()) byUse.remove(use);
		}
		Iterator<Map<String, Use>> all = pairs.values().iterator();
		while (all.hasNext()) {
			Map<String, Use> after = all.next();
			Use use = after.remove(lower);
			if (use != null) {
				byUse.remove(use);
				pairCount--;
			}
			if (after.isEmpty()) all.remove();
		}
	}

	/** Forgets everything. */
	public synchronized void clear() {
		words.clear();
		byFold.clear();
		pairs.clear();
		byUse.clear();
		pairCount = 0;
	}

	/** Every word remembered, for the user to read, in alphabetical order. */
	public synchronized List<String> words() {
		List<String> out = new ArrayList<String>(words.keySet());
		Collections.sort(out);
		return out;
	}

	/** What frequent use adds to a gain, or -1 when it is not learned yet. */
	private int extra(Use use) {
		if (use == null || use.times < minTimes) return -1;
		int doublings = 0;
		for (int n = use.times / minTimes; n > 1 && doublings < MAX_DOUBLINGS; n /= 2) doublings++;
		return doublings * DOUBLING_GAIN;
	}

	/** Whether a word was typed often enough to be one. */
	public synchronized boolean knows(String lower) {
		return extra(words.get(lower)) >= 0;
	}

	/** What frequent use of a word adds, or -1 when it is not learned yet. */
	synchronized int extraOf(String lower) {
		return extra(words.get(lower));
	}

	/** The learned words that start with a folded prefix, each with what its use adds. */
	synchronized Map<String, Integer> startingWith(String prefix) {
		Map<String, Integer> out = new HashMap<String, Integer>();
		if (prefix.isEmpty()) return out;
		for (String word : byFold.subMap(prefix, prefix + LAST).values()) {
			int extra = extra(words.get(word));
			if (extra >= 0) out.put(word, extra);
		}
		return out;
	}

	/** The learned words that follow a word, each with what its use adds. */
	synchronized Map<String, Integer> after(String before) {
		Map<String, Integer> out = new HashMap<String, Integer>();
		Map<String, Use> after = pairs.get(before);
		if (after == null) return out;
		for (Map.Entry<String, Use> entry : after.entrySet()) {
			int extra = extra(entry.getValue());
			if (extra >= 0) out.put(entry.getKey(), extra);
		}
		return out;
	}

	private static void write(StringBuilder out, Use use, String key) {
		out.append(use.times).append('\t').append(use.last).append('\t').append(key);
		if (use.kept) out.append('\t').append(KEPT);
		out.append('\n');
	}

	/** The memory as text, one word or pair per line: times, last use, words, and whether its correction was taken back. */
	public synchronized String save() {
		StringBuilder out = new StringBuilder();
		for (String word : words()) write(out, words.get(word), word);
		for (Map.Entry<String, Map<String, Use>> after : new TreeMap<String, Map<String, Use>>(pairs).entrySet()) {
			for (Map.Entry<String, Use> entry : new TreeMap<String, Use>(after.getValue()).entrySet()) {
				write(out, entry.getValue(), after.getKey() + SEPARATOR + entry.getKey());
			}
		}
		return out.toString();
	}

	/** Replaces the memory by a saved text. */
	public synchronized void load(String saved) {
		clear();
		clock = 0;
		for (String line : saved.split("\n")) {
			if (line.isEmpty()) continue;
			String[] fields = line.split("\t");
			boolean kept = fields.length == 4 && fields[3].equals(KEPT);
			if (fields.length != 3 && !kept) throw new IllegalArgumentException("learned words: malformed line");
			int space = fields[2].indexOf(SEPARATOR);
			Use use = space < 0 ? wordUse(fields[2])
				: pairUse(fields[2].substring(0, space), fields[2].substring(space + 1));
			place(use, Integer.parseInt(fields[0]), Long.parseLong(fields[1]));
			use.kept = kept;
			clock = Math.max(clock, use.last);
		}
		// Here, while the caller waits for nothing: the first word typed would forget them one by one.
		forgetLeastUsed();
	}
}
