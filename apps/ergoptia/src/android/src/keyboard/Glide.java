package keyboard;

import ergopti.dictionary.Letters;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collection;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;
import java.util.TreeSet;

/**
 * Which word a finger drew over the keys, on any layout. Each key of a word must lie near the trace, in order, and the trace
 * near the lines between them; what the words share at their beginning is computed once. The distances are in key widths.
 * Its figures were set on the public traces of FUTO: see the page on swipe typing of the touch-keyboard package.
 */
final class Glide {

	/** The points a trace is cut into, at equal distances. */
	private static final int POINTS = 32;
	/** How far a finger passes from a key, how far it strays from the line between two, and how far it starts and ends. */
	private static final float KEY = .6f,
		LINE = .75f,
		END = .6f;
	/** What a key width of trace that a word does not explain costs, and what a point of the score of a word gives. */
	private static final float EXCESS = .5f,
		SCORE = .12f;
	/** A word this much worse than the best one found is not looked for. */
	private static final float BEAM = 8,
		NEVER = 1e18f;
	/** Longer words are not drawn. */
	private static final int LONGEST = 32;

	/** Where the keys are: the middle of the one that writes a letter, x then y; null when none does. */
	interface Keys {
		float[] of(char letter);
	}

	static final class Found {

		final String word;
		final float cost;
		/** How many letters what is elided takes, its apostrophe included: 2 in « c'est », else 0. */
		final int elided;

		Found(String word, float cost, int elided) {
			this.word = word;
			this.cost = cost;
			this.elided = elided;
		}
	}

	/** Words by their letters, in arrays: the children of a node follow one another, and end where those of the next begin. */
	static final class Tree implements ergopti.handwriting.Tree {

		private final char[] letters;
		private final int[] children;
		/** The score of the word that ends there, 0 for none, and the best one from there on. */
		private final byte[] scores, best;
		/** What may be elided before these words, each with its apostrophe, or null. */
		private Tree heads;

		/** @param words In the order of String, in small letters, each once. */
		Tree(String[] words, byte[] scored) {
			int most = 1;
			for (int i = 0; i < words.length; i++) most += words[i].length() - (i == 0 ? 0 : shared(words[i - 1], words[i]));
			letters = new char[most];
			children = new int[most + 1];
			scores = new byte[most];
			best = new byte[most];
			// The words of each node, from first to last, while the tree is made from its root down.
			int[] from = new int[most],
				to = new int[most],
				deep = new int[most];
			to[0] = words.length;
			int made = 1;
			for (int n = 0; n < made; n++) {
				int i = from[n],
					end = to[n],
					d = deep[n];
				children[n] = made;
				if (i < end && words[i].length() == d) scores[n] = scored[i++];
				while (i < end) {
					char c = words[i].charAt(d);
					int first = i;
					while (i < end && words[i].charAt(d) == c) i++;
					letters[made] = c;
					from[made] = first;
					to[made] = i;
					deep[made++] = d + 1;
				}
			}
			children[made] = made;
			for (int n = made - 1; n >= 0; n--) {
				best[n] = scores[n];
				for (int k = children[n]; k < children[n + 1]; k++) if (best[k] > best[n]) best[n] = best[k];
			}
		}

		/** @param elisions What loses its vowel before a word of this tree: « c », « qu ». */
		Tree after(Collection<String> elisions) {
			String[] all = new TreeSet<String>(elisions).toArray(new String[0]);
			for (int i = 0; i < all.length; i++) all[i] += Letters.APOSTROPHE;
			Arrays.sort(all);
			byte[] promise = new byte[all.length];
			// What follows may be the best word there is.
			Arrays.fill(promise, best[0]);
			heads = all.length == 0 || best[0] == 0 ? null : new Tree(all, promise);
			return this;
		}

		@Override
		public int children(int node) {
			return children[node];
		}

		@Override
		public char letter(int node) {
			return letters[node];
		}

