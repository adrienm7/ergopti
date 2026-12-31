package keyboard;

import android.content.SharedPreferences;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** How often each sign of a long press is taken, so that the usual ones may come first. The counts stay on this phone. */
final class HeldUses {

	/** Whether the signs of a long press follow their use; off, since a place that never moves is learned by the finger. */
	static final String ON = "heldByUse",
		COUNTS = "heldUses";
	/** At this count all are halved: what was usual once gives way to what is now. */
	private static final int FULL = Shared.Tuning.HELD_FULL;

	private HeldUses() {}

	private static Map<String, Integer> read(SharedPreferences p) {
		Map<String, Integer> all = new HashMap<String, Integer>();
		for (String s : p.getString(COUNTS, "").split("\n")) {
			int cut = s.lastIndexOf(' ');
			if (cut > 0) all.put(s.substring(0, cut), Integer.parseInt(s.substring(cut + 1)));
		}
		return all;
	}

	/** A sign was taken from a long press. */
	static void use(SharedPreferences p, String sign) {
		if (!p.getBoolean(ON, Shared.Defaults.HELD_BY_USE)) return;
		Map<String, Integer> all = read(p);
		all.put(sign, all.getOrDefault(sign, 0) + 1);
		boolean full = all.get(sign) >= FULL;
		StringBuilder b = new StringBuilder();
		for (Map.Entry<String, Integer> e : all.entrySet()) {
			int count = full ? e.getValue() / 2 : e.getValue();
			if (count > 0) b.append(e.getKey()).append(' ').append(count).append('\n');
		}
		p.edit().putString(COUNTS, b.toString()).apply();
	}

	/** These signs, the most used first after the one of the key itself; those used as much keep their order. */
	static List<String> sorted(SharedPreferences p, java.util.Collection<String> signs) {
		List<String> l = new ArrayList<String>(signs);
		if (l.size() < 2 || !p.getBoolean(ON, Shared.Defaults.HELD_BY_USE)) return l;
		final Map<String, Integer> all = read(p);
		l.subList(1, l.size()).sort(
			new java.util.Comparator<String>() {
				public int compare(String a, String b) {
					return score(all, b) - score(all, a);
				}
			}
		);
		return l;
	}

	/** How often a sign was taken; its other case counts for less, so that « É » follows « é » but never passes it. */
	private static int score(Map<String, Integer> all, String s) {
		return (
			2 * all.getOrDefault(s, 0) + all.getOrDefault(Hotstrings.lower(s), 0) + all.getOrDefault(Hotstrings.upper(s), 0)
		);
	}
}
