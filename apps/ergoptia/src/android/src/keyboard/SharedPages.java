package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import java.util.ArrayList;
import java.util.Iterator;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The pages of settings as the shared data describes them: their sections, and in each the switches, the sliders and the
 * choices. What only code can draw has a slot there, which the caller fills.
 */
final class SharedPages {

	interface Slots {
		void fill(String slot);

		/** Opens a page of this name, with the line of that name in sight. */
		void open(String page, String line);
	}

	private static JSONObject pages;
	private final Ui ui;
	/** The general settings, or those of the situation whose page is drawn. */
	SharedPreferences prefs;
	/** Draws the page again, for what a setting shows or hides. */
	private final Act again;
	private final Slots slots;

	SharedPages(Context c, Ui ui, Act again, Slots slots) {
		this.ui = ui;
		this.again = again;
		this.slots = slots;
		prefs = Store.prefs(c);
		if (pages == null) pages = Store.data(c, "settings.json");
	}

	/** Whether the lines marked « more » are drawn too, and how many of them were left out since `left` was set to 0. */
	boolean whole;
	int left;

	/** The mode whose settings are shown, for those that each mode has of its own. */
	private Mode mode;

	void draw(Mode mode, String page) {
		this.mode = mode;
		try {
			JSONArray sections = pages.getJSONArray(page);
			for (int i = 0; i < sections.length(); i++) {
				JSONObject s = sections.getJSONObject(i);
				JSONArray rows = s.getJSONArray("rows");
				List<JSONObject> drawn = new ArrayList<JSONObject>();
				// A section for wide screens has nothing to say of a narrow one, not even to the search.
				if (s.optBoolean("wide") && mode == Mode.NARROW) continue;
				boolean open = shown(s);
				for (int k = 0; k < rows.length(); k++) {
					JSONObject r = rows.getJSONObject(k);
					if (r.has("default")) ui.keys.add(key(r));
					if (!open || !shown(r)) behind(s, r, open ? r : s);
					else if (r.optBoolean("more") && !whole && !prefs.contains(key(r))) left++;
					else drawn.add(r);
				}
				if (drawn.isEmpty()) continue;
				ui.card(s.getString("title"), s.optString("help"));
				if (ui.lines != null) ui.lines.words = s.optString("words");
				for (JSONObject r : drawn) row(r);
			}
		} catch (JSONException e) {
			throw new IllegalStateException("settings " + page, e);
		}
	}

	private String key(JSONObject r) {
		return r.optString("id") + (r.optBoolean("perMode") ? mode.key : "");
	}

	/** Tells the search of a line that another setting hides, and which one it is. */
	private void behind(JSONObject section, JSONObject r, JSONObject asks) throws JSONException {
		if (ui.lines == null || !r.has("label")) return;
		ui.lines.section = section.getString("title");
		ui.lines.words = section.optString("words");
		ui.lines.key = key(r);
		String on = asks.getJSONObject("when").getString("id");
		for (Iterator<String> p = pages.keys(); p.hasNext(); ) {
			JSONArray sections = pages.getJSONArray(p.next());
			for (int i = 0; i < sections.length(); i++) {
				JSONArray rows = sections.getJSONObject(i).getJSONArray("rows");
				for (int k = 0; k < rows.length(); k++) if (on.equals(rows.getJSONObject(k).optString("id"))) {
					ui.lines.hidden(r.getString("label"), r.optString("help"), rows.getJSONObject(k).getString("label"));
					return;
				}
			}
		}
	}

	private void row(JSONObject r) throws JSONException {
		String type = r.getString("type"),
			name = r.optString("label"),
			help = r.optString("help"),
			key = key(r);
		Act then = r.optBoolean("redraws") ? again : null;
		if (type.equals("slot")) {
			slots.fill(r.getString("slot"));
			missing(r.optJSONArray("lines"));
		} else if (type.equals("link")) link(name, help, r.getString("page"));
		else if (type.equals("missing")) ui.missing(name, r.optString("reason"));
		else if (type.equals("switch")) ui.toggle(name, help, key, r.getBoolean("default"), then);
		else if (type.equals("slider")) ui.slider(
			name,
			help,
			r.optString("unit"),
			key,
			usual(r),
			r.getInt("min"),
			r.getInt("max"),
			r.getInt("step")
		);
		else if (type.equals("choice")) choice(r, name, help, key, then);
		else throw new JSONException("type " + type);
	}

	/** A line that leads to the place of a setting. The search says nothing of it: it finds the setting itself. */
	private void link(final String name, String help, final String page) {
		Finder.Listener lines = ui.lines;
		ui.lines = null;
		ui.link(
			name,
			help,
			"",
			new Act() {
				void run() {
					slots.open(page, name);
				}
			}
		);
		ui.lines = lines;
	}

