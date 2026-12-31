package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.util.Log;
import ergopti.dictionary.Letters;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.Future;
import java.util.concurrent.FutureTask;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** The settings and the files of the app. */
final class Store {

	private Store() {}

	static final class Item {

		String id, name, lang, source;
		/** What the order of a list measures, or nothing. */
		String note = "";

		public String toString() {
			return name;
		}
	}

	static final class Family {

		String id, name, hint;
		/** Whether it is on until the user chooses. */
		boolean on;

		Family(String i, String n, String h, boolean on) {
			id = i;
			name = n;
			hint = h;
			this.on = on;
		}
	}

	static final Family[] FAMILIES = families();

	private static Family[] families() {
		Family[] l = new Family[Shared.Hotstrings.FAMILIES_ID.length];
		for (int i = 0; i < l.length; i++) l[i] = new Family(
			Shared.Hotstrings.FAMILIES_ID[i],
			Shared.Hotstrings.FAMILIES_NAME[i],
			Shared.Hotstrings.FAMILIES_HINT[i],
			Shared.Hotstrings.FAMILIES_ON[i]
		);
		return l;
	}

	/** From this width in dp the screen counts as open. */
	static final int WIDE = Shared.Tuning.KEYBOARD_WIDE;
	static final String[] SHAPES = Shared.Shapes.KEYBOARDS_ID;
	static final String[] SHAPE_NAMES = Shared.Shapes.KEYBOARDS_NAME;
	private static JSONObject boards;

	/** The keys of a column keyboard: code, x, y, row. */
	static String[][] board(Context c, String id) {
		try {
			if (boards == null) boards = data(c, "boards.json");
			JSONArray a = boards.getJSONArray(id);
			String[][] r = new String[a.length()][];
			for (int i = 0; i < r.length; i++) r[i] = a.getString(i).split(" ");
			return r;
		} catch (JSONException e) {
			throw new IllegalStateException("board " + id, e);
		}
	}

	/** The file of the settings. */
	static final String SETTINGS = "clavier";

	/** Lets go of the shapes of the keyboards, read again for the next one. */
	static void forget() {
		boards = null;
	}

	/**
	 * The settings. One key reads some thirty of them, and each used to ask Android for their file again, behind a lock
	 * every thread of the app shares.
	 */
	static SharedPreferences prefs(Context c) {
		// A preview wears settings of its own, which are never those that are kept here.
		if (c instanceof Worn) return c.getSharedPreferences(SETTINGS, Context.MODE_PRIVATE);
		Context app = c.getApplicationContext();
		Settings now = settings;
		if (now == null || app == null || now.app.get() != app) settings = now = new Settings(
			app,
			c.getSharedPreferences(SETTINGS, Context.MODE_PRIVATE)
		);
		return now.file;
	}

	private static final class Settings {

		/** The application these are the settings of; another one, in a test, has its own. */
		final java.lang.ref.WeakReference<Context> app;
		final SharedPreferences file;

		Settings(Context app, SharedPreferences file) {
			this.app = new java.lang.ref.WeakReference<Context>(app);
			this.file = file;
		}
	}

	private static volatile Settings settings;

	/** Whether a hotstring family is on: the user's choice, or that of the shared data. */
	static boolean family(Context c, String id) {
		for (Family f : FAMILIES) if (f.id.equals(id)) return prefs(c).getBoolean("family_" + id, f.on);
		throw new IllegalArgumentException("family " + id);
	}

	/** A file the build put in the application: a phone that cannot read it cannot read the application. */
	static byte[] carried(Context c, String path) {
		try {
			return bytes(c, path);
		} catch (IOException e) {
			throw new IllegalStateException(path, e);
		}
	}

	/** The text of such a file. */
	static String asset(Context c, String path) {
		return new String(carried(c, path), StandardCharsets.UTF_8);
	}

	/** The object of such a file. */
	static JSONObject data(Context c, String path) {
		try {
			return new JSONObject(asset(c, path));
		} catch (JSONException e) {
			throw new IllegalStateException(path, e);
		}
	}

	private static volatile Letters letters;

