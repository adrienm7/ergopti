package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.util.Log;
import ergopti.dictionary.LearnedCore;
import ergopti.dictionary.Letters;
import java.io.File;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Iterator;
import java.util.List;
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
 * times the user chose: LearnedCore, the same on every system, counts and offers. This class adds what is the phone's:
 * the settings, the file, the words sent away and the corrections taken back. All of it stays in a private file of the app; nothing comes from a password, an address or a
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
	static final String[] TAKES = Shared.Choices.LEARN_TAKE_ID,
		TAKE_NAMES = Shared.Choices.LEARN_TAKE_NAME;
	static final int MOST_WORDS = 3000,
		MOST_PAIRS = 6000,
		SHORTEST = 3,
		LONGEST = 40;
	/** Those the engine is told, the best ones: together less than it holds (learning.max_entries), or it sorts them out while the user types. */
	static final int TOLD_WORDS = 2000,
		TOLD_PAIRS = 2900;
	private static final long DAY = 86400000L;

	private final Context c;
	private final Letters letters;
	private LearnedCore.Memory core = LearnedCore.create();
	/** The spellings whose correction was taken back. */
	private final java.util.Set<String> kept = new java.util.TreeSet<String>();
	/** The words never offered again, in small letters. */
	private final java.util.Set<String> banned = new java.util.TreeSet<String>();
	private boolean dirty;
	/** Where the file is written, one version after the other: thousands of words take longer than a frame. */
	private static final ExecutorService DISK = Executors.newSingleThreadExecutor(
		new java.util.concurrent.ThreadFactory() {
			public Thread newThread(Runnable r) {
				return (disk = new Thread(r, "learned words"));
			}
		}
	);
	private static volatile Thread disk;
	private static Future<?> writing;

	Learned(Context c) {
		this.c = c;
		letters = Store.letters(c);
		load();
	}

	private SharedPreferences prefs() {
		return Store.prefs(c);
	}

	/** What the core counts with: how many times the user chose, and the most this phone keeps. */
	private LearnedCore.Limits limits(int times) {
		return new LearnedCore.Limits(times, SHORTEST, LONGEST, MOST_WORDS, MOST_PAIRS, 0);
	}

	private LearnedCore.Limits limits() {
		return limits(prefs().getInt(TIMES, TWICE));
	}

	static File file(Context c) {
		return new File(c.getFilesDir(), "mots-appris.json");
	}

	/** Reads the words on a thread of their own. */
	static Future<Learned> reading(final Context c) {
		return DISK.submit(
			new Callable<Learned>() {
				public Learned call() {
					Opening.begins(Opening.LEARNED);
					Learned l = new Learned(c);
					Opening.ends(Opening.LEARNED);
					return l;
				}
			}
		);
	}

	/** Waits for the last version of the file. */
	private static void settle() {
		// A reading on that very thread comes after what was written before it, and would wait for ever for what comes next.
		if (Thread.currentThread() == disk) return;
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

	private void load() {
		settle();
		if (!file(c).exists()) return;
		try {
			JSONObject o = new JSONObject(Store.text(file(c)));
			read(o.getJSONObject("words"));
			read(o.getJSONObject("pairs"));
			JSONArray k = o.optJSONArray("kept");
			for (int i = 0; k != null && i < k.length(); i++) kept.add(k.getString(i));
			k = o.optJSONArray("banned");
			for (int i = 0; k != null && i < k.length(); i++) banned.add(k.getString(i));
		} catch (IOException e) {
			startAfresh();
		} catch (JSONException e) {
			startAfresh();
		}
	}

	/**
	 * A damaged file is put aside, never written over, and the keyboard starts without it: half of the words read from
	 * it would replace them all at the next writing. The error is not logged, its message quotes the whole file.
	 */
	private void startAfresh() {
		core = LearnedCore.create();
		kept.clear();
		banned.clear();
		File damaged = file(c),
			aside = new File(damaged.getPath() + ".corrupt");
		for (int i = 1; aside.exists(); i++) aside = new File(damaged.getPath() + ".corrupt." + i);
		// A folder where nothing moves takes no new file either: the damaged one is not written over.
		boolean isKept = damaged.renameTo(aside);
		Log.e("Clavier", "learned words damaged, starting without them; put aside as " + aside.getName() + ": " + isKept);
	}

	/** Words, or pairs « word next ». */
	private void read(JSONObject o) throws JSONException {
		for (Iterator<String> i = o.keys(); i.hasNext(); ) {
			String k = i.next();
			JSONArray a = o.getJSONArray(k);
			int space = k.indexOf(' ');
			String before = space < 0 ? "" : k.substring(0, space);
			LearnedCore.restore(core, letters, before, k.substring(space + 1), a.getInt(0), a.getInt(1));
		}
	}

	/** Entries copied so that the keys go on while they are written. */
	private static final class Copy {

		final String[] befores, words;
		final int[] times, days;

		Copy(List<LearnedCore.Entry> from) {
			int n = from.size();
			befores = new String[n];
			words = new String[n];
			times = new int[n];
			days = new int[n];
			for (int i = 0; i < n; i++) {
				LearnedCore.Entry e = from.get(i);
				befores[i] = e.before;
				words[i] = e.word;
				times[i] = e.times;
				days[i] = e.day;
			}
		}

		JSONObject json() throws JSONException {
			JSONObject o = new JSONObject();
			for (int i = 0; i < words.length; i++) {
				String k = befores[i].isEmpty() ? words[i] : befores[i] + " " + words[i];
				o.put(k, new JSONArray().put(times[i]).put(days[i]));
			}
			return o;
		}
	}

	/** Every word, however few times it was typed, the most typed first. */
	private List<LearnedCore.Entry> words() {
		return LearnedCore.known(core, limits(1));
	}

	/** Writes the file, on its own thread, when something was learned since the last time. */
	synchronized void save() {
		if (!dirty) return;
		LearnedCore.trim(core, limits());
		final Copy words = new Copy(words()),
			pairs = new Copy(LearnedCore.bestPairs(core));
		final String[] k = kept.toArray(new String[0]),
			b = banned.toArray(new String[0]);
		dirty = false;
		synchronized (DISK) {
			writing = DISK.submit(
				new Runnable() {
					public void run() {
						write(words, pairs, k, b);
					}
				}
			);
		}
	}

	private void write(Copy words, Copy pairs, String[] k, String[] b) {
		File part = new File(c.getFilesDir(), "mots-appris.part");
		try {
			Store.write(
				part,
				new JSONObject()
					.put("words", words.json())
					.put("pairs", pairs.json())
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

	/** The last word of a text, letters with apostrophes and hyphens inside. */
	static String last(String text) {
		int i = text.length();
		while (i > 0 && inside(text.charAt(i - 1))) i--;
		String w = text.substring(i);
		while (!w.isEmpty() && !Character.isLetterOrDigit(w.charAt(0))) w = w.substring(1);
		return w;
	}

	/** Whether a word goes on with this sign. */
	static boolean inside(char x) {
		return Character.isLetterOrDigit(x) || x == '\'' || x == '’' || x == '-';
	}

	/** Whether this very spelling was typed often enough to be the user's own. */
	synchronized boolean owns(String word) {
		LearnedCore.Entry e = core.words.get(word);
		return e != null && e.times >= prefs().getInt(TIMES, TWICE) && offers(word);
	}

	/** Whether a word may be learned: neither a code nor too long. */
	boolean takes(String w) {
		if (!prefs().getBoolean(ON, true) || w.length() < SHORTEST || w.length() > LONGEST) return false;
		return !isCode(w);
	}

	private static boolean isCode(String w) {
		for (int i = 0; i < w.length(); i++) if (Character.isDigit(w.charAt(i))) return true;
		return false;
	}

	/**
	 * The words and the pairs, as the shared engine reads them: times, last use, words. It knows no capitals, so names
	 * stay here: « Maisno » typed often does not make « maisno » a word.
	 */
	synchronized String memory() {
		StringBuilder b = new StringBuilder();
		if (!prefs().getBoolean(ON, true)) return "";
		tell(words(), TOLD_WORDS, b);
		tell(LearnedCore.bestPairs(core), TOLD_PAIRS, b);
		return b.toString();
	}

	private void tell(List<LearnedCore.Entry> all, int most, StringBuilder to) {
		int told = 0;
		for (LearnedCore.Entry e : all) {
			if (told == most) return;
			if (!e.word.equals(Hotstrings.lower(e.word))) continue;
			told++;
			to.append(e.times).append('\t').append(e.day).append('\t');
			if (!e.before.isEmpty()) to.append(e.before).append(' ');
			to.append(e.word);
			if (e.before.isEmpty() && kept.contains(e.word)) to.append("\tkept");
			to.append('\n');
		}
	}

	/** A word has just ended: `before` is the text up to its last letter. */
	synchronized void typed(String before) {
		if (!prefs().getBoolean(ON, true)) return;
		String w = last(before);
		if (w.isEmpty() || w.length() > LONGEST || isCode(w)) return;
		String start = before.substring(0, before.length() - w.length());
		String rest = start.trim();
		boolean first = rest.isEmpty() || ".!?…:".indexOf(rest.charAt(rest.length() - 1)) >= 0;
		String previous = start.endsWith(" ") ? last(rest) : "";
		LearnedCore.learn(core, limits(), letters, previous, w, first, (int) (System.currentTimeMillis() / DAY));
		dirty = true;
	}

	/** The user took back the correction of a word. */
	synchronized void keep(String word) {
		typed(word);
		if (kept.add(Hotstrings.lower(word))) dirty = true;
	}

	/** The user parted two words again that a correction had joined: they stay two. */
	synchronized void part(String both) {
		if (prefs().getBoolean(ON, true) && kept.add(Hotstrings.lower(both))) dirty = true;
	}

	synchronized boolean parts(String both) {
		return kept.contains(Hotstrings.lower(both));
	}

	/** Words typed often that begin with `typed`, accents aside, in its casing. */
	synchronized List<String> suggest(String typed, int max) {
		if (!prefs().getBoolean(ON, true)) return new ArrayList<String>();
		return offered(LearnedCore.starting(core, limits(), letters, typed, Integer.MAX_VALUE), max);
	}

	/** The first of these words that the user has not sent away. */
	private List<String> offered(List<String> from, int max) {
		List<String> r = new ArrayList<String>();
		for (String s : from) if (r.size() < max && offers(s)) r.add(s);
		return r;
	}

	/** Words that often follow the last word of a text that ends with a space. */
	synchronized List<String> next(String before, int max) {
		List<String> r = new ArrayList<String>();
		if (!before.endsWith(" ") || !prefs().getBoolean(ON, true) || !prefs().getBoolean(NEXT, true)) return r;
		String w = last(before.trim());
		if (w.isEmpty()) return r;
		return offered(LearnedCore.following(core, limits(), letters, w, Integer.MAX_VALUE), max);
	}

	/** The words offered, the most typed first. */
	synchronized List<String> known() {
		List<String> r = new ArrayList<String>();
		for (LearnedCore.Entry e : LearnedCore.known(core, limits())) if (offers(e.word)) r.add(e.word);
		return r;
	}

	/** The same for what is drawn over the keys: none once the user turned the learning off. */
	List<String> often() {
		return prefs().getBoolean(ON, true) ? known() : new ArrayList<String>();
	}

	/** Whether a word may be offered: the user has not sent it away. */
	synchronized boolean offers(String word) {
		return banned.isEmpty() || !banned.contains(Hotstrings.lower(word));
	}

	/** Forgets a word in every casing and never offers it again, in any language, until the user takes it back. */
	synchronized void ban(String word) {
		String w = Hotstrings.lower(word);
		banned.add(w);
		for (String k : new ArrayList<String>(core.words.keySet()))
			if (Hotstrings.lower(k).equals(w)) LearnedCore.forget(core, letters, k);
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
		LearnedCore.forget(core, letters, word);
		kept.remove(Hotstrings.lower(word));
		dirty = true;
		save();
	}

	/** How often a word added by hand counts as typed: enough for every choice of the user. */
	static final int ADDED = Shared.Choices.LEARN_TIMES_ID[Shared.Choices.LEARN_TIMES_ID.length - 1];

	/** Every word kept, those not offered yet too, the most typed first. */
	synchronized List<LearnedCore.Entry> all() {
		List<LearnedCore.Entry> r = new ArrayList<LearnedCore.Entry>();
		for (LearnedCore.Entry e : words()) if (offers(e.word)) r.add(e);
		return r;
	}

	/** Why a text can be no learned word, or null when it can. */
	static String refusal(String word) {
		if (word.length() < SHORTEST) return Shared.Texts.WORDS_TOO_SHORT.replace("{count}", String.valueOf(SHORTEST));
		if (word.length() > LONGEST) return Shared.Texts.WORDS_TOO_LONG.replace("{count}", String.valueOf(LONGEST));
		if (isCode(word)) return Shared.Texts.WORDS_DIGIT;
		if (!last(word).equals(word)) return Shared.Texts.WORDS_SEVERAL_WORDS;
		return null;
	}

	/** Keeps a word the user gave, typed this often: offered at once, and never corrected. */
	synchronized void add(String word, int times) {
		LearnedCore.Entry e = core.words.get(word);
		int most = e == null ? times : Math.max(e.times, times);
		LearnedCore.restore(core, letters, "", word, most, (int) (System.currentTimeMillis() / DAY));
		String w = Hotstrings.lower(word);
		banned.remove(w);
		kept.add(w);
		dirty = true;
	}

	/** Writes a word another way, in the pairs too; the count of both spellings adds up when the new one was known. */
	synchronized void rename(String from, String to) {
		LearnedCore.Entry was = core.words.get(from);
		if (was == null || from.equals(to)) return;
		String before = Hotstrings.lower(from),
			after = Hotstrings.lower(to);
		List<LearnedCore.Entry> moved = new ArrayList<LearnedCore.Entry>();
		for (LearnedCore.Entry e : LearnedCore.bestPairs(core))
			if (e.before.equals(before) || Hotstrings.lower(e.word).equals(before)) moved.add(e);
		LearnedCore.Entry same = core.words.get(to);
		int times = was.times + (same == null ? 0 : same.times);
		LearnedCore.forget(core, letters, from);
		LearnedCore.restore(core, letters, "", to, times, was.day);
		for (LearnedCore.Entry e : moved)
			LearnedCore.restore(
				core,
				letters,
				e.before.equals(before) ? after : e.before,
				Hotstrings.lower(e.word).equals(before) ? to : e.word,
				e.times,
				e.day
			);
		kept.remove(before);
		kept.add(after);
		banned.remove(after);
		dirty = true;
	}

	/** Refuses learned words that come from outside when anything in them is none. */
	static void check(JSONObject o) throws JSONException {
		for (String part : new String[] { "words", "pairs" }) {
			JSONObject l = o.getJSONObject(part);
			if (l.length() > (part.equals("words") ? MOST_WORDS : MOST_PAIRS)) throw new JSONException("trop de mots appris");
			for (Iterator<String> i = l.keys(); i.hasNext(); ) {
				String k = i.next();
				JSONArray a = l.getJSONArray(k);
				boolean pair = part.equals("pairs");
				for (String w : k.split(" ", -1))
					if (w.isEmpty() || w.length() > LONGEST || isCode(w)) throw new JSONException("mot appris");
				if (k.split(" ", -1).length != (pair ? 2 : 1)) throw new JSONException("mot appris");
				if (a.getInt(0) < 1 || a.getInt(0) > MOST_TIMES || a.getInt(1) < 0) throw new JSONException("mot appris");
			}
		}
		for (String part : new String[] { "kept", "banned" }) {
			JSONArray l = o.optJSONArray(part);
			for (int i = 0; l != null && i < l.length(); i++) l.getString(i);
		}
	}

	/** More than anyone types a word: a count beyond it comes from a damaged file. */
	private static final int MOST_TIMES = 1000000;

	/** Adds the words of a file to those known here; the larger count of both stays. */
	synchronized void merge(JSONObject o) throws JSONException {
		for (String part : new String[] { "words", "pairs" }) {
			JSONObject l = o.getJSONObject(part);
			for (Iterator<String> i = l.keys(); i.hasNext(); ) {
				String k = i.next();
				int space = k.indexOf(' ');
				String before = space < 0 ? "" : k.substring(0, space),
					word = k.substring(space + 1);
				java.util.Map<String, LearnedCore.Entry> known = space < 0 ? core.words : core.pairs.get(before);
				LearnedCore.Entry e = known == null ? null : known.get(word);
				int times = l.getJSONArray(k).getInt(0),
					day = l.getJSONArray(k).getInt(1);
				LearnedCore.restore(
					core,
					letters,
					before,
					word,
					e == null ? times : Math.max(times, e.times),
					e == null ? day : Math.max(day, e.day)
				);
			}
		}
		JSONArray k = o.optJSONArray("kept"),
			b = o.optJSONArray("banned");
		for (int i = 0; k != null && i < k.length(); i++) kept.add(k.getString(i));
		for (int i = 0; b != null && i < b.length(); i++) banned.add(b.getString(i));
		dirty = true;
	}

	/** All that is kept, as its file holds it, or an empty text. */
	static String text(Context c) {
		settle();
		try {
			return file(c).exists() ? Store.text(file(c)) : "";
		} catch (IOException e) {
			throw new IllegalStateException("learned words", e);
		}
	}

	/** Puts back what `text` gave. */
	static void put(Context c, String text) throws IOException {
		settle();
		if (text.isEmpty()) {
			clear(c);
			return;
		}
		File part = new File(c.getFilesDir(), "mots-appris.part");
		Store.write(part, text);
		if (!part.renameTo(file(c))) throw new IOException("copie impossible");
	}

	static void clear(Context c) {
		settle();
		if (file(c).exists() && !file(c).delete()) throw new IllegalStateException("learned words not deleted");
	}
}
