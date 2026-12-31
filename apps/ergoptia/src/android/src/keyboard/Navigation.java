package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import ergopti.taphold.TapHoldData;
import java.io.File;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The layer of navigation in use: which file each layout takes, those the user changed, and what a key of one says. The
 * files are those of the computers (LayerFile), so that one made there works here.
 */
final class Navigation {

	/** The setting of a layout: the layer it opens; without one, that of every layout, then the one Ergopti ships. */
	static final String CHOSEN = "layer_",
		EVERYWHERE = "layer";
	/** A layout without a layer. */
	static final String NONE = "none",
		OF_LAYOUT = "layout";
	/** What begins the name of a file of the user. */
	static final String OWN = "own-";
	/** The settings of a version before the files, a key each. */
	static final String OLD = "nav_";
	/** The choices of a key before the actions: the one advised, nothing, or the letter it writes. */
	static final String ADVISED = "",
		LETTER = "letter";
	private static final String FOLDER = "layers",
		END = ".toml",
		/** The file of the user made from the settings of a version before. */
		CONVERTED = OWN + "navigation",
		BEFORE = "navigation-avant.json";
	/** The names of the engines for the keys the files name in another way, and the other way round. */
	private static final Map<String, String> CODES = new HashMap<String, String>(),
		NAMES = new HashMap<String, String>();
	/** How the keys sent read, in the words of the settings. */
	private static final String[][] SAID = {
		{ "ctrl", "Ctrl" },
		{ "shift", "Maj" },
		{ "alt", "Alt" },
	};

	static {
		for (String s : TapHoldData.CODES) {
			int space = s.indexOf(' ');
			CODES.put(s.substring(0, space), s.substring(space + 1));
			NAMES.put(s.substring(space + 1), s.substring(0, space));
		}
	}

	private Navigation() {}

	/** The name of a key in the files, from the one an engine gives it; and the other way round. */
	static String code(String key) {
		return CODES.containsKey(key) ? CODES.get(key) : key;
	}

	static String name(String code) {
		return NAMES.containsKey(code) ? NAMES.get(code) : code;
	}

	// ----- The files -----

	/** The files of the user. */
	static File folder(Context c) {
		File d = new File(c.getFilesDir(), FOLDER);
		if (!d.isDirectory() && !d.mkdirs()) throw new IllegalStateException("layers folder");
		return d;
	}

	private static File file(Context c, String id) {
		return new File(folder(c), id + END);
	}

	/** Whether a name is one of a file of the user. */
	static boolean isOwn(String id) {
		return id.matches(OWN + "[a-z0-9-]+");
	}

	/** The files of the user, by name. */
	static List<String> own(Context c) {
		List<String> all = new ArrayList<String>();
		for (String f : folder(c).list())
			if (f.endsWith(END) && isOwn(f.substring(0, f.length() - END.length()))) all.add(
				f.substring(0, f.length() - END.length())
			);
		Collections.sort(all);
		return all;
	}

	/** The text of a layer; one that is gone, or that a later version ships, gives the one of Ergopti, and « none » an empty one. */
	static String text(Context c, String id) throws IOException {
		if (id.equals(NONE)) return "";
		if (file(c, id).isFile()) return Store.text(file(c, id));
		boolean isShipped = java.util.Arrays.asList(c.getAssets().list(FOLDER)).contains(id + END);
		if (!isShipped) android.util.Log.w("Clavier", "no layer " + id + ": the one of Ergopti serves");
		return Store.asset(c, HeldLayer.shipped(isShipped ? id : Shared.Navigation.FILE));
	}

	/** Writes a file of the user at once: a phone that stops now keeps the one before. */
	static void write(Context c, String id, String text) throws IOException {
		if (!isOwn(id)) throw new IllegalArgumentException(id);
		File part = new File(folder(c), id + ".part");
		Store.write(part, text);
		if (!part.renameTo(file(c, id))) throw new IOException("not renamed");
		changes++;
	}

	// ----- The layer in use -----

	/** How many times a file of the user was written: the layer in use is then read again. */
	private static volatile int changes;
	private static volatile Read last;

	private static final class Read {

		final String id;
		final int changes;
		final HeldLayer layer;

		Read(String id, int changes, HeldLayer layer) {
			this.id = id;
			this.changes = changes;
			this.layer = layer;
		}
	}

	/** The layer a layout opens. */
	static String chosen(SharedPreferences p, String layout) {
		String id = p.getString(CHOSEN + layout, p.getString(EVERYWHERE, Shared.Navigation.FILE));
		// No layout carries a layer of its own yet.
		return id.equals(OF_LAYOUT) ? Shared.Navigation.FILE : id;
	}

	/** The layer of a layout, read once until it changes. */
	static HeldLayer of(Context c, String layout) {
		Read r = last;
		if (r == null) convert(c);
		String id = chosen(Store.prefs(c), layout);
		if (r != null && r.id.equals(id) && r.changes == changes) return r.layer;
		int now = changes;
		try {
			last = r = new Read(id, now, new HeldLayer(HeldLayer.read(text(c, id))));
			return r.layer;
		} catch (IOException e) {
			throw new IllegalStateException("layer " + id, e);
		}
	}

	/** Gives a key other work, in a file of the user: one that Ergopti ships is copied first. Null: its usual work. */
	static void change(Context c, String layout, String code, String what) throws IOException {
		change(c, layout, Collections.singletonMap(code, what));
	}

