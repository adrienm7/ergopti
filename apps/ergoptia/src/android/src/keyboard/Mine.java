package keyboard;

import ergopti.hotstrings.Exchange;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** The hotstrings of the user as they are kept: a list in JSON, like Backup.swift; both replay own_vectors.json. */
final class Mine {

	private static final String TRIGGER = "trigger",
		OUTPUT = "output",
		FLAGS = "flags",
		SIGN = " = ",
		LINE = "\\n";

	private Mine() {}

	static List<Exchange.Entry> read(String kept) {
		if (kept.startsWith("[")) try {
			return list(new JSONArray(kept));
		} catch (JSONException e) {
			// An abbreviation of before may begin like a list.
			return lines(kept);
		}
		return lines(kept);
	}

	private static List<Exchange.Entry> list(JSONArray kept) throws JSONException {
		List<Exchange.Entry> all = new ArrayList<Exchange.Entry>();
		for (int i = 0; i < kept.length(); i++) {
			JSONObject one = kept.getJSONObject(i);
			all.add(new Exchange.Entry(one.getString(TRIGGER), one.getString(OUTPUT), one.getInt(FLAGS)));
		}
		return all;
	}

	/**
	 * What the versions before kept: one « abréviation = texte » per line, a line of the text written \n. The sign with its
	 * spaces ends the abbreviation, which may hold one: « =&gt; ».
	 */
	private static List<Exchange.Entry> lines(String lines) {
		List<Exchange.Entry> all = new ArrayList<Exchange.Entry>();
		for (String line : lines.split("\n")) {
			int end = line.indexOf(SIGN),
				from = end + SIGN.length();
			if (end < 0) {
				end = line.indexOf('=');
				from = end + 1;
			}
			if (end < 0) continue;
			String key = line.substring(0, end).trim(),
				text = line.substring(from).trim();
			if (!key.isEmpty() && !text.isEmpty()) all.add(new Exchange.Entry(key, text.replace(LINE, "\n")));
		}
		return all;
	}

	static String write(List<Exchange.Entry> all) {
		JSONArray kept = new JSONArray();
		for (Exchange.Entry e : all) {
			Map<String, Object> one = new LinkedHashMap<String, Object>();
			one.put(TRIGGER, e.trigger);
			one.put(OUTPUT, e.output);
			one.put(FLAGS, e.flags);
			kept.put(new JSONObject(one));
		}
		return kept.toString();
	}
}
