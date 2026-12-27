package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import java.io.File;
import java.io.IOException;
import java.util.ArrayList;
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
	private static final byte RARE = 5;

	private final Context c;
	private final Glide glide = new Glide();
	private FutureTask<Glide.Tree[]> trees;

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
			return;
		}
		if (trees != null && !changed) return;
		trees = new FutureTask<Glide.Tree[]>(
			new Callable<Glide.Tree[]>() {
				public Glide.Tree[] call() throws IOException {
					List<Glide.Tree> r = new ArrayList<Glide.Tree>();
					for (String[] l : Languages.ALL) {
						File words = Languages.stored(c, l[0]);
						if (words != null && Predictor.uses(c, l[0])) r.add(read(words));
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
		for (Glide.Found f : glide.find(x, y, n, keys, MOST, Store.waited(trees))) {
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
		return r;
	}

	/** Every word of a language, with how often it is used, from the file of its words. */
	private static Glide.Tree read(File file) throws IOException {
		TreeMap<String, Byte> all = new TreeMap<String, Byte>();
		for (byte[] part : Languages.read(file)) {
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
