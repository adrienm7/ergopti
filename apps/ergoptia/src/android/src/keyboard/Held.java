package keyboard;

import android.content.SharedPreferences;
import java.util.ArrayList;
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
	static final String KEYS = "long_";
	/** Each letter with its accents, the most frequent first. */
	private static final String[] ACCENTS = Shared.Typing.ACCENTS;
	/** As many as a phone shows on one line. */
	static final int MOST = Shared.Tuning.HELD_MOST;
	/** The layers in the order they are offered: Shift, AltGr, both, none. */
	private static final int[] LAYERS = { 1, 2, 3, 0 };

	private Held() {}

	/** The object a setting holds; Known refuses anything else, so it can only be missing. */
	private static JSONObject read(SharedPreferences p, String name) {
		return read(p.getString(name, "{}"), name);
	}

	private static JSONObject read(String keys, String name) {
		try {
			return new JSONObject(keys);
		} catch (JSONException e) {
			throw new IllegalStateException(name, e);
		}
	}

	/** The signs chosen for a key, parted by spaces, or null. */
	static String own(SharedPreferences p, String layout, String code) {
		String tried = Trial.held(layout);
		return (tried == null ? read(p, KEYS + layout) : read(tried, layout)).optString(code, null);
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

	/**
	 * What a key offers before the user changes it.
	 * @param languages Those of the keyboard in use, whose accents come first; none for who has one keyboard.
	 */
	static List<String> usual(Layout layout, String code, String now, List<String> languages) {
		Set<String> s = new LinkedHashSet<String>();
		if (code != null) for (int l : LAYERS)
			if (layout.at(code, l) != null && !Guess.is(layout.at(code, l))) s.add(layout.at(code, l));
		if (now != null) for (String a : ACCENTS)
			if (a.startsWith(Hotstrings.lower(now))) for (int i = 1; i < a.length(); i++) {
				String q = OwnKeyboards.accents(a, languages).substring(i, i + 1);
				s.add(now.equals(a.substring(0, 1)) ? q : Hotstrings.upper(q));
			}
		s.remove(now);
		return new ArrayList<String>(s);
	}

	/**
	 * What to show over a held key: what it writes now, then its signs, in an order that HeldUses may change.
	 * @param code Its physical key, or null for one that writes a text of the user's.
	 * @param now What it writes on the layer in use, or null.
	 */
	static List<String> signs(SharedPreferences p, Layout layout, String code, String now, List<String> languages) {
		String own = code == null ? null : own(p, layout.id, code);
		List<String> r = new ArrayList<String>();
		if (own == null) r.addAll(usual(layout, code, now, languages));
		else {
			boolean large = now != null && !now.equals(Hotstrings.lower(now));
			for (String s : parted(own)) r.add(large && Layout.letter(s) ? Hotstrings.upper(s) : s);
			r.remove(now);
		}
		if (now != null) r.add(0, now);
		return r;
	}
}
