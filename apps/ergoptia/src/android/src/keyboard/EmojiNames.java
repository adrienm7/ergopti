package keyboard;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;

/**
 * The words that name the emojis, in every language, each once and in order, then the places where it stands:
 * emoji-names.mjs writes them. A search looks its words up instead of reading the names of two thousand emojis.
 */
final class EmojiNames {

	/** The places of an emoji: one for each language of its names, then its keywords. */
	private static final int SLOTS = Shared.Tuning.EMOJI_NAMES_SLOTS;
	/** The keywords, among the slots of an emoji that found() gives as bits. */
	static final int KEYWORDS = 1 << (SLOTS - 1);
	private static final int MORE = 1 << Shared.Tuning.EMOJI_NAMES_BITS,
		LOW = 0xff;

	private final int emojis, words;
	/** The letters of all the words, and where each word begins. */
	private final byte[] letters;
	private final int[] starts;
	/** The places of all the words, and where those of each begin. */
	private final char[] places;
	private final int[] at;
	/** How many words each name has. */
	private final byte[] lengths;

	EmojiNames(byte[] file, int emojis) {
		ByteBuffer in = ByteBuffer.wrap(file);
		this.emojis = in.getInt();
		if (this.emojis != emojis) throw new IllegalArgumentException(this.emojis + " names for " + emojis + " emojis");
		words = in.getInt();
		int tails = in.getInt(),
			counts = in.getInt();
		places = new char[in.getInt()];
		int high = in.position(),
			shared = high + words,
			added = shared + words,
			count = added + words,
			tail = file.length - tails,
			low = tail - words;
		starts = new int[words + 1];
		for (int i = 0; i < words; i++) starts[i + 1] = starts[i] + (file[shared + i] & LOW) + (file[added + i] & LOW);
		letters = new byte[starts[words]];
		at = new int[words + 1];
		lengths = new byte[emojis * SLOTS];
		ByteBuffer many = in.duplicate(),
			gaps = in.duplicate();
		many.position(count);
		gaps.position(count + counts);
		for (int i = 0; i < words; i++) {
			int same = file[shared + i] & LOW,
				own = file[added + i] & LOW;
			if (i > 0) System.arraycopy(letters, starts[i - 1], letters, starts[i], same);
			System.arraycopy(file, tail, letters, starts[i] + same, own);
			tail += own;
			at[i + 1] = at[i] + small(many);
			int place = ((file[high + i] & LOW) << 8) | (file[low + i] & LOW);
			for (int k = at[i]; k < at[i + 1]; k++) {
				if (k > at[i]) place += small(gaps);
				places[k] = (char) place;
				lengths[place]++;
			}
		}
	}

	/** A number in seven bits to a byte, the lowest first. */
	private static int small(ByteBuffer in) {
		int r = 0;
		for (int shift = 0; ; shift += Shared.Tuning.EMOJI_NAMES_BITS) {
			int b = in.get();
			r |= (b & (MORE - 1)) << shift;
			if ((b & MORE) == 0) return r;
		}
	}

	/** The first word that does not come before this one, or before all those that begin so. */
	private int first(byte[] word, boolean after) {
		int low = 0,
			high = words;
		while (low < high) {
			int middle = (low + high) >>> 1,
				order = order(middle, word);
			if (order < 0 || (after && order == 0)) low = middle + 1;
			else high = middle;
		}
		return low;
	}

	/** How a word stands next to these first letters: before, beginning so, or after. */
	private int order(int word, byte[] start) {
		int from = starts[word],
			length = starts[word + 1] - from;
		for (int i = 0; i < start.length; i++) {
			if (i == length) return -1;
			int apart = (letters[from + i] & LOW) - (start[i] & LOW);
			if (apart != 0) return apart;
		}
		return 0;
	}

	private boolean is(int word, byte[] text) {
		return word < words && starts[word + 1] - starts[word] == text.length && order(word, text) == 0;
	}

	/**
	 * Whether this word names an emoji by itself: a name of one word, or a keyword when those count. Each letter typed
	 * asks, and nearly always it does not: nothing else is made to say so.
	 */
	boolean alone(String word, boolean keywords) {
		byte[] text = word.getBytes(StandardCharsets.UTF_8);
		int i = first(text, false);
		if (is(i, text)) for (int k = at[i]; k < at[i + 1]; k++) if (
			places[k] % SLOTS == SLOTS - 1 ? keywords : lengths[places[k]] == 1
		) return true;
		return false;
	}

	/** In which slots each emoji has this word, one bit for each; or a word that begins so. */
	byte[] found(String word, boolean whole) {
		byte[] text = word.getBytes(StandardCharsets.UTF_8),
			r = new byte[emojis];
		int from = first(text, false),
			to = !whole ? first(text, true) : is(from, text) ? from + 1 : from;
		for (int k = at[from]; k < at[to]; k++) r[places[k] / SLOTS] |= (byte) (1 << (places[k] % SLOTS));
		return r;
	}

	/** How many words the shortest of these names of an emoji has; the most there is when they are only keywords. */
	int length(int emoji, int slots) {
		int least = Integer.MAX_VALUE;
		for (int slot = 0; slot < SLOTS - 1; slot++) if ((slots & (1 << slot)) != 0) least = Math.min(
			least,
			lengths[emoji * SLOTS + slot]
		);
		return least;
	}
}
