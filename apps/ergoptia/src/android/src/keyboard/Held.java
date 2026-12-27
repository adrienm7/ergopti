package keyboard;

import android.content.SharedPreferences;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.Iterator;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * What a long press on a key offers: its own signs on the other layers and the accents of its letter, or the signs the
 * user chose for this key of this layout. Read when a key is held, never when it is pressed.
 */
final class Held {

	/** The keys the user changed, one setting for each layout. */
	static final String KEYS = "long_",
		/** Whether the signs picked most come first, and how often each was. */
		BY_USE = "heldByUse",
		USES = "heldUses";
	/** Each letter with its accents, the most frequent first. */
	private static final String[] ACCENTS = { "aàâäæáãå", "eéèêë", "iîïíì", "oôöœóòõ", "uùûüú", "cç", "nñ", "yÿý", "sß" };
	/** As many as a phone shows on one line. */
	static final int MOST = 8;
	/** From this count on, every count is halved: what was picked long ago gives way. */
	private static final int FULL = 200;
	/** The layers in the order they are offered: Shift, AltGr, both, none. */
	private static final int[] LAYERS = { 1, 2, 3, 0 };

	private Held() {}

	/** The object a setting holds; Known refuses anything else, so it can only be missing. */
	private static JSONObject read(SharedPreferences p, String name) {
		try {
			return new JSONObject(p.getString(name, "{}"));
		} catch (JSONException e) {
			throw new IllegalStateException(name, e);
		}
	}

	/** The signs chosen for a key, parted by spaces, or null. */
	static String own(SharedPreferences p, String layout, String code) {
		return read(p, KEYS + layout).optString(code, null);
	}

	/** How many keys of a layout were changed. */
	static int changed(SharedPreferences p, String layout) {
		return read(p, KEYS + layout).length();
	}

	/** Chooses the signs of a key, or forgets the choice when `signs` is null. */
	static void choose(SharedPreferences p, String layout, String code, String signs) {
		JSONObject o = read(p, KEYS + layout);
		try {
			o.put(code, signs == null ? null : String.join(" ", parted(signs)));
		} catch (JSONException e) {
			throw new IllegalStateException(KEYS, e);
		}
		SharedPreferences.Editor e = p.edit();
		if (o.length() == 0) e.remove(KEYS + layout);
		else e.putString(KEYS + layout, o.toString());
		e.apply();
	}

	/** The signs of a text, each once. */
	static List<String> parted(String signs) {
		Set<String> s = new LinkedHashSet<String>();
		for (String x : signs.trim().split("\\s+")) if (!x.isEmpty() && s.size() < MOST) s.add(x);
		return new ArrayList<String>(s);
	}

	/** What a key offers before the user changes it. */
	static List<String> usual(Layout layout, String code, String now) {
		Set<String> s = new LinkedHashSet<String>();
		if (code != null) for (int l : LAYERS)
			if (layout.at(code, l) != null && !Guess.is(layout.at(code, l))) s.add(layout.at(code, l));
		if (now != null) for (String a : ACCENTS)
			if (a.startsWith(Hotstrings.lower(now))) for (int i = 1; i < a.length(); i++) {
				String q = a.substring(i, i + 1);
				s.add(now.equals(a.substring(0, 1)) ? q : Hotstrings.upper(q));
			}
		s.remove(now);
		return new ArrayList<String>(s);
	}

	/**
	 * What to show over a held key: what it writes now, then its signs.
	 * @param code Its physical key, or null for one that writes a text of the user's.
	 * @param now What it writes on the layer in use, or null.
	 */
	static List<String> signs(SharedPreferences p, Layout layout, String code, String now) {
		String own = code == null ? null : own(p, layout.id, code);
		List<String> r = new ArrayList<String>();
		if (own == null) r.addAll(usual(layout, code, now));
		else {
			boolean large = now != null && !now.equals(Hotstrings.lower(now));
			for (String s : parted(own)) r.add(large && Layout.letter(s) ? Hotstrings.upper(s) : s);
			r.remove(now);
		}
		if (p.getBoolean(BY_USE, false)) {
			final JSONObject uses = read(p, USES);
			Collections.sort(
				r,
				new Comparator<String>() {
					public int compare(String a, String b) {
						return score(uses, b) - score(uses, a);
					}
				}
			);
		}
		if (now != null) r.add(0, now);
		return r;
	}

	/** How often a sign was picked; its other case counts for less, so that « É » follows « é » but never passes it. */
	private static int score(JSONObject uses, String s) {
		return 2 * uses.optInt(s) + uses.optInt(Hotstrings.lower(s)) + uses.optInt(Hotstrings.upper(s));
	}

	/** A sign was picked over a held key; counted only while the order follows the use. */
	static void picked(SharedPreferences p, String sign) {
		if (!p.getBoolean(BY_USE, false)) return;
		JSONObject o = read(p, USES);
		try {
			o.put(sign, o.optInt(sign) + 1);
			if (o.getInt(sign) >= FULL) for (String s : names(o)) {
				if (o.getInt(s) > 1) o.put(s, o.getInt(s) / 2);
				else o.remove(s);
			}
		} catch (JSONException e) {
			throw new IllegalStateException(USES, e);
		}
		p.edit().putString(USES, o.toString()).apply();
	}

	private static List<String> names(JSONObject o) {
		List<String> r = new ArrayList<String>();
		for (Iterator<String> i = o.keys(); i.hasNext(); ) r.add(i.next());
		return r;
	}
}
