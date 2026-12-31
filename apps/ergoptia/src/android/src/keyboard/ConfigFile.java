package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import java.io.File;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * The file of the settings, config.toml, as the computers write theirs: the same names where a computer has the same
 * setting, [phone] for the others, and only what the user changed. The file is the truth. What the keyboard reads while
 * it draws is a copy of it, made again only when the file is another one than the last that was read or written.
 */
final class ConfigFile {

	static final String FILE = "config.toml";
	/** Which file the copy was made from: kept beside the settings, whose every change draws the keyboard again. */
	private static final String READ = "config";
	/** Whether the settings that change now only lose what says nothing: their values stay, so nothing is drawn again. */
	static boolean settling;
	private static final List<String> STAMP = Toml.path(Shared.Config.STAMP);
	/** Several settings often change together: the file is written once they have. */
	private static final int SETTLED_MS = Shared.Config.SETTLED_MS;
	private static final ExecutorService WRITER = Executors.newSingleThreadExecutor();

	private ConfigFile() {}

	static File file(Context c) {
		return new File(c.getFilesDir(), FILE);
	}

	// ----- Names -----

	/** Whether a setting is in the file: not what stays on this phone, nor what has a file of its own on a computer. */
	static boolean holds(String name) {
		if (Situation.of(name) != null) return Situation.takes(Situation.setting(name));
		if (Backup.local(name) || Arrays.asList(Shared.Config.APART).contains(name)) return false;
		for (String b : Shared.Config.APART_BEGINS) if (name.startsWith(b)) return false;
		return true;
	}

	/** Where a setting stands in the file. */
	static List<String> path(String name) {
		String situation = Situation.of(name);
		if (situation != null) {
			List<String> l = new ArrayList<String>(Toml.path(Shared.Situations.TABLE));
			l.add(situation);
			l.add(snake(Situation.setting(name)));
			return l;
		}
		for (int i = 0; i < Shared.Config.DESKTOP_ID.length; i++) if (
			Shared.Config.DESKTOP_ID[i].equals(name)
		) return Toml.path(Shared.Config.DESKTOP_PATH[i]);
		for (int i = 0; i < Shared.Config.GROUPS_BEGINS.length; i++) {
			if (!name.startsWith(Shared.Config.GROUPS_BEGINS[i])) continue;
			List<String> l = new ArrayList<String>(Toml.path(Shared.Config.GROUPS_TABLE[i]));
			String rest = name.substring(Shared.Config.GROUPS_BEGINS[i].length());
			int cut = PerApp.isKey(name) ? rest.lastIndexOf('.') : -1;
			if (cut > 0) l.add(rest.substring(0, cut));
			l.add(rest.substring(cut + 1));
			return l;
		}
		return Arrays.asList(Shared.Config.TABLE, snake(name));
	}

