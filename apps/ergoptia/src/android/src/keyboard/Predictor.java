package keyboard;

import android.content.Context;
import android.os.Handler;
import android.util.Log;
import ergopti.dictionary.KeyNeighbours;
import ergopti.dictionary.KeySearch;
import ergopti.dictionary.Letters;
import ergopti.dictionary.Rules;
import ergopti.dictionary.Stray;
import ergopti.dictionary.UserWords;
import ergopti.dictionary.Vocabulary;
import ergopti.dictionary.WordEngine;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.Future;

/**
 * The words the keyboard expects: which come next, which letter follows, and what a finished word should have been. The
 * decisions are those of the shared dictionary engine; this class loads it off the main thread, and remembers where the
 * fingers fell on the word being typed.
 */
final class Predictor {

	/** How much the engine dares, from the most careful. */
	static final String BOLD = "wordsBold";
	static final String[] BOLDS = Shared.Choices.WORDS_BOLD_ID,
		BOLD_NAMES = Shared.Choices.WORDS_BOLD_NAME;
	/** Followed by the code of a language: whether the user writes it. */
	static final String LANGUAGE = "words_";

	/** Whether a language is used until the user chooses: those of the phone, and English, which everyone types. */
	static boolean usual(Context c, String code) {
		if (code.equals("en")) return true;
		android.os.LocaleList l = c.getResources().getConfiguration().getLocales();
		for (int i = 0; i < l.size(); i++) if (l.get(i).getLanguage().equals(code)) return true;
		return false;
	}

	static boolean uses(Context c, String code) {
		return Store.prefs(c).getBoolean(LANGUAGE + code, usual(c, code));
	}

	private static final int LONGEST = 40;

	private final Context c;
	private volatile WordEngine engine;
	/** The same words by the keys of a board that has several letters on each: a few bytes until one is touched. */
	private volatile KeySearch search;
	/** The languages whose words are read: one may be chosen, and still on its way. */
	private volatile List<String> loaded = Collections.emptyList();
	/** How many times the words were asked for: only the last reading counts. */
	private int turns;
	private Letters letters;
	private boolean french;
	private Rules rules;
	private UserWords user;
	private List<String> elisions = new ArrayList<String>();
	private KeyNeighbours keys = new KeyNeighbours(Collections.<KeyNeighbours.Key>emptyList());
	/** The letters just typed on the keys, and where each finger fell, x then y, in key widths. */
	private final StringBuilder touched = new StringBuilder();
	private final List<float[]> touches = new ArrayList<float[]>();
	/** The touches since the last space that wrote no letter, each after so many of those that did. */
	private final List<Slip> slips = new ArrayList<Slip>();

	Predictor(Context c) {
		this.c = c;
	}

	/** Reads the dictionaries of the languages the user writes, then tells `then` on the main thread. */
	void load(final Future<Learned> learned, final Runnable then) {
		final int turn;
		synchronized (this) {
			turn = ++turns;
		}
		new Thread("words") {
			@Override
			public void run() {
				try {
					read(Store.waited(learned).memory(), turn);
				} catch (IOException e) {
					throw new IllegalStateException("words", e);
				}
				new Handler(c.getMainLooper()).post(then);
			}
		}.start();
	}

	private void read(String known, int turn) throws IOException {
		Letters l = Store.letters(c);
		Rules r = new Rules(Store.asset(c, "words/context.toml"));
		UserWords u = new UserWords(l, r);
		List<Vocabulary> offered = new ArrayList<Vocabulary>();
		List<String> cut = new ArrayList<String>(),
			codes = new ArrayList<String>();
		for (String[] g : Languages.ALL) {
			File words = Languages.stored(c, g[0]);
			if (words == null || !uses(c, g[0])) continue;
			try {
				offered.add(vocabulary(words, l));
				codes.add(g[0]);
				Collections.addAll(cut, r.elisions(g[0]));
			} catch (IOException | RuntimeException e) {
				// Written for another version of the engine: its own words are on their way.
				Log.w("Clavier", "words of " + g[0], e);
			}
		}
		u.load(known);
		synchronized (this) {
			// The languages changed since: a later reading, which may have ended before, knows them.
			if (turn != turns) return;
			letters = l;
			rules = r;
			user = u;
			elisions = cut;
			read = null;
			french = uses(c, "fr");
			engine = new WordEngine(l, r, offered, offered, keys, u);
			search = new KeySearch(l, r, offered, u);
			loaded = codes;
			notifyAll();
		}
	}

