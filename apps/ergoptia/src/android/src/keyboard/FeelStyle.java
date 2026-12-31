package keyboard;

import android.content.SharedPreferences;
import java.io.IOException;
import java.io.InputStream;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * A whole style of vibrations and sounds: the settings it says, the others of the same family being as they are until the
 * user chooses. It goes from phone to phone as a file, with the user's own vibrations and nothing else.
 */
final class FeelStyle {

	/** How the name of a vibration of the user's own begins; a number follows. */
	static final String OWN = Shared.Feedback.FILE_OWN;
	private static final String FORMAT = "format",
		KIND = "kind",
		SET = "settings",
		RHYTHMS = "patterns";
	private static final List<String> FAMILY = Arrays.asList(Shared.Feedback.SETTINGS);

	private FeelStyle() {}

	/** The theme that goes with the ready-made style in force, or nothing: a choice made by hand since ends the style. */
	static String theme(SharedPreferences p) {
		Map<String, Object> now = now(p);
		now.remove(Feel.PATTERNS);
		for (int i = 0; i < Shared.Feedback.STYLES_ID.length; i++) if (
			now.equals(ready(i))
		) return Shared.Feedback.STYLES_THEME[i];
		return "";
	}

	/** What a ready-made one says. */
	static Map<String, Object> ready(int style) {
		Map<String, Object> r = new HashMap<String, Object>();
		for (String s : Shared.Feedback.STYLES_SET[style]) {
			int at = s.indexOf('=');
			r.put(s.substring(0, at), Profiles.value(s.substring(at + 1)));
		}
		return r;
	}

	/** What the user has, the own vibrations included. */
	static Map<String, Object> now(SharedPreferences p) {
		Map<String, Object> r = new TreeMap<String, Object>();
		for (Map.Entry<String, ?> e : p.getAll().entrySet())
			if (FAMILY.contains(e.getKey()) || e.getKey().equals(Feel.PATTERNS)) r.put(e.getKey(), e.getValue());
		return r;
	}

	/** Puts a style in the place of what there was. The own vibrations stay, unless it says others. */
	static void put(SharedPreferences p, Map<String, Object> style) {
		SharedPreferences.Editor e = p.edit();
		for (String k : FAMILY) if (!style.containsKey(k)) e.remove(k);
		for (Map.Entry<String, Object> s : style.entrySet()) {
			Object v = s.getValue();
			if (v instanceof Boolean) e.putBoolean(s.getKey(), (Boolean) v);
			else if (v instanceof Integer) e.putInt(s.getKey(), (Integer) v);
			else e.putString(s.getKey(), (String) v);
		}
		e.apply();
	}

	/** The first name no own vibration has. */
	static String free(Map<String, String> own) {
		int n = 1;
		while (own.containsKey(OWN + n)) n++;
		return OWN + n;
	}

	static String write(SharedPreferences p) throws JSONException {
		Map<String, Object> all = now(p);
		Object own = all.remove(Feel.PATTERNS);
		return new JSONObject()
			.put(KIND, Shared.Feedback.FILE_KIND)
			.put(FORMAT, Shared.Feedback.FILE_FORMAT)
			.put(SET, new JSONObject(all))
			.put(RHYTHMS, new JSONObject(own == null ? Shared.Defaults.VIBRATION_PATTERNS : (String) own))
			.toString(1);
	}

	static Map<String, Object> read(SharedPreferences p, InputStream in) throws IOException {
		byte[] all = Sounds.whole(in, Shared.Feedback.LIMITS_STYLE_BYTES, Shared.Texts.FEEDBACK_WRONG_FILE);
		try {
			return read(p, new String(all, "UTF-8"));
		} catch (JSONException e) {
			throw new IOException(Shared.Texts.FEEDBACK_WRONG_FILE, e);
		}
	}

	/** The style a file says, its vibrations beside those that are here; a file with anything else is refused whole. */
	static Map<String, Object> read(SharedPreferences p, String text) throws IOException, JSONException {
		JSONObject o = new JSONObject(text);
		if (
			!o.optString(KIND).equals(Shared.Feedback.FILE_KIND) || o.optInt(FORMAT) != Shared.Feedback.FILE_FORMAT
		) throw new IOException(Shared.Texts.FEEDBACK_WRONG_FILE);
		Map<String, Object> r = new HashMap<String, Object>();
		JSONObject set = o.getJSONObject(SET);
		for (Iterator<String> i = set.keys(); i.hasNext(); ) {
			String k = i.next();
			if (!FAMILY.contains(k) || !Known.takes(k, set.get(k))) throw new IOException(Shared.Texts.FEEDBACK_WRONG_FILE);
			r.put(k, set.get(k));
		}
		String theirs = o.getJSONObject(RHYTHMS).toString();
		if (!Known.takes(Feel.PATTERNS, theirs)) throw new IOException(Shared.Texts.FEEDBACK_WRONG_FILE);
		Map<String, String> own = Choices.read(p.getString(Feel.PATTERNS, Shared.Defaults.VIBRATION_PATTERNS)),
			names = new HashMap<String, String>();
		for (Map.Entry<String, String> e : new TreeMap<String, String>(Choices.read(theirs)).entrySet())
			names.put(e.getKey(), join(own, e.getValue()));
		if (own.size() > Shared.Feedback.LIMITS_PATTERNS) throw new IOException(
			Shared.Texts.FEEDBACK_MOST.replace("{count}", String.valueOf(Shared.Feedback.LIMITS_PATTERNS))
		);
		r.put(Feel.PATTERNS, Choices.write(own));
		if (r.containsKey(Feel.FELT)) {
			Map<String, String> felt = Choices.read((String) r.get(Feel.FELT));
			for (Map.Entry<String, String> e : felt.entrySet())
				if (names.containsKey(e.getValue())) e.setValue(names.get(e.getValue()));
			r.put(Feel.FELT, Choices.write(felt));
		}
		return r;
	}

	/** The name a vibration has here: that of the same one, or a new one. */
	private static String join(Map<String, String> own, String rhythm) {
		for (Map.Entry<String, String> e : own.entrySet()) if (e.getValue().equals(rhythm)) return e.getKey();
		String id = free(own);
		own.put(id, rhythm);
		return id;
	}
}
