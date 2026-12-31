package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** What the widgets without a number show: the layout, the thing to learn today, and what a touch copies, wears or opens. */
final class Items {

	/** The names in the answer: what each tile says, its icon, and what a touch of it does. */
	static final String LABELS = "labels",
		ICONS = "icons",
		ACTS = "acts";
	/** The drawing of each icon that the shared data names. */
	private static final String[][] DRAWN = {
		{ "CHART", Icons.CHART },
		{ "FLAG", Icons.FLAG },
		{ "BOLT", Icons.BOLT },
		{ "SPARK", Icons.SPARK },
		{ "DONE", Icons.DONE },
		{ "TYPE", Icons.TYPE },
		{ "CLOCK", Icons.CLOCK },
		{ "SORT", Icons.SORT },
		{ "GRID", Icons.GRID },
		{ "KEYS", Icons.KEYS },
		{ "HANDS", Icons.HANDS },
		{ "DATES", Icons.DATES },
		{ "WORLD", Icons.WORLD },
		{ "CARDS", Icons.CARDS },
		{ "SEARCH", Icons.SEARCH },
		{ "BULB", Icons.BULB },
		{ "GO", Icons.GO },
		{ "EMOJI", Icons.EMOJI },
		{ "HASH", Icons.HASH },
		{ "PIN", Icons.PIN },
		{ "EDIT", Icons.EDIT },
		{ "COLORS", Icons.COLORS },
		{ "VOICE", Icons.VOICE },
		{ "GLOBE", Icons.GLOBE },
		{ "BOOK", Icons.BOOK },
		{ "CLIPS", Icons.CLIPS },
		{ "SETTINGS", Icons.SETTINGS },
	};

	private Items() {}

	/** An icon by the name the shared data gives it. */
	static String icon(String name) {
		for (String[] one : DRAWN) if (one[0].equals(name)) return one[1];
		throw new IllegalArgumentException("icon " + name);
	}

	/** What a widget shows; `today` is the number of the day, which chooses among a list. */
	static JSONObject of(Context c, Choice o, Say say, Figures f) {
		try {
			JSONObject d = fill(c, o, say, f);
			if (!d.has(Figures.STATE)) d.put(Figures.STATE, Figures.READY);
			return d;
		} catch (JSONException e) {
			throw new IllegalStateException(o.widget, e);
		}
	}

	private static JSONObject empty(String told) throws JSONException {
		return new JSONObject().put(Figures.STATE, Figures.EMPTY).put("told", told);
	}

