package keyboard;

import java.util.HashMap;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** One layout of the library (Packs) or of the user: four levels per physical key, and the dead keys. A value starting with \1 is a dead key. */
final class Layout {

	String id, name;
	/** The one it was made from, for a layout of the user; or null. */
	String from;
	/** The language it writes, as the library names it, or nothing. */
	String lang;
	final Map<String, String[]> rows = new LinkedHashMap<String, String[]>();
	final Map<String, Map<String, String>> dead = new HashMap<String, Map<String, String>>();
	boolean altgr;
	/** The board of big keys this layout is made for; null for the keys of a usual keyboard. */
	Big big;
	/** Whether it was made for a keyboard without a key after the left Shift. */
	boolean ansi;

	/** Whether a small keyboard must find room for this key. */
	boolean wanted(String code) {
		return letter(rows.get(code)[0]);
	}

	static Layout parse(String id, String json) throws JSONException {
		JSONObject o = new JSONObject(json),
			r = o.getJSONObject("rows"),
			d = o.getJSONObject("dead");
		Layout l = new Layout();
		l.id = id;
		l.name = o.getString("name");
		// The files of the versions that did not ask for the language hold none, and counted as French.
		l.lang = o.optString("language", "fr");
		l.ansi = o.optBoolean("ansi");
		l.from = o.optString(Personal.FROM, null);
		for (Iterator<String> i = r.keys(); i.hasNext(); ) {
			String k = i.next();
			JSONArray a = r.getJSONArray(k);
			String[] v = new String[4];
			for (int j = 0; j < a.length() && j < 4; j++) v[j] = a.isNull(j) ? null : a.getString(j);
			if (v[2] != null && !k.equals("Space")) l.altgr = true;
			l.rows.put(k, v);
		}
		for (Iterator<String> i = d.keys(); i.hasNext(); ) {
			String k = i.next();
			JSONObject t = d.getJSONObject(k);
			Map<String, String> m = new HashMap<String, String>();
			for (Iterator<String> j = t.keys(); j.hasNext(); ) {
				String c = j.next();
				m.put(c, t.getString(c));
			}
			l.dead.put(k, m);
		}
		if (o.has("board")) l.big = new Big(o.getJSONObject("board"));
		return l;
	}

	/** The same in the shape parse() reads, for a page of the computers. */
	JSONObject json() throws JSONException {
		JSONObject keys = new JSONObject(),
			states = new JSONObject();
		for (Map.Entry<String, String[]> k : rows.entrySet()) {
			JSONArray four = new JSONArray();
			for (String v : k.getValue()) four.put(v == null ? JSONObject.NULL : v);
			keys.put(k.getKey(), four);
		}
		for (Map.Entry<String, Map<String, String>> d : dead.entrySet())
			states.put(d.getKey(), new JSONObject(d.getValue()));
		return new JSONObject()
			.put("name", name)
			.put("language", lang)
			.put("ansi", ansi)
			.put("rows", keys)
			.put("dead", states);
	}

	/** What stands between two values, two lists and two parts of a layout of the library, and for no value. */
	private static final char VALUE = '\u001f',
		LIST = '\u001e',
		PART = '\u001d';
	private static final String NOTHING = "\u001c";
	private static final int LEVELS = 4;

	/**
	 * A layout of the library, as make-assets.mjs writes it: its name, its language, its keys and its dead keys. The keyboard
	 * opens with one, and JSON makes thirty times its size of objects to read it.
	 */
	static Layout carried(String id, String text) {
		Layout l = new Layout();
		l.id = id;
		int a = text.indexOf(PART),
			b = text.indexOf(PART, a + 1),
			c = text.indexOf(PART, b + 1),
			last = text.indexOf(PART, c + 1),
			stop = last < 0 ? text.length() : last;
		l.name = text.substring(0, a);
		l.lang = text.substring(a + 1, b);
		// Few have a last part: made for a keyboard without a key after the left Shift.
		l.ansi = last >= 0;
		for (int at = b + 1; at < c; ) {
			int end = end(text, at, c),
				value = text.indexOf(VALUE, at);
			String code = text.substring(at, value);
			String[] v = new String[LEVELS];
			for (int i = 0; i < LEVELS; i++) {
				int next = text.indexOf(VALUE, value + 1);
				if (next < 0 || next > end) next = end;
				String one = text.substring(value + 1, next);
				v[i] = one.equals(NOTHING) ? null : one;
				value = next;
			}
			if (v[2] != null && !code.equals("Space")) l.altgr = true;
			l.rows.put(code, v);
			at = end + 1;
		}
		for (int at = c + 1; at < stop; ) {
			int end = end(text, at, stop),
				value = text.indexOf(VALUE, at);
			if (value < 0 || value > end) value = end;
			Map<String, String> table = new HashMap<String, String>();
			l.dead.put(text.substring(at, value), table);
			while (value < end) {
				int middle = text.indexOf(VALUE, value + 1),
					next = text.indexOf(VALUE, middle + 1);
				if (next < 0 || next > end) next = end;
				table.put(text.substring(value + 1, middle), text.substring(middle + 1, next));
				value = next;
			}
			at = end + 1;
		}
		return l;
	}

