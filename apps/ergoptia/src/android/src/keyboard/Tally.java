package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import java.util.HashMap;
import java.util.Map;
import java.util.TreeMap;

/**
 * How often each key of a layout, each language and each application served: totals without a date, so that none tells a
 * text. Nothing is counted before a widget that shows it is added, and all of it goes with the last of these widgets.
 */
final class Tally {

	/** What is counted, as widgets.json names it. */
	static final String KEYS = "keys",
		LANGUAGES = "languages",
		APPS = "apps";
	/** The file of the totals, which no backup takes. */
	static final String FILE = "typingTotals";
	/** What stands between the name of a total and the layout it is of. */
	private static final char OF = '/';

	private final Context c;
	/** What was typed since the last save. */
	private final Map<String, Integer> more = new HashMap<String, Integer>();
	private boolean keys, languages, apps;
	/** After how many changes of the widgets that was read. */
	private int read;

	Tally(Context c) {
		this.c = c;
		wanted();
	}

	/** Reads again what the widgets of the home screen need. */
	private void wanted() {
		read = Widgets.changes;
		keys = Widgets.counts(c, KEYS);
		languages = Widgets.counts(c, LANGUAGES);
		apps = Widgets.counts(c, APPS);
	}

	/** Whether the keys are counted: finding the one of a letter would be work for nothing. */
	boolean keys() {
		if (read != Widgets.changes) wanted();
		return keys;
	}

	boolean languages() {
		return languages;
	}

	void key(String layout, String code) {
		if (keys) add(KEYS + OF + layout + OF + code);
	}

	void language(String code) {
		if (languages && !code.isEmpty()) add(LANGUAGES + OF + code);
	}

	private boolean wants(String name) {
		return name.startsWith(KEYS + OF) ? keys : name.startsWith(LANGUAGES + OF) ? languages : apps;
	}

	/** Whether anything is counted at all. */
	boolean counts() {
		return keys() || languages || apps;
	}

	void app(String app) {
		if (apps && !app.isEmpty()) add(APPS + OF + app);
	}

	private void add(String name) {
		Integer n = more.get(name);
		more.put(name, n == null ? 1 : n + 1);
	}

	/** Adds what was typed to the totals, on another thread; the largest of a list is halved with its neighbors once full. */
	void save() {
		if (more.isEmpty()) return;
		if (read != Widgets.changes) wanted();
		SharedPreferences p = file(c);
		SharedPreferences.Editor e = p.edit();
		TreeMap<String, Integer> full = new TreeMap<String, Integer>();
		for (Map.Entry<String, Integer> it : more.entrySet()) {
			// Its widget went since: what it showed is erased, and what waited here goes with it.
			if (!wants(it.getKey())) continue;
			int n = p.getInt(it.getKey(), 0) + it.getValue();
			e.putInt(it.getKey(), n);
			if (n > Shared.Widgets.LIMITS_KEYS_MOST) full.put(list(it.getKey()), n);
		}
		e.apply();
		more.clear();
		for (String list : full.keySet()) {
			e = p.edit();
			for (Map.Entry<String, ?> it : p.getAll().entrySet())
				if (list(it.getKey()).equals(list)) e.putInt(it.getKey(), (Integer) it.getValue() / 2);
			e.apply();
		}
	}

	private static String list(String name) {
		return name.substring(0, name.lastIndexOf(OF) + 1);
	}

	/** The totals of a kind, for the layout when it is keys. */
	static Map<String, Integer> read(Context c, String kind, String layout) {
		String start = kind + OF + (layout.isEmpty() ? "" : layout + OF);
		Map<String, Integer> of = new TreeMap<String, Integer>();
		for (Map.Entry<String, ?> e : file(c).getAll().entrySet())
			if (list(e.getKey()).equals(start)) of.put(e.getKey().substring(start.length()), (Integer) e.getValue());
		return of;
	}

	/** Erases a kind that no widget shows any more. */
	static void forget(Context c, String kind) {
		SharedPreferences.Editor e = file(c).edit();
		for (String name : file(c).getAll().keySet()) if (name.startsWith(kind + OF)) e.remove(name);
		e.apply();
	}

	static void forget(Context c) {
		file(c).edit().clear().apply();
	}

	private static SharedPreferences file(Context c) {
		return c.getSharedPreferences(FILE, Context.MODE_PRIVATE);
	}
}