	/**
	 * The words of a language, from the file prepared the first time they are read: it opens in a moment, and its pages are
	 * the system's to take back. Android empties this folder with each update of the app.
	 */
	private Vocabulary vocabulary(File words, Letters l) throws IOException {
		File prepared = Languages.prepared(c, words);
		if (prepared.isFile()) try {
			return new Vocabulary(map(prepared), l);
		} catch (RuntimeException e) {
			Log.w("Clavier", prepared.getName() + ", made again", e);
		}
		byte[][] from = Languages.read(words);
		Vocabulary read = new Vocabulary(from[0], from[1], l);
		try {
			prepare(read, prepared);
		} catch (IOException e) {
			// A full phone: the words serve from memory, and the next start tries again.
			Log.w("Clavier", words.getName() + " not prepared", e);
			return read;
		}
		return new Vocabulary(map(prepared), l);
	}

	private static ByteBuffer map(File f) throws IOException {
		FileInputStream in = new FileInputStream(f);
		try {
			return in.getChannel().map(FileChannel.MapMode.READ_ONLY, 0, f.length());
		} finally {
			in.close();
		}
	}

	/** Writes the file whole under another name first: what bears its name is never cut short. */
	private static void prepare(Vocabulary words, File to) throws IOException {
		File part = File.createTempFile("words", ".part", to.getParentFile());
		try {
			FileOutputStream out = new FileOutputStream(part);
			try {
				words.write(out);
				out.getFD().sync();
			} finally {
				out.close();
			}
			if (!part.renameTo(to)) throw new IOException(to + " not written");
		} finally {
			if (part.exists() && !part.delete()) Log.w("Clavier", part + " not deleted");
		}
	}

	boolean ready() {
		return engine != null;
	}

	/** Waits for the dictionaries, this long at most. Never called on the main thread. */
	synchronized boolean waited(long ms) {
		long until = android.os.SystemClock.elapsedRealtime() + ms;
		try {
			for (long left = ms; engine == null && left > 0; left = until - android.os.SystemClock.elapsedRealtime()) wait(
				left
			);
		} catch (InterruptedException e) {
			Thread.currentThread().interrupt();
		}
		return engine != null;
	}

	/** The keys as they stand now, in key widths. */
	synchronized void keys(List<KeyNeighbours.Key> drawn) {
		keys = new KeyNeighbours(drawn);
		if (engine != null) engine.setNeighbours(keys);
	}

	/** The last text read, with its words: one key asks about the same text six times. */
	private static final class Read {

		final String text;
		final ergopti.dictionary.Context context;

		Read(String text, ergopti.dictionary.Context context) {
			this.text = text;
			this.context = context;
		}
	}

	private volatile Read read;

	private ergopti.dictionary.Context context(String before) {
		Read last = read;
		if (last != null && last.text.equals(before)) return last.context;
		read = last = new Read(before, fresh(before));
		return last.context;
	}

	private ergopti.dictionary.Context fresh(String before) {
		return ergopti.dictionary.Context.of(apart(before), elisions.toArray(new String[0]), letters);
	}

	private Rules.Strength strength() {
		String s = Store.prefs(c).getString(BOLD, BOLDS[1]);
		return s.equals(BOLDS[0])
			? Rules.Strength.QUIET
			: s.equals(BOLDS[2])
				? Rules.Strength.EAGER
				: Rules.Strength.NORMAL;
	}

	/** The word being typed at the end of a text, without « l’ » or « qu’ ». */
	String word(String before) {
		return engine == null ? "" : word(before, context(before));
	}

	private static String word(String before, ergopti.dictionary.Context at) {
		int n = at.typed.length(),
			i = before.length();
		while (n > 0) n -= apart(before.substring(--i, i + 1)).length();
		return before.substring(i);
	}