		@Override
		public int score(int node) {
			return scores[node];
		}

		@Override
		public int best(int node) {
			return best[node];
		}

		@Override
		public Tree heads() {
			return heads;
		}

		private static int shared(String a, String b) {
			int i = 0;
			while (i < a.length() && i < b.length() && a.charAt(i) == b.charAt(i)) i++;
			return i;
		}
	}

	private final float[] px = new float[POINTS],
		py = new float[POINTS];
	private final float[][] costs = new float[LONGEST + 1][POINTS];
	private final char[] path = new char[LONGEST];
	private final List<Found> found = new ArrayList<Found>();
	private float step, total, limit;
	private Tree tree;
	/** While what is elided is walked, the words that may follow it; how many letters it took, and what it costs. */
	private Tree words;
	private int elided;
	private String after;
	private float extra;
	private Keys keys;
	private int most;

	/** The words this trace may be, the likeliest first. */
	List<Found> find(float[] x, float[] y, int n, Keys keys, int most, Tree... trees) {
		this.keys = keys;
		this.most = most;
		found.clear();
		limit = NEVER;
		cut(x, y, n);
		for (Tree t : trees) {
			begin(t);
			if (t.heads == null) continue;
			words = t;
			begin(t.heads);
			words = null;
		}
		sort();
		while (found.size() > most) found.remove(found.size() - 1);
		return new ArrayList<Found>(found);
	}

	private void begin(Tree t) {
		tree = t;
		for (int c = t.children[0]; c < t.children[1]; c++) {
			char l = t.letters[c];
			begin(c, l, keys.of(l));
			char plain = plain(l);
			if (plain != l) begin(c, l, keys.of(plain));
		}
	}

	private void begin(int node, char letter, float[] key) {
		if (key == null) return;
		float[] d = costs[0];
		Arrays.fill(d, NEVER);
		d[0] = near(0, key, END);
		path[0] = letter;
		walk(node, key, 1, 0);
	}

	/** @param length That of the lines between the keys so far. */
	private void walk(int node, float[] key, int deep, float length) {
		float[] d = costs[deep - 1];
		int score = tree.scores[node];
		if (score > 0 && words != null) {
			elide(key, deep, length);
			return;
		}
		if (score > 0 && deep > 1) {
			float c = d[POINTS - 1] + near(POINTS - 1, key, END) + EXCESS * Math.abs(total - length) - SCORE * score + extra;
			if (c < limit) keep(new String(path, 0, deep), c);
		}
		next(node, key, deep, length);
	}

	/** What is elided ends there: a word follows, from its first letter. */
	private void elide(float[] key, int deep, float length) {
		Tree heads = tree,
			words = this.words;
		tree = words;
		this.words = null;
		elided = deep;
		after = after(new String(path, 0, deep - 1));
		extra = SCORE * Shared.Drawn.ELISION;
		next(0, key, deep, length);
		extra = 0;
		elided = 0;
		this.words = words;
		tree = heads;
	}

	/** The first letters a word may have after this elision. */
	private static String after(String elided) {
		for (int i = 0; i < Shared.Drawn.ONLY_ELISION.length; i++) if (
			Shared.Drawn.ONLY_ELISION[i].equals(elided)
		) return Shared.Drawn.ONLY_AFTER[i];
		return Shared.Drawn.AFTER_ELISION;
	}

	/** The letters that may follow. */
	private void next(int node, float[] key, int deep, float length) {
		if (deep == LONGEST) return;
		float[] d = costs[deep - 1];
		float least = NEVER;
		for (float v : d) if (v < least) least = v;
		for (int c = tree.children[node]; c < tree.children[node + 1]; c++) {
			if (least - SCORE * tree.best[c] + extra > limit) continue;
			if (deep == elided && after.indexOf(plain(tree.letters[c])) < 0) continue;
			char l = tree.letters[c],
				plain = plain(l);
			path[deep] = l;
			float[] own = keys.of(l),
				bare = plain == l ? null : keys.of(plain);
			// A sign without a key, like an apostrophe, is not drawn.
			if (own == null && bare == null) {
				System.arraycopy(d, 0, costs[deep], 0, POINTS);
				walk(c, key, deep + 1, length);
				continue;
			}
			if (own != null) line(c, key, own, deep, length);
			if (bare != null) line(c, key, bare, deep, length);
		}
	}

