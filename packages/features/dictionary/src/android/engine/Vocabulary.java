// packages/features/dictionary/src/android/engine/Vocabulary.java
package ergopti.dictionary;

import java.io.UnsupportedEncodingException;
import java.util.Arrays;
import java.util.Comparator;
import java.util.HashMap;
import java.util.Map;

/**
 * One language: its dictionary (build-dictionaries.cjs) and its words in
 * context (build-word-context.cjs). A keyboard stays in memory, so nothing here
 * is an object per word: the files stay as their bytes, whose sorted lines are
 * found by halves, and the words that may be offered are numbered and packed.
 */
public final class Vocabulary {
	private static final int INDEX_BASE = 36;
	private static final String FORMAT = "1";
	private static final String UTF_8 = "UTF-8";
	/** Slots of the word table for each word: a power of two follows. */
	private static final int SLOTS_PER_WORD = 2;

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

	/** The lines « key TAB rest » of a section, sorted by key. */
	private static final class Lines {
		final byte[] file;
		final int[] starts;
		final int end;

		Lines(byte[] file, int[] section) {
			this.file = file;
			end = section[1];
			int count = 0;
			for (int i = section[0]; i < end; i++) if (file[i] == '\n') count++;
			starts = new int[count];
			int next = 0;
			for (int i = section[0]; i < end; i++) {
				if (i == section[0] || file[i - 1] == '\n') starts[next++] = i;
			}
		}

		/** Where the rest of a key's line starts, or -1. */
		int find(byte[] key) {
			int low = 0;
			int high = starts.length - 1;
			while (low <= high) {
				int middle = (low + high) >>> 1;
				int order = compare(starts[middle], key);
				if (order == 0) return starts[middle] + key.length + 1;
				if (order < 0) low = middle + 1;
				else high = middle - 1;
			}
			return -1;
		}

		private int compare(int at, byte[] key) {
			for (int i = 0; i < key.length; i++) {
				int mine = file[at + i] == '\t' ? -1 : file[at + i] & 0xff;
				if (mine != (key[i] & 0xff)) return mine - (key[i] & 0xff);
			}
			return file[at + key.length] == '\t' ? 0 : 1;
		}
	}

	/** Texts one after the other in one array. */
	private static final class Packed {
		byte[] bytes = new byte[1 << 16];
		int[] starts = new int[1 << 12];
		int count;

		void add(byte[] text) {
			int from = starts[count];
			if (from + text.length > bytes.length) bytes = Arrays.copyOf(bytes, 2 * (from + text.length));
			if (count + 2 > starts.length) starts = Arrays.copyOf(starts, 2 * starts.length);
			System.arraycopy(text, 0, bytes, from, text.length);
			starts[++count] = from + text.length;
		}

		void trim() {
			bytes = Arrays.copyOf(bytes, starts[count]);
			starts = Arrays.copyOf(starts, count + 1);
		}

		String get(int i) {
			return text(bytes, starts[i], starts[i + 1]);
		}

		boolean is(int i, byte[] text) {
			return starts[i + 1] - starts[i] == text.length && startsWith(i, text);
		}

		boolean startsWith(int i, byte[] prefix) {
			int from = starts[i];
			if (starts[i + 1] - from < prefix.length) return false;
			for (int k = 0; k < prefix.length; k++) if (bytes[from + k] != prefix[k]) return false;
			return true;
		}
	}

	public final String language;
	private final Letters letters;
	private final Lines lexicon;
	private final Lines accents;
	private final Lines pairs;
	private final Lines triples;
	private final Packed words = new Packed();
	private final Packed folds = new Packed();
	/** The words shown otherwise than in lower case. */
	private final Map<Integer, String> shown = new HashMap<Integer, String>();
	private byte[] alone = new byte[1 << 12];
	private int[] slots = new int[1 << 12];
	private int[] byFold;
	private final int predicted;
	private String alphabet = "";

	/**
	 * @param dictionary The bytes of <language>.txt.
	 * @param context The bytes of context.txt.
	 */
	public Vocabulary(byte[] dictionary, byte[] context, Letters letters) {
		this.letters = letters;
		language = header(dictionary, "language ");
		String named = header(context, "language ");
		if (!language.equals(named)) {
			throw new IllegalArgumentException("the context of " + named + " beside the words of " + language);
		}
		for (byte[] file : new byte[][] { dictionary, context }) {
			if (!header(file, "format ").equals(FORMAT)) throw new IllegalArgumentException("word data of another format");
		}
		placeAll(context, section(context, "words", "pairs"), ':');
		predicted = words.count;
		placeAll(dictionary, section(dictionary, "frequent", "lexicon"), '\t');
		words.trim();
		alone = Arrays.copyOf(alone, words.count);
		pairs = new Lines(context, section(context, "pairs", "triples"));
		triples = new Lines(context, section(context, "triples", "end"));
		int[] listed = section(dictionary, "lexicon", "accents");
		int[] restored = section(dictionary, "accents", "completions");
		// The rest of the file serves other engines: it is not kept.
		byte[] kept = Arrays.copyOfRange(dictionary, listed[0], restored[1]);
		lexicon = new Lines(kept, new int[] { 0, listed[1] - listed[0] });
		accents = new Lines(kept, new int[] { restored[0] - listed[0], restored[1] - listed[0] });
		sortByFold();
	}