	/** Whether the next word starts a sentence, so that its capital is not its own. */
	boolean starts(String before) {
		return engine != null && context(before).startsSentence();
	}

	/** Whether a word exists, in a language or for this user. */
	boolean knows(String word) {
		String l = engine == null ? null : letters.toLower(word);
		return l != null && engine.knows(l);
	}

	/** Whether a language has this word, whatever the user types. */
	boolean lists(String word) {
		String l = engine == null ? null : letters.toLower(apart(word));
		return l != null && engine.isListed(l);
	}

	/** Whether a word is one of the user's languages without its accents: « regle ». */
	boolean lacksAccents(String word) {
		String l = engine == null ? null : letters.toLower(word);
		return l != null && engine.lacksAccents(l);
	}

	/** The likeliest words: the next one after a space, else the ends of the one being typed. */
	List<String> suggest(String before) {
		return suggest(before, 3);
	}

	List<String> suggest(String before, int count) {
		List<String> r = new ArrayList<String>();
		if (engine == null) return r;
		boolean ligature = ligated(word(before));
		for (WordEngine.Suggestion s : engine.suggest(context(before), strength(), count)) {
			String w = mark(s.text, before);
			if (!ligature || ligated(w)) r.add(w);
		}
		return r;
	}

	/** The words by their keys, or null while none is read. */
	KeySearch search() {
		return search;
	}

	/** The words the keys may have meant at the end of this text. */
	List<KeySearch.Found> meant(String before, int count) {
		List<KeySearch.Found> r = new ArrayList<KeySearch.Found>();
		for (KeySearch.Found f : search.words(context(before), count)) r.add(f.written(mark(f.text, before)));
		return r;
	}

	/** The words expected after this text, in small letters, each with its score. */
	Map<String, Integer> expected(String before, int count) {
		Map<String, Integer> r = new HashMap<String, Integer>();
		if (engine != null) for (WordEngine.Suggestion s : engine.suggest(fresh(before), strength(), count))
			r.put(Hotstrings.lower(s.text), s.score);
		return r;
	}

	/** The word as the languages write it, with its own capital: « Paris ». */
	String written(String word) {
		return mark(word, "");
	}

	/** What the word that ends this text could have been. */
	List<String> alternatives(String before, int count) {
		List<String> r = new ArrayList<String>();
		if (engine != null) for (String s : engine.alternatives(context(before), count)) r.add(mark(s, before));
		return r;
	}

	private static boolean ligated(String word) {
		return word.toLowerCase(Locale.ROOT).indexOf('œ') >= 0;
	}

	// ----- The text of an application, for the spell checker: on its own threads, once `waited` said yes, and without
	// keeping anything of it -----

	/** Whether the words of this language are read. */
	boolean speaks(String language) {
		return loaded.contains(language);
	}

	/** The word that ends this text, without « l’ » or « qu’ ». */
	String ending(String before) {
		return word(before, fresh(before));
	}

	boolean begins(String before) {
		return fresh(before).startsSentence();
	}

	/** What the word that ends this text should have been, or null. */
	String judged(String before) {
		ergopti.dictionary.Context at = fresh(before);
		String w = word(before, at);
		if (ligated(w)) return ligature(w);
		WordEngine.Correction k = engine.correct(at, strength(), null);
		return k == null ? null : mark(k.text, before);
	}

	/** What else it could be. */
	List<String> others(String before, int count) {
		List<String> r = new ArrayList<String>();
		for (String s : engine.alternatives(fresh(before), count)) r.add(mark(s, before));
		return r;
	}

	/** The share of each letter to come. */
	Map<Character, Float> next(String before) {
		return engine == null ? new HashMap<Character, Float>() : engine.nextLetters(context(before));
	}

	/** A finished word before more text, before the end of its sentence, and before what cuts the sentence. */
	static final String OPEN = null,
		END = ergopti.dictionary.Context.START,
		CUT = ergopti.dictionary.Context.BREAK;

