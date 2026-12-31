package keyboard;

import android.content.SharedPreferences;
import java.util.ArrayList;
import java.util.List;

/** What one application changes: its keyboard (InUse), or its layout alone, and which aids it keeps. Without a choice, it is as everywhere else. */
final class PerApp {

	/** The applications the keyboard wrote in, the last first, so that the settings can offer them. Never in a backup. */
	static final String SEEN = "apps";
	private static final int MOST = 20;
	private static final String KEY = "app.";
	static final String LAYOUT = ".layout",
		CORRECT = ".correct",
		TIPS = ".tips",
		HOT = ".hot";
	/** The value of a choice left as everywhere else. */
	static final String SAME = "";
	static final String[] ONS = { SAME, "off" },
		ON_NAMES = { "Comme partout", "Jamais ici" };
	private static final String[] ALL = { LAYOUT, CORRECT, TIPS, HOT };

	private PerApp() {}

	static String key(String app, String what) {
		return KEY + app + what;
	}

	static boolean isKey(String key) {
		return key != null && key.startsWith(KEY);
	}

	static String get(SharedPreferences p, String app, String what, String usual) {
		String v = app.isEmpty() ? SAME : p.getString(key(app, what), SAME);
		return v.equals(SAME) ? usual : v;
	}

	static boolean off(SharedPreferences p, String app, String what) {
		return get(p, app, what, SAME).equals("off");
	}

	/** Whether this application has a choice of its own. */
	static boolean set(SharedPreferences p, String app) {
		for (String w : ALL) if (!p.getString(key(app, w), SAME).equals(SAME)) return true;
		return false;
	}

	static void clear(SharedPreferences p, String app) {
		SharedPreferences.Editor e = p.edit();
		for (String w : ALL) e.remove(key(app, w));
		e.apply();
	}

	static List<String> seen(SharedPreferences p) {
		List<String> r = new ArrayList<String>();
		for (String s : p.getString(SEEN, "").split("\n")) if (!s.isEmpty()) r.add(s);
		return r;
	}

	/** Remembers an application; those with a choice of their own are never dropped. */
	static void see(SharedPreferences p, String app) {
		// Asked at each field, nearly always for the application already first.
		if (app.isEmpty() || p.getString(SEEN, "").startsWith(app + "\n")) return;
		List<String> l = seen(p);
		l.remove(app);
		l.add(0, app);
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < l.size(); i++) if (i < MOST || set(p, l.get(i))) b.append(l.get(i)).append('\n');
		p.edit().putString(SEEN, b.toString()).apply();
	}
}