	// ======= Bytes =======

	private static String text(byte[] bytes, int from, int to) {
		try {
			return new String(bytes, from, to - from, UTF_8);
		} catch (UnsupportedEncodingException impossible) {
			throw new IllegalStateException(impossible);
		}
	}

	static byte[] bytes(String text) {
		try {
			return text.getBytes(UTF_8);
		} catch (UnsupportedEncodingException impossible) {
			throw new IllegalStateException(impossible);
		}
	}

	private static int indexOf(byte[] file, byte[] sought, int from, int to) {
		for (int i = from; i <= to - sought.length; i++) {
			int k = 0;
			while (k < sought.length && file[i + k] == sought[k]) k++;
			if (k == sought.length) return i;
		}
		return -1;
	}

	private static int lineEnd(byte[] file, int from) {
		int to = from;
		while (to < file.length && file[to] != '\n') to++;
		return to;
	}

	private static String header(byte[] file, String name) {
		byte[] sought = bytes("\n@" + name);
		int at = indexOf(file, sought, 0, file.length);
		if (at < 0) throw new IllegalArgumentException("word data without @" + name);
		return text(file, at + sought.length, lineEnd(file, at + sought.length));
	}

	/** Where a section starts and ends. */
	private static int[] section(byte[] file, String name, String next) {
		byte[] first = bytes("\n@" + name + "\n");
		int from = indexOf(file, first, 0, file.length);
		int to = from < 0 ? -1 : indexOf(file, bytes("\n@" + next + "\n"), from + first.length - 1, file.length);
		if (to < 0) throw new IllegalArgumentException("word data cut short: no @" + next + " after @" + name);
		return new int[] { from + first.length, to + 1 };
	}

	// ======= Loading =======

	/** Numbers the words of the lines « score, separator, words ». */
	private void placeAll(byte[] file, int[] section, char separator) {
		for (int at = section[0]; at < section[1];) {
			int to = lineEnd(file, at);
			int colon = at;
			while (file[colon] != separator) colon++;
			int score = number(file, at, colon, 10);
			for (int word = colon + 1; word < to;) {
				int end = word;
				while (end < to && file[end] != ' ') end++;
				place(text(file, word, end), score);
				word = end + 1;
			}
			at = to + 1;
		}
	}

	private static int number(byte[] file, int from, int to, int base) {
		int value = 0;
		for (int i = from; i < to; i++) value = value * base + Character.digit(file[i], base);
		return value;
	}

	private void place(String display, int score) {
		String word = letters.toLower(display);
		byte[] packed = bytes(word);
		if (find(packed) >= 0) return;
		if ((words.count + 1) * SLOTS_PER_WORD > slots.length) growSlots();
		if (words.count == alone.length) alone = Arrays.copyOf(alone, 2 * alone.length);
		alone[words.count] = (byte) score;
		if (!word.equals(display)) shown.put(words.count, display);
		words.add(packed);
		putSlot(packed, words.count);
	}

	private void growSlots() {
		slots = new int[2 * slots.length];
		for (int i = 0; i < words.count; i++) {
			putSlot(Arrays.copyOfRange(words.bytes, words.starts[i], words.starts[i + 1]), i + 1);
		}
	}

	private static int hash(byte[] word) {
		int hash = Arrays.hashCode(word);
		return hash ^ (hash >>> 15);
	}

	private void putSlot(byte[] word, int numbered) {
		int slot = hash(word) & (slots.length - 1);
		while (slots[slot] != 0) slot = (slot + 1) & (slots.length - 1);
		slots[slot] = numbered;
	}

	private int find(byte[] word) {
		for (int slot = hash(word) & (slots.length - 1); slots[slot] != 0; slot = (slot + 1) & (slots.length - 1)) {
			if (words.is(slots[slot] - 1, word)) return slots[slot] - 1;
		}
		return -1;
	}