	/** Where the list that begins there ends, before this limit. */
	private static int end(String text, int from, int limit) {
		int end = text.indexOf(LIST, from);
		return end < 0 || end > limit ? limit : end;
	}

	static boolean isDead(String v) {
		return v != null && v.length() > 0 && v.charAt(0) == 1;
	}

	static boolean letter(String v) {
		return v != null && v.length() > 0 && (isDead(v) || Character.isLetter(v.codePointAt(0)));
	}

	/** What a key gives. Level: +1 Shift, +2 AltGr. */
	String at(String code, int level) {
		String[] a = rows.get(code);
		if (a == null) return null;
		if (level == 1 && a[1] == null && a[0] != null && !isDead(a[0])) return Hotstrings.upper(a[0]);
		return a[level];
	}

	/** The dead keys named after the one mark they add, whatever else a layout hangs on them. */
	private static final String[] MARKS = {
		"acute",
		"grave",
		"circumflex",
		"diaeresis",
		"tilde",
		"cedilla",
		"caron",
		"breve",
		"macron",
		"ogonek",
		"stroke",
		"above",
		"below",
		"greek",
		"currency",
	};
	private static final int SEVERAL = 3;
	private final Map<String, Boolean> layers = new HashMap<String, Boolean>();

	/**
	 * Whether a dead key opens a whole layer rather than adding one mark, as the « 1dk » of Ergo-L, Erglace and others
	 * does: it gives letters several different marks. Their own drawings print a star on it.
	 */
	boolean layer(String name) {
		Boolean known = layers.get(name);
		if (known != null) return known;
		boolean marked = false;
		for (String m : MARKS) marked |= name.contains(m);
		java.util.Set<Character> marks = new java.util.HashSet<Character>();
		if (!marked && dead.get(name) != null) for (Map.Entry<String, String> e : dead.get(name).entrySet()) {
			String d = java.text.Normalizer.normalize(e.getValue(), java.text.Normalizer.Form.NFD);
			if (
				d.length() == 2 &&
				Character.isLetter(d.charAt(0)) &&
				Character.getType(d.charAt(1)) == Character.NON_SPACING_MARK
			) marks.add(d.charAt(1));
		}
		layers.put(name, marks.size() >= SEVERAL);
		return marks.size() >= SEVERAL;
	}

	/** Stands for a space no line may break at. */
	static final char NO_BREAK = '⍽';

	/** How a value is drawn. */
	String show(String v) {
		if (v == null) return "";
		if (Guess.is(v)) return Guess.show(v);
		if (Way.is(v)) return Way.show(v);
		if (isDead(v)) {
			if (layer(v.substring(1))) return "★";
			Map<String, String> t = dead.get(v.substring(1));
			String s = t == null ? null : t.get(" ");
			return s == null || s.trim().isEmpty() || isDead(s) ? "◌" : s.trim();
		}
		if (v.equals(" ")) return "␣";
		// A space no line may break at is drawn, with the sign the shared keyboards use: « ⍽? » writes both.
		return v.trim().replace('\u00a0', NO_BREAK).replace('\u202f', NO_BREAK);
	}

	/** What a value becomes after a dead key, or null when the dead key says nothing about it. */
	String after(String deadKey, String v) {
		Map<String, String> t = deadKey == null || v == null ? null : dead.get(deadKey);
		return t == null ? null : t.get(v);
	}

	/** What a value writes after a dead key: their combination, else what the dead key writes alone, then the value. */
	String combined(String deadKey, String v) {
		String r = after(deadKey, v);
		if (r != null) return r;
		String alone = after(deadKey, " ");
		return (alone == null || isDead(alone) ? "" : alone) + (isDead(v) ? "" : v);
	}
}