	/** The letters every driver knows, read once: a key may ask for them. */
	static Letters letters(Context c) {
		Letters l = letters;
		if (l != null) return l;
		l = new Letters(asset(c, "words/charset.txt"));
		letters = l;
		return l;
	}

	/** A file of the application that a test build may lack. */
	static byte[] bytes(Context c, String path) throws IOException {
		InputStream in = c.getAssets().open(path);
		try {
			ByteArrayOutputStream o = new ByteArrayOutputStream();
			byte[] b = new byte[16384];
			int n;
			while ((n = in.read(b)) > 0) o.write(b, 0, n);
			return o.toByteArray();
		} finally {
			in.close();
		}
	}

	/** No file or answer read here is nested deeper; beyond, reading it would fill the stack. */
	private static final int DEEPEST = 32;

	/** Reads an object that comes from outside the application. */
	static JSONObject json(String s) throws JSONException {
		int deep = 0;
		boolean quoted = false;
		for (int i = 0; i < s.length(); i++) {
			char c = s.charAt(i);
			if (quoted && c == '\\') i++;
			else if (c == '"') quoted = !quoted;
			else if (!quoted && (c == '{' || c == '[') && ++deep > DEEPEST) throw new JSONException("trop de niveaux");
			else if (!quoted && (c == '}' || c == ']')) deep--;
		}
		return new JSONObject(s);
	}

	static String text(java.io.File f) throws IOException {
		InputStream in = new java.io.FileInputStream(f);
		try {
			ByteArrayOutputStream o = new ByteArrayOutputStream();
			byte[] b = new byte[16384];
			int n;
			while ((n = in.read(b)) > 0) o.write(b, 0, n);
			return o.toString("UTF-8");
		} finally {
			in.close();
		}
	}

	static void write(java.io.File f, String s) throws IOException {
		java.io.FileOutputStream o = new java.io.FileOutputStream(f);
		try {
			o.write(s.getBytes("UTF-8"));
			// On the disk before the file takes its name, or a phone that stops now would keep an empty one.
			o.getFD().sync();
		} finally {
			o.close();
		}
	}

	/** The layouts the user imported, one file each. */
	static java.io.File imported(Context c) {
		java.io.File d = new java.io.File(c.getFilesDir(), "layouts");
		if (!d.isDirectory() && !d.mkdirs()) throw new IllegalStateException("layouts folder");
		return d;
	}

	/** A layout with fewer keys than this could not write a word. */
	private static final int LEAST = 20;

	/** The file of an imported layout: its name in plain letters, and a sign of its own when these do not say it all. */
	static String id(String name) {
		String folded = Words.fold(name),
			plain = folded.replaceAll("[^a-z0-9]+", "-");
		boolean whole = !plain.replace("-", "").isEmpty();
		for (char c : folded.toCharArray()) whole &= c < 128 || !Character.isLetterOrDigit(c);
		return "own-" + plain + (whole ? "" : "-" + Integer.toHexString(name.hashCode()));
	}

	static String importLayout(Context c, String name, byte[] file) throws IOException, JSONException {
		String s = new String(file, "UTF-8");
		JSONObject o = s.trim().startsWith("{") ? json(s) : Keylayout.read(file);
		String id = id(o.getString("name"));
		if (Layout.parse(id, o.toString()).rows.size() < LEAST) throw new IOException(
			"Moins de " + LEAST + " touches lues"
		);
		write(new java.io.File(imported(c), id + ".json"), o.toString());
		return id;
	}

	static Layout layout(Context c) {
		return layout(c, prefs(c).getString("layout", Shared.Defaults.LAYOUT));
	}

	/** Whether a layout chosen once is still there: a backup may have replaced those the user imported. */
	static boolean has(Context c, String id) {
		if (id.startsWith("own-")) return new java.io.File(imported(c), id + ".json").isFile();
		try {
			Packs.layout(c, id);
			return true;
		} catch (IOException e) {
			return false;
		}
	}

	/** One of the library; ours in its place while the file that holds it is still to come. */
	private static Layout shared(Context c, String id) throws IOException {
		try {
			return Packs.layout(c, id);
		} catch (java.io.FileNotFoundException e) {
			android.util.Log.w("Clavier", "layout " + id + " to come", e);
			return Packs.standIn(c, id);
		}
	}