	private void sortByFold() {
		Integer[] order = new Integer[words.count];
		final String[] plain = new String[words.count];
		boolean[] used = new boolean[letters.all().length()];
		for (int i = 0; i < order.length; i++) {
			order[i] = i;
			String word = words.get(i);
			plain[i] = letters.fold(word);
			for (int k = 0; k < word.length(); k++) {
				int letter = letters.all().indexOf(word.charAt(k));
				if (letter >= 0) used[letter] = true;
			}
		}
		StringBuilder found = new StringBuilder();
		for (int i = 0; i < used.length; i++) if (used[i]) found.append(letters.all().charAt(i));
		alphabet = found.toString();
		Arrays.sort(order, new Comparator<Integer>() {
			@Override
			public int compare(Integer a, Integer b) {
				int folded = plain[a].compareTo(plain[b]);
				return folded != 0 ? folded : a - b;
			}
		});
		byFold = new int[order.length];
		for (int i = 0; i < order.length; i++) {
			byFold[i] = order[i];
			folds.add(bytes(plain[order[i]]));
		}
		folds.trim();
	}

	private static Followers followers(Lines lines, String context) {
		int from = lines.find(bytes(context));
		if (from < 0) return null;
		byte[] file = lines.file;
		int to = lineEnd(file, from);
		int count = 0;
		for (int i = from; i < to; i++) if (file[i] == ' ' || file[i] == ':') count++;
		int[] ids = new int[count];
		int[] scores = new int[count];
		int next = 0;
		int score = 0;
		for (int at = from; at < to;) {
			int end = at;
			while (end < to && file[end] != ' ' && file[end] != ':' && file[end] != ';') end++;
			if (end < to && file[end] == ':') score = number(file, at, end, 10);
			else {
				ids[next] = number(file, at, end, INDEX_BASE);
				scores[next++] = score;
			}
			at = end + 1;
		}
		return new Followers(ids, scores);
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
		return find(bytes(word));
	}

	String word(int place) {
		return words.get(place);
	}

	/** The word with its own capitals. */
	String shown(int place) {
		String display = shown.get(place);
		return display == null ? words.get(place) : display;
	}

	/** Its score without context. */
	int alone(int place) {
		return alone[place];
	}

	/** How many words, the most frequent first, the context data chose to predict. */
	int predictedCount() {
		return predicted;
	}

	/** The letters its words use. */
	String alphabet() {
		return alphabet;
	}

	/** Whether a word is only a name: the context data write it with a capital, and no dictionary lists it. */
	boolean isOnlyName(String word) {
		return shown.containsKey(placeOf(word)) && !isListed(word);
	}

	/** Whether a lower-case word exists. */
	public boolean knows(String word) {
		return placeOf(word) >= 0 || isListed(word);
	}

	private boolean isListed(String word) {
		if (word.isEmpty()) return false;
		int from = lexicon.find(bytes(word.substring(0, Math.min(2, word.length()))));
		if (from < 0) return false;
		// The words of a line are between spaces, but for its two ends.
		int to = lineEnd(lexicon.file, from);
		byte[] sought = bytes(word);
		for (int at = from; at < to;) {
			int end = at;
			while (end < to && lexicon.file[end] != ' ') end++;
			if (end - at == sought.length && indexOf(lexicon.file, sought, at, end) == at) return true;
			at = end + 1;
		}
		return false;
	}

	/** The one accented word an unaccented spelling stands for, or null. */
	String accented(String fold) {
		int from = accents.find(bytes(fold));
		return from < 0 ? null : text(accents.file, from, lineEnd(accents.file, from));
	}

	/** The first position whose folded word is not before a prefix. */
	int firstFold(byte[] prefix) {
		int low = 0;
		int high = folds.count;
		while (low < high) {
			int middle = (low + high) >>> 1;
			if (isBefore(middle, prefix)) low = middle + 1;
			else high = middle;
		}
		return low;
	}

	private boolean isBefore(int position, byte[] prefix) {
		int from = folds.starts[position];
		int length = folds.starts[position + 1] - from;
		for (int i = 0; i < prefix.length; i++) {
			if (i == length) return true;
			if (folds.bytes[from + i] != prefix[i]) return folds.bytes[from + i] < prefix[i];
		}
		return false;
	}

	/** Whether a position exists and its folded word starts with a prefix. */
	boolean foldStarts(int position, byte[] prefix) {
		return position < folds.count && folds.startsWith(position, prefix);
	}

	/** Whether a position exists and its folded word is this one. */
	boolean foldIs(int position, byte[] fold) {
		return position < folds.count && folds.is(position, fold);
	}

	/** The score without context of the word at a position. */
	int aloneAtFold(int position) {
		return alone[byFold[position]];
	}

	int placeAtFold(int position) {
		return byFold[position];
	}
}
