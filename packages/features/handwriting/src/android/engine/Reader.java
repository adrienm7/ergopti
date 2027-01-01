// packages/features/handwriting/src/android/engine/Reader.java
package ergopti.handwriting;

import java.text.Normalizer;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;

/**
 * Reads ink: the network tells the signs of each frame, then the words of the languages choose among what it saw. A word is
 * walked letter after letter, and left as soon as the best it could still give is worse than what was found.
 */
public final class Reader {

	/** What one point of the score of a word gives, and what a word no language knows costs. */
	private static final float SCORE = (float) Figures.READER_SCORE,
		UNKNOWN = (float) Figures.READER_UNKNOWN;
	/** What an accent left out costs, and a capital where none was expected. */
	private static final float BARE = (float) Figures.READER_BARE,
		CAPITAL = (float) Figures.READER_CAPITAL;
	/** A word this much worse than the best one found is not looked for. */
	private static final float BEAM = (float) Figures.READER_BEAM,
		NEVER = (float) Figures.READER_NEVER;
	private static final int LONGEST = Figures.READER_LONGEST;
	private static final char APOSTROPHE = '’',
		TYPED = '\'',
		SPACE = ' ';

	/** One way to read a word, and what it costs: the least is the likeliest. */
	public static final class Reading {

		public final String text;
		public final float cost;
		/** How many letters what is elided takes, its apostrophe included: 2 in « l’eau », else 0. */
		public final int elided;

		Reading(String text, float cost, int elided) {
			this.text = text;
			this.cost = cost;
			this.elided = elided;
		}
	}

	/** One word of the ink: its readings, the likeliest first, and where it stands. */
	public static final class Word {

		public final List<Reading> readings;
		/** Whether a space comes before it, and from where to where it goes, in the unit of the ink. */
		public final boolean apart;
		public final double left, right;

		Word(List<Reading> readings, boolean apart, double left, double right) {
			this.readings = readings;
			this.apart = apart;
			this.left = left;
			this.right = right;
		}
	}

	private static final Comparator<Reading> BEST_FIRST = new Comparator<Reading>() {
		public int compare(Reading a, Reading b) {
			int by = Float.compare(a.cost, b.cost);
			return by != 0 ? by : a.text.compareTo(b.text);
		}
	};

	private final Net net;
	private final int outputs;

	/** The page being read: what each sign costs at each frame. */
	private float[] costs;
	/** The part of it being read, and the least that the frames after each one cost. */
	private int from, frames;
	private float[] rest;
	/** By depth: what the letters so far cost when the last one, or nothing, is at each frame. */
	private float[][] on, off;
	private final char[] path = new char[LONGEST];
	private final List<Reading> found = new ArrayList<Reading>();
	private float limit;
	private int most;
	private Tree tree;
	/** While what is elided is walked, the words that may follow it; then how many letters it took. */
	private Tree words;
	private int elided;

	/** @param model What train_handwriting.py wrote. */
	public Reader(byte[] model) {
		net = new Net(model);
		outputs = net.signs.length();
	}

	/**
	 * The words of this ink, from first to last.
	 *
	 * @param least The smallest height a small letter may have, in the unit of the ink.
	 * @param most How many readings of each word are wanted.
	 */
	public List<Word> read(Ink ink, double least, int most, Tree... trees) {
		List<Word> r = new ArrayList<Word>();
		if (ink.isEmpty()) return r;
		Frames all = new Frames(ink.strokes(), least);
		costs = net.read(all);
		for (int i = 0; i < costs.length; i++) costs[i] = -costs[i];
		this.most = most;
		int n = all.count,
			start = 0;
		int[] signs = new int[n];
		for (int t = 0; t < n; t++) for (int s = 1; s < outputs; s++) if (cost(t, s) < cost(t, signs[t])) signs[t] = s;
		// A space ends a word; so do its frames, which belong to none.
		for (int t = 0; t <= n; t++) {
			if (t < n && net.signs.charAt(signs[t]) != SPACE) continue;
			List<Reading> readings = word(signs, start, t, trees);
			if (!readings.isEmpty()) {
				double[] sides = sides(all, start, t);
				r.add(new Word(readings, !r.isEmpty(), sides[0], sides[1]));
			}
			start = t + 1;
		}
		costs = null;
		return r;
	}

	private static double[] sides(Frames all, int from, int to) {
		double left = all.xs[from],
			right = left;
		for (int t = from; t < to; t++) {
			left = Math.min(left, all.xs[t]);
			right = Math.max(right, all.xs[t]);
		}
		return new double[] { left, right };
	}

