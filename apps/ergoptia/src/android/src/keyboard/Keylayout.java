package keyboard;

import java.io.IOException;
import java.util.Arrays;
import java.util.HashSet;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** Turns a macOS .keylayout file, read by MacLayout, into the format of the app's own layouts. */
final class Keylayout {

	private static final String[] CODES = new String[51];

	static {
		String[] s = (
			"10 Backquote 18 Digit1 19 Digit2 20 Digit3 21 Digit4 23 Digit5 22 Digit6 26 Digit7 28 Digit8 25 Digit9 29 Digit0 27 Minus 24 Equal 12 KeyQ 13 KeyW 14 KeyE 15 KeyR 17 KeyT 16 KeyY 32 KeyU 34 KeyI 31 KeyO " +
			"35 KeyP 33 BracketLeft 30 BracketRight 0 KeyA 1 KeyS 2 KeyD 3 KeyF 5 KeyG 4 KeyH 38 KeyJ 40 KeyK 37 KeyL 41 Semicolon 39 Quote 42 Backslash 50 IntlBackslash 6 KeyZ 7 KeyX 8 KeyC 9 KeyV 11 KeyB 45 KeyN 46 KeyM " +
			"43 Comma 47 Period 44 Slash 49 Space"
		).split(" ");
		for (int i = 0; i < s.length; i += 2) CODES[Integer.parseInt(s[i])] = s[i + 1];
	}

	/** The levels of the app's layouts: nothing held, Shift, Option, both. */
	private static final String[][] LEVELS = { {}, { "shift" }, { "option" }, { "shift", "option" } };

	private Keylayout() {}

	static JSONObject read(byte[] file) throws IOException, JSONException {
		// The mark of UTF-16, in the order of either kind of processor: old Macs wrote the other one.
		boolean wide = file.length > 1 && ((file[0] == -1 && file[1] == -2) || (file[0] == -2 && file[1] == -1));
		return converted(MacLayout.read(new String(file, wide ? "UTF-16" : "UTF-8")));
	}

	/** The rows of the four levels, and what each dead key makes of each letter. */
	private static JSONObject converted(MacLayout l) throws JSONException {
		long[] maps = new long[LEVELS.length];
		for (int i = 0; i < maps.length; i++) maps[i] = l.map(new HashSet<String>(Arrays.asList(LEVELS[i])));
		JSONObject rows = new JSONObject(),
			dead = new JSONObject();
		for (int c = 0; c < CODES.length; c++) {
			if (CODES[c] == null) continue;
			JSONArray a = new JSONArray();
			boolean any = false;
			for (long map : maps) {
				String v = value(l, l.key(map, c));
				any |= v != null;
				a.put(v == null ? JSONObject.NULL : v);
			}
			if (any) rows.put(CODES[c], a);
		}
		for (Map<String, MacLayout.When> action : l.actions.values()) {
			String base = value(action);
			if (base != null) for (Map.Entry<String, MacLayout.When> w : action.entrySet()) {
				String out = value(w.getValue());
				if (out != null && !w.getKey().equals(MacLayout.NEUTRAL)) of(dead, w.getKey()).put(base, out);
			}
		}
		for (Map.Entry<String, String> e : l.terminators.entrySet())
			if (printable(e.getValue()) && !of(dead, e.getKey()).has(" ")) of(dead, e.getKey()).put(" ", e.getValue());
		return new JSONObject()
			.put("name", l.name.isEmpty() ? "Sans nom" : l.name)
			.put("language", "")
			.put("source", "Importée")
			.put("rows", rows)
			.put("dead", dead);
	}

	private static JSONObject of(JSONObject dead, String state) throws JSONException {
		if (!dead.has(state)) dead.put(state, new JSONObject());
		return dead.getJSONObject(state);
	}

	/** What a key writes where no dead key waits, or the dead key it is; null for nothing. */
	private static String value(MacLayout l, MacLayout.Key k) {
		if (k == null) return null;
		if (k.output != null) return printable(k.output) ? k.output : null;
		Map<String, MacLayout.When> action = l.actions.get(k.action);
		return action == null ? null : value(action);
	}

	private static String value(Map<String, MacLayout.When> action) {
		MacLayout.When w = action.get(MacLayout.NEUTRAL);
		return w == null ? null : value(w);
	}

	private static String value(MacLayout.When w) {
		if (printable(w.output)) return w.output;
		return w.next == null || w.next.isEmpty() ? null : DEAD + w.next;
	}

	/** What begins the name of a dead key among the values of a layout. */
	private static final char DEAD = '\u0001';

	/** Whether this shows something: some files mark an unused key with a control character. */
	private static boolean printable(String s) {
		if (s == null || s.isEmpty()) return false;
		for (int i = 0; i < s.length(); i++) if (Character.isISOControl(s.charAt(i))) return false;
		return true;
	}
}