	/** The finger goes from one key to another. */
	private void line(int node, float[] from, float[] to, int deep, float length) {
		float[] d = costs[deep - 1],
			e = costs[deep];
		float sx = to[0] - from[0],
			sy = to[1] - from[1],
			square = sx * sx + sy * sy;
		// A letter doubled is one place for the finger.
		if (square < 1e-6f) {
			System.arraycopy(d, 0, e, 0, POINTS);
			walk(node, to, deep + 1, length);
			return;
		}
		float low = NEVER,
			sum = 0,
			most = limit + SCORE * tree.best[node] - extra;
		boolean any = false;
		for (int i = 0; i < POINTS; i++) {
			float x = px[i] - from[0],
				y = py[i] - from[1],
				t = Math.max(0, Math.min(1, (x * sx + y * sy) / square)),
				a = x - t * sx,
				b = y - t * sy;
			sum += ((a * a + b * b) / (2 * LINE * LINE)) * step;
			low = Math.min(low, d[i] - sum);
			e[i] = low + sum + near(i, to, KEY);
			any |= e[i] < most;
		}
		if (any) walk(node, to, deep + 1, length + (float) Math.sqrt(square));
	}

	private float near(int i, float[] key, float wide) {
		float a = px[i] - key[0],
			b = py[i] - key[1];
		return (a * a + b * b) / (2 * wide * wide);
	}

	private void keep(String word, float cost) {
		for (int i = 0; i < found.size(); i++) if (found.get(i).word.equals(word)) {
			if (found.get(i).cost <= cost) return;
			found.remove(i);
			break;
		}
		found.add(new Found(word, cost, elided));
		limit = Math.min(limit, cost + BEAM);
		if (found.size() < 4 * most) return;
		sort();
		while (found.size() > most) found.remove(found.size() - 1);
		limit = Math.min(limit, found.get(most - 1).cost);
	}

	private void sort() {
		Collections.sort(
			found,
			new Comparator<Found>() {
				public int compare(Found a, Found b) {
					return Float.compare(a.cost, b.cost);
				}
			}
		);
	}

	private static char plain(char c) {
		if (c < 128) return c;
		if (c >= PLAIN.length) return bare(c);
		if (PLAIN[c] == 0) PLAIN[c] = bare(c);
		return PLAIN[c];
	}

	private static char bare(char c) {
		return Words.fold(String.valueOf(c)).charAt(0);
	}

	/** The Latin letters without their accents, each once it was met: a trace asks for thousands of them. */
	private static final char[] PLAIN = new char['\u0250'];

	/** The same trace with points at equal distances. */
	private void cut(float[] x, float[] y, int n) {
		total = 0;
		for (int i = 1; i < n; i++) total += (float) Math.hypot(x[i] - x[i - 1], y[i] - y[i - 1]);
		step = total / (POINTS - 1);
		px[0] = x[0];
		py[0] = y[0];
		int j = 1;
		float gone = 0;
		for (int i = 1; i < n; i++) {
			float len = (float) Math.hypot(x[i] - x[i - 1], y[i] - y[i - 1]);
			for (; j < POINTS && len > 0 && gone + len >= j * step; j++) {
				float t = (j * step - gone) / len;
				px[j] = x[i - 1] + t * (x[i] - x[i - 1]);
				py[j] = y[i - 1] + t * (y[i] - y[i - 1]);
			}
			gone += len;
		}
		for (; j < POINTS; j++) {
			px[j] = x[n - 1];
			py[j] = y[n - 1];
		}
	}
}
