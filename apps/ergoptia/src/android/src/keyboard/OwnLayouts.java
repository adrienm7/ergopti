package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import java.io.File;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The layouts of the user: those they brought and those they made, one file each. The page of the Lab reads and changes
 * them (LayoutPage); only this process keeps them, since it holds the settings that name them.
 */
final class OwnLayouts {

	/** What the name of their files begins with, which no layout of the library has. */
	static final String OWN = "own-";
	/** Changed when a file is: the keyboard in use reads its layout again. */
	static final String CHANGED = "layoutsAt";

	private OwnLayouts() {}

	static boolean is(String id) {
		return id.startsWith(OWN);
	}

	/** Their folder. */
	static File folder(Context c) {
		File d = new File(c.getFilesDir(), "layouts");
		if (!d.isDirectory() && !d.mkdirs()) throw new IllegalStateException("layouts folder");
		return d;
	}

	static File file(Context c, String id) {
		return new File(folder(c), id + ".json");
	}

	/** The file of a layout as it is. */
	static JSONObject read(Context c, String id) throws IOException, JSONException {
		return new JSONObject(Store.text(file(c, id)));
	}

	static void write(Context c, String id, JSONObject layout) throws IOException {
		Store.write(file(c, id), layout.toString());
		tell(Store.prefs(c).edit(), id);
	}

	/** Each name with its layout, in the order of the names. */
	static Map<String, String> names(Context c) {
		Map<String, String> names = new TreeMap<String, String>(String.CASE_INSENSITIVE_ORDER);
		for (File f : folder(c).listFiles()) {
			if (!f.getName().endsWith(".json")) continue;
			String id = f.getName().substring(0, f.getName().length() - ".json".length());
			names.put(Store.name(c, id), id);
		}
		return names;
	}

	/** A name for a new file: that of the layout in plain letters, and a sign of its own when these do not say it all. */
	static String free(Context c, String name) {
		String folded = Words.fold(name),
			plain = folded.replaceAll("[^a-z0-9]+", "-").replaceAll("^-|-$", "");
		boolean whole = !plain.isEmpty();
		for (char x : folded.toCharArray()) whole &= x < 128 || !Character.isLetterOrDigit(x);
		String first = OWN + plain + (whole ? "" : "-" + Integer.toHexString(name.hashCode())),
			id = first;
		for (int i = 2; file(c, id).exists(); i++) id = first + "-" + i;
		return id;
	}

	/**
	 * Keeps a layout.
	 *
	 * @param layout In the shape of the library (phone_layout.js).
	 * @param held The signs of the long presses the user chose: key → signs parted by spaces.
	 * @param id The one it takes the place of, or null for a new one.
	 * @return Its id.
	 */
	static String keep(Context c, JSONObject layout, JSONObject held, String id) throws IOException, JSONException {
		String name = layout.getString("name").trim();
		if (name.isEmpty()) throw new JSONException("name");
		if (Layout.parse(OWN, layout.toString()).rows.size() < Shared.AppPages.LEAST_KEYS) throw new IOException(
			Shared.Texts.OWN_LAYOUTS_FEW.replace("{least}", String.valueOf(Shared.AppPages.LEAST_KEYS))
		);
		for (java.util.Iterator<String> i = held.keys(); i.hasNext(); ) held.getString(i.next());
		if (id != null && !(is(id) && file(c, id).isFile())) throw new IOException(Shared.Texts.OWN_LAYOUTS_GONE);
		String to = id == null ? free(c, name) : id;
		// The page of the Lab gives the keys alone: the file says still what it was made from.
		if (id != null) layout.put(Personal.FROM, read(c, id).opt(Personal.FROM));
		Store.write(file(c, to), layout.put("name", name).toString());
		// The keys changed one by one in the settings are in the file from now on.
		SharedPreferences.Editor e = Store.prefs(c)
			.edit()
			.remove(Personal.KEYS + to);
		if (held.length() == 0) e.remove(Held.KEYS + to);
		else e.putString(Held.KEYS + to, held.toString());
		tell(e, to);
		return to;
	}

