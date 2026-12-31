// packages/features/dictionary/src/android/engine/Vocabulary.java
package ergopti.dictionary;

import java.io.IOException;
import java.io.OutputStream;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.BitSet;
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
	private static final String DICTIONARY_FORMAT = "1";
	private static final String CONTEXT_FORMAT = "3";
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

	/** The lines « key TAB rest » of a section, sorted by key; the text may stay in a file. */
	private static final class Lines {
		final ByteBuffer text;
		final int[] starts;

		Lines(ByteBuffer text, int[] starts) {
			this.text = text;
			this.starts = starts;
		}

		Lines(byte[] file, int[] section) {
			text = ByteBuffer.wrap(file);
			int end = section[1];
			int count = 0;
			for (int i = section[0]; i < end; i++) if (file[i] == '\n') count++;
			starts = new int[count];
			int next = 0;
			for (int i = section[0]; i < end; i++) {
				if (i == section[0] || file[i - 1] == '\n') starts[next++] = i;
			}
		}

		/** The line of a key, or -1. */
		int find(byte[] key) {
			int low = 0;
			int high = starts.length - 1;
			while (low <= high) {
				int middle = (low + high) >>> 1;
				int order = compare(starts[middle], key);
				if (order == 0) return middle;
				if (order < 0) low = middle + 1;
				else high = middle - 1;
			}
			return -1;
		}

		/** Where the rest of a line starts, after its key. */
		int rest(int line, byte[] key) {
			return starts[line] + key.length + 1;
		}

		/** Where a line ends. The next one tells: a line may hold every word of two first letters, too long to be read through. */
		int end(int line) {
			return line + 1 < starts.length ? starts[line + 1] - 1 : lineEnd(text, starts[line]);
		}

		private int compare(int at, byte[] key) {
			for (int i = 0; i < key.length; i++) {
				int mine = text.get(at + i) == '\t' ? -1 : text.get(at + i) & 0xff;
				if (mine != (key[i] & 0xff)) return mine - (key[i] & 0xff);
			}
			return text.get(at + key.length) == '\t' ? 0 : 1;
		}
	}

	/** Texts one after the other in one array. */
	private static final class Packed {
		byte[] bytes;
		int[] starts;
		int count;

		Packed() {
			this(new byte[1 << 16], new int[1 << 12]);
			count = 0;
		}

		/** The texts that write() wrote. */
		Packed(byte[] bytes, int[] starts) {
			this.bytes = bytes;
			this.starts = starts;
			count = starts.length - 1;
		}

		void add(byte[] text) {
			add(text, 0, text.length);
		}

		void add(byte[] from, int start, int end) {
			int at = starts[count];
			int length = end - start;
			if (at + length > bytes.length) bytes = Arrays.copyOf(bytes, 2 * (at + length));
			if (count + 2 > starts.length) starts = Arrays.copyOf(starts, 2 * starts.length);
			System.arraycopy(from, start, bytes, at, length);
			starts[++count] = at + length;
		}

		/** The order of two texts, which is that of their letters. */
		int compare(int a, int b) {
			int left = starts[a];
			int right = starts[b];
			int shared = Math.min(starts[a + 1] - left, starts[b + 1] - right);
			for (int i = 0; i < shared; i++) {
				if (bytes[left + i] != bytes[right + i]) return (bytes[left + i] & 0xff) - (bytes[right + i] & 0xff);
			}
			return starts[a + 1] - left - (starts[b + 1] - right);
		}

		boolean is(int i, byte[] text, int from, int to) {
			if (starts[i + 1] - starts[i] != to - from) return false;
			for (int k = from, at = starts[i]; k < to; k++, at++) if (bytes[at] != text[k]) return false;
			return true;
		}

		void trim() {
			bytes = Arrays.copyOf(bytes, starts[count]);
			starts = Arrays.copyOf(starts, count + 1);
		}

		String get(int i) {
			return text(bytes, starts[i], starts[i + 1]);
		}

		boolean is(int i, byte[] text) {
			return is(i, text, 0, text.length);
		}

		boolean endsWith(int i, byte[] end) {
			int from = starts[i + 1] - end.length;
			if (from < starts[i]) return false;
			for (int k = 0; k < end.length; k++) if (bytes[from + k] != end[k]) return false;
			return true;
		}

		boolean startsWith(int i, byte[] prefix, int length) {
			int from = starts[i];
			if (starts[i + 1] - from < length) return false;
			for (int k = 0; k < length; k++) if (bytes[from + k] != prefix[k]) return false;
			return true;
		}
	}

	public final String language;
	private final Letters letters;
	private final Lines lexicon;
	private final Lines accents;
	private final Lines pairs;
	private final Lines triples;
	private final Packed words;
	private final Packed folds;
	/** The words shown otherwise than in lower case. */
	private final Map<Integer, String> shown = new HashMap<Integer, String>();
	/** The places in it: nearly every word asked for has none, and says so without an object. */
	private final BitSet isShown = new BitSet();
	private byte[] alone = new byte[1 << 12];
	private int[] slots = new int[1 << 12];
	private int[] byFold;
	/** The best score without context of each block of the words sorted by fold, to skip those that cannot win. */
	private byte[] highest;
	private static final int BLOCK = 64;
	private final int predicted;
	private String alphabet = "";
	/** The class of each word, by place, and how much each class around a word speaks for each other one (word-grammar.cjs). */
	private final byte[] classes;
	private final ByteBuffer grammar;
	private final int classCount;
	/** The classes of the nouns (word-nouns.cjs), a letter each, and a bit for each of them by place. */
	private final String nounClasses;
	private final byte[] nouns;

	/**
	 * @param dictionary The bytes of <language>.txt.
	 * @param context The bytes of context.txt.
	 */
	public Vocabulary(byte[] dictionary, byte[] context, Letters letters) {
		this.letters = letters;
		words = new Packed();
		folds = new Packed();
		language = header(dictionary, "language ");
		String named = header(context, "language ");
		if (!language.equals(named)) {
			throw new IllegalArgumentException("the context of " + named + " beside the words of " + language);
		}
		if (!header(dictionary, "format ").equals(DICTIONARY_FORMAT) || !header(context, "format ").equals(CONTEXT_FORMAT)) {
			throw new IllegalArgumentException("word data of another format");
		}
		int[] marks = marks(context);
		int[] marked = marks(dictionary);
		placeAll(context, section(context, marks, "words", "pairs"), ':');
		predicted = words.count;
		placeAll(dictionary, section(dictionary, marked, "frequent", "lexicon"), '\t');
		words.trim();
		alone = Arrays.copyOf(alone, words.count);
		int[] paired = section(context, marks, "pairs", "triples");
		int[] tripled = section(context, marks, "triples", "classes");
		classes = hexadecimal(context, section(context, marks, "classes", "grammar"));
		if (classes.length != words.count) {
			throw new IllegalArgumentException(classes.length + " classes for " + words.count + " words of " + language);
		}
		byte[] table = hexadecimal(context, section(context, marks, "grammar", "nouns"));
		StringBuilder nounLetters = new StringBuilder();
		nouns = nouns(context, section(context, marks, "nouns", "end"), nounLetters, words.count);
		nounClasses = nounLetters.toString();
		grammar = ByteBuffer.wrap(table);
		classCount = side(table.length);
		// The words of the first section are placed: only what follows them is kept.
		byte[] followed = Arrays.copyOfRange(context, paired[0], tripled[1]);
		pairs = new Lines(followed, new int[] { 0, paired[1] - paired[0] });
		triples = new Lines(followed, new int[] { tripled[0] - paired[0], tripled[1] - paired[0] });
		int[] listed = section(dictionary, marked, "lexicon", "accents");
		int[] restored = section(dictionary, marked, "accents", "completions");
		// The rest of the file serves other engines: it is not kept.
		byte[] kept = Arrays.copyOfRange(dictionary, listed[0], restored[1]);
		lexicon = new Lines(kept, new int[] { 0, listed[1] - listed[0] });
		accents = new Lines(kept, new int[] { restored[0] - listed[0], restored[1] - listed[0] });
		sortByFold();
		bareHeads = bareHeads();
		byStart = byStart();
	}

	// ======= Prepared file =======

	/** The first number of a prepared file: another one when what write() writes changes. */
	private static final int PREPARED = 0x45525633;

	/**
	 * Opens what write() wrote, in a moment: what every letter reads is copied, the long texts stay in the file, whose
	 * pages the system reads when they are asked for and takes back when it lacks memory.
	 *
	 * @throws IllegalArgumentException When the file is of another version.
	 */
	public Vocabulary(ByteBuffer file, Letters letters) {
		this.letters = letters;
		PreparedReader in = new PreparedReader(file);
		if (in.number() != PREPARED) throw new IllegalArgumentException("prepared words of another version");
		language = in.text();
		alphabet = in.text();
		predicted = in.number();
		words = new Packed(in.bytes(), in.numbers());
		folds = new Packed(in.bytes(), in.numbers());
		alone = in.bytes();
		slots = in.numbers();
		byFold = in.numbers();
		highest = in.bytes();
		for (int left = in.number(); left > 0; left--) show(in.number(), in.text());
		ByteBuffer followed = in.kept();
		pairs = new Lines(followed, in.numbers());
		triples = new Lines(followed, in.numbers());
		ByteBuffer listed = in.kept();
		lexicon = new Lines(listed, in.numbers());
		accents = new Lines(listed, in.numbers());
		classes = in.bytes();
		grammar = in.kept();
		nounClasses = in.text();
		nouns = in.bytes();
		classCount = side(grammar.limit());
		bareHeads = bareHeads();
		byStart = byStart();
	}

	/** Writes the vocabulary as it stands, for the constructor above. */
	public void write(OutputStream to) throws IOException {
		PreparedWriter out = new PreparedWriter(to);
		out.number(PREPARED);
		out.text(language);
		out.text(alphabet);
		out.number(predicted);
		for (Packed packed : new Packed[] { words, folds }) {
			out.bytes(packed.bytes);
			out.numbers(packed.starts);
		}
		out.bytes(alone);
		out.numbers(slots);
		out.numbers(byFold);
		out.bytes(highest);
		out.number(shown.size());
		for (Map.Entry<Integer, String> word : shown.entrySet()) {
			out.number(word.getKey());
			out.text(word.getValue());
		}
		for (Lines[] shared : new Lines[][] { { pairs, triples }, { lexicon, accents } }) {
			out.kept(shared[0].text);
			for (Lines lines : shared) out.numbers(lines.starts);
		}
		out.bytes(classes);
		out.kept(grammar);
		out.text(nounClasses);
		out.bytes(nouns);
	}

	// ======= Bytes =======

	static String text(byte[] bytes, int from, int to) {
		return new String(bytes, from, to - from, StandardCharsets.UTF_8);
	}

	static byte[] bytes(String text) {
		return text.getBytes(StandardCharsets.UTF_8);
	}

	private static int indexOf(byte[] file, byte[] sought, int from, int to) {
		for (int i = from; i <= to - sought.length; i++) {
			int k = 0;
			while (k < sought.length && file[i + k] == sought[k]) k++;
			if (k == sought.length) return i;
		}
		return -1;
	}

	private static int lineEnd(ByteBuffer file, int from) {
		int to = from;
		while (to < file.limit() && file.get(to) != '\n') to++;
		return to;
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

	/** Where the lines that start with « @ » do, in order. */
	private static int[] marks(byte[] file) {
		int[] found = new int[16];
		int count = 0;
		for (int i = 1; i < file.length; i++) {
			if (file[i] != '@' || file[i - 1] != '\n') continue;
			if (count == found.length) found = Arrays.copyOf(found, 2 * count);
			found[count++] = i;
		}
		return Arrays.copyOf(found, count);
	}

	private static int marked(byte[] file, int[] marks, String name, int after) {
		byte[] line = bytes("@" + name + "\n");
		for (int at : marks) if (at >= after && indexOf(file, line, at, Math.min(file.length, at + line.length)) == at) return at;
		return -1;
	}

	/** Where a section starts and ends. */
	private static int[] section(byte[] file, int[] marks, String name, String next) {
		int from = marked(file, marks, name, 0);
		int to = from < 0 ? -1 : marked(file, marks, next, from);
		if (to < 0) throw new IllegalArgumentException("word data cut short: no @" + next + " after @" + name);
		return new int[] { from + name.length() + 2, to };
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
				place(file, word, end, score);
				word = end + 1;
			}
			at = to + 1;
		}
	}

	private static int number(byte[] file, int from, int to, int base) {
		return number(ByteBuffer.wrap(file), from, to, base);
	}

	private static int number(ByteBuffer file, int from, int to, int base) {
		int value = 0;
		for (int i = from; i < to; i++) value = value * base + Character.digit(file.get(i), base);
		return value;
	}

	/** The bytes written as two hexadecimal digits each, in as many lines as wanted. */
	private static byte[] hexadecimal(byte[] file, int[] section) {
		byte[] out = new byte[(section[1] - section[0]) / 2];
		int count = 0;
		for (int i = section[0]; i < section[1]; i++) {
			if (file[i] == '\n') continue;
			out[count++] = (byte) (Character.digit(file[i], 16) << 4 | Character.digit(file[++i], 16));
		}
		return Arrays.copyOf(out, count);
	}

	/** The lines « class TAB places in base 36 »: a bit by class for each word. */
	private static byte[] nouns(byte[] file, int[] section, StringBuilder named, int count) {
		byte[] found = new byte[count];
		for (int at = section[0]; at < section[1]; at = lineEnd(file, at) + 1) {
			int to = lineEnd(file, at);
			if (at + 1 >= to || file[at + 1] != '\t' || named.length() == Byte.SIZE) {
				throw new IllegalArgumentException("a class of nouns is one letter, " + Byte.SIZE + " at most");
			}
			int bit = 1 << named.length();
			named.append((char) file[at]);
			for (int word = at + 2; word < to;) {
				int end = word;
				while (end < to && file[end] != ' ') end++;
				int place = number(file, word, end, INDEX_BASE);
				if (place >= count) throw new IllegalArgumentException("a noun at place " + place + " of " + count + " words");
				found[place] |= bit;
				word = end + 1;
			}
		}
		return found;
	}

	/** How many classes a grammar of this many scores has. */
	private static int side(int scores) {
		int side = (int) Math.round(Math.sqrt(scores / (double) POSITIONS));
		if (side * side * POSITIONS != scores) throw new IllegalArgumentException("a grammar of " + scores + " scores");
		return side;
	}

	/** Whether these bytes are small unaccented letters, which are stored as they are. */
	private static boolean isPlain(byte[] file, int from, int to) {
		for (int i = from; i < to; i++) if (file[i] < 'a' || file[i] > 'z') return false;
		return true;
	}

	private void place(byte[] file, int from, int to, int score) {
		if (isPlain(file, from, to)) {
			number(file, from, to, score, null);
			return;
		}
		String display = text(file, from, to);
		String word = letters.toLower(display);
		byte[] packed = bytes(word);
		number(packed, 0, packed.length, score, word.equals(display) ? null : display);
	}

	private void number(byte[] word, int from, int to, int score, String display) {
		if (find(word, from, to) >= 0) return;
		if ((words.count + 1) * SLOTS_PER_WORD > slots.length) growSlots();
		if (words.count == alone.length) alone = Arrays.copyOf(alone, 2 * alone.length);
		alone[words.count] = (byte) score;
		if (display != null) show(words.count, display);
		words.add(word, from, to);
		putSlot(word, from, to, words.count);
	}

	private void growSlots() {
		slots = new int[2 * slots.length];
		for (int i = 0; i < words.count; i++) {
			putSlot(words.bytes, words.starts[i], words.starts[i + 1], i + 1);
		}
	}

	private static int hash(byte[] text, int from, int to) {
		int hash = 1;
		for (int i = from; i < to; i++) hash = 31 * hash + text[i];
		return hash ^ (hash >>> 15);
	}

	private void putSlot(byte[] word, int from, int to, int numbered) {
		int slot = hash(word, from, to) & (slots.length - 1);
		while (slots[slot] != 0) slot = (slot + 1) & (slots.length - 1);
		slots[slot] = numbered;
	}

	private int find(byte[] word, int from, int to) {
		for (int slot = hash(word, from, to) & (slots.length - 1); slots[slot] != 0; slot = (slot + 1) & (slots.length - 1)) {
			if (words.is(slots[slot] - 1, word, from, to)) return slots[slot] - 1;
		}
		return -1;
	}

	private void sortByFold() {
		Packed plain = new Packed();
		boolean[] used = new boolean[letters.all().length()];
		for (int i = 0; i < words.count; i++) {
			int from = words.starts[i];
			int to = words.starts[i + 1];
			if (isPlain(words.bytes, from, to)) {
				for (int k = from; k < to; k++) used[letters.indexOf((char) words.bytes[k])] = true;
				plain.add(words.bytes, from, to);
				continue;
			}
			String word = words.get(i);
			for (int k = 0; k < word.length(); k++) {
				int letter = letters.indexOf(word.charAt(k));
				if (letter >= 0) used[letter] = true;
			}
			plain.add(bytes(letters.fold(word)));
		}
		StringBuilder found = new StringBuilder();
		for (int i = 0; i < used.length; i++) if (used[i]) found.append(letters.all().charAt(i));
		alphabet = found.toString();
		byFold = sorted(plain);
		highest = new byte[byFold.length / BLOCK + 1];
		for (int i = 0; i < byFold.length; i++) {
			folds.add(plain.bytes, plain.starts[byFold[i]], plain.starts[byFold[i] + 1]);
			highest[i / BLOCK] = (byte) Math.max(highest[i / BLOCK], alone[byFold[i]]);
		}
		folds.trim();
	}

	/** The numbers of the texts in their order, equal ones by number: runs are merged two by two, without an object each. */
	private static int[] sorted(Packed texts) {
		int[] from = new int[texts.count];
		int[] to = new int[texts.count];
		for (int i = 0; i < from.length; i++) from[i] = i;
		for (int run = 1; run < from.length; run *= 2) {
			for (int start = 0; start < from.length; start += 2 * run) {
				int middle = Math.min(start + run, from.length);
				int end = Math.min(middle + run, from.length);
				int left = start;
				int right = middle;
				for (int i = start; i < end; i++) {
					boolean first = right == end || (left < middle && texts.compare(from[left], from[right]) <= 0);
					to[i] = first ? from[left++] : from[right++];
				}
			}
			int[] merged = to;
			to = from;
			from = merged;
		}
		return from;
	}

	private static Followers followers(Lines lines, String context) {
		byte[] key = bytes(context);
		int line = lines.find(key);
		if (line < 0) return null;
		ByteBuffer file = lines.text;
		int from = lines.rest(line, key);
		int to = lines.end(line);
		int count = 0;
		for (int i = from; i < to; i++) if (file.get(i) == ' ' || file.get(i) == ':') count++;
		int[] ids = new int[count];
		int[] scores = new int[count];
		int next = 0;
		int score = 0;
		for (int at = from; at < to;) {
			int end = at;
			while (end < to && file.get(end) != ' ' && file.get(end) != ':' && file.get(end) != ';') end++;
			if (end < to && file.get(end) == ':') score = number(file, at, end, 10);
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

	/** Where the words that speak for another one stand: three, two and one before it, then one after it. */
	static final int POSITIONS = 4;
	/** The classes of what is no word of this language: any other word, the marks of Context, and nothing at all. */
	private static final int UNKNOWN_CLASS = 0;
	private static final int START_CLASS = 1;
	private static final int BREAK_CLASS = 2;
	private static final int NO_CLASS = 3;

	/** The class of a word around another one, or of a mark of Context; empty when there is none. */
	int classOf(String around) {
		if (around.isEmpty()) return NO_CLASS;
		if (around.equals(Context.START)) return START_CLASS;
		if (around.equals(Context.BREAK)) return BREAK_CLASS;
		int place = placeOf(around);
		return place < 0 ? UNKNOWN_CLASS : classes[place];
	}

	/** Whether the nouns have a class, named by its letter. */
	boolean hasNounClass(String nounClass) {
		return nounClass.length() == 1 && nounClasses.contains(nounClass);
	}

	/** Whether a word is a noun of some class. */
	boolean isNoun(int place) {
		return nouns[place] != 0;
	}

	/** Whether a word is a noun of a class the nouns have (hasNounClass). */
	boolean isNoun(int place, String nounClass) {
		return (nouns[place] >> nounClasses.indexOf(nounClass) & 1) != 0;
	}

	/** How much a class at one position speaks for a word there, in the unit of the scores. */
	int agreement(int position, int around, int place) {
		return grammar.get((position * classCount + around) * classCount + classes[place]);
	}

	/** The place of a lower-case word that may be offered or corrected to, or -1. */
	int placeOf(String word) {
		return placeOf(word.toCharArray(), word.length());
	}

	/** The same for the first letters of an array, so that a spelling to try needs no object of its own. */
	int placeOf(char[] word, int length) {
		int hash = 1;
		for (int i = 0; i < length; i++) {
			char c = word[i];
			if (c < TWO_BYTES) hash = 31 * hash + c;
			else if (c < THREE_BYTES) hash = 31 * (31 * hash + (byte) (0xc0 | c >> 6)) + (byte) (0x80 | c & 0x3f);
			else hash = 31 * (31 * (31 * hash + (byte) (0xe0 | c >> 12)) + (byte) (0x80 | c >> 6 & 0x3f)) + (byte) (0x80 | c & 0x3f);
		}
		hash ^= hash >>> 15;
		for (int slot = hash & (slots.length - 1); slots[slot] != 0; slot = (slot + 1) & (slots.length - 1)) {
			if (isWord(slots[slot] - 1, word, length)) return slots[slot] - 1;
		}
		return -1;
	}

	/** From these letters on, UTF-8 writes two bytes, then three. No word holds a letter that takes four. */
	private static final char TWO_BYTES = 0x80;
	private static final char THREE_BYTES = 0x800;

	private boolean isWord(int place, char[] word, int length) {
		int at = words.starts[place];
		int end = words.starts[place + 1];
		for (int i = 0; i < length; i++) {
			if (at >= end) return false;
			int size = sizeAt(at);
			if (letterAt(at) != word[i]) return false;
			at += size;
		}
		return at == end;
	}

	private int sizeAt(int at) {
		int first = words.bytes[at];
		return first >= 0 ? 1 : (first & 0xe0) == 0xc0 ? 2 : 3;
	}

	private char letterAt(int at) {
		byte[] b = words.bytes;
		int size = sizeAt(at);
		if (size == 1) return (char) b[at];
		if (size == 2) return (char) ((b[at] & 0x1f) << 6 | b[at + 1] & 0x3f);
		return (char) ((b[at] & 0x0f) << 12 | (b[at + 1] & 0x3f) << 6 | b[at + 2] & 0x3f);
	}

	/** The letter of a word at an index, or 0 after its end. */
	char letter(int place, int index) {
		int at = words.starts[place];
		int end = words.starts[place + 1];
		for (int i = 0; i < index && at < end; i++) at += sizeAt(at);
		return at < end ? letterAt(at) : 0;
	}

	/** The order of two words, which is that of their letters. */
	int compareWords(int a, int b) {
		return words.compare(a, b);
	}

	String word(int place) {
		Text text = texts[place & TEXTS - 1];
		if (text == null || text.place != place) texts[place & TEXTS - 1] = text = new Text(place, words.get(place));
		return text.text;
	}

	/** A word read lately. It never changes, so threads that meet on its slot only make it twice. */
	private static final class Text {
		final int place;
		final String text;

		Text(int place, String text) {
			this.place = place;
			this.text = text;
		}
	}

	/** A power of two. Each letter compares some hundred words, nearly all among the first places: the most frequent ones. */
	private static final int TEXTS = 1 << 9;
	private final Text[] texts = new Text[TEXTS];

	/** The places, in order, of the words that are only the start of another one most of the time: « qu » is « qu’ ». */
	private final int[] bareHeads;

	boolean isBareHead(int place) {
		return Arrays.binarySearch(bareHeads, place) >= 0;
	}

	private int[] bareHeads() {
		byte[] mark = bytes(String.valueOf(Letters.APOSTROPHE));
		int[] found = new int[words.count];
		int count = 0;
		for (int place = 0; place < words.count; place++) {
			if (!words.endsWith(place, mark)) continue;
			String whole = words.get(place);
			int head = placeOf(whole.substring(0, whole.length() - 1));
			if (head >= 0 && alone[place] > alone[head]) found[count++] = head;
		}
		Arrays.sort(found, 0, count);
		return Arrays.copyOf(found, count);
	}

	/** The word with its own capitals. */
	String shown(int place) {
		return isShown.get(place) ? shown.get(place) : word(place);
	}

	private void show(int place, String display) {
		shown.put(place, display);
		isShown.set(place);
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

	/** Receives the words of a language one after the other. */
	public interface Visitor {
		/**
		 * @param text The word, in lower case.
		 * @param score Its score without context, in zipf10; 0 for a word no text shows.
		 */
		void word(String text, int score);
	}

	/**
	 * Goes through every known word once: those with a score, then those the dictionary only lists. They are read where
	 * they are, without a list of them all.
	 */
	public void each(Visitor visitor) {
		for (int place = 0; place < words.count; place++) visitor.word(words.get(place), alone[place]);
		ByteBuffer file = lexicon.text;
		byte[] letters = new byte[1 << 7];
		for (int start : lexicon.starts) {
			int at = start;
			while (file.get(at) != '\t') at++;
			for (int end = lineEnd(file, at); at < end;) {
				int length = 0;
				for (at++; at < end && file.get(at) != ' '; at++) {
					if (length == letters.length) letters = Arrays.copyOf(letters, 2 * length);
					letters[length++] = file.get(at);
				}
				if (length > 0 && find(letters, 0, length) < 0) visitor.word(text(letters, 0, length), 0);
			}
		}
	}

	/** Whether a lower-case word exists. */
	public boolean knows(String word) {
		return placeOf(word) >= 0 || isListed(word);
	}

	private boolean isListed(String word) {
		if (word.isEmpty()) return false;
		byte[] start = bytes(word.substring(0, Math.min(2, word.length())));
		int line = lexicon.find(start);
		if (line < 0) return false;
		// The words of a line are between spaces and in order: they are found by halves too.
		ByteBuffer file = lexicon.text;
		int from = lexicon.rest(line, start);
		int to = lexicon.end(line);
		byte[] sought = bytes(word);
		while (from < to) {
			int at = (from + to) >>> 1;
			while (at > from && file.get(at - 1) != ' ') at--;
			int end = at;
			while (end < to && file.get(end) != ' ') end++;
			int order = compare(file, at, end, sought);
			if (order == 0) return true;
			if (order < 0) from = end + 1;
			else to = at;
		}
		return false;
	}

	private static int compare(ByteBuffer file, int from, int to, byte[] word) {
		int shared = Math.min(to - from, word.length);
		for (int i = 0; i < shared; i++) {
			if (file.get(from + i) != word[i]) return (file.get(from + i) & 0xff) - (word[i] & 0xff);
		}
		return to - from - word.length;
	}

	/** The one accented word an unaccented spelling stands for, or null. */
	String accented(String fold) {
		byte[] key = bytes(fold);
		int line = accents.find(key);
		if (line < 0) return null;
		int from = accents.rest(line, key);
		byte[] word = new byte[accents.end(line) - from];
		for (int i = 0; i < word.length; i++) word[i] = accents.text.get(from + i);
		return text(word, 0, word.length);
	}

	/** The first position whose folded word is not before a prefix. */
	int firstFold(byte[] prefix) {
		return firstFold(prefix, prefix.length);
	}

	int firstFold(byte[] prefix, int length) {
		int start = length < 2 ? -1 : startOf(prefix[0], prefix[1]);
		return start < 0 ? firstFold(prefix, length, 0, folds.count, 0) : firstFold(prefix, length, byStart[start], byStart[start + 1], 2);
	}

	/**
	 * Where the folded words of each two first letters begin, one more after « z »: a mistake looked for tries hundreds of
	 * spellings, each of which used to be sought among all the words.
	 */
	private final int[] byStart;
	private static final int LETTERS = 26;

	/** The place of two letters in byStart, or -1 for what is no plain letter. */
	private static int startOf(byte first, byte second) {
		int a = first - 'a';
		int b = second - 'a';
		return a < 0 || a >= LETTERS || b < 0 || b >= LETTERS ? -1 : a * (LETTERS + 1) + b;
	}

	private int[] byStart() {
		int[] found = new int[LETTERS * (LETTERS + 1)];
		byte[] start = new byte[2];
		int from = 0;
		for (int i = 0; i < found.length; i++) {
			start[0] = (byte) ('a' + i / (LETTERS + 1));
			start[1] = (byte) ('a' + i % (LETTERS + 1));
			found[i] = from = firstFold(start, start.length, from, folds.count, 0);
		}
		return found;
	}

	/** @param shared How many first letters every word between the two positions has in common with the prefix. */
	private int firstFold(byte[] prefix, int length, int from, int to, int shared) {
		int low = from;
		int high = to;
		while (low < high) {
			int middle = (low + high) >>> 1;
			if (isBefore(middle, prefix, length, shared)) low = middle + 1;
			else high = middle;
		}
		return low;
	}

	private boolean isBefore(int position, byte[] prefix, int length, int shared) {
		int from = folds.starts[position];
		int own = folds.starts[position + 1] - from;
		for (int i = shared; i < length; i++) {
			if (i == own) return true;
			if (folds.bytes[from + i] != prefix[i]) return folds.bytes[from + i] < prefix[i];
		}
		return false;
	}

	/** Whether a position exists and its folded word starts with a prefix. */
	boolean foldStarts(int position, byte[] prefix) {
		return foldStarts(position, prefix, prefix.length);
	}

	boolean foldStarts(int position, byte[] prefix, int length) {
		return position < folds.count && folds.startsWith(position, prefix, length);
	}

	/** The position after the last one that starts with a prefix, from the first one that does. */
	int endOfFolds(int first, byte[] prefix, int length) {
		int low = first;
		int high = folds.count;
		// Most starts are those of a few words: the end is looked for nearby first.
		for (int step = 1; low + step < high; step *= 2) {
			if (folds.startsWith(low + step, prefix, length)) low += step;
			else high = low + step;
		}
		while (low < high) {
			int middle = (low + high) >>> 1;
			if (folds.startsWith(middle, prefix, length)) low = middle + 1;
			else high = middle;
		}
		return low;
	}

	/** The next position from this one, whole blocks skipped, whose score may reach at least this much. */
	int nextReaching(int position, int least) {
		int at = position;
		while (at < byFold.length && highest[at / BLOCK] < least) at = (at / BLOCK + 1) * BLOCK;
		return at;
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

	/** How many positions there are. */
	int foldCount() {
		return folds.count;
	}

	int foldLength(int position) {
		return folds.starts[position + 1] - folds.starts[position];
	}

	byte foldByte(int position, int index) {
		return folds.bytes[folds.starts[position] + index];
	}
}