	private float cost(int frame, int sign) {
		return costs[frame * outputs + sign];
	}

	/** The readings of what stands between two spaces: its letters by the words, its digits and signs as they are. */
	private List<Reading> word(int[] signs, int start, int end, Tree[] trees) {
		List<Reading> r = null;
		int t = start;
		while (t < end) {
			while (t < end && signs[t] == 0) t++;
			if (t == end) break;
			int first = t,
				last = t,
				letters = 0,
				digits = 0;
			boolean worded = isWord(signs[t]);
			for (; t < end; t++) {
				if (signs[t] == 0) continue;
				if (isWord(signs[t]) != worded) break;
				last = t;
				if (Character.isDigit(net.signs.charAt(signs[t]))) digits++;
				else letters++;
			}
			List<Reading> part = part(signs, first, worded ? Math.max(last + 1, t) : last + 1, worded && letters >= digits, trees);
			r = r == null ? part : joined(r, part);
		}
		return r == null ? Collections.<Reading>emptyList() : r;
	}

	/** Whether a sign may stand in a word: a letter, its accent, an apostrophe or a digit. */
	private boolean isWord(int sign) {
		char c = net.signs.charAt(sign);
		return Character.isLetterOrDigit(c) || Character.getType(c) == Character.NON_SPACING_MARK || c == TYPED;
	}

	private List<Reading> joined(List<Reading> a, List<Reading> b) {
		List<Reading> r = new ArrayList<Reading>();
		for (Reading x : a) for (Reading y : b) r.add(new Reading(x.text + y.text, x.cost + y.cost, 0));
		Collections.sort(r, BEST_FIRST);
		return new ArrayList<Reading>(r.subList(0, Math.min(most, r.size())));
	}

	private List<Reading> part(int[] signs, int start, int end, boolean words, Tree[] trees) {
		StringBuilder b = new StringBuilder();
		float cost = 0;
		int before = 0;
		for (int t = start; t < end; t++) {
			cost += cost(t, signs[t]);
			if (signs[t] != before && signs[t] != 0) b.append(net.signs.charAt(signs[t]));
			before = signs[t];
		}
		String seen = Normalizer.normalize(b, Normalizer.Form.NFC).replace(TYPED, APOSTROPHE);
		found.clear();
		if (!words) {
			found.add(new Reading(seen, cost, 0));
			return new ArrayList<Reading>(found);
		}
		limit = NEVER;
		keep(seen, cost + UNKNOWN);
		look(start, end, trees);
		Collections.sort(found, BEST_FIRST);
		List<Reading> r = new ArrayList<Reading>();
		for (Reading one : found.subList(0, Math.min(2 * most, found.size()))) r.add(one.text.equals(seen) ? one : written(one));
		Collections.sort(r, BEST_FIRST);
		List<Reading> once = new ArrayList<Reading>();
		for (Reading one : r) {
			boolean known = false;
			for (Reading other : once) known |= other.text.equals(one.text);
			if (!known && once.size() < most) once.add(one);
		}
		return once;
	}

	/** Looks for the words in these frames. */
	private void look(int start, int end, Tree[] trees) {
		from = start;
		frames = end - start;
		rest = new float[frames + 1];
		for (int t = frames - 1; t >= 0; t--) {
			float least = NEVER;
			for (int s = 0; s < outputs; s++) least = Math.min(least, cost(from + t, s));
			rest[t] = rest[t + 1] + least;
		}
		if (on == null || on[0].length < frames + 1) {
			on = new float[LONGEST + Figures.READER_SPARE][frames + 1];
			off = new float[LONGEST + Figures.READER_SPARE][frames + 1];
		}
		begin();
		for (Tree one : trees) {
			tree = one;
			walk(0, 0, 0, 0);
			if (one.heads() == null) continue;
			words = one;
			tree = one.heads();
			walk(0, 0, 0, 0);
			words = null;
		}
	}

	/** Before the first letter, where place 0 is before the first frame. */
	private void begin() {
		Arrays.fill(on[0], 0, frames + 1, NEVER);
		off[0][0] = 0;
		for (int t = 1; t <= frames; t++) off[0][t] = off[0][t - 1] + cost(from + t - 1, 0);
	}

