package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.util.Log;
import java.io.File;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * What the user types often: words, and the word that follows another. A word is offered once it was typed the number of
 * times the user chose. All of it stays in a private file of the app; nothing comes from a password, an address or a
 * field that asks for no learning, and codes with digits are left out.
 */
final class Learned {

	static final String ON = "learn",
		TIMES = "learnTimes",
		NEXT = "learnNext",
		TAKE = "learnTake";
	static final int TWICE = 2;
	/** What accepts the first suggestion besides a tap. */
	static final String[] TAKES = { "tap", "star", "space" },
		TAKE_NAMES = {
			"Un appui dessus seulement",
			"La touche ★, si aucune hotstring ne part",
			"Espace, tant que le mot n’est pas fini",
		};
	private static final int MOST_WORDS = 3000,
		MOST_PAIRS = 6000,
		SHORTEST = 3,
		LONGEST = 40;
	private static final long DAY = 86400000L;

	private static final class Entry {

		int count;
		long day;
	}

	private final Context c;
	private final Map<String, Entry> words = new HashMap<String, Entry>(),
		pairs = new HashMap<String, Entry>();
	/** The spellings whose correction was taken back. */
	private final java.util.Set<String> kept = new java.util.TreeSet<String>();
	/** The words never offered again, in small letters. */
	private final java.util.Set<String> banned = new java.util.TreeSet<String>();
	private boolean dirty;

	Learned(Context c) {
		this.c = c;
		load();
	}

	private SharedPreferences prefs() {
		return Store.prefs(c);
	}

	static File file(Context c) {
		return new File(c.getFilesDir(), "mots-appris.json");
	}

	private void load() {
		words.clear();
		pairs.clear();
		kept.clear();
		banned.clear();
		if (!file(c).exists()) return;
		try {
			JSONObject o = new JSONObject(Store.text(file(c)));
			read(o.getJSONObject("words"), words);
			read(o.getJSONObject("pairs"), pairs);
			JSONArray k = o.optJSONArray("kept");
			for (int i = 0; k != null && i < k.length(); i++) kept.add(k.getString(i));
			k = o.optJSONArray("banned");
			for (int i = 0; k != null && i < k.length(); i++) banned.add(k.getString(i));
		} catch (IOException e) {
			Log.w("Clavier", "learned words", e);
		} catch (JSONException e) {
			Log.w("Clavier", "learned words", e);
		}
	}

	private static void read(JSONObject o, Map<String, Entry> to) throws JSONException {
		for (Iterator<String> i = o.keys(); i.hasNext(); ) {
			String k = i.next();
			JSONArray a = o.getJSONArray(k);
			Entry e = new Entry();
			e.count = a.getInt(0);
			e.day = a.getLong(1);
			to.put(k, e);
		}
	}

	private static JSONObject write(Map<String, Entry> from) throws JSONException {
		JSONObject o = new JSONObject();
		for (Map.Entry<String, Entry> e : from.entrySet())
			o.put(e.getKey(), new JSONArray().put(e.getValue().count).put(e.getValue().day));
		return o;
	}

	/** Writes the file when something was learned since the last time. */
	void save() {
		if (!dirty) return;
		trim(words, MOST_WORDS);
		trim(pairs, MOST_PAIRS);
		File part = new File(c.getFilesDir(), "mots-appris.part");
		try {
			Store.write(
				part,
				new JSONObject()
					.put("words", write(words))
					.put("pairs", write(pairs))
					.put("kept", new JSONArray(kept))
					.put("banned", new JSONArray(banned))
					.toString()
			);
			if (part.renameTo(file(c))) dirty = false;
			else Log.w("Clavier", "learned words not saved");
		} catch (IOException e) {
			Log.w("Clavier", "learned words", e);
		} catch (JSONException e) {
			throw new IllegalStateException("learned words", e);
		}
	}

	/** Forgets the least typed and oldest beyond `most`. */
	private static void trim(final Map<String, Entry> m, int most) {
		if (m.size() <= most) return;
		List<String> keys = new ArrayList<String>(m.keySet());
		Collections.sort(keys, best(m));
		for (String k : keys.subList((most * 9) / 10, keys.size())) m.remove(k);
	}

	private static Comparator<String> best(final Map<String, Entry> m) {
		return new Comparator<String>() {
			public int compare(String a, String b) {
				Entry x = m.get(a),
					y = m.get(b);
				return x.count != y.count ? y.count - x.count : x.day != y.day ? Long.compare(y.day, x.day) : a.compareTo(b);
			}
		};
	}

	private static void count(Map<String, Entry> m, String k) {
		Entry e = m.get(k);
		if (e == null) m.put(k, (e = new Entry()));
		e.count++;
		e.day = System.currentTimeMillis() / DAY;
	}

	/** The last word of a text, letters with apostrophes and hyphens inside. */
	static String last(String text) {
		int i = text.length();
		while (i > 0 && inside(text.charAt(i - 1))) i--;
		String w = text.substring(i);
		while (!w.isEmpty() && !Character.isLetterOrDigit(w.charAt(0))) w = w.substring(1);
		return w;
	}

	private static boolean inside(char x) {
		return Character.isLetterOrDigit(x) || x == '\'' || x == '’' || x == '-';
	}

	/** Whether this very spelling was typed often enough to be the user's own. */
	boolean owns(String word) {
		return known().contains(word);
	}

	/** Whether a word may be learned: neither a code nor too long. */
	boolean takes(String w) {
		if (!prefs().getBoolean(ON, true) || w.length() < SHORTEST || w.length() > LONGEST) return false;
		for (int i = 0; i < w.length(); i++) if (Character.isDigit(w.charAt(i))) return false;
		return true;
	}