	static Layout layout(Context c, String id) {
		try {
			Layout l = id.startsWith("own-")
				? Layout.parse(id, text(new java.io.File(imported(c), id + ".json")))
				: shared(c, id);
			JSONObject own = own(c, id);
			for (java.util.Iterator<String> i = own.keys(); i.hasNext(); ) {
				String k = i.next();
				JSONArray a = own.getJSONArray(k);
				String[] v = new String[4];
				for (int j = 0; j < 4; j++) v[j] = a.isNull(j) ? null : a.getString(j);
				l.rows.put(k, v);
				if (v[2] != null) l.altgr = true;
			}
			return l;
		} catch (IOException e) {
			throw new IllegalStateException("layout " + id, e);
		} catch (JSONException e) {
			throw new IllegalStateException("layout " + id, e);
		}
	}

	/** The keys the user changed in a layout: code → four levels. */
	static JSONObject own(Context c, String id) {
		try {
			return new JSONObject(prefs(c).getString("own_" + id, "{}"));
		} catch (JSONException e) {
			throw new IllegalStateException("own keys of " + id, e);
		}
	}

	/** The layouts used last, the newest first; those offered at first follow until enough are used. */
	static List<String> recent(Context c) {
		List<String> ids = new ArrayList<String>();
		for (String id : prefs(c).getString("last", Shared.Defaults.LAST).split(",")) if (!id.isEmpty()) ids.add(id);
		return ids;
	}

	/** The same, or none before the user chose one. */
	static List<String> used(Context c) {
		return prefs(c).contains("last") ? recent(c) : new ArrayList<String>();
	}

	/** Every layout: the last ones used first, then French, then the others, by name. */
	static List<Item> items(Context c) {
		final List<String> last = recent(c);
		List<Item> r = new ArrayList<Item>();
		try {
			java.io.File others = Packs.others(c);
			// The application's own come first: it reads those in its place, whatever the file says of them.
			Set<String> ids = new HashSet<String>();
			list(r, ids, asset(c, "index.json"));
			if (others != null) list(
				r,
				ids,
				new String(LanguageFile.part(others, Shared.LanguageFiles.PART_LAYOUTS_INDEX), "UTF-8")
			);
			for (java.io.File f : imported(c).listFiles()) {
				Item t = new Item();
				t.id = f.getName().replace(".json", "");
				t.name = new JSONObject(text(f)).getString("name");
				t.lang = "fr";
				t.source = "Importée";
				r.add(t);
			}
		} catch (IOException e) {
			throw new IllegalStateException("index", e);
		} catch (JSONException e) {
			throw new IllegalStateException("index", e);
		}
		Collections.sort(
			r,
			new Comparator<Item>() {
				private int rank(Item t) {
					int i = last.indexOf(t.id);
					return i >= 0 ? i : t.lang.equals("fr") ? 100 : 200;
				}

				public int compare(Item a, Item b) {
					int d = rank(a) - rank(b);
					return d != 0 ? d : a.name.compareToIgnoreCase(b.name);
				}
			}
		);
		return r;
	}

	private static void list(List<Item> r, Set<String> ids, String index) throws JSONException {
		JSONArray a = new JSONArray(index);
		for (int i = 0; i < a.length(); i++) {
			JSONArray x = a.getJSONArray(i);
			if (!ids.add(x.getString(0))) continue;
			Item t = new Item();
			t.id = x.getString(0);
			t.name = x.getString(1);
			t.lang = x.getString(2);
			t.source = x.getString(3);
			r.add(t);
		}
	}

	/** Whether a layout writes a language whose words are all known here; an imported one counts as French, as in items(). */
	static boolean known(Layout l) {
		return l.id.startsWith("own-") || l.lang.equals("fr") || l.lang.equals("en");
	}

	static void choose(Context c, String id) {
		StringBuilder l = new StringBuilder(id);
		int n = 1;
		for (String s : recent(c)) if (!s.equals(id) && n++ < 10) l.append(',').append(s);
		prefs(c).edit().putString("layout", id).putString("last", l.toString()).apply();
	}

