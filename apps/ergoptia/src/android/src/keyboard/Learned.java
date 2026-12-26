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
import java.util.NavigableMap;
import java.util.TreeMap;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * What the user types often: words, and the word that follows another. A word is offered once it was typed the number of
 * times the user chose. All of it stays in a private file of the app; nothing comes from a password, an address or a
 * field that asks for no learning, and codes with digits are left out. The keys ask it while another thread reads or
 * writes its file, so every method that touches the words takes its lock.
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
		SHORTEST_START = 2,
		LONGEST = 40;
	/** Those the engine is told, the best ones: together less than it holds (learning.max_entries), or it sorts them out while the user types. */
	static final int TOLD_WORDS = 2000,
		TOLD_PAIRS = 2900;
	private static final long DAY = 86400000L;

	private static final class Entry {

		int count;
		long day;
	}

	private final Context c;
	private final Map<String, Entry> words = new HashMap<String, Entry>();
	/** The pairs « word next », in order, so that those of a word stand together. */
	private final TreeMap<String, Entry> pairs = new TreeMap<String, Entry>();
	/** The words by their spelling without accents, then themselves: each letter typed looks for those it begins. */
	private final TreeMap<String, String> byFold = new TreeMap<String, String>();
	private static final char APART = '\n',
		LAST = '\uffff';
	/** The spellings whose correction was taken back. */
	private final java.util.Set<String> kept = new java.util.TreeSet<String>();
	/** The words never offered again, in small letters. */
	private final java.util.Set<String> banned = new java.util.TreeSet<String>();
	private boolean dirty;
	/** Where the file is written, one version after the other: thousands of words take longer than a frame. */
	private static final ExecutorService DISK = Executors.newSingleThreadExecutor();
	private static Future<?> writing;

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

	/** Reads the words on a thread of their own. */
	static Future<Learned> reading(final Context c) {
		return DISK.submit(
			new Callable<Learned>() {
				public Learned call() {
					return new Learned(c);
				}
			}
		);
	}

	/** Waits for the last version of the file. */
	private static void settle() {
		Future<?> last;
		synchronized (DISK) {
			last = writing;
		}
		if (last == null) return;
		try {
			last.get();
		} catch (InterruptedException e) {
			throw new IllegalStateException("learned words", e);
		} catch (ExecutionException e) {
			throw new IllegalStateException("learned words", e);
		}
	}

	private static String place(String word) {
		return Words.fold(word) + APART + word;
	}

	private void drop(String word) {
		if (words.remove(word) != null) byFold.remove(place(word));
	}

	private static <T> NavigableMap<String, T> starting(TreeMap<String, T> all, String start) {
		return all.subMap(start, true, start + LAST, false);
	}

	private void load() {
		settle();
		if (!file(c).exists()) return;
		try {
			JSONObject o = new JSONObject(Store.text(file(c)));
			read(o.getJSONObject("words"), words);
			for (String w : words.keySet()) byFold.put(place(w), w);
			read(o.getJSONObject("pairs"), pairs);
			JSONArray k = o.optJSONArray("kept");
			for (int i = 0; k != null && i < k.length(); i++) kept.add(k.getString(i));
			k = o.optJSONArray("banned");
			for (int i = 0; k != null && i < k.length(); i++) banned.add(k.getString(i));
		} catch (IOException e) {
			Log.w("Clavier", "learned words", e);
		} catch (JSONException e) {
			// The message of this error quotes the whole file.
			Log.w("Clavier", "learned words unreadable");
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

	private static JSONObject write(String[] names, long[] uses) throws JSONException {
		JSONObject o = new JSONObject();
		for (int i = 0; i < names.length; i++) o.put(names[i], new JSONArray().put(uses[2 * i]).put(uses[2 * i + 1]));
		return o;
	}

	/** The counts and days of these entries, copied so that the keys go on while they are written. */
	private static long[] uses(Map<String, Entry> from) {
		long[] r = new long[2 * from.size()];
		int i = 0;
		for (Entry e : from.values()) {
			r[i++] = e.count;
			r[i++] = e.day;
		}
		return r;
	}

	/** Writes the file, on its own thread, when something was learned since the last time. */
	synchronized void save() {
		if (!dirty) return;
		for (String w : extra(words, MOST_WORDS)) drop(w);
		for (String p : extra(pairs, MOST_PAIRS)) pairs.remove(p);
		final String[] w = words.keySet().toArray(new String[0]),
			p = pairs.keySet().toArray(new String[0]),
			k = kept.toArray(new String[0]),
			b = banned.toArray(new String[0]);
		final long[] ofWords = uses(words),
			ofPairs = uses(pairs);
		dirty = false;
		synchronized (DISK) {
			writing = DISK.submit(
				new Runnable() {
					public void run() {
						write(w, ofWords, p, ofPairs, k, b);
					}
				}
			);
		}
	}

	private void write(String[] w, long[] ofWords, String[] p, long[] ofPairs, String[] k, String[] b) {
		File part = new File(c.getFilesDir(), "mots-appris.part");
		try {
			Store.write(
				part,
				new JSONObject()
					.put("words", write(w, ofWords))
					.put("pairs", write(p, ofPairs))
					.put("kept", new JSONArray(java.util.Arrays.asList(k)))
					.put("banned", new JSONArray(java.util.Arrays.asList(b)))
					.toString()
			);
			if (part.renameTo(file(c))) return;
			Log.w("Clavier", "learned words not saved");
		} catch (IOException e) {
			Log.w("Clavier", "learned words", e);
		} catch (JSONException e) {
			throw new IllegalStateException("learned words", e);
		}
		synchronized (this) {
			dirty = true;
		}
	}

	/** The least typed and oldest beyond `most`, which are forgotten. */
	private static List<String> extra(Map<String, Entry> m, int most) {
		if (m.size() <= most) return Collections.emptyList();
		List<String> keys = new ArrayList<String>(m.keySet());
		Collections.sort(keys, best(m));
		return keys.subList((most * 9) / 10, keys.size());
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
	synchronized boolean owns(String word) {
		Entry e = words.get(word);
		return e != null && e.count >= prefs().getInt(TIMES, TWICE) && offers(word);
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
	synchronized String memory() {
		StringBuilder b = new StringBuilder();
		if (!prefs().getBoolean(ON, true)) return "";
		for (Map<String, Entry> m : java.util.Arrays.asList(words, pairs)) {
			List<String> l = new ArrayList<String>();
			for (String k : m.keySet()) if (k.equals(Hotstrings.lower(k))) l.add(k);
			Collections.sort(l, best(m));
			for (String k : l.subList(0, Math.min(l.size(), m == words ? TOLD_WORDS : TOLD_PAIRS))) {
				b.append(m.get(k).count).append('\t').append(m.get(k).day).append('\t').append(k);
				if (m == words && kept.contains(k)) b.append("\tkept");
				b.append('\n');
			}
		}
		return b.toString();
	}

	/** A word has just ended: `before` is the text up to its last letter. */
	synchronized void typed(String before) {
		if (!prefs().getBoolean(ON, true)) return;
		String w = last(before);
		if (w.isEmpty() || w.length() > LONGEST) return;
		String start = before.substring(0, before.length() - w.length());
		for (int i = 0; i < w.length(); i++) if (Character.isDigit(w.charAt(i))) return;
		String rest = start.trim();
		boolean first = rest.isEmpty() || ".!?…:".indexOf(rest.charAt(rest.length() - 1)) >= 0;
		// The capital of a sentence is not the word's own.
		String own = first && w.equals(Hotstrings.title(Hotstrings.lower(w))) ? Hotstrings.lower(w) : w;
		if (own.length() >= SHORTEST) {
			count(words, own);
			byFold.put(place(own), own);
		}
		String before2 = start.endsWith(" ") && !first ? last(rest) : "";
		if (!before2.isEmpty()) count(pairs, Hotstrings.lower(before2) + " " + own);
		dirty = true;
	}

	/** The user took back the correction of a word. */
	synchronized void keep(String word) {
		typed(word);
		if (kept.add(Hotstrings.lower(word))) dirty = true;
	}

	/** Words typed often that begin with `typed`, accents aside, in its casing. */
	synchronized List<String> suggest(String typed, int max) {
		List<String> r = new ArrayList<String>();
		if (typed.length() < SHORTEST_START || !prefs().getBoolean(ON, true)) return r;
		int times = prefs().getInt(TIMES, TWICE);
		List<String> found = new ArrayList<String>();
		for (String k : starting(byFold, Words.fold(typed)).values())
			if (words.get(k).count >= times && k.length() > typed.length() && offers(k)) found.add(k);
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
	synchronized List<String> next(String before, int max) {
		List<String> r = new ArrayList<String>();
		if (!before.endsWith(" ") || !prefs().getBoolean(ON, true) || !prefs().getBoolean(NEXT, true)) return r;
		String w = last(before.trim());
		if (w.isEmpty() || !before.trim().endsWith(w)) return r;
		int times = prefs().getInt(TIMES, TWICE);
		String k = Hotstrings.lower(w) + " ";
		List<String> found = new ArrayList<String>();
		for (Map.Entry<String, Entry> e : starting(pairs, k).entrySet())
			if (e.getValue().count >= times) found.add(e.getKey());
		Collections.sort(found, best(pairs));
		for (String s : found) if (r.size() < max && offers(s.substring(k.length()))) r.add(s.substring(k.length()));
		return r;
	}

	/** The words offered, the most typed first. */
	synchronized List<String> known() {
		List<String> r = new ArrayList<String>();
		for (Map.Entry<String, Entry> e : words.entrySet())
			if (e.getValue().count >= prefs().getInt(TIMES, TWICE) && offers(e.getKey())) r.add(e.getKey());
		Collections.sort(r, best(words));
		return r;
	}

	/** Whether a word may be offered: the user has not sent it away. */
	synchronized boolean offers(String word) {
		return banned.isEmpty() || !banned.contains(Hotstrings.lower(word));
	}

	/** Forgets a word in every casing and never offers it again, in any language, until the user takes it back. */
	synchronized void ban(String word) {
		String w = Hotstrings.lower(word);
		banned.add(w);
		for (String k : new ArrayList<String>(words.keySet())) if (Hotstrings.lower(k).equals(w)) drop(k);
		forget(w);
	}

	synchronized void allow(String word) {
		if (banned.remove(word)) dirty = true;
		save();
	}

	synchronized List<String> banned() {
		return new ArrayList<String>(banned);
	}

	synchronized void forget(String word) {
		drop(word);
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
		settle();
		if (file(c).exists() && !file(c).delete()) throw new IllegalStateException("learned words not deleted");
	}
}
