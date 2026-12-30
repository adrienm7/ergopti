package ergopti.workflows;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** A key under modifiers, as a step writes it: « ctrl+shift+a ». The grammar of send_input.lua, with the same cases. */
public final class Combo {

	private static final String PLUS = "+";
	/** By their identities in send_keys.json, in its order. */
	public final List<String> modifiers = new ArrayList<String>();
	/** A named key, or one sign. */
	public final String key;

	private Combo(String key) {
		this.key = key;
	}

	@Override
	public String toString() {
		StringBuilder b = new StringBuilder();
		for (String m : modifiers) b.append(m).append(PLUS);
		return b.append(key).toString();
	}

	/** The identity of a key or of a modifier, by any of its names, or null. */
	private static String id(JSONArray entries, String name) throws JSONException {
		for (int i = 0; i < entries.length(); i++) {
			JSONObject e = entries.getJSONObject(i);
			if (e.getString("id").equals(name)) return name;
			JSONArray others = e.getJSONArray("aliases");
			for (int j = 0; j < others.length(); j++) if (others.getString(j).equals(name)) return e.getString("id");
		}
		return null;
	}

	private static String key(String s, JSONObject vocabulary) throws JSONException {
		String named = id(vocabulary.getJSONArray("keys"), s.toLowerCase(Locale.ROOT));
		if (named != null) return named;
		if (s.isEmpty() || s.codePointCount(0, s.length()) != 1 || s.charAt(0) <= ' ') return null;
		char c = s.charAt(0);
		return c >= 'A' && c <= 'Z' ? s.toLowerCase(Locale.ROOT) : s;
	}

	/** @return null when it is no key under at least one modifier. */
	public static Combo of(String value, JSONObject vocabulary) throws JSONException {
		String s = value.trim();
		int cut = s.endsWith(PLUS + PLUS) ? s.length() - 2 : s.lastIndexOf(PLUS);
		if (cut < 0) return null;
		String key = key(s.substring(cut + 1).trim(), vocabulary);
		if (key == null) return null;
		List<String> held = new ArrayList<String>();
		for (String m : s.substring(0, cut).split("\\+", -1)) {
			String id = id(vocabulary.getJSONArray("modifiers"), m.trim().toLowerCase(Locale.ROOT));
			if (id == null || held.contains(id)) return null;
			held.add(id);
		}
		Combo c = new Combo(key);
		JSONArray order = vocabulary.getJSONArray("modifiers");
		for (int i = 0; i < order.length(); i++) {
			String id = order.getJSONObject(i).getString("id");
			if (held.contains(id)) c.modifiers.add(id);
		}
		return c;
	}
}