	/** Its file changed: its name may be another, and the keyboard may be using it. */
	static void tell(SharedPreferences.Editor e, String id) {
		Store.forget(id);
		e.putLong(CHANGED, System.currentTimeMillis()).apply();
	}

	/** Whether another layout of the user has this name. */
	static boolean taken(Context c, String name, String id) {
		String other = names(c).get(name.trim());
		return other != null && !other.equals(id);
	}

	static void rename(Context c, String id, String name) throws IOException, JSONException {
		write(c, id, read(c, id).put("name", name.trim()));
	}

	/** Any layout as a new one of the user's, with the keys and the long presses they changed in it. */
	static String copy(Context c, String id) throws IOException, JSONException {
		Layout l = Store.layout(c, id);
		String name = Shared.Texts.OWN_LAYOUTS_COPIED.replace("{name}", l.name);
		for (int i = 2; taken(c, name, null); i++) name = Shared.Texts.OWN_LAYOUTS_COPIED_AGAIN.replace(
			"{name}",
			l.name
		).replace("{number}", String.valueOf(i));
		String from = OwnLayouts.is(id) ? Personal.from(c, id) : id;
		return keep(c, l.json().put("name", name).put(Personal.FROM, from), held(c, id), null);
	}

	/** The long presses the user chose in a layout. */
	static JSONObject held(Context c, String id) throws JSONException {
		return new JSONObject(Store.prefs(c).getString(Held.KEYS + id, "{}"));
	}

	/** Takes a layout away; what used it goes back to the one it was made from, or to that of who never chose one. */
	static Gone remove(Context c, String id) throws IOException, JSONException {
		SharedPreferences p = Store.prefs(c);
		Gone gone = new Gone(c, id);
		SharedPreferences.Editor e = p.edit();
		String back = Personal.back(c, id);
		if (InUse.listed(p)) {
			OwnKeyboards all = InUse.all(c);
			for (OwnKeyboards.One k : new ArrayList<OwnKeyboards.One>(all.all))
				if (k.layout.equals(id)) all.change(new OwnKeyboards.One(k.id, back, k.languages, k.name));
			e.putString(InUse.LIST, all.text());
		}
		for (Map.Entry<String, ?> s : p.getAll().entrySet())
			if (s.getKey().endsWith(PerApp.LAYOUT) && id.equals(s.getValue())) e.remove(s.getKey());
		if (p.getString("layout", Shared.Defaults.LAYOUT).equals(id)) e.putString("layout", back);
		if (p.contains("last")) {
			List<String> last = new ArrayList<String>(Store.recent(c));
			last.remove(id);
			if (last.isEmpty()) e.remove("last");
			else e.putString("last", android.text.TextUtils.join(",", last));
		}
		e.remove(Personal.KEYS + id).remove(Held.KEYS + id);
		// First what names it, then the file: a keyboard drawn meanwhile finds it still.
		tell(e, id);
		if (!file(c, id).delete()) throw new IOException(file(c, id).getName());
		return gone;
	}

	/** A layout that was taken away, with what named it: all of it comes back. */
	static final class Gone {

		private final String id;
		private final JSONObject layout;
		private final Map<String, String> named = new TreeMap<String, String>();

		private Gone(Context c, String id) throws IOException, JSONException {
			this.id = id;
			layout = read(c, id);
			for (Map.Entry<String, ?> s : Store.prefs(c).getAll().entrySet()) {
				String key = s.getKey();
				boolean lists =
					key.equals("layout") || key.equals("last") || key.equals(InUse.LIST) || key.equals(Held.KEYS + id);
				if (lists || (key.endsWith(PerApp.LAYOUT) && id.equals(s.getValue()))) named.put(key, (String) s.getValue());
			}
		}

		void back(Context c) throws IOException {
			write(c, id, layout);
			SharedPreferences.Editor e = Store.prefs(c).edit();
			for (Map.Entry<String, String> s : named.entrySet()) e.putString(s.getKey(), s.getValue());
			tell(e, id);
		}
	}
}
