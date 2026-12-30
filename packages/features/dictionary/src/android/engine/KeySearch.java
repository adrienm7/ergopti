// packages/features/dictionary/src/android/engine/KeySearch.java
package ergopti.dictionary;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * The words of a keyboard with several letters on each key: which ones its keys
 * may have written, the likeliest first for the text before.
 *
 * Each key narrows the words already kept, among the words sorted without their
 * accents: only what the new key adds is looked for, and a key taken back costs
 * nothing.
 */
public final class KeySearch {
	/** A word the keys may have meant. */
	public static final class Found {
		/** As it is written, with an accent the keys did not tell and its own capital. */
		public final String text;
		/** Whether the keys are its end, and not only its beginning. */
		public final boolean whole;
		final int score;

		Found(String text, boolean whole, int score) {
			this.text = text;
			this.whole = whole;
			this.score = score;
		}

		/** The same word as the user writes it: « cœur » for « coeur ». */
		public Found written(String text) {
			return new Found(text, whole, score);
		}
	}

	/** One language, or what follows « l’ » in it: the words still possible after each key. */
	private static final class Track {
		final Vocabulary vocabulary;
		/** What stands before the word without its apostrophe key: « l’ », or nothing. */
		final String head;
		/** After each key, the words kept: where each run of them starts and ends. */
		final List<int[]> kept = new ArrayList<int[]>();

		Track(Vocabulary vocabulary, String head) {
			this.vocabulary = vocabulary;
			this.head = head;
			kept.add(new int[] { 0, vocabulary.foldCount() });
		}

		int[] now() {
			return kept.get(kept.size() - 1);
		}

		void add(String letters) {
			int depth = kept.size() - 1;
			int[] from = now();
			int[] to = new int[from.length * letters.length()];
			int count = 0;
			for (int i = 0; i < from.length; i += 2) {
				for (int k = 0; k < letters.length(); k++) {
					int start = first(from[i], from[i + 1], depth, letters.charAt(k));
					int end = first(start, from[i + 1], depth, letters.charAt(k) + 1);
					if (start == end) continue;
					to[count++] = start;
					to[count++] = end;
				}
			}
			kept.add(Arrays.copyOf(to, count));
		}

		/** The first word of a run whose letter at this depth is not before this one; a word that ended comes before any. */
		private int first(int low, int high, int depth, int letter) {
			while (low < high) {
				int middle = (low + high) >>> 1;
				int own = vocabulary.foldLength(middle) == depth ? -1 : vocabulary.foldByte(middle, depth);
				if (own < letter) low = middle + 1;
				else high = middle;
			}
			return low;
		}
	}

	/** The scores are ten times the logarithm of a share of a billion words: this is the score of all of them. */
	private static final int ALL = Limits.SCORE_WHOLE;
	private static final String ELIDED = "aeiouyh";

	private final Letters letters;
	private final List<Vocabulary> languages;
	private final Map<Vocabulary, String[]> elisions = new HashMap<Vocabulary, String[]>();
	private final UserWords user;
	private final int step;
	private final int gain;
	/** As in WordEngine: how many words before tell the language, and the most another one loses. */
	private final int detected;
	private final int unknown;
	private final int maxForeign;
	private final List<String> keys = new ArrayList<String>();
	/** By the number of keys before them: what follows « l’ » starts one key later. */
	private final List<Track> tracks = new ArrayList<Track>();

	public KeySearch(Letters letters, Rules rules, List<Vocabulary> languages, UserWords user) {
		this.letters = letters;
		this.languages = languages;
		this.user = user;
		step = rules.number("ranking.fallback_cost");
		gain = rules.number("learning.gain");
		detected = rules.number("detection.words");
		unknown = rules.number("detection.unknown");
		maxForeign = rules.number("detection.max_cost");
		for (Vocabulary vocabulary : languages) elisions.put(vocabulary, rules.elisions(vocabulary.language));
	}

	/** Forgets the keys: another word begins. */
	public void clear() {
		keys.clear();
		tracks.clear();
	}