	/** backWords is back_words in a file. */
	static String snake(String name) {
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < name.length(); i++) {
			char c = name.charAt(i);
			if (c >= 'A' && c <= 'Z') b.append(i > 0 && name.charAt(i - 1) != '_' ? "_" : "").append((char) (c + 32));
			else b.append(c);
		}
		return b.toString();
	}

	/** The setting that stands there, or null when this version has none. */
	private static String name(List<String> path, Map<String, String> own) {
		String last = path.get(path.size() - 1);
		List<String> table = path.subList(0, path.size() - 1);
		for (int i = 0; i < Shared.Config.DESKTOP_PATH.length; i++) if (
			Toml.path(Shared.Config.DESKTOP_PATH[i]).equals(path)
		) return Shared.Config.DESKTOP_ID[i];
		if (table.equals(Arrays.asList(Shared.Config.TABLE))) return own.get(last);
		for (String s : Shared.Situations.SITUATIONS_ID) {
			List<String> t = new ArrayList<String>(Toml.path(Shared.Situations.TABLE));
			t.add(s);
			if (table.equals(t)) return own.get(last) == null ? null : Situation.key(s, own.get(last));
		}
		for (int i = 0; i < Shared.Config.GROUPS_BEGINS.length; i++) {
			List<String> t = Toml.path(Shared.Config.GROUPS_TABLE[i]);
			String begins = Shared.Config.GROUPS_BEGINS[i];
			if (t.equals(table)) return begins + last;
			if (PerApp.isKey(begins) && table.size() == t.size() + 1 && table.subList(0, t.size()).equals(t)) return (
				begins + table.get(t.size()) + "." + last
			);
		}
		return null;
	}

	// ----- Values -----

	private static Object toFile(String name, Object v) {
		if (v instanceof Integer && Known.isColor(name)) {
			int color = (Integer) v;
			return color >>> 24 == 0xff ? String.format("#%06x", color & 0xffffff) : String.format("#%08x", color);
		}
		return v instanceof Integer ? (Object) Long.valueOf((Integer) v) : v;
	}

	/** The value as the keyboard keeps it, or null when it is none this setting may have. */
	private static Object fromFile(String name, Object v) {
		Object r = v;
		if (v instanceof Long) {
			long n = (Long) v;
			if (n < Integer.MIN_VALUE || n > Integer.MAX_VALUE) return null;
			r = (int) n;
		} else if (v instanceof String && Known.isColor(name)) {
			String s = (String) v;
			if (!s.matches("#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})")) return null;
			r = (int) Long.parseLong((s.length() == 7 ? "ff" : "") + s.substring(1), 16);
		}
		return Known.takes(name, r) ? r : null;
	}

	/** The value a setting has until the user chooses, or null where that depends on something else. */
	static Object usual(String name) {
		// An exception says something whatever its value, unless the situation has it by itself.
		if (Situation.of(name) != null) return Situation.usual(Situation.of(name), Situation.setting(name));
		if (PerApp.isKey(name)) return PerApp.SAME;
		if (name.startsWith(Predictor.FIXES) || name.startsWith("gif_")) return true;
		if (name.startsWith(Strikes.KEY) || Shortcuts.isKey(name)) return Gestes.NONE;
		return Usual.ALL.get(name);
	}

	private static final class Usual {

		static final Map<String, Object> ALL = new HashMap<String, Object>();

		static {
			for (int i = 0; i < Shared.Config.FLAGS_ID.length; i++) ALL.put(
				Shared.Config.FLAGS_ID[i],
				Shared.Config.FLAGS_USUAL[i]
			);
			for (int i = 0; i < Shared.Config.NUMBERS_ID.length; i++) ALL.put(
				Shared.Config.NUMBERS_ID[i],
				Shared.Config.NUMBERS_USUAL[i]
			);
			for (int i = 0; i < Shared.Config.TEXTS_ID.length; i++) ALL.put(
				Shared.Config.TEXTS_ID[i],
				Shared.Config.TEXTS_USUAL[i]
			);
			for (int i = 0; i < KeyboardView.TOOLS.length; i++) ALL.put("tool" + i, KeyboardView.TOOLS_ON.contains(i));
			for (int fingers = Gestes.FEWEST; fingers <= Gestes.MOST; fingers++) for (String move : Gestes.MOVES)
				ALL.put(Gestes.key(fingers, move), Gestes.usual(fingers, move));
			for (String[] k : Layers.KEYS) {
				ALL.put(Layers.key(Layers.SHIFT, k[0]), k[1]);
				ALL.put(Layers.key(Layers.ALT, k[0]), k[2]);
			}
			for (int i = 0; i < Shared.WrapSymbols.GROUPS_ID.length; i++) ALL.put(
				Wrap.GROUP + Shared.WrapSymbols.GROUPS_ID[i],
				Shared.WrapSymbols.GROUPS_USUAL[i]
			);
			for (String key : Navigation.keys()) ALL.put(Navigation.KEY + key, Navigation.ADVISED);
			// A wide screen follows the narrow one until it has a choice of its own.
			for (String shape : new String[] { "shape", "middle", "beyond", "zero" })
				for (Mode m : Mode.values()) if (m != Mode.NARROW) ALL.put(shape + m.key, Mode.AS_NARROW);
			ALL.put("shape" + Mode.NARROW.key, Mode.NARROW.shape);
			ALL.put("middle" + Mode.NARROW.key, Board.MIDDLE[0]);
			ALL.put("beyond" + Mode.NARROW.key, Mode.BEYONDS[0]);
			ALL.put("zero" + Mode.NARROW.key, Mode.ZEROS[1]);
			ALL.put(TryField.ON, true);
			ALL.put(Autofills.ON, true);
			ALL.put(Dates.ON, Shared.Dates.ON);
			ALL.put(Layers.LOCKED, false);
			ALL.put("whole", false);
		}
	}

	// ----- Reading and writing a file -----

	/** What a file says. */
	static final class Said {

		/** The settings this version has, as the keyboard keeps them. */
		final Map<String, Object> settings = new TreeMap<String, Object>();
		/** The names this version does not have, or that hold something else here. */
		final List<String> unknown = new ArrayList<String>();
		/** The lines that say nothing. */
		final List<Integer> broken;

		Said(Toml t) {
			broken = t.broken;
			Map<String, String> own = new HashMap<String, String>();
			for (String n : Known.names()) if (holds(n)) own.put(snake(n), n);
			for (Toml.Entry e : t.entries) {
				if (e.path.equals(STAMP)) continue;
				String name = name(e.path, own);
				Object v = name == null ? null : fromFile(name, e.value);
				if (v == null) unknown.add(android.text.TextUtils.join(".", e.path));
				else settings.put(name, v);
			}
		}

		/** Whether this is no settings file at all. */
		boolean isNothing() {
			return settings.isEmpty() && unknown.isEmpty();
		}
	}

	/** The file these settings make of the one before: a line nobody changed keeps its bytes. */
	static String written(String before, Map<String, ?> settings) {
		Toml t = new Toml(before);
		if (t.text.trim().isEmpty()) t = new Toml("").with(STAMP, (long) Shared.Config.VERSION);
		Map<String, Object> now = new TreeMap<String, Object>();
		for (Map.Entry<String, ?> e : settings.entrySet())
			if (chosen(e.getKey(), e.getValue())) now.put(e.getKey(), e.getValue());
		for (String name : new Said(t).settings.keySet()) if (!now.containsKey(name)) t = t.with(path(name), null);
		for (Map.Entry<String, Object> e : now.entrySet()) t = t.with(path(e.getKey()), toFile(e.getKey(), e.getValue()));
		return t.text;
	}

	/** Whether the file says it: a setting of its own, whose value is not the usual one. */
	private static boolean chosen(String name, Object v) {
		return holds(name) && Known.takes(name, v) && !v.equals(usual(name));
	}

	// ----- The file of this phone -----

	private static final Handler MAIN = new Handler(Looper.getMainLooper());
	/** Android keeps a listener only as long as someone else does. */
	private static SharedPreferences.OnSharedPreferenceChangeListener listener;
	private static SharedPreferences heard;

	/** Reads the file if it is not the one the settings came from, and follows what changes from now on. */
	static void open(Context c) {
		final Context app = c.getApplicationContext();
		final SharedPreferences p = Store.file(app);
		File f = file(app);
		if (f.isFile() && !stamp(f).equals(mark(app).getString(READ, ""))) try {
			read(app, p, f);
		} catch (IOException e) {
			Log.e("Clavier", "settings file unreadable", e);
		}
		if (heard == p) return;
		final Runnable write = new Runnable() {
			public void run() {
				WRITER.execute(
					new Runnable() {
						public void run() {
							write(app);
						}
					}
				);
			}
		};
		listener = new SharedPreferences.OnSharedPreferenceChangeListener() {
			public void onSharedPreferenceChanged(SharedPreferences from, String name) {
				if (settling || (name != null && !holds(name))) return;
				MAIN.removeCallbacks(write);
				MAIN.postDelayed(write, SETTLED_MS);
			}
		};
		heard = p;
		p.registerOnSharedPreferenceChangeListener(listener);
		// A phone that stopped before the file was written, or that never had one.
		MAIN.postDelayed(write, SETTLED_MS);
	}

	/** Waits until nothing is left to write; for the tests. */
	static void idle() throws Exception {
		WRITER.submit(
			new Runnable() {
				public void run() {}
			}
		).get();
	}

	private static SharedPreferences mark(Context c) {
		return c.getSharedPreferences(READ, Context.MODE_PRIVATE);
	}

	private static String stamp(File f) {
		return f.length() + ":" + f.lastModified();
	}

	private static void read(Context c, SharedPreferences p, File f) throws IOException {
		Said said = new Said(new Toml(Store.text(f)));
		if (!said.broken.isEmpty()) Log.w("Clavier", "settings file, lines left out: " + said.broken);
		Map<String, Object> after = new HashMap<String, Object>(said.settings);
		for (Map.Entry<String, ?> e : p.getAll().entrySet()) if (!holds(e.getKey())) after.put(e.getKey(), e.getValue());
		Worn.put(p, after);
		mark(c).edit().putString(READ, stamp(f)).apply();
	}

	/** Whether the user changed a setting: it holds something else than what it has by itself. */
	static boolean changed(SharedPreferences p, String name) {
		if (p instanceof InForce && ((InForce) p).isPage()) {
			String key = ((InForce) p).key(name);
			return p.getAll().containsKey(key) && !p.getAll().get(key).equals(usual(key));
		}
		if (!p.contains(name)) return false;
		return !p.getAll().get(name).equals(usual(name));
	}

	/** The file as it is now, what was just changed included. */
	static String text(Context c) throws IOException {
		File f = file(c);
		return written(f.isFile() ? Store.text(f) : "", Store.file(c).getAll());
	}

	static void write(Context c) {
		write(c, null);
	}

	/**
	 * Puts the settings in the file, and forgets those whose value is the usual one: they follow it if it changes.
	 *
	 * @param from The file to write them in, or null for the one of this phone.
	 */
	static synchronized void write(Context c, String from) {
		final SharedPreferences p = Store.file(c);
		File f = file(c);
		try {
			final Map<String, ?> now = p.getAll();
			String before = f.isFile() ? Store.text(f) : "";
			String after = written(from == null ? before : from, now);
			if (!f.isFile() || !after.equals(before)) {
				File next = new File(f.getPath() + ".new");
				Store.write(next, after);
				if (!next.renameTo(f)) throw new IOException("settings file not replaced");
			}
			mark(c).edit().putString(READ, stamp(f)).apply();
			Runnable follow = new Runnable() {
				public void run() {
					follow(p, now);
				}
			};
			// What listens to the settings hears of them on this thread, before `settling` ends.
			if (Looper.myLooper() == Looper.getMainLooper()) follow.run();
			else MAIN.post(follow);
		} catch (IOException e) {
			Log.e("Clavier", "settings file not written", e);
		}
	}

	/** Forgets the settings that were written with their usual value, unless another one was chosen meanwhile. */
	private static void follow(SharedPreferences p, Map<String, ?> written) {
		SharedPreferences.Editor e = p.edit();
		Map<String, ?> now = p.getAll();
		for (Map.Entry<String, ?> s : written.entrySet()) {
			String name = s.getKey();
			if (holds(name) && s.getValue().equals(usual(name)) && s.getValue().equals(now.get(name))) e.remove(name);
		}
		settling = true;
		try {
			e.apply();
		} finally {
			settling = false;
		}
	}
}
