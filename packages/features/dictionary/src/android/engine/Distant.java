// packages/features/dictionary/src/android/engine/Distant.java
package ergopti.dictionary;

/**
 * The words two mistakes away from the typed letters, or one mistake and their
 * accents. Trying every pair of mistakes would make a hundred thousand
 * spellings: the words are compared with the letters instead, and most of them
 * are out at once by their length and by the letters they do not share.
 */
final class Distant {
	private static final int LETTERS = 26;
	private static final int FAR = 1 << 20;

	private final KeyNeighbours near;
	private final int neighbour;
	private final int doubled;
	private final int swapped;
	private final int missing;
	private final int added;

	Distant(KeyNeighbours near, int neighbour, int doubled, int swapped, int missing, int added) {
		this.near = near;
		this.neighbour = neighbour;
		this.doubled = doubled;
		this.swapped = swapped;
		this.missing = missing;
		this.added = added;
	}

	/** The letters of a text without accents, one bit each. */
	static int signature(byte[] text, int from, int to) {
		int signed = 0;
		for (int i = from; i < to; i++) if (text[i] >= 'a' && text[i] < 'a' + LETTERS) signed |= 1 << (text[i] - 'a');
		return signed;
	}

	/** Keeps the words of a vocabulary at most this many mistakes away, with what the mistakes cost together. */
	void find(Vocabulary vocabulary, byte[] typed, int mistakes, Costs found) {
		int most = mistakes * missing;
		int mine = signature(typed, 0, typed.length);
		int[][] rows = new int[3][typed.length + 1];
		int[] extra = new int[typed.length];
		for (int i = 0; i < typed.length; i++) extra[i] = extra(typed, i);
		int[] signatures = vocabulary.signatures();
		for (int at = 0; at < signatures.length; at++) {
			if (Integer.bitCount(signatures[at] ^ mine) > 2 * mistakes) continue;
			if (Math.abs(vocabulary.foldLength(at) - typed.length) > mistakes) continue;
			int cost = cost(vocabulary, at, typed, extra, most, rows);
			if (cost <= most) found.keep(vocabulary.placeAtFold(at), cost);
		}
	}

	/** What a letter too many costs. */
	private int extra(byte[] typed, int i) {
		char before = i > 0 ? (char) typed[i - 1] : 0;
		char after = i + 1 < typed.length ? (char) typed[i + 1] : 0;
		char c = (char) typed[i];
		if (c == before || c == after) return doubled;
		return near.touching(c, before) || near.touching(c, after) ? neighbour : added;
	}

	/** What it costs to have typed these letters for a word; anything above `most` when it is too far. */
	private int cost(Vocabulary vocabulary, int at, byte[] typed, int[] extra, int most, int[][] rows) {
		int length = vocabulary.foldLength(at);
		int[] before = rows[0];
		int[] last = rows[1];
		int[] row = rows[2];
		last[0] = 0;
		for (int i = 0; i < typed.length; i++) last[i + 1] = last[i] + extra[i];
		for (int j = 0; j < length; j++) {
			byte meant = vocabulary.foldByte(at, j);
			byte previous = j > 0 ? vocabulary.foldByte(at, j - 1) : 0;
			boolean twice = meant == previous || (j + 1 < length && meant == vocabulary.foldByte(at, j + 1));
			int left = twice ? doubled : missing;
			int least = row[0] = last[0] + left;
			for (int i = 0; i < typed.length; i++) {
				int best = Math.min(last[i + 1] + left, row[i] + extra[i]);
				byte c = typed[i];
				if (c == meant) best = Math.min(best, last[i]);
				else {
					if (near.touching((char) c, (char) meant)) best = Math.min(best, last[i] + neighbour);
					if (i > 0 && j > 0 && c == previous && typed[i - 1] == meant) best = Math.min(best, before[i - 1] + swapped);
				}
				row[i + 1] = best;
				least = Math.min(least, best);
			}
			if (least > most) return FAR;
			int[] free = before;
			before = last;
			last = row;
			row = free;
		}
		return last[typed.length];
	}
}