	/**
	 * The words and the pairs, as the shared engine reads them: times, last use, words. It knows no capitals, so names
	 * stay here: « Maisno » typed often does not make « maisno » a word.
	 */
	String memory() {
		StringBuilder b = new StringBuilder();
		if (!prefs().getBoolean(ON, true)) return "";
		for (Map<String, Entry> m : java.util.Arrays.asList(words, pairs))
			for (Map.Entry<String, Entry> e : m.entrySet()) {
				if (!e.getKey().equals(Hotstrings.lower(e.getKey()))) continue;
				b.append(e.getValue().count).append('\t').append(e.getValue().day).append('\t').append(e.getKey());
				if (m == words && kept.contains(e.getKey())) b.append("\tkept");
				b.append('\n');
			}
		return b.toString();
	}

	/** A word has just ended: `before` is the text up to its last letter. */
	void typed(String before) {
		if (!prefs().getBoolean(ON, true)) return;
		String w = last(before);
		if (w.isEmpty() || w.length() > LONGEST) return;
		String start = before.substring(0, before.length() - w.length());
		for (int i = 0; i < w.length(); i++) if (Character.isDigit(w.charAt(i))) return;
		String rest = start.trim();
		boolean first = rest.isEmpty() || ".!?…:".indexOf(rest.charAt(rest.length() - 1)) >= 0;
		// The capital of a sentence is not the word's own.
		String own = first && w.equals(Hotstrings.title(Hotstrings.lower(w))) ? Hotstrings.lower(w) : w;
		if (own.length() >= SHORTEST) count(words, own);
		String before2 = start.endsWith(" ") && !first ? last(rest) : "";
		if (!before2.isEmpty()) count(pairs, Hotstrings.lower(before2) + " " + own);
		dirty = true;
	}

	/** The user took back the correction of a word. */
	void keep(String word) {
		typed(word);
		if (kept.add(Hotstrings.lower(word))) dirty = true;
	}

	/** Words typed often that begin with `typed`, accents aside, in its casing. */
	List<String> suggest(String typed, int max) {
		List<String> r = new ArrayList<String>();
		if (typed.length() < 2 || !prefs().getBoolean(ON, true)) return r;
		int times = prefs().getInt(TIMES, TWICE);
		String f = Words.fold(typed);
		List<String> found = new ArrayList<String>();
		for (Map.Entry<String, Entry> e : words.entrySet()) {
			String k = e.getKey();
			if (
				e.getValue().count >= times && k.length() > typed.length() && offers(k) && Words.fold(k).startsWith(f)
			) found.add(k);
		}
		Collections.sort(found, best(words));
		boolean up = typed.length() > 1 && typed.equals(Hotstrings.upper(typed)),
			title = Character.isUpperCase(typed.charAt(0));
		for (String k : found) {
			String s = up ? Hotstrings.upper(k) : title ? Hotstrings.title(k) : k;
			if (!r.contains(s)) r.add(s);
			if (r.size() == max) break;
		}
		return r;
	}

	/** Words that often follow the last word of a text that ends with a space. */
	List<String> next(String before, int max) {
		List<String> r = new ArrayList<String>();
		if (!before.endsWith(" ") || !prefs().getBoolean(ON, true) || !prefs().getBoolean(NEXT, true)) return r;
		String w = last(before.trim());
		if (w.isEmpty() || !before.trim().endsWith(w)) return r;
		int times = prefs().getInt(TIMES, TWICE);
		String k = Hotstrings.lower(w) + " ";
		List<String> found = new ArrayList<String>();
		for (Map.Entry<String, Entry> e : pairs.entrySet())
			if (e.getValue().count >= times && e.getKey().startsWith(k)) found.add(e.getKey());
		Collections.sort(found, best(pairs));
		for (String s : found) if (r.size() < max && offers(s.substring(k.length()))) r.add(s.substring(k.length()));
		return r;
	}

	/** The words offered, the most typed first. */
	List<String> known() {
		List<String> r = new ArrayList<String>();
		for (Map.Entry<String, Entry> e : words.entrySet())
			if (e.getValue().count >= prefs().getInt(TIMES, TWICE) && offers(e.getKey())) r.add(e.getKey());
		Collections.sort(r, best(words));
		return r;
	}

	/** Whether a word may be offered: the user has not sent it away. */
	boolean offers(String word) {
		return banned.isEmpty() || !banned.contains(Hotstrings.lower(word));
	}

	/** Forgets a word in every casing and never offers it again, in any language, until the user takes it back. */
	void ban(String word) {
		String w = Hotstrings.lower(word);
		banned.add(w);
		for (String k : new ArrayList<String>(words.keySet())) if (Hotstrings.lower(k).equals(w)) words.remove(k);
		forget(w);
	}

	void allow(String word) {
		if (banned.remove(word)) dirty = true;
		save();
	}

	List<String> banned() {
		return new ArrayList<String>(banned);
	}

	void forget(String word) {
		words.remove(word);
		kept.remove(Hotstrings.lower(word));
		String w = Hotstrings.lower(word);
		for (Iterator<String> i = pairs.keySet().iterator(); i.hasNext(); ) {
			String k = Hotstrings.lower(i.next());
			if (k.startsWith(w + " ") || k.endsWith(" " + w)) i.remove();
		}
		dirty = true;
		save();
	}

	static void clear(Context c) {
		if (file(c).exists() && !file(c).delete()) throw new IllegalStateException("learned words not deleted");
	}
}
