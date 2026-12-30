package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.util.Log;
import java.io.File;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.concurrent.Callable;
import java.util.concurrent.FutureTask;

/**
 * The words written by drawing them over the keys: which one was drawn, told by the trace (Glide) and by the words before.
 * The words of the languages are only read when the user turned this on, and leave the memory when it is turned off.
 */
final class Drawn {

	static final String ON = "glideWords";
	/** The words the trace proposes, among which the words before choose. */
	private static final int MOST = 10,
		EXPECTED = 60;
	/** What one point of the score of an expected word gives, and what being expected at all gives, in points. */
	private static final float EXPECTS = .12f;
	private static final int AT_ALL = 5;
	/** The score of a word no text of the frequencies holds. */
	private static final byte RARE = 5,
		/** Those of a word the user types often, and of a name. */
		OFTEN = 45,
		NAME = 25;

	private final Context c;
	private final Glide glide = new Glide();
	private FutureTask<Glide.Tree[]> trees;

	/** Words that come from the user: a tree of small letters, and how each is written. */
	private static final class Own {

		/** The list they were made from, to know when another one came. */
		final Object from;
		final Glide.Tree tree;
		final Map<String, String> written = new HashMap<String, String>();

		Own(Object from, Iterable<String> words, byte score) {
			this.from = from;
			for (String w : words) {
				String l = Hotstrings.lower(w);
				// The first one is the most used.
				if (!written.containsKey(l)) written.put(l, w);
			}
			String[] all = written.keySet().toArray(new String[0]);
			Arrays.sort(all);
			byte[] scores = new byte[all.length];
			Arrays.fill(scores, score);
			tree = new Glide.Tree(all, scores);
		}
	}

	private Own typed, named;

	/** What the user types often and the names it may offer; made again only when they changed. */
	void own(List<String> often, Names names) {
		if (typed == null || !typed.from.equals(often)) typed = new Own(often, often, OFTEN);
		if (named == null || named.from != names) named = new Own(names, names.each(), NAME);
	}

	/** Lets go of every word: refresh() reads them again. */
	void release() {
		trees = null;
		disown();
	}

	/** Keeps none of them in memory. */
	void disown() {
		typed = named = null;
	}

	Drawn(Context c) {
		this.c = c;
	}

	static boolean on(SharedPreferences p) {
		return p.getBoolean(ON, false);
	}

	/** Reads the words, or lets them go; `changed` when the languages did. */
	void refresh(boolean changed) {
		if (!on(Store.prefs(c))) {
			trees = null;
			disown();
			return;
		}
		if (trees != null && !changed) return;
		trees = new FutureTask<Glide.Tree[]>(
			new Callable<Glide.Tree[]>() {
				public Glide.Tree[] call() {
					List<Glide.Tree> r = new ArrayList<Glide.Tree>();
					for (String[] l : Languages.ALL) {
						File words = Languages.stored(c, l[0]);
						if (words != null && Predictor.uses(c, l[0])) try {
							r.add(read(words));
						} catch (IOException | RuntimeException e) {
							// Of another version of the app: its own words are on their way, and are read when they arrive.
							Log.w("Clavier", "drawn words of " + l[0], e);
						}
					}
					return r.toArray(new Glide.Tree[0]);
				}
			}
		);
		new Thread(trees, "drawn words").start();
	}

	/** The likeliest words first; none when nothing looks like the trace. */
	List<String> find(float[] x, float[] y, int n, Glide.Keys keys, String before, Predictor words) {
		List<String> r = new ArrayList<String>();
		if (trees == null) return r;
		final Map<String, Float> costs = new HashMap<String, Float>();
		Glide.Tree[] of = Store.waited(trees);
		if (typed != null) {
			of = Arrays.copyOf(of, of.length + 2);
			of[of.length - 2] = typed.tree;
			of[of.length - 1] = named.tree;
		}
		for (Glide.Found f : glide.find(x, y, n, keys, MOST, of)) {
			r.add(f.word);
			costs.put(f.word, f.cost);
		}
		Map<String, Integer> next = words.expected(before, EXPECTED);
		int least = Integer.MAX_VALUE;
		for (int s : next.values()) least = Math.min(least, s);
		for (Map.Entry<String, Integer> e : next.entrySet()) {
			Float cost = costs.get(e.getKey());
			if (cost != null) costs.put(e.getKey(), cost - EXPECTS * (e.getValue() - least + AT_ALL));
		}
		Collections.sort(
			r,
			new Comparator<String>() {
				public int compare(String a, String b) {
					return Float.compare(costs.get(a), costs.get(b));
				}
			}
		);
		return typed == null ? r : written(r, words);
	}

	/** With their capitals: a name is written as one, after the word it also is, if any: « pierre », then « Pierre ». */
	private List<String> written(List<String> found, Predictor words) {
		List<String> r = new ArrayList<String>();
		for (String w : found) {
			String t = typed.written.get(w),
				n = named.written.get(w);
			if (words.knows(w) || (t == null && n == null)) r.add(w);
			for (String own : new String[] { t, n }) if (own != null && !r.contains(own)) r.add(own);
		}
		return r;
	}

	/** Every word of a language, with how often it is used, from the file of its words. */
	private static Glide.Tree read(File file) throws IOException {
		TreeMap<String, Byte> all = new TreeMap<String, Byte>();
		byte[][] parts = Languages.read(file);
		for (byte[] part : new byte[][] { parts[0], parts[1] }) {
			String section = "";
			String text = new String(part, "UTF-8");
			for (int from = 0; from < text.length(); ) {
				int to = text.indexOf('\n', from);
				if (to < 0) to = text.length();
				char first = to > from ? text.charAt(from) : '#';
				if (first == '@') section = text.substring(from, to);
				else if (first != '#') {
					if (section.equals("@lexicon")) add(all, text.substring(text.indexOf('\t', from) + 1, to), RARE);
					else if (section.equals("@frequent") || section.equals("@words")) {
						int end = text.indexOf(section.equals("@words") ? ':' : '\t', from);
						add(all, text.substring(end + 1, to), Byte.parseByte(text.substring(from, end)));
					}
				}
				from = to + 1;
			}
		}
		String[] words = all.keySet().toArray(new String[0]);
		byte[] scores = new byte[words.length];
		for (int i = 0; i < scores.length; i++) scores[i] = all.get(words[i]);
		return new Glide.Tree(words, scores);
	}

	private static void add(Map<String, Byte> to, String line, byte score) {
		for (String w : line.split(" ")) {
			String l = Hotstrings.lower(w);
			Byte now = to.get(l);
			if (now == null || now < score) to.put(l, (byte) Math.max(1, score));
		}
	}
}