	public int size() {
		return keys.size();
	}

	/** One more key: the letters it may mean, in lower case; one with an accent means itself alone. */
	public void add(String group) {
		if (group.isEmpty()) throw new IllegalArgumentException("a key without a letter");
		String plain = letters.fold(group);
		if (keys.isEmpty()) for (Vocabulary vocabulary : languages) tracks.add(new Track(vocabulary, ""));
		for (Track track : tracks) track.add(plain);
		keys.add(group);
		for (Vocabulary vocabulary : languages)
			for (String elision : elisions.get(vocabulary))
				if (elision.length() == keys.size() && fits(elision)) tracks.add(new Track(vocabulary, elision + Letters.APOSTROPHE));
	}

	/** Takes the last key back. */
	public void remove() {
		if (keys.isEmpty()) return;
		int size = keys.size();
		keys.remove(size - 1);
		for (int i = tracks.size() - 1; i >= 0; i--) {
			Track track = tracks.get(i);
			track.kept.remove(track.kept.size() - 1);
			if (track.kept.isEmpty()) tracks.remove(i);
		}
		if (size == 1) tracks.clear();
	}

	/** Whether these letters may be those of the keys, an apostrophe inside the word having none: « don’t ». */
	private boolean fits(String word) {
		int next = 0;
		for (int i = 0; i < word.length() && next < keys.size(); i++) {
			char letter = word.charAt(i);
			if (letter == Letters.APOSTROPHE) continue;
			String key = keys.get(next++);
			boolean isExact = key.length() == 1 && isAccented(key);
			if (key.indexOf(isExact ? letter : plain(letter)) < 0) return false;
		}
		return true;
	}

	private boolean isAccented(String letter) {
		return !letters.fold(letter).equals(letter);
	}

	/** The letter without its accent; one that folds into two stands for its first. */
	private char plain(char letter) {
		String fold = letters.fold(String.valueOf(letter));
		return fold.isEmpty() ? letter : fold.charAt(0);
	}

	/** What a word scores after the words before it. */
	private int score(Vocabulary vocabulary, int place, Vocabulary.Followers pair, Vocabulary.Followers triple) {
		int best = vocabulary.alone(place) - step - (triple == null ? 0 : step);
		if (pair != null) best = Math.max(best, pair.scoreOf(place) - (triple == null ? 0 : step));
		if (triple != null) best = Math.max(best, triple.scoreOf(place));
		int extra = user.extraOf(vocabulary.word(place));
		return extra < 0 ? best : best + gain + extra;
	}

	/**
	 * The words the keys may have meant.
	 * @param context What stands before the word; the letters typed there are not read.
	 * @param count How many are wanted.
	 * @return The whole words, best first, then the longer ones.
	 */
	public List<Found> words(Context context, int count) {
		final Map<String, Found> best = new HashMap<String, Found>();
		Map<Vocabulary, Integer> foreign = foreign(context);
		for (Track track : tracks) collect(track, context, foreign.get(track.vocabulary), best);
		for (String word : user.words()) {
			int extra = user.extraOf(word);
			int length = letters.fold(word).length();
			if (extra < 0 || length < keys.size() || !fits(word)) continue;
			keep(best, word, new Found(word, length == keys.size(), gain + extra));
		}
		List<Found> all = new ArrayList<Found>(best.values());
		Collections.sort(all, new Comparator<Found>() {
			@Override
			public int compare(Found a, Found b) {
				if (a.whole != b.whole) return a.whole ? -1 : 1;
				return a.score != b.score ? b.score - a.score : a.text.compareTo(b.text);
			}
		});
		return all.size() > count ? new ArrayList<Found>(all.subList(0, count)) : all;
	}

