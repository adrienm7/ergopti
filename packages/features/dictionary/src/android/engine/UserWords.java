// packages/features/dictionary/src/android/engine/UserWords.java
package ergopti.dictionary;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * What the user's own typing teaches: words and pairs of words, on this device
 * only. The caller decides where the text of save() is kept, and calls learn()
 * only in a field that allows it: never a password, never a private window.
 */
public final class UserWords {
	private static final String SEPARATOR = " ";
	private static final int DOUBLING_GAIN = 2;
	private static final int MAX_DOUBLINGS = 5;

	private static final class Use {
		int times;
		long last;
	}

	private final Map<String, Use> uses = new HashMap<>();
	private final Letters letters;
	private final int minTimes;
	private final int maxEntries;
	private final int maxLength;
	private long clock;

	public UserWords(Letters letters, Rules rules) {
		this.letters = letters;
		minTimes = rules.number("learning.min_times");
		maxEntries = rules.number("learning.max_entries");
		maxLength = rules.number("learning.max_word_length");
	}

	private boolean isWord(String lower) {
		return lower != null && !lower.isEmpty() && lower.length() <= maxLength;
	}

	private void use(String key, int times) {
		Use use = uses.get(key);
		if (use == null) uses.put(key, use = new Use());
		use.times = Math.max(use.times + 1, times);
		use.last = ++clock;
	}

	/** Remembers a finished word and the one before it. */
	public void learn(Context context, String word) {
		String lower = letters.toLower(word);
		if (!isWord(lower)) return;
		use(lower, 0);
		boolean real = !context.second.equals(Context.START) && !context.second.equals(Context.BREAK);
		if (real && isWord(context.second)) use(context.second + SEPARATOR + lower, 0);
		if (uses.size() > maxEntries) dropLeastUsed();
	}

	/** The user took back the correction of a word: it is a word from now on. */
	public void keep(String word) {
		String lower = letters.toLower(word);
		if (isWord(lower)) use(lower, minTimes);
	}

	private void dropLeastUsed() {
		String least = null;
		Use least_use = null;
		for (Map.Entry<String, Use> entry : uses.entrySet()) {
			Use use = entry.getValue();
			if (least == null || use.times < least_use.times
				|| (use.times == least_use.times && use.last < least_use.last)) {
				least = entry.getKey();
				least_use = use;
			}
		}
		uses.remove(least);
	}

	/** Forgets a word and every pair it is in. */
	public void forget(String word) {
		String lower = letters.toLower(word);
		uses.keySet().removeIf(key -> key.equals(lower) || key.startsWith(lower + SEPARATOR)
			|| key.endsWith(SEPARATOR + lower));
	}

	/** Forgets everything. */
	public void clear() {
		uses.clear();
	}

	/** Every word remembered, for the user to read, in alphabetical order. */
	public List<String> words() {
		List<String> out = new ArrayList<>();
		for (String key : uses.keySet()) if (!key.contains(SEPARATOR)) out.add(key);
		out.sort(null);
		return out;
	}

	/** Whether a word was typed often enough to be one. */
	public boolean knows(String lower) {
		return extra(lower) >= 0;
	}

	/** What frequent use adds to the gain of a word or a pair, or -1 when it is not learned yet. */
	private int extra(String key) {
		Use use = uses.get(key);
		if (use == null || use.times < minTimes) return -1;
		int doublings = 0;
		for (int n = use.times / minTimes; n > 1 && doublings < MAX_DOUBLINGS; n /= 2) doublings++;
		return doublings * DOUBLING_GAIN;
	}

	int extraOf(String lower) {
		return extra(lower);
	}

	int extraOf(String before, String lower) {
		return extra(before + SEPARATOR + lower);
	}

	/** The learned words that start with a folded prefix. */
	List<String> startingWith(String prefix) {
		List<String> out = new ArrayList<>();
		for (String key : uses.keySet()) {
			if (!key.contains(SEPARATOR) && knows(key) && letters.fold(key).startsWith(prefix)) out.add(key);
		}
		return out;
	}

	/** The learned words that follow a word. */
	List<String> after(String before) {
		List<String> out = new ArrayList<>();
		String head = before + SEPARATOR;
		for (String key : uses.keySet()) if (key.startsWith(head) && knows(key)) out.add(key.substring(head.length()));
		return out;
	}

	/** The memory as text, one word or pair per line: times, last use, words. */
	public String save() {
		StringBuilder out = new StringBuilder();
		List<String> keys = new ArrayList<>(uses.keySet());
		keys.sort(null);
		for (String key : keys) {
			Use use = uses.get(key);
			out.append(use.times).append('\t').append(use.last).append('\t').append(key).append('\n');
		}
		return out.toString();
	}

	/** Replaces the memory by a saved text. */
	public void load(String saved) {
		uses.clear();
		clock = 0;
		for (String line : saved.split("\n")) {
			if (line.isEmpty()) continue;
			String[] fields = line.split("\t");
			if (fields.length != 3) throw new IllegalArgumentException("learned words: malformed line");
			Use use = new Use();
			use.times = Integer.parseInt(fields[0]);
			use.last = Long.parseLong(fields[1]);
			clock = Math.max(clock, use.last);
			uses.put(fields[2], use);
		}
	}
}
