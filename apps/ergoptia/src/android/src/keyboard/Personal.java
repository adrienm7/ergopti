package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collection;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The layouts made from another one by a change. A layout of the library is never changed: the first change makes one of
 * the user's, which is used from then on, and the original stays in the list. The rules are those of Personal.swift; both
 * replay personal_layouts_vectors.json.
 */
final class Personal {

	/** What the file of a layout says of the one it was made from. */
	static final String FROM = "from";
	/** The keys changed over a layout, as the versions before kept them: one setting for each layout. */
	static final String KEYS = "own_";

	private Personal() {}

	/** How the one made from a layout is called, when the layouts of the user have these names. */
	static String name(String original, Collection<String> taken) {
		Set<String> all = new TreeSet<String>(String.CASE_INSENSITIVE_ORDER);
		all.addAll(taken);
		String name = Shared.Texts.OWN_LAYOUTS_PERSONAL.replace("{name}", original);
		for (int i = 2; all.contains(name); i++) name = Shared.Texts.OWN_LAYOUTS_PERSONAL_AGAIN.replace(
			"{name}",
			original
		).replace("{number}", String.valueOf(i));
		return name;
	}

	/** The keys that do not write what they do in the original. */
	static Set<String> changed(Layout l, Layout original) {
		Set<String> codes = new TreeSet<String>(l.rows.keySet()),
			keys = new TreeSet<String>();
		codes.addAll(original.rows.keySet());
		for (String code : codes) if (!Arrays.equals(l.rows.get(code), original.rows.get(code))) keys.add(code);
		return keys;
	}

	/** The layout one was made from, or null: none, or one this version no longer has. */
	static String from(Context c, String id) {
		if (!OwnLayouts.is(id)) return null;
		try {
			String from = OwnLayouts.read(c, id).optString(FROM, null);
			return from != null && Store.has(c, from) ? from : null;
		} catch (IOException e) {
			throw new IllegalStateException("layout " + id, e);
		} catch (JSONException e) {
			throw new IllegalStateException("layout " + id, e);
		}
	}

	/** The layout that follows a removed one: the one it was made from if it is still there, or that of who never chose one. */
	static String back(String from, Collection<String> there) {
		return from != null && there.contains(from) ? from : Shared.Defaults.LAYOUT;
	}

	/** The layout that follows this one once it is removed. */
	static String back(Context c, String id) {
		String from = from(c, id);
		return back(
			from,
			from == null || from.equals(id)
				? java.util.Collections.<String>emptyList()
				: java.util.Collections.singletonList(from)
		);
	}

	/** Makes one from a layout of the library, with its long presses; it is not used yet. */
	private static String make(Context c, String id) throws IOException, JSONException {
		Layout l = Store.layout(c, id);
		return OwnLayouts.keep(
			c,
			l
				.json()
				.put("name", name(l.name, OwnLayouts.names(c).keySet()))
				.put(FROM, id),
			OwnLayouts.held(c, id),
			null
		);
	}

	/** The layout to change in the place of the one in use: itself when it is of the user, or a new one, used from now on. */
	static String ofUse(Context c) throws IOException, JSONException {
		String id = Store.prefs(c).getString("layout", Shared.Defaults.LAYOUT);
		// The big keys and the boards of signals have no key to change.
		if (OwnLayouts.is(id) || Store.layout(c, id).big != null) return id;
		String mine = make(c, id);
		Store.choose(c, mine);
		return mine;
	}

	/** Tells that the layout in use is a new one, when it was another before. */
	static void tell(Ui ui, String before, String now) {
		if (!before.equals(now)) ui.say(Shared.Texts.OWN_LAYOUTS_MADE.replace("{name}", Store.name(ui.a, now)));
	}

	/** Changes a key of a layout of the user; without values (null), gives it back what the original writes. */
	static void change(Context c, String id, String code, JSONArray values) throws IOException, JSONException {
		JSONObject o = OwnLayouts.read(c, id),
			rows = o.getJSONObject("rows");
		if (values != null) rows.put(code, values);
		else {
			JSONObject first = Store.layout(c, from(c, id)).json().getJSONObject("rows");
			// A key the original does not have goes.
			rows.put(code, first.opt(code));
		}
		OwnLayouts.write(c, id, o);
	}

	/** Gives every key what the original writes. */
	static void reset(Context c, String id) throws IOException, JSONException {
		JSONObject o = OwnLayouts.read(c, id);
		OwnLayouts.write(c, id, o.put("rows", Store.layout(c, from(c, id)).json().getJSONObject("rows")));
	}

	/** Makes the layouts of what the versions before changed over those of the library, and names them wherever they were used. */
	static void move(Context c) {
		SharedPreferences p = Store.prefs(c);
		Set<String> all = new TreeSet<String>();
		for (String key : p.getAll().keySet()) {
			String id = key.startsWith(KEYS)
				? key.substring(KEYS.length())
				: key.startsWith(Held.KEYS)
					? key.substring(Held.KEYS.length())
					: null;
			// The long presses of a layout of the user stand beside its file.
			if (
				id != null &&
				Store.has(c, id) &&
				!(OwnLayouts.is(id) && key.startsWith(Held.KEYS)) &&
				Store.layout(c, id).big == null
			) all.add(id);
		}
		for (String id : all)
			try {
				move(c, p, id);
			} catch (IOException e) {
				// A phone without room keeps them as they are, and tries again the next time.
				android.util.Log.w("Clavier", "personal layout of " + id, e);
			} catch (JSONException e) {
				throw new IllegalStateException("personal layout of " + id, e);
			}
	}

	private static void move(Context c, SharedPreferences p, String id) throws IOException, JSONException {
		JSONObject keys = Store.own(c, id);
		boolean mine = OwnLayouts.is(id);
		if (keys.length() == 0 && OwnLayouts.held(c, id).length() == 0) {
			p.edit()
				.remove(KEYS + id)
				.remove(Held.KEYS + id)
				.apply();
			return;
		}
		// Store.layout() lays the changed keys over the layout: the file made from it holds them.
		if (mine) {
			JSONObject o = OwnLayouts.read(c, id);
			OwnLayouts.write(c, id, o.put("rows", Store.layout(c, id).json().getJSONObject("rows")));
			p.edit()
				.remove(KEYS + id)
				.apply();
			return;
		}
		String to = make(c, id);
		SharedPreferences.Editor e = p
			.edit()
			.remove(KEYS + id)
			.remove(Held.KEYS + id);
		if (p.getString("layout", Shared.Defaults.LAYOUT).equals(id)) e.putString("layout", to);
		if (p.contains("last")) {
			List<String> last = new ArrayList<String>();
			for (String one : Store.recent(c)) last.add(one.equals(id) ? to : one);
			e.putString("last", android.text.TextUtils.join(",", last));
		}
		if (InUse.listed(p)) {
			OwnKeyboards list = InUse.all(c);
			for (OwnKeyboards.One k : new ArrayList<OwnKeyboards.One>(list.all))
				if (k.layout.equals(id)) list.change(new OwnKeyboards.One(k.id, to, k.languages, k.name));
			e.putString(InUse.LIST, list.text());
		}
		for (Map.Entry<String, ?> s : p.getAll().entrySet())
			if (s.getKey().endsWith(PerApp.LAYOUT) && id.equals(s.getValue())) e.putString(s.getKey(), to);
		e.apply();
	}
}
