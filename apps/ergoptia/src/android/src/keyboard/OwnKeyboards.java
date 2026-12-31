package keyboard;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The keyboards of the user, in their order: each is a layout with the languages typed on it. The same layout may be there
 * twice. The rules, and the cases that hold both phones to them, are those of the touch-keyboard package (keyboards.json,
 * keyboards_vectors.json). Those of the computer kind, plugged in, are in Keyboards.java.
 */
final class OwnKeyboards {

	/** One of them; it never changes: OwnKeyboards.change() puts another in its place. */
	static final class One {

		final String id, layout;
		/** The languages typed on it, the main one first: it is the one dictated and read aloud. */
		final List<String> languages;
		/** The name the user gave, or null. */
		final String name;

		One(String id, String layout, List<String> languages, String name) {
			this.id = id;
			this.layout = layout;
			this.languages = Collections.unmodifiableList(new ArrayList<String>(languages));
			this.name = name;
		}

		/** What the space bar says: « AZERTY · FR DE ». */
		String title(String layoutName) {
			String first = name == null ? layoutName : name;
			if (languages.isEmpty()) return first;
			return first + " · " + android.text.TextUtils.join(" ", languages).toUpperCase(Locale.ROOT);
		}

		/** What a screen reader says: « AZERTY, Français, Allemand ». */
		String said(String layoutName, List<String> languageNames) {
			List<String> all = new ArrayList<String>(languageNames);
			all.add(0, name == null ? layoutName : name);
			return android.text.TextUtils.join(", ", all);
		}

		/**
		 * The ways to write it needs: « letters » for all the languages written so, then each language that converts. More than
		 * one means a key that goes from one to the other.
		 *
		 * @param ids The languages known.
		 * @param how How each of them is written.
		 */
		List<String> inputs(String[] ids, String[] how) {
			List<String> r = new ArrayList<String>();
			boolean letters = false;
			for (String l : languages) {
				int at = Arrays.asList(ids).indexOf(l);
				if (at < 0) continue;
				if (how[at].equals(CONVERSION)) r.add(l);
				else letters = true;
			}
			if (letters || r.isEmpty()) r.add(0, LETTERS);
			return r;
		}
	}

	/** The keyboards shown above a held space bar, the nearest to the finger first. */
	static final class Above {

		final List<One> shown = new ArrayList<One>();
		/** Whether one more row leads to the whole list. */
		boolean all;
	}

	private static final String MARK = "k";
	/** How a language is written: what the keys write is the text, or they spell and the text is chosen among candidates. */
	private static final String LETTERS = "letters",
		CONVERSION = "conversion";

	final List<One> all = new ArrayList<One>();

	private OwnKeyboards() {}

	/** The one keyboard of who never made a list, from the settings that held it. */
	static OwnKeyboards first(String layout, List<String> languages) {
		OwnKeyboards r = new OwnKeyboards();
		r.all.add(new One(MARK + 1, layout, languages, null));
		return r;
	}

	/**
	 * @param text What text() gave.
	 * @throws JSONException On anything it would not have given.
	 */
	static OwnKeyboards read(String text) throws JSONException {
		OwnKeyboards r = new OwnKeyboards();
		JSONArray a = new JSONArray(text);
		Set<String> ids = new HashSet<String>();
		for (int i = 0; i < a.length(); i++) {
			JSONObject o = a.getJSONObject(i);
			String id = o.getString("id"),
				layout = o.getString("layout"),
				name = o.has("name") ? o.getString("name") : null;
			JSONArray l = o.getJSONArray("languages");
			List<String> languages = new ArrayList<String>();
			for (int j = 0; j < l.length(); j++) languages.add(l.getString(j));
			boolean sound = id.matches(Shared.Keyboards.ID) && ids.add(id) && !layout.isEmpty() && !"".equals(name);
			for (String s : languages) sound &= s.matches(Shared.Keyboards.CODE);
			sound &= new HashSet<String>(languages).size() == languages.size();
			if (!sound) throw new JSONException("keyboards: " + o);
			r.all.add(new One(id, layout, languages, name));
		}
		if (r.all.isEmpty() || r.all.size() > Shared.Keyboards.MOST) throw new JSONException("keyboards: " + r.all.size());
		return r;
	}

	/** What to store. */
	String text() {
		try {
			JSONArray a = new JSONArray();
			for (One k : all) {
				JSONObject o = new JSONObject()
					.put("id", k.id)
					.put("layout", k.layout)
					.put("languages", new JSONArray(k.languages));
				if (k.name != null) o.put("name", k.name);
				a.put(o);
			}
			return a.toString();
		} catch (JSONException e) {
			throw new IllegalStateException("keyboards", e);
		}
	}

	private int place(String id) {
		for (int i = 0; i < all.size(); i++) if (all.get(i).id.equals(id)) return i;
		return -1;
	}