	/** The user's own hotstrings, one « abréviation = texte » per line. */
	static String mine(Context c) {
		return prefs(c).getString("mine", "mel = Je te rappelle dans cinq minutes.\n");
	}

	/** The hotstrings, read on a thread of their own: nothing needs them before the second letter of a word. */
	static Future<Hotstrings> reading(final Context c) {
		FutureTask<Hotstrings> r = new FutureTask<Hotstrings>(
			new Callable<Hotstrings>() {
				public Hotstrings call() {
					Opening.begins(Opening.HOTSTRINGS);
					Hotstrings h = hotstrings(c);
					Opening.ends(Opening.HOTSTRINGS);
					return h;
				}
			}
		);
		new Thread(r, "hotstrings").start();
		return r;
	}

	/** No hotstring at all, for an application set apart without them. */
	static Future<Hotstrings> none() {
		FutureTask<Hotstrings> r = new FutureTask<Hotstrings>(
			new Callable<Hotstrings>() {
				public Hotstrings call() {
					return new Hotstrings();
				}
			}
		);
		r.run();
		return r;
	}

	/** Deletes a file that serves no more; what Android keeps all the same is told in the log. */
	static void drop(java.io.File f) {
		if (f.exists() && !f.delete()) Log.w("Clavier", f.getName() + " not deleted");
	}

	/** What another thread reads, once it is there. */
	static <T> T waited(Future<T> reading) {
		try {
			return reading.get();
		} catch (InterruptedException e) {
			throw new IllegalStateException("reading", e);
		} catch (ExecutionException e) {
			throw new IllegalStateException("reading", e);
		}
	}

	static Hotstrings hotstrings(Context c) {
		Hotstrings h = new Hotstrings();
		Map<String, String> came = came(c);
		for (Family f : FAMILIES) {
			if (!family(c, f.id)) continue;
			if (language(f.id) == null) read(h, asset(c, "hotstrings/" + f.id + ".tsv"));
			else if (came.containsKey(f.id)) read(h, came.get(f.id));
		}
		for (String[] own : Mine.read(mine(c)))
			h.add(own[0], own[1], Hotstrings.WORD | (own[0].endsWith(Hotstrings.MAGIC) ? Hotstrings.AUTO : 0), 50);
		h.ready();
		return h;
	}

	/** The language a family of hotstrings comes with, or null for one of the application. */
	static String language(String family) {
		String[] all = Shared.HotstringLanguages.FAMILY;
		for (int i = 0; i < all.length; i++) if (all[i].equals(family)) return Shared.HotstringLanguages.LANGUAGE[i];
		return null;
	}

	/** The families that came with the languages, each as the application would carry it. A line there starts with its family. */
	private static Map<String, String> came(Context c) {
		Map<String, String> r = new HashMap<String, String>();
		for (String l : LanguageFiles.spoken(c)) {
			java.io.File f = LanguageFiles.stored(c, LanguageFiles.HOTSTRINGS, l);
			if (f != null) try {
				String all = new String(LanguageFile.part(f, Shared.LanguageFiles.PART_HOTSTRINGS_FAMILIES), "UTF-8");
				// Its lines follow one another by family.
				for (int from = 0; from < all.length(); ) {
					String family = all.substring(from, all.indexOf('\t', from));
					StringBuilder b = new StringBuilder();
					while (all.startsWith(family + "\t", from)) {
						int end = all.indexOf('\n', from) + 1;
						if (end == 0) throw new IOException("cut short");
						b.append(all, from + family.length() + 1, end);
						from = end;
					}
					r.put(family, b.toString());
				}
			} catch (IOException | RuntimeException e) {
				// The others go on, until the file comes again.
				android.util.Log.w("Clavier", "hotstrings of " + l, e);
			}
		}
		return r;
	}

	static void read(Hotstrings h, String tsv) {
		for (String s : tsv.split("\n")) {
			if (s.isEmpty()) continue;
			String[] f = s.split("\t", -1);
			h.add(
				f[0].replace("\\n", "\n").replace("\\t", "\t"),
				f[1].replace("\\n", "\n").replace("\\t", "\t"),
				Integer.parseInt(f[2]),
				Integer.parseInt(f[3])
			);
		}
	}
}