	private static JSONObject fill(Context c, Choice o, Say say, Figures f) throws JSONException {
		SharedPreferences p = Store.prefs(c);
		JSONObject d = new JSONObject();
		String i = o.widget;
		if (i.equals("layout") || i.equals("keyboards")) return i.equals("layout") ? d : d.put("about", "");
		if (i.equals("find_key")) {
			Layout l = Store.layout(c);
			List<String> known = new ArrayList<String>();
			for (String code : Shared.Widgets.FIND_ORDER) if (l.rows.containsKey(code) && l.wanted(code)) known.add(code);
			return known.isEmpty() ? empty("state.empty") : d.put("code", known.get(f.pick(known.size())));
		}
		if (i.equals("tip")) return d.put("id", Shared.Widgets.TIPS_ID[f.pick(Shared.Widgets.TIPS_ID.length)]);
		if (i.equals("exercise")) {
			List<String> words = Practice.today(Store.layout(c), f.today);
			// A layout of another alphabet writes none of them.
			return words.isEmpty() ? empty("state.empty") : d.put("word", words.get(0));
		}
		if (i.equals("hotstring")) {
			List<Integer> on = new ArrayList<Integer>();
			for (int k = 0; k < Shared.Widgets.HOTSTRINGS_FAMILY.length; k++) if (
				Store.family(c, Shared.Widgets.HOTSTRINGS_FAMILY[k])
			) on.add(k);
			if (on.isEmpty()) return empty("state.empty");
			int k = on.get(f.pick(on.size()));
			return d.put("trigger", Shared.Widgets.HOTSTRINGS_TRIGGER[k]).put("text", Shared.Widgets.HOTSTRINGS_TEXT[k]);
		}
		if (i.equals("emojis")) {
			List<String> all = new ArrayList<String>();
			if (o.emojis.equals("mine")) all.addAll(new EmojiUses(p).mine());
			for (String e : EmojiUses.USUAL.split(" ")) if (!all.contains(e)) all.add(e);
			return copies(d, all.subList(0, MOST));
		}
		if (i.equals("symbols")) return copies(d, Arrays.asList(Shared.Widgets.SYMBOLS));
		if (i.equals("clips")) {
			List<String> all = new ArrayList<String>(),
				seen = new ArrayList<String>();
			// The sensitive ones are in another file, encrypted, that no widget opens.
			for (Clips.Clip k : ClipFile.kept(c))
				if (k.pinned && !k.text.trim().isEmpty() && all.size() < MOST) {
					all.add(k.text);
					seen.add(k.name.isEmpty() ? Clips.brief(k.text) : k.name);
				}
			if (all.isEmpty()) return empty("state.no_clips");
			return copies(d, all).put(LABELS, new JSONArray(seen));
		}
		if (i.equals("note")) {
			String s = Widgets.note(c);
			return s.isEmpty() ? empty("state.no_note") : d.put("text", s);
		}
		if (i.equals("themes")) return d
			.put(ACTS, new JSONArray(Arrays.asList(Shared.Widgets.THEMES)))
			.put("on", Arrays.asList(Shared.Widgets.THEMES).indexOf(Palette.theme(p)));
		if (i.equals("layouts")) {
			JSONArray ids = new JSONArray(),
				names = new JSONArray(),
				icons = new JSONArray();
			// In the order of their names: a tile that moves at each touch would be touched by mistake.
			List<String> used = new ArrayList<String>(Store.recent(c));
			used.remove(Store.layout(c).id);
			used.add(0, Store.layout(c).id);
			used = new ArrayList<String>(used.subList(0, Math.min(used.size(), Faces.room(i, ""))));
			java.util.Collections.sort(used);
			for (String id : used) {
				ids.put(id);
				names.put(Store.layout(c, id).name);
				icons.put("KEYS");
			}
			return d
				.put(ACTS, ids)
				.put(LABELS, names)
				.put(ICONS, icons)
				.put("on", used.indexOf(Store.layout(c).id));
		}
		if (i.equals("shortcuts")) {
			JSONArray names = new JSONArray(),
				icons = new JSONArray(Arrays.asList("VOICE", "CLIPS", "GO", "SETTINGS"));
			for (String s : Shared.Widgets.SHORTCUTS)
				names.put(say.get(s.equals("dictation") ? "name.dictation" : "shortcut." + s));
			return d
				.put(ACTS, new JSONArray(Arrays.asList(Shared.Widgets.SHORTCUTS)))
				.put(LABELS, names)
				.put(ICONS, icons);
		}
		if (i.equals("dictation")) return d.put("about", say.get("text.into_note"));
		if (i.equals("next_theme")) {
			String worn = Palette.theme(p);
			boolean ours = Arrays.asList(Shared.Widgets.THEMES).contains(worn);
			// Another one, ready-made or of the user, has no name in every language: none is said rather than a wrong one.
			return d.put(
				"about",
				ours ? Faces.theme(say, worn) : Palette.follows(worn) ? say.get("option.color_system") : ""
			);
		}
		if (i.equals("learned")) return d.put("about", say.number(Learned.size(c)) + " " + say.get("unit.words"));
		throw new IllegalArgumentException("widget " + i);
	}

	/** The most tiles a widget has. */
	private static final int MOST = Shared.Widgets.LIMITS_CLIPS;

	private static JSONObject copies(JSONObject d, List<String> all) throws JSONException {
		return d.put(LABELS, new JSONArray(all)).put(ACTS, new JSONArray(all));
	}
}
