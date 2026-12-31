package keyboard;

import android.content.SharedPreferences;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/** What the user makes of the emojis: how often each one is written, and the skin tone chosen for it. */
final class EmojiUses {

	/** The setting of the counts, which stays on this phone, and that of the skin tones. */
	static final String COUNTS = "emojiUses",
		TONES = "emojiTones";
	/** What most people write the most, shown until the user has used enough others. */
	static final String USUAL = Shared.Emoji.USUAL;
	private static final int MOST = 100;
	/** After this many days, one use counts for half. */
	private static final double HALF = 14;
	private static final double DAY = 24 * 60 * 60 * 1000.0;

	private static final class Count {

		double score, day;

		double at(double now) {
			return score * Math.pow(2, (day - now) / HALF);
		}
	}

	private final SharedPreferences prefs;
	private final Map<String, Count> counts = new HashMap<String, Count>();
	private final Map<String, String> tones = new HashMap<String, String>();

	EmojiUses(SharedPreferences prefs) {
		this.prefs = prefs;
		for (String s : prefs.getString(COUNTS, "").split(";")) {
			if (s.isEmpty()) continue;
			String[] f = s.split(" ");
			Count c = new Count();
			c.score = Double.parseDouble(f[1]);
			c.day = Double.parseDouble(f[2]);
			counts.put(f[0], c);
		}
		for (String s : prefs.getString(TONES, "").split(";")) {
			if (s.isEmpty()) continue;
			String[] f = s.split(" ");
			tones.put(f[0], f[1]);
		}
	}

	private static double today() {
		return System.currentTimeMillis() / DAY;
	}

	/** The rank of an emoji among the usual ones, after all of them when it is not one. */
	static int usual(String emoji) {
		int at = (USUAL + " ").indexOf(emoji + " ");
		return at < 0 ? USUAL.length() : at;
	}

	double score(String emoji) {
		return score(emoji, today());
	}

	double score(String emoji, double day) {
		Count c = counts.get(emoji);
		return c == null ? 0 : c.at(day);
	}

	void use(String emoji) {
		use(emoji, today());
	}

	/** Counts one use of the emoji, without its skin tone; the ones that faded the most are forgotten. */
	void use(String emoji, double day) {
		Count c = new Count();
		c.score = score(emoji, day) + 1;
		c.day = day;
		counts.put(emoji, c);
		List<String> l = ranked(day);
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < l.size(); i++) {
			Count k = counts.get(l.get(i));
			if (i < MOST) b.append(l.get(i)).append(' ').append(k.score).append(' ').append(k.day).append(';');
			else counts.remove(l.get(i));
		}
		prefs.edit().putString(COUNTS, b.toString()).apply();
	}

	/** Those the user wrote, the most used first. */
	List<String> mine() {
		return ranked(today());
	}

	private List<String> ranked(final double day) {
		List<String> l = new ArrayList<String>(counts.keySet());
		Collections.sort(
			l,
			new Comparator<String>() {
				public int compare(String a, String b) {
					int by = Double.compare(score(b, day), score(a, day));
					return by != 0 ? by : a.compareTo(b);
				}
			}
		);
		return l;
	}

	/** The most used emojis, completed by the usual ones. */
	List<Emoji> most(Emoji.Catalog catalog, int count) {
		Set<String> all = new LinkedHashSet<String>(ranked(today()));
		Collections.addAll(all, USUAL.split(" "));
		List<Emoji> l = new ArrayList<Emoji>();
		for (String s : all) {
			Emoji e = catalog.get(s);
			if (e != null && l.size() < count) l.add(e);
		}
		return l;
	}

	/** The emoji with the skin tone last chosen for it. */
	String written(Emoji e) {
		String t = tones.get(e.text);
		return t == null ? e.text : t;
	}

	void choose(Emoji e, String written) {
		if (written.equals(e.text)) tones.remove(e.text);
		else tones.put(e.text, written);
		StringBuilder b = new StringBuilder();
		for (Map.Entry<String, String> t : tones.entrySet())
			b.append(t.getKey()).append(' ').append(t.getValue()).append(';');
		prefs.edit().putString(TONES, b.toString()).apply();
	}
}