	/**
	 * The same words, the whole ones in the order of the sentence before. One the engine offers in no language, « l’ami »
	 * or a word of the user, keeps its place.
	 */
	public List<Found> words(Context context, int count, WordEngine engine) {
		List<Found> found = words(context, count);
		Map<String, Found> whole = new HashMap<String, Found>();
		for (Found one : found) if (one.whole) whole.put(letters.toLower(one.text), one);
		if (whole.size() < 2) return found;
		List<Found> ranked = new ArrayList<Found>();
		for (WordEngine.Suggestion next : engine.rank(context, new ArrayList<String>(whole.keySet()), count))
			ranked.add(whole.get(letters.toLower(next.text)));
		int next = 0;
		for (int i = 0; i < found.size(); i++)
			if (found.get(i).whole && ranked.contains(found.get(i))) found.set(i, ranked.get(next++));
		return found;
	}

	private static void keep(Map<String, Found> best, String word, Found found) {
		Found known = best.get(word);
		if (known == null || known.score < found.score) best.put(word, found);
	}

	/** How much less the words before look like each language than like the likeliest one. */
	private Map<Vocabulary, Integer> foreign(Context context) {
		List<String> words = context.earlier.subList(Math.max(0, context.earlier.size() - detected), context.earlier.size());
		Map<Vocabulary, Integer> cost = new HashMap<Vocabulary, Integer>();
		int most = Integer.MIN_VALUE;
		for (Vocabulary vocabulary : languages) {
			int total = 0;
			for (String word : words) {
				int place = vocabulary.placeOf(word);
				total += place < 0 ? unknown : Math.max(unknown, vocabulary.alone(place));
			}
			cost.put(vocabulary, total);
			most = Math.max(most, total);
		}
		for (Map.Entry<Vocabulary, Integer> own : cost.entrySet()) own.setValue(Math.min(maxForeign, most - own.getValue()));
		return cost;
	}

	private void collect(Track track, Context context, int foreign, Map<String, Found> best) {
		Vocabulary vocabulary = track.vocabulary;
		String second = context.second;
		String first = context.first;
		int before = -foreign;
		if (!track.head.isEmpty()) {
			// « l’ » is a word of its own, and the next one follows it.
			int place = vocabulary.placeOf(track.head);
			if (place < 0) return;
			before += score(vocabulary, place, vocabulary.after(second), first.isEmpty() ? null : vocabulary.after(first, second)) - ALL;
			first = second;
			second = track.head;
		}
		Vocabulary.Followers pair = vocabulary.after(second);
		Vocabulary.Followers triple = first.isEmpty() ? null : vocabulary.after(first, second);
		int depth = track.kept.size() - 1;
		int[] runs = track.now();
		int longer = -1;
		for (int i = 0; i < runs.length; i += 2) {
			int at = runs[i];
			for (; at < runs[i + 1] && vocabulary.foldLength(at) == depth; at++) {
				int place = vocabulary.placeAtFold(at);
				String word = vocabulary.word(place);
				if (track.head.isEmpty() ? !fits(word) : !isElided(word)) continue;
				keep(best, track.head + word, new Found(track.head + vocabulary.shown(place), true, before + score(vocabulary, place, pair, triple)));
			}
			// Of the longer words, the likeliest one of each language: it shows where the keys lead.
			for (at = vocabulary.nextReaching(at, least(vocabulary, longer)); at < runs[i + 1]; at = vocabulary.nextReaching(at + 1, least(vocabulary, longer))) {
				if (longer < 0 || vocabulary.aloneAtFold(at) > vocabulary.alone(longer)) longer = vocabulary.placeAtFold(at);
			}
		}
		if (longer < 0) return;
		String word = vocabulary.word(longer);
		if (track.head.isEmpty() ? !fits(word) : !isElided(word)) return;
		keep(best, track.head + word, new Found(track.head + vocabulary.shown(longer), false, before + score(vocabulary, longer, pair, triple)));
	}

	/** Whether « l’ » can stand before a word: it begins with a vowel, or with the h that hides one. */
	private boolean isElided(String word) {
		return !word.isEmpty() && ELIDED.indexOf(plain(word.charAt(0))) >= 0;
	}

	private static int least(Vocabulary vocabulary, int longer) {
		return longer < 0 ? 0 : vocabulary.alone(longer) + 1;
	}
}
