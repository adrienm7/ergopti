// packages/features/dictionary/src/android/engine/Distant.java
package ergopti.dictionary;

/**
 * The words two mistakes away from the typed letters, or one mistake and their
 * accents. Trying every pair of mistakes would make a hundred thousand
 * spellings: the sorted words are walked instead, those that start the same
 * together, and a start already too far takes all its words away with it.
 */
final class Distant {
	/** Added to the cost of each mistake: fewer mistakes win over cheaper ones, and the sum tells how many there are. */
	private static final int ONE = 1 << 10;
	private static final int FAR = 1 << 20;
	private static final int LETTERS = 26;

	/** What it costs to have hit one key for another beside it. */
	interface Slip {
		int cost(char typed, char meant, int index);
	}

	private final KeyNeighbours near;
	private final Slip slip;
	private final int neighbour;
	private final int doubled;
	private final int swapped;
	private final int missing;
	private final int added;

	/**
	 * @param slip What a key beside the right one costs, from where the finger fell.
	 * @param neighbour The same for a letter too many, which a finger between two keys adds.
	 */
	Distant(KeyNeighbours near, Slip slip, int neighbour, int doubled, int swapped, int missing, int added) {
		this.near = near;
		this.slip = slip;
		this.neighbour = ONE + neighbour;
		this.doubled = ONE + doubled;
		this.swapped = ONE + swapped;
		this.missing = ONE + missing;
		this.added = ONE + added;
	}

	/** Keeps the words of a vocabulary at most this many mistakes away, with what the mistakes cost together. */
	void find(Vocabulary vocabulary, byte[] typed, int mistakes, Costs found) {
		int most = (mistakes + 1) * ONE - 1;
		int longest = typed.length + mistakes;
		int[] extra = new int[typed.length];
		// For each letter typed, what it costs to have meant each other one.
		int[][] slips = new int[typed.length][LETTERS];
		for (int i = 0; i < typed.length; i++) {
			extra[i] = extra(typed, i);
			for (int letter = 0; letter < LETTERS; letter++) {
				char hit = (char) typed[i];
				char meant = (char) ('a' + letter);
				slips[i][letter] = hit == meant ? 0 : near.touching(hit, meant) ? ONE + slip.cost(hit, meant, i) : FAR;
			}
		}
		// One row for each letter of the word compared: what it costs to have typed the first letters for its first ones.
		int[][] rows = new int[longest + 1][typed.length + 1];
		for (int i = 0; i < typed.length; i++) rows[0][i + 1] = rows[0][i] + extra[i];
		byte[] word = new byte[longest];
		int shared = 0;
		int count = vocabulary.foldCount();
		for (int at = 0; at < count;) {
			int length = vocabulary.foldLength(at);
			int depth = shared;
			boolean isNear = true;
			while (isNear && depth < length && depth < longest) {
				word[depth] = vocabulary.foldByte(at, depth);
				isNear = row(typed, extra, slips, word, depth, mistakes, rows) <= most;
				depth++;
			}
			if (isNear && length <= longest) {
				int cost = rows[length][typed.length];
				if (cost <= most && length >= typed.length - mistakes) found.keep(vocabulary.placeAtFold(at), cost % ONE);
				at++;
			} else at = vocabulary.endOfFolds(at, word, depth);
			shared = at < count ? Math.min(depth, shared(vocabulary, at, word, depth)) : 0;
		}
	}

	/** How many letters a word starts with that were just compared. */
	private static int shared(Vocabulary vocabulary, int at, byte[] word, int most) {
		int length = Math.min(most, vocabulary.foldLength(at));
		int same = 0;
		while (same < length && vocabulary.foldByte(at, same) == word[same]) same++;
		return same;
	}

	/** What a letter too many costs. */
	private int extra(byte[] typed, int i) {
		char before = i > 0 ? (char) typed[i - 1] : 0;
		char after = i + 1 < typed.length ? (char) typed[i + 1] : 0;
		char c = (char) typed[i];
		if (c == before || c == after) return doubled;
		return near.touching(c, before) || near.touching(c, after) ? neighbour : added;
	}

	/**
	 * Fills the row after one more letter of the word, and answers the least any longer word can cost: two letters
	 * swapped reach over a row.
	 */
	private int row(byte[] typed, int[] extra, int[][] slips, byte[] word, int j, int mistakes, int[][] rows) {
		byte meant = word[j];
		byte previous = j > 0 ? word[j - 1] : 0;
		boolean isTwice = meant == previous;
		boolean wasTwice = j > 1 && previous == word[j - 2];
		int[] last = rows[j];
		int[] row = rows[j + 1];
		int left = isTwice ? doubled : missing;
		// No more letters may be missing or added than there are mistakes: the rest of the row is too far.
		int from = Math.max(0, j - mistakes);
		int to = Math.min(typed.length, j + 1 + mistakes);
		row[from] = from == 0 ? last[0] + left : FAR;
		int least = Math.min(row[from], last[from] + swapped);
		for (int i = from; i < to; i++) {
			// The last row stops one letter before this one.
			int above = i + 1 > j + mistakes ? FAR : last[i + 1];
			int best = Math.min(above + left, row[i] + extra[i]);
			best = Math.min(best, last[i] + slips[i][meant - 'a']);
			if (i > 0 && j > 0 && typed[i] == previous && typed[i - 1] == meant && previous != meant) {
				best = Math.min(best, rows[j - 1][i - 1] + swapped);
				// « lycne » for « lycéen »: the letter written once is the one swapped.
				if (wasTwice && i < j + mistakes) best = Math.min(best, rows[j - 2][i - 1] + doubled + swapped);
			}
			row[i + 1] = best;
			least = Math.min(least, Math.min(best, above + swapped));
		}
		return least;
	}
}