	/** After what code draws of a slot, the lines of it that this system lacks. */
	void missing(JSONArray lines) throws JSONException {
		for (int i = 0; lines != null && i < lines.length(); i++) {
			JSONObject line = lines.getJSONObject(i);
			String reason = line.optString("reason");
			if (!reason.isEmpty()) ui.missing(line.getString("label"), reason);
		}
	}

	/** What a slider shows until it is moved: its own default, or the setting it follows, of the same mode when asked. */
	private int usual(JSONObject r) throws JSONException {
		int own = r.getInt("default");
		if (!r.has("follows")) return own;
		String name = r.getString("follows");
		if (name.equals("side")) return mode.side(prefs);
		return prefs.getInt(name + (r.optBoolean("followsMode") ? mode.key : ""), own);
	}

	private void choice(JSONObject r, String name, String help, String key, Act then) throws JSONException {
		JSONArray l = r.getJSONArray("choices");
		String[] names = new String[l.length()];
		for (int i = 0; i < names.length; i++) names[i] = l.getJSONObject(i).getString("name");
		if (r.get("default") instanceof Integer) {
			int[] ids = new int[names.length];
			for (int i = 0; i < ids.length; i++) ids[i] = l.getJSONObject(i).getInt("id");
			ui.numbers(name, help, key, ids, names, r.getInt("default"));
			return;
		}
		String[] ids = new String[names.length];
		for (int i = 0; i < ids.length; i++) ids[i] = l.getJSONObject(i).getString("id");
		ui.choice(name, help, key, ids, names, r.getString("default"), then);
	}

	/** The rows of a page whose settings may have an exception in a situation. */
	static List<JSONObject> general(String page) {
		try {
			List<JSONObject> r = new ArrayList<JSONObject>();
			JSONArray sections = pages.getJSONArray(page);
			for (int i = 0; i < sections.length(); i++) {
				JSONArray rows = sections.getJSONObject(i).getJSONArray("rows");
				for (int k = 0; k < rows.length(); k++) if (Situation.takes(rows.getJSONObject(k).optString("id"))) r.add(
					rows.getJSONObject(k)
				);
			}
			return r;
		} catch (JSONException e) {
			throw new IllegalStateException("settings " + page, e);
		}
	}

	/** The row of a stored setting, whatever its mode, or null for one that only code knows. */
	static JSONObject row(String key) {
		// An exception is one of the values of its setting.
		if (Situation.of(key) != null) return row(Situation.setting(key));
		String plain = key;
		for (Mode m : Mode.values()) if (key.endsWith(m.key)) plain = key.substring(0, key.length() - m.key.length());
		try {
			for (Iterator<String> p = pages.keys(); p.hasNext(); ) {
				JSONArray sections = pages.getJSONArray(p.next());
				for (int i = 0; i < sections.length(); i++) {
					JSONArray rows = sections.getJSONObject(i).getJSONArray("rows");
					for (int k = 0; k < rows.length(); k++) {
						JSONObject r = rows.getJSONObject(k);
						// An old version kept some of these without their mode: nothing reads that name any more.
						if (r.optBoolean("perMode") && plain.equals(key)) continue;
						if (r.has("default") && r.getString("id").equals(r.optBoolean("perMode") ? plain : key)) return r;
					}
				}
			}
			return null;
		} catch (JSONException e) {
			throw new IllegalStateException("settings", e);
		}
	}

	/** Whether what this asks of another setting is so, and of the one its « and » asks. */
	private boolean shown(JSONObject it) throws JSONException {
		return holds(it.optJSONObject("when"));
	}

	private boolean holds(JSONObject when) throws JSONException {
		if (when == null) return true;
		if (!holds(when.optJSONObject("and"))) return false;
		String key = when.getString("id");
		Object value = prefs instanceof InForce ? ((InForce) prefs).value(key) : prefs.getAll().get(key);
		if (value == null) value = when.has("default") ? when.get("default") : usual(key);
		return when.has("in") ? holds(when.getJSONArray("in"), value) : !holds(when.getJSONArray("notIn"), value);
	}

	private static boolean holds(JSONArray values, Object value) throws JSONException {
		for (int i = 0; i < values.length(); i++) if (values.get(i).equals(value)) return true;
		return false;
	}

	/** What a setting is until the user chooses. */
	private static Object usual(String key) throws JSONException {
		for (Iterator<String> p = pages.keys(); p.hasNext(); ) {
			JSONArray sections = pages.getJSONArray(p.next());
			for (int i = 0; i < sections.length(); i++) {
				JSONArray rows = sections.getJSONObject(i).getJSONArray("rows");
				for (int k = 0; k < rows.length(); k++) if (key.equals(rows.getJSONObject(k).optString("id"))) return rows
					.getJSONObject(k)
					.get("default");
			}
		}
		throw new JSONException("no setting " + key);
	}
}