	/** What a finished word should have been, or null; `next` is what the sign after it tells: OPEN, END or CUT. */
	String correct(String before, String next) {
		if (engine == null) return null;
		String w = word(before);
		// Nobody types « œ » by mistake.
		if (ligated(w)) return ligature(w);
		String typed = context(before).typed;
		Fell fell = fell(typed);
		ergopti.dictionary.Context at = context(before.substring(0, before.length() - typed.length()) + fell.meant(typed));
		WordEngine.Correction k = engine.correct(at, next, null, strength(), fell.places, fell.strays);
		if (k == null) return null;
		// A word left before its end is not a longer way to write a shorter one; the comma given back is no letter of it.
		int length = k.text.endsWith(",") ? k.text.length() - 1 : k.text.length();
		if (length < at.typed.length()) for (WordEngine.Suggestion s : engine.suggest(at, strength()))
			if (Words.fold(s.text).startsWith(Words.fold(at.typed))) return null;
		return mark(k.text, before);
	}

	/**
	 * What the word that ends this text should have been, now that the word after it is known; or null.
	 *
	 * @param typed What the keys wrote there, which a correction may have changed since.
	 * @param next That word, or END or CUT.
	 * @param beyond The word after that one, or null while it is not known.
	 */
	String correctBefore(String before, String typed, String next, String beyond) {
		boolean sign = END.equals(next) || CUT.equals(next);
		String lower = sign ? next : letters.toLower(apart(next));
		if (ligated(typed) || lower == null || (!sign && !engine.knows(lower))) return null;
		String text = before.substring(0, before.length() - word(before).length()) + typed,
			last = context(text).typed;
		Fell fell = earlier.containsKey(last) ? earlier.get(last) : Fell.UNKNOWN;
		ergopti.dictionary.Context at = context(text.substring(0, text.length() - last.length()) + fell.meant(last));
		WordEngine.Correction k = engine.correct(
			at,
			lower,
			beyond == null ? null : letters.toLower(apart(beyond)),
			strength(),
			fell.places,
			fell.strays
		);
		return k == null ? null : mark(k.text, text);
	}

	/**
	 * What letters should have been when a finger missed one of them for the sign or the digit beside it, « ;e » for « Je »;
	 * or null.
	 *
	 * @param before The text up to the last space.
	 * @param typed What the keys wrote since.
	 * @param next As correct() is told it, or the word after these.
	 */
	String unsigned(String before, String typed, String next) {
		String lower = next == null || next.equals(END) || next.equals(CUT) ? next : letters.toLower(apart(next));
		if (engine == null || ligated(typed)) return null;
		Fell fell = fell(typed);
		if (fell.places == null && earlier.containsKey(typed)) fell = earlier.get(typed);
		WordEngine.Correction k = engine.mend(apart(before) + typed, lower, strength(), fell.places);
		return k == null ? null : mark(k.text, before + typed);
	}

	/**
	 * The one word that a space cut in two at the end of this text, with the capital of its first part; or null.
	 *
	 * @param before The text, both parts as the keys wrote them.
	 * @param first The first of them.
	 */
	String joined(String before, String first, String next) {
		if (engine == null || ligated(before)) return null;
		WordEngine.Correction k = engine.join(fresh(before), next, strength());
		return k == null ? null : mark(letters.write(k.text, letters.shape(first)), before);
	}

	/** Where the fingers fell for the last words, which the next one may still correct. */
	private final Map<String, Fell> earlier = new java.util.LinkedHashMap<String, Fell>() {
		@Override
		protected boolean removeEldestEntry(Map.Entry<String, Fell> oldest) {
			return size() > EARLIER;
		}
	};
	private static final int EARLIER = 4;

	/** « œ » stands before u or i in French words: « cœru » can only be « cœur ». Null when nothing is out of order. */
	private String ligature(String word) {
		if (!french || knows(word)) return null;
		String sorted = word.replaceAll("([œŒ])(\\p{L})([uiUI])", "$1$3$2");
		return !sorted.equals(word) && knows(sorted) ? sorted : null;
	}

	/** As the dictionaries write it: « coeur ». */
	private static String apart(String text) {
		return text.replace("œ", "oe").replace("Œ", "Oe");
	}