	/**
	 * @param row Where the costs of the letters so far are.
	 * @param last The sign that ended them, 0 when another may follow without a pause.
	 */
	private void walk(int node, int deep, int row, int last) {
		int score = tree.score(node);
		if (score > 0 && words != null) {
			Tree heads = tree;
			tree = words;
			words = null;
			elided = deep;
			walk(0, deep, row, last);
			elided = 0;
			words = tree;
			tree = heads;
			return;
		}
		if (score > 0) keep(new String(path, 0, deep), Math.min(on[row][frames], off[row][frames]) - SCORE * score);
		if (deep == LONGEST) return;
		for (int c = tree.children(node), end = tree.children(node + 1); c < end; c++) {
			char letter = tree.letter(c);
			int sign = add(letter, row, last, true);
			if (sign < 0 || bound(row + 1) - SCORE * tree.best(c) > limit) continue;
			path[deep] = letter;
			walk(c, deep + 1, row + 1, sign);
		}
	}

	/** The least that what follows may cost. */
	private float bound(int row) {
		float least = NEVER;
		for (int t = 0; t <= frames; t++) least = Math.min(least, Math.min(on[row][t], off[row][t]) + rest[t]);
		return least;
	}

	/**
	 * Adds a letter after those of a row, in the next one; -1 when the network has no such sign.
	 *
	 * @param either Whether its capital may stand for it.
	 */
	private int add(char letter, int row, int last, boolean either) {
		if (letter == APOSTROPHE) letter = TYPED;
		int sign = net.signs.indexOf(letter),
			mark = 0;
		if (sign < 0) {
			String parts = Normalizer.normalize(String.valueOf(letter), Normalizer.Form.NFD);
			sign = net.signs.indexOf(parts.charAt(0));
			mark = parts.length() == 2 ? net.signs.indexOf(parts.charAt(1)) : -1;
			if (sign < 0 || mark < 0) return -1;
		}
		char capital = Character.toUpperCase(net.signs.charAt(sign));
		int other = either ? net.signs.indexOf(capital) : -1;
		sign(sign, other < 0 ? sign : other, row, row + 1, last);
		if (mark == 0) return sign;
		// The accent is after its letter, or was not written at all.
		int apart = on.length - 1;
		sign(mark, mark, row + 1, apart, sign);
		for (int t = 0; t <= frames; t++) {
			on[row + 1][t] = Math.min(on[row + 1][t] + BARE, on[apart][t]);
			off[row + 1][t] = Math.min(off[row + 1][t] + BARE, off[apart][t]);
		}
		return 0;
	}

	private void sign(int sign, int other, int row, int to, int last) {
		float[] before = on[row],
			paused = off[row],
			here = on[to],
			after = off[to];
		here[0] = after[0] = NEVER;
		boolean again = sign == last;
		for (int t = 1, at = from * outputs; t <= frames; t++, at += outputs) {
			float begun = again ? paused[t - 1] : Math.min(paused[t - 1], before[t - 1]);
			here[t] = Math.min(here[t - 1], begun) + Math.min(costs[at + sign], costs[at + other]);
			after[t] = Math.min(after[t - 1], here[t - 1]) + costs[at];
		}
	}

	private void keep(String word, float cost) {
		if (cost >= limit) return;
		for (int i = 0; i < found.size(); i++) if (found.get(i).text.equals(word)) {
			if (found.get(i).cost <= cost) return;
			found.remove(i);
			break;
		}
		found.add(new Reading(word, cost, elided));
		Collections.sort(found, BEST_FIRST);
		while (found.size() > 2 * most) found.remove(found.size() - 1);
		limit = Math.min(limit, found.get(0).cost + BEAM);
		if (found.size() == 2 * most) limit = Math.min(limit, found.get(found.size() - 1).cost);
	}

	/** The word as it was written: in small letters, with a capital, or all in capitals. */
	private Reading written(Reading one) {
		String word = one.text,
			title = word.substring(0, 1).toUpperCase(java.util.Locale.ROOT) + word.substring(1),
			upper = word.toUpperCase(java.util.Locale.ROOT);
		float small = exactly(word),
			big = exactly(title) + CAPITAL,
			all = word.length() == 1 ? NEVER : exactly(upper) + CAPITAL,
			least = Math.min(small, Math.min(big, all));
		// What the word itself gave, whatever its letters look like.
		float given = one.cost - loosely(word);
		return new Reading(least == small ? word : least == big ? title : upper, least + given, one.elided);
	}

	private float exactly(String word) {
		return along(word, false);
	}

	private float loosely(String word) {
		return along(word, true);
	}

	private float along(String word, boolean either) {
		int last = 0;
		for (int i = 0; i < word.length(); i++) {
			last = add(word.charAt(i), i, last, either);
			if (last < 0) return NEVER;
		}
		return Math.min(on[word.length()][frames], off[word.length()][frames]);
	}
}