	/** The keyboard of this id; the first when it is gone. */
	One of(String id) {
		return all.get(Math.max(0, place(id)));
	}

	/** Every language typed on one of them, whose files the phone keeps. */
	List<String> languages() {
		List<String> r = new ArrayList<String>();
		for (One k : all) for (String l : k.languages) if (!r.contains(l)) r.add(l);
		return r;
	}

	// ----- Changing of keyboard -----

	/** The one some places after it, around the end of the list. */
	One after(String id, int steps) {
		return all.get(Math.floorMod(Math.max(0, place(id)) + steps, all.size()));
	}

	/** The keyboard an application remembers, or null: it may keep nothing, or the layout alone of an older version. */
	private One remembered(String app) {
		int at = app.startsWith(Shared.Keyboards.BY_APP) ? place(app.substring(Shared.Keyboards.BY_APP.length())) : -1;
		return at < 0 ? null : all.get(at);
	}

	/** The keyboard a field gets, from the one in use and what its application remembers. */
	One used(String now, String app) {
		One own = remembered(app);
		return own == null ? of(now) : own;
	}

	/** The layout it gets. */
	String layout(String now, String app) {
		boolean alone = !app.isEmpty() && !app.startsWith(Shared.Keyboards.BY_APP);
		return alone ? app : used(now, app).layout;
	}

	/** What a held space bar shows, for the rows there is room for: the next one first, the one in use last. */
	Above above(String now, int rows) {
		Above r = new Above();
		if (all.size() < 2) return r;
		r.all = all.size() > rows;
		int most = r.all ? Math.max(1, rows - 1) : all.size();
		for (int i = 1; i <= most; i++) r.shown.add(after(now, i));
		return r;
	}

	/**
	 * The row a finger is on, or -1 while it is on the space bar.
	 *
	 * @param up How far it went up from there, in heights of a key.
	 * @param rows How many are shown.
	 */
	static int row(double up, int rows) {
		if (up < Shared.Keyboards.RISE) return -1;
		return Math.min(rows - 1, (int) ((up - Shared.Keyboards.RISE) / Shared.Keyboards.ROW));
	}

	// ----- Changing the list -----

	boolean full() {
		return all.size() >= Shared.Keyboards.MOST;
	}

	/** The number after the greatest: one that left is not given again while a later one is there. */
	private String fresh() {
		int most = 0;
		for (One k : all) most = Math.max(most, Integer.parseInt(k.id.substring(MARK.length())));
		return MARK + (most + 1);
	}

	private One put(int at, String layout, List<String> languages, String name) {
		if (full()) throw new IllegalStateException("no more keyboards");
		One k = new One(fresh(), layout, languages, name);
		all.add(at, k);
		return k;
	}

	/** Adds a keyboard at the end. */
	One add(String layout, List<String> languages) {
		return put(all.size(), layout, languages, null);
	}

	/** Adds the same keyboard after it. */
	One copy(String id) {
		One k = of(id);
		return put(all.indexOf(k) + 1, k.layout, k.languages, k.name);
	}

	/**
	 * Removes a keyboard, but never the last one.
	 *
	 * @return The keyboard in use from then on.
	 */
	String remove(String id, String now) {
		if (all.size() < 2) throw new IllegalStateException("the last keyboard stays");
		int at = place(id);
		if (at < 0) return now;
		all.remove(at);
		return id.equals(now) ? all.get(Math.min(at, all.size() - 1)).id : now;
	}

	void move(String id, int to) {
		int from = place(id);
		if (from >= 0) all.add(to, all.remove(from));
	}

	/** Puts a changed keyboard in the place of the one of its id. */
	void change(One k) {
		int at = place(k.id);
		if (at < 0) throw new IllegalArgumentException(k.id);
		all.set(at, k);
	}

	// ----- What follows its languages -----

	/** Whether what is of one language, or of none, is of use there; `languages` is null for who has one keyboard. */
	static boolean serves(String language, List<String> languages) {
		return languages == null || language.isEmpty() || languages.contains(language);
	}

	/**
	 * A letter with its accents, those of the languages of a keyboard first.
	 *
	 * @param usual The letter, then its accents in the order of who has one keyboard, which the others keep.
	 */
	static String accents(String usual, List<String> languages) {
		StringBuilder r = new StringBuilder(usual.substring(0, 1));
		List<String> known = java.util.Arrays.asList(Shared.Keyboards.LANGUAGES_ID);
		for (String l : languages)
			if (known.contains(l)) {
				String own = Shared.Keyboards.LANGUAGES_ACCENTS[known.indexOf(l)];
				for (char a : own.toCharArray()) if (usual.indexOf(a) > 0 && r.indexOf(String.valueOf(a)) < 0) r.append(a);
			}
		for (char a : usual.toCharArray()) if (r.indexOf(String.valueOf(a)) < 0) r.append(a);
		return r.toString();
	}
}