	/** A word as it is written: « cœur » in French, and with the apostrophe the user types. */
	private String mark(String word, String before) {
		String text = french
			? word.replace("oeu", "œu").replace("Oeu", "Œu").replace("oeil", "œil").replace("Oeil", "Œil")
			: word;
		return before.indexOf('\'') >= 0 && before.indexOf(Letters.APOSTROPHE) < 0
			? text.replace(Letters.APOSTROPHE, '\'')
			: text;
	}

	// ----- Where the fingers fell -----

	/** A letter was typed by a finger that fell there. */
	void touch(String letter, float x, float y) {
		if (touches.size() == LONGEST) lift();
		erasing = false;
		touched.append(letter);
		touches.add(new float[] { x, y });
	}

	/** Whether the key before was Backspace too. */
	private boolean erasing;

	/** The last letter was erased, by a finger that fell there near the edge of its key; null when it fell well. */
	void erase(float[] at) {
		boolean again = erasing;
		erasing = true;
		int n = touches.size() - 1;
		// Erased twice, it was meant; and what stood after the letters that remain is gone.
		if (again) slips.clear();
		for (int i = slips.size() - 1; i >= 0; i--) if (slips.get(i).after > n) slips.remove(i);
		if (n < 0) return;
		if (at != null && n > 0 && !again) slips.add(new Slip(n, at, touched.substring(n)));
		touches.remove(n);
		touched.setLength(n);
	}

	/** Shift was tapped inside a word, near the edge of its key. */
	void slip(float[] at) {
		int n = touches.size();
		if (n == 0) return;
		boolean twice = !slips.isEmpty() && slips.get(slips.size() - 1).after == n;
		// Tapped again at once, it was meant, or taken back.
		if (twice) slips.remove(slips.size() - 1);
		else slips.add(new Slip(n, at, ""));
	}

	/** The next letters begin another word. */
	void lift() {
		if (!touches.isEmpty()) earlier.put(touched.toString(), fell(touched.toString()));
		touches.clear();
		slips.clear();
		erasing = false;
		touched.setLength(0);
	}

	/** Where the fingers fell for a word, as far as it was typed letter by letter on the keys. */
	private Fell fell(String word) {
		int n = word.length(),
			from = touched.length() - n;
		if (n == 0 || from < 0 || !touched.substring(from).equals(word)) return Fell.UNKNOWN;
		float[] r = new float[2 * n];
		for (int i = 0; i < n; i++) System.arraycopy(touches.get(from + i), 0, r, 2 * i, 2);
		List<Slip> in = new ArrayList<Slip>();
		for (Slip s : slips) if (s.after > from) in.add(new Slip(s.after - from, s.at, s.erased));
		return new Fell(r, in);
	}

	/** A touch on Shift or Backspace that may have been for the letter beside. */
	private static final class Slip {

		final int after;
		final float[] at;
		final String erased;

		Slip(int after, float[] at, String erased) {
			this.after = after;
			this.at = at;
			this.erased = erased;
		}
	}

	/** Where the fingers fell for a word: x then y for each letter, or null; and those that wrote no letter. */
	private static final class Fell {

		static final Fell UNKNOWN = new Fell(null, Collections.<Slip>emptyList());
		final float[] places;
		final List<Stray> strays = new ArrayList<Stray>();
		private final List<Slip> slips;

		Fell(float[] places, List<Slip> slips) {
			this.places = places;
			this.slips = slips;
			for (Slip s : slips) strays.add(new Stray(s.after, s.at[0], s.at[1], s.erased));
		}

		/** The word without the capital that a Shift nobody meant gave inside it: « boJour » lacks its « n ». */
		String meant(String word) {
			String r = word;
			for (Slip s : slips) {
				if (!s.erased.isEmpty() || s.after >= word.length()) continue;
				r = r.substring(0, s.after) + Hotstrings.lower(r.substring(s.after, s.after + 1)) + r.substring(s.after + 1);
			}
			return r;
		}
	}

	// ----- What is learned -----

	void learn(String before, String word) {
		if (user != null) user.learn(context(before), word);
	}

	void forget(String word) {
		if (user != null) user.forget(word);
	}

	void keep(String word) {
		if (user != null) user.keep(word);
	}
}
