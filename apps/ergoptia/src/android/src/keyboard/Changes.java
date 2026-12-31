package keyboard;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.TreeSet;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** What differs between two sets of settings, in the words of the pages that show them. */
final class Changes {

	/** The settings only code knows, by how their names begin, the longest first where one begins another. */
	private static final String[][] NAMED = {
		{ "own_", "Touches changées" },
		{ Held.KEYS, Shared.Texts.HELD_DIFFERS },
		{ Tools.ORDER, "Ordre des boutons de la barre" },
		{ "family_", "Hotstrings fournies" },
		{ "gesture_", "Gestes" },
		{ "on_", "Touches selon la couche" },
		{ "gif", "GIF et mèmes" },
		{ Predictor.LANGUAGE, "Langues" },
		{ Modifiers.ROW, "Rangée d’un terminal" },
		{ "tool", "Boutons de la barre" },
		{ "layout", "Disposition" },
		{ "last", "Dernière colonne à droite" },
		{ "mine", "Mes hotstrings" },
		{ "row", "Rangée du bas" },
		{ "even", "Rangée du bas" },
		{ "center", "Centre du clavier" },
		{ "edge", "Colonne du bord gauche" },
		{ "beyond", "Une colonne de plus à droite" },
		{ "zero", "À droite du 0" },
		{ "middle", "Touche du milieu" },
		{ "shape", "Géométrie" },
		{ "digits", "Rangée des chiffres" },
		{ "theme", "Thème" },
		{ "style", "Couleurs des touches" },
		{ "cHot", "Couleur d’accent" },
		{ "c", "Mes couleurs" },
	};
	private static final String OTHERS = "Autres réglages";

	private Changes() {}

	/** One line for each setting that differs, « name : before → after »; those without words of their own are counted. */
	static List<String> between(Map<String, ?> before, Map<String, ?> after) {
		TreeSet<String> keys = new TreeSet<String>(before.keySet());
		keys.addAll(after.keySet());
		// What changes, by the modes it changes in: the three together need no name.
		TreeMap<String, List<String>> lines = new TreeMap<String, List<String>>();
		TreeMap<String, Integer> counted = new TreeMap<String, Integer>();
		for (String k : keys) {
			Object a = before.get(k),
				b = after.get(k);
			// One of the two has it.
			if (a != null && a.equals(b)) continue;
			// The list of the layouts used lately follows the layout.
			if (k.equals("last")) continue;
			JSONObject row = SharedPages.row(k);
			if (row != null) {
				String line = line(row, k, a, b);
				if (line == null) continue;
				if (!lines.containsKey(line)) lines.put(line, new ArrayList<String>());
				if (row.optBoolean("perMode")) lines.get(line).add(mode(k));
				continue;
			}
			String name = name(k);
			Integer n = counted.get(name);
			counted.put(name, n == null ? 1 : n + 1);
		}
		List<String> r = new ArrayList<String>();
		for (Map.Entry<String, List<String>> e : lines.entrySet()) {
			boolean all = e.getValue().isEmpty() || e.getValue().size() == Mode.values().length;
			r.add(all ? e.getKey() : e.getKey() + " (" + android.text.TextUtils.join(", ", e.getValue()) + ")");
		}
		for (Map.Entry<String, Integer> e : counted.entrySet())
			r.add(e.getKey() + (e.getValue() == 1 ? " : 1 changement" : " : " + e.getValue() + " changements"));
		return r;
	}

	private static String name(String key) {
		for (String[] n : NAMED) if (key.startsWith(n[0])) return n[1];
		return OTHERS;
	}

	/** Null when a setting that was never chosen takes its usual value. */
	private static String line(JSONObject row, String key, Object a, Object b) {
		Object usual = row.opt("default");
		String situation = Situation.of(key);
		// Without an exception, a situation has the general value.
		String was = a == null && situation != null ? Shared.Texts.SITUATIONS_AS_USUAL : now(key, a == null ? usual : a),
			is = b == null && situation != null ? Shared.Texts.SITUATIONS_AS_USUAL : now(key, b == null ? usual : b);
		if (was.equals(is)) return null;
		String label = row.optString("label");
		// Its page says it of the keys of the pad, whose names are those of the letters elsewhere.
		String of = key.startsWith(Pad.ON) ? "Pavé numérique, " + Hotstrings.lower(label) : label;
		return of + (situation == null ? "" : " (" + Situation.name(situation) + ")") + " : " + was + " → " + is;
	}

	/** What a setting is until the user chooses, in words, or null where that depends on something else. */
	static String usual(String key) {
		Object v = ConfigFile.usual(key);
		String said = v == null ? "" : now(key, v);
		return said.isEmpty() ? null : said;
	}

	/** The value of a setting in words, or nothing for one that only code knows. */
	static String now(String key, Object v) {
		JSONObject row = SharedPages.row(key);
		try {
			return row != null ? said(row, v) : v instanceof Boolean ? yes((Boolean) v) : "";
		} catch (JSONException e) {
			throw new IllegalStateException("settings " + key, e);
		}
	}

	private static String yes(boolean v) {
		return v ? Shared.Texts.SETTINGS_ON : Shared.Texts.SETTINGS_OFF;
	}

	private static String mode(String key) {
		for (Mode m : Mode.values()) if (key.endsWith(m.key)) return Hotstrings.lower(m.title);
		throw new IllegalArgumentException("mode of " + key);
	}

	private static String said(JSONObject row, Object v) throws JSONException {
		if (v instanceof Boolean) return yes((Boolean) v);
		JSONArray l = row.optJSONArray("choices");
		for (int i = 0; l != null && i < l.length(); i++) if (l.getJSONObject(i).get("id").equals(v)) return l
			.getJSONObject(i)
			.getString("name");
		return v + row.optString("unit");
	}
}