	private static void change(Context c, String layout, Map<String, String> keys) throws IOException {
		SharedPreferences p = Store.prefs(c);
		String id = chosen(p, layout);
		LayerFile file = HeldLayer.read(text(c, id));
		if (!file.isWritable()) throw new IOException("layer " + id + ": " + file.errors);
		String to = isOwn(id) ? id : free(c);
		write(c, to, file.changed(Shared.Navigation.LAYER, keys));
		if (!to.equals(id)) p.edit()
			.putString(CHOSEN + layout, to)
			.apply();
	}

	/** The first name no file of the user has. */
	private static String free(Context c) {
		List<String> taken = own(c);
		for (int n = 1; ; n++) if (!taken.contains(OWN + n)) return OWN + n;
	}

	// ----- The settings of a version before -----

	/** Puts what the user had changed, a setting for each key, in a file of their own; the old values are set aside. */
	static synchronized void convert(Context c) {
		SharedPreferences p = Store.prefs(c);
		Map<String, String> keys = new HashMap<String, String>();
		JSONObject before = new JSONObject();
		SharedPreferences.Editor e = p.edit();
		try {
			for (Map.Entry<String, ?> x : p.getAll().entrySet()) {
				if (!x.getKey().startsWith(OLD)) continue;
				String own = String.valueOf(x.getValue());
				before.put(x.getKey(), own);
				e.remove(x.getKey());
				if (!own.equals(ADVISED)) keys.put(code(x.getKey().substring(OLD.length())), what(own));
			}
			if (before.length() == 0) return;
			Store.write(new File(folder(c), BEFORE), before.toString());
			if (!keys.isEmpty()) {
				LayerFile advised = HeldLayer.read(text(c, Shared.Navigation.FILE));
				write(c, CONVERTED, advised.changed(Shared.Navigation.LAYER, keys));
				e.putString(EVERYWHERE, CONVERTED);
			}
			if (!e.commit()) android.util.Log.e("Clavier", "the layer of an earlier version is read again");
		} catch (IOException | JSONException x) {
			throw new IllegalStateException("old layer", x);
		}
	}

	/** An action of the keyboard as a file writes it: the name of the computers when they have one. Null: the letter. */
	static String what(String action) {
		if (action.equals(LETTER)) return null;
		int at = java.util.Arrays.asList(Shared.Navigation.ACTIONS_DOES).indexOf(action);
		return at >= 0 ? Shared.Navigation.ACTIONS_ID[at] : Shared.Navigation.PHONE + action;
	}

	// ----- What the settings say -----

	/** The keys of a layer, row by row as they stand on a keyboard. */
	static List<String> keys(HeldLayer layer) {
		List<String> all = new ArrayList<String>();
		for (String k : TapHoldData.KEYS) {
			String code = code(k.substring(k.indexOf(' ') + 1));
			if (layer.binding(code) != null) all.add(code);
		}
		return all;
	}

	/** What a key does, in the words of the settings; a key the layer leaves free writes its letter. */
	static String said(Context c, HeldLayer.Deed d) {
		if (d == null) return Shared.Navigation.LETTER;
		if (d.count > 0) return Shared.Navigation.TIMES.replace("{n}", "" + d.count);
		if (d.action != null) return Gestes.name(c, d.action);
		if (HeldLayer.why(d) != null) return HeldLayer.reason(HeldLayer.why(d));
		StringBuilder b = new StringBuilder();
		for (String chord : d.chords) {
			if (b.length() > 0) b.append(", ");
			String[] parts = chord.split("\\+");
			for (int i = 0; i < parts.length; i++) b.append(i > 0 ? " + " : "").append(said(parts[i]));
		}
		return b.toString();
	}

	private static String said(String key) {
		for (String[] n : SAID) if (n[0].equals(key)) return n[1];
		return key;
	}

	/** One line for each key, by what it writes in the layout of the screen. */
	static void settings(final Ui ui) {
		final Layout l = Store.layout(ui.a);
		HeldLayer shipped = new HeldLayer(advised(ui.a));
		List<String> keys = keys(shipped);
		for (String code : keys(of(ui.a, l.id))) if (!keys.contains(code)) keys.add(code);
		for (final String code : keys) {
			String letter = code.equals(code("alt_gr")) ? "AltGr" : l.show(l.at(code, 0));
			LayerPick.line(ui, letter, l.id, code);
		}
	}

	/** The layer Ergopti ships. */
	static LayerFile advised(Context c) {
		try {
			return HeldLayer.read(text(c, Shared.Navigation.FILE));
		} catch (IOException e) {
			throw new IllegalStateException("shipped layer", e);
		}
	}

	/** How many keys do something else than what Ergopti advises. */
	static int changed(Context c, String layout) {
		HeldLayer now = of(c, layout),
			advised = new HeldLayer(advised(c));
		List<String> keys = keys(advised);
		for (String code : keys(now)) if (!keys.contains(code)) keys.add(code);
		int n = 0;
		for (String code : keys) if (!same(now.binding(code), advised.binding(code))) n++;
		return n;
	}

	static boolean same(LayerFile.Binding a, LayerFile.Binding b) {
		return a == null || b == null ? a == b : a.form.equals(b.form);
	}
}
