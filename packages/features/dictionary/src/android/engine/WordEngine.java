// packages/features/dictionary/src/android/engine/WordEngine.java
package ergopti.dictionary;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Predicts, completes and corrects words from the ones before them. One
 * ranking serves the three: the score of a word in its context, minus what the
 * mistakes between it and the typed letters cost. Safe to ask from several
 * threads; loading a Vocabulary is what to keep off the one that draws.
 */
public final class WordEngine {
	/** Why a word was corrected. */
	public enum Kind { ACCENT, EDIT, SPLIT }

	/** A word to offer. */
	public static final class Suggestion {
		public final String text;
		public final int score;

		Suggestion(String text, int score) {
			this.text = text;
			this.score = score;
		}
	}

	/** What replaces a typed word. */
	public static final class Correction {
		public final String text;
		public final Kind kind;

		Correction(String text, Kind kind) {
			this.text = text;
			this.kind = kind;
		}
	}

	private static final int CERTAIN_SCORE = 90;
	private static final int TOP_WORDS = 30;
	private static final String BASE_LETTERS = "abcdefghijklmnopqrstuvwxyz";
	/** The longest start whose next letters are kept once counted. */
	private static final int KEPT_START = 2;
	private static final int NEVER = Integer.MIN_VALUE;

	private final Letters letters;
	private final Rules rules;
	private final List<Vocabulary> languages;
	private final List<Vocabulary> guards;
	private final UserWords user;
	/** Names left out of the word data because its authors overuse them: known, never offered. */
	private final Set<String> names = new HashSet<String>();
	/** The likelihood each score stands for. */
	private final double[] likelihood = new double[CERTAIN_SCORE + 1];
	private final Map<String, double[]> afterStart = new ConcurrentHashMap<String, double[]>();
	private volatile KeyNeighbours neighbours;

	private final int step;
	private final int detected;
	private final int maxForeign;
	private final int unknown;
	private final int offered;
	private final int minLengthMistake;
	private final int gain;
	private final int newWordScore;
	private final int pairScore;
	private final int costNeighbour;
	private final int costDoubled;
	private final int costSwapped;
	private final int costMissing;
	private final int costOther;
	private final int costUnfinished;
	private final int costApostrophe;
	private final int costTouchSquare;
	private final int minPartLength;
	private final int minWordLength;
	private final int minLengthAccent;
	private final int foreignAccent;
	private final int seldomBare;
	private final int minScore;
	/** From how many letters a word with a capital inside a sentence is corrected; 0 when only names have one. */
	private final int capitalNouns;

	/**
	 * @param languages The languages words are offered in.
	 * @param guards Every language typed: a word of one of them is never corrected.
	 */
	public WordEngine(Letters letters, Rules rules, List<Vocabulary> languages, List<Vocabulary> guards,
		KeyNeighbours neighbours, UserWords user) {
		this.letters = letters;
		this.rules = rules;
		this.languages = languages;
		this.guards = guards;
		this.neighbours = neighbours;
		this.user = user;
		for (Vocabulary vocabulary : guards) {
			names.addAll(Arrays.asList(rules.list("languages." + vocabulary.language + ".stock_names")));
		}
		for (int i = 0; i < likelihood.length; i++) likelihood[i] = Math.pow(10, (i - CERTAIN_SCORE) / 10.0);
		int nouns = 0;
		for (Vocabulary vocabulary : languages) nouns = Math.max(nouns, rules.numberIfAny("languages." + vocabulary.language + ".capital_nouns"));
		capitalNouns = nouns;
		step = rules.number("ranking.fallback_cost");
		detected = rules.number("detection.words");
		maxForeign = rules.number("detection.max_cost");
		unknown = rules.number("detection.unknown");
		offered = rules.number("suggestion.count");
		minLengthMistake = rules.number("suggestion.min_length_mistake");
		gain = rules.number("learning.gain");
		newWordScore = rules.number("learning.new_word_score");
		pairScore = rules.number("learning.pair_score");
		costNeighbour = rules.number("correction.cost_neighbour");
		costDoubled = rules.number("correction.cost_doubled");
		costSwapped = rules.number("correction.cost_swapped");
		costMissing = rules.number("correction.cost_missing");
		costOther = rules.number("correction.cost_other");
		costUnfinished = rules.number("correction.cost_unfinished");
		costApostrophe = rules.number("correction.cost_apostrophe");
		costTouchSquare = rules.number("correction.cost_touch_square");
		minPartLength = rules.number("correction.min_part_length");
		minWordLength = rules.number("correction.min_word_length");
		minLengthAccent = rules.number("correction.min_length_accent");
		foreignAccent = rules.number("correction.accent_foreign");
		seldomBare = rules.number("correction.accent_seldom");
		minScore = rules.number("correction.min_score");
	}

	/** The layout or its shape changed. */
	public void setNeighbours(KeyNeighbours changed) {
		neighbours = changed;
	}

	// ======= Ranking =======

	/** What one language says of the words before, which are the same for every letter of a word. */
	private final class Before {
		final Vocabulary.Followers pair;
		final Vocabulary.Followers triple;
		/** What a word loses when the text is in another language. */
		final int foreign;
		private Named named;

		Before(Vocabulary vocabulary, Context context) {
			pair = vocabulary.after(context.second);
			triple = vocabulary.after(context.first, context.second);
			foreign = languages.size() < 2 ? 0 : behind(vocabulary, context);
		}

		synchronized Named named(Vocabulary vocabulary) {
			if (named == null) named = new Named(vocabulary, pair, triple);
			return named;
		}
	}

	/** The answers of every language about the words before one context, kept for the next letters of the word. */
	private final class Kept {
		final Context context;
		final Before[] languages;

		Kept(Context context) {
			this.context = context;
			languages = new Before[WordEngine.this.languages.size()];
			for (int i = 0; i < languages.length; i++) languages[i] = new Before(WordEngine.this.languages.get(i), context);
		}

		boolean answers(Context asked) {
			return context.first.equals(asked.first) && context.second.equals(asked.second)
				&& context.earlier.equals(asked.earlier);
		}
	}

	private volatile Kept typing;
	/** The same for a word alone, which lacksAccents() asks about between two letters of the text. */
	private volatile Kept alone;

	private Before before(Vocabulary vocabulary, Context context) {
		boolean isAlone = context.second.equals(Context.BREAK) && context.earlier.isEmpty();
		Kept kept = isAlone ? alone : typing;
		if (kept == null || !kept.answers(context)) {
			kept = new Kept(context);
			if (isAlone) alone = kept;
			else typing = kept;
		}
		return kept.languages[languages.indexOf(vocabulary)];
	}

	/** The words before, in one language, with what the user's own typing adds. */
	private final class Place {
		final Vocabulary vocabulary;
		final Before before;
		final Vocabulary.Followers pair;
		final Vocabulary.Followers triple;
		final Map<String, Integer> learnedAfter;
		/** What a word loses for not being named by the longer contexts. */
		final int lost;
		final int foreign;

		Place(Vocabulary vocabulary, Context context, Map<String, Integer> learnedAfter) {
			this(vocabulary, before(vocabulary, context), learnedAfter);
		}

		Place(Vocabulary vocabulary, Before before, Map<String, Integer> learnedAfter) {
			this.vocabulary = vocabulary;
			this.before = before;
			this.learnedAfter = learnedAfter;
			pair = before.pair;
			triple = before.triple;
			lost = triple == null ? 0 : step;
			foreign = before.foreign;
		}

		int withoutContext(int alone) {
			return alone - step - lost - foreign;
		}

		int score(int place) {
			int best = withoutContext(vocabulary.alone(place));
			if (triple != null) best = Math.max(best, triple.scoreOf(place) - foreign);
			if (pair != null) best = Math.max(best, pair.scoreOf(place) - lost - foreign);
			String word = vocabulary.word(place);
			int extra = user.extraOf(word);
			return withPair(learnedAfter.get(word), extra < 0 ? best : best + gain + extra);
		}
	}

	/** How much less the last words look like this language than like the likeliest one. */
	private int behind(Vocabulary vocabulary, Context context) {
		int best = NEVER;
		int own = 0;
		for (Vocabulary other : languages) {
			int total = 0;
			List<String> words = context.earlier;
			for (String word : words.subList(Math.max(0, words.size() - detected), words.size())) {
				int place = other.placeOf(word);
				total += place >= 0 ? Math.max(unknown, other.alone(place)) : unknown;
			}
			best = Math.max(best, total);
			if (other == vocabulary) own = total;
		}
		return Math.min(maxForeign, best - own);
	}

	/** A pair the user types often is likely, whatever the word data say. */
	private int withPair(Integer paired, int score) {
		return paired == null ? score : Math.max(score, pairScore + paired);
	}

	// ======= Suggestions =======

	private static final class Offers {
		final Map<String, Suggestion> best = new HashMap<String, Suggestion>();

		void add(String word, String shown, int score) {
			Suggestion known = best.get(word);
			if (known == null || known.score < score) best.put(word, new Suggestion(shown, score));
		}

		List<Map.Entry<String, Suggestion>> ranked() {
			List<Map.Entry<String, Suggestion>> out = new ArrayList<Map.Entry<String, Suggestion>>(best.entrySet());
			Collections.sort(out, new Comparator<Map.Entry<String, Suggestion>>() {
				@Override
				public int compare(Map.Entry<String, Suggestion> a, Map.Entry<String, Suggestion> b) {
					int byScore = b.getValue().score - a.getValue().score;
					return byScore != 0 ? byScore : a.getKey().compareTo(b.getKey());
				}
			});
			return out;
		}
	}

	/** The words to offer, as many as a bar shows. */
	public List<Suggestion> suggest(Context context, Rules.Strength strength) {
		return suggest(context, strength, offered);
	}

	/**
	 * The words to offer, best first: the next word after a space, else the
	 * endings of the typed letters, a mistake among them forgiven.
	 * @param count The most words wanted, for instance for an opened list.
	 */
	public List<Suggestion> suggest(Context context, Rules.Strength strength, int count) {
		if (count < 1) throw new IllegalArgumentException("suggestions wanted: " + count);
		List<Suggestion> chosen = new ArrayList<Suggestion>();
		String typed = letters.toLower(context.typed);
		Letters.Shape shape = letters.shape(context.typed);
		if (typed == null || shape == Letters.Shape.MIXED) return chosen;
		Offers offers = new Offers();
		Map<String, Integer> learnedAfter = user.after(context.second);
		List<Place> places = new ArrayList<Place>();
		for (Vocabulary vocabulary : languages) {
			Place place = new Place(vocabulary, context, learnedAfter);
			places.add(place);
			if (typed.isEmpty()) offerNext(place, offers);
			else offerEndings(place, typed, count, offers);
		}
		offerLearned(places, learnedAfter, typed, offers);
		offers.best.remove(typed);
		if (typed.isEmpty() && context.startsSentence()) shape = Letters.Shape.TITLE;
		int least = rules.number("suggestion.min_score", strength);
		for (Map.Entry<String, Suggestion> entry : offers.ranked()) {
			Suggestion offer = entry.getValue();
			if (chosen.size() == count || offer.score < least) break;
			chosen.add(new Suggestion(letters.write(offer.text, shape), offer.score));
		}
		return chosen;
	}

	private void offer(Place place, int word, int cost, Offers offers) {
		Vocabulary vocabulary = place.vocabulary;
		offers.add(vocabulary.word(word), vocabulary.shown(word), place.score(word) - cost);
	}

	/** Offers each word found, at its least cost. */
	private void offerAll(Place place, Costs found, Offers offers) {
		for (int slot = 0; slot < found.slots(); slot++) {
			if (found.placeAt(slot) >= 0) offer(place, found.placeAt(slot), found.costAt(slot), offers);
		}
	}

	private void offerNext(Place place, Offers offers) {
		if (place.triple != null) for (int word : place.triple.words) offer(place, word, 0, offers);
		if (place.pair != null) for (int word : place.pair.words) offer(place, word, 0, offers);
		int top = Math.min(TOP_WORDS, place.vocabulary.predictedCount());
		for (int word = 0; word < top; word++) offer(place, word, 0, offers);
	}

	/** The words the context names, with their folded spelling, and their order by it. */
	private final class Named {
		final int[] words;
		private final byte[][] folds;
		private final int[] order;

		Named(Vocabulary vocabulary, Vocabulary.Followers pair, Vocabulary.Followers triple) {
			int pairs = pair == null ? 0 : pair.words.length;
			int triples = triple == null ? 0 : triple.words.length;
			words = new int[pairs + triples];
			folds = new byte[words.length][];
			Integer[] sorted = new Integer[words.length];
			for (int i = 0; i < words.length; i++) {
				words[i] = i < pairs ? pair.words[i] : triple.words[i - pairs];
				folds[i] = Vocabulary.bytes(letters.fold(vocabulary.word(words[i])));
				sorted[i] = i;
			}
			Arrays.sort(sorted, new Comparator<Integer>() {
				@Override
				public int compare(Integer a, Integer b) {
					return Named.this.compare(folds[a], folds[b], folds[b].length);
				}
			});
			order = new int[sorted.length];
			for (int i = 0; i < order.length; i++) order[i] = sorted[i];
		}

		/** The order of a text and of the first letters of another. */
		private int compare(byte[] text, byte[] other, int length) {
			int shared = Math.min(text.length, length);
			for (int i = 0; i < shared; i++) if (text[i] != other[i]) return text[i] - other[i];
			return text.length - length;
		}

		boolean starts(int i, byte[] prefix) {
			return startsWith(folds[i], prefix, prefix.length);
		}

		private boolean startsWith(byte[] text, byte[] prefix, int length) {
			if (text.length < length) return false;
			for (int i = 0; i < length; i++) if (text[i] != prefix[i]) return false;
			return true;
		}

		/** Keeps the cost of every word that starts with these letters. */
		void keep(byte[] prefix, int length, int cost, Costs found) {
			int low = 0;
			int high = order.length;
			while (low < high) {
				int middle = (low + high) >>> 1;
				if (compare(folds[order[middle]], prefix, length) < 0) low = middle + 1;
				else high = middle;
			}
			for (; low < order.length && startsWith(folds[order[low]], prefix, length); low++) found.keep(words[order[low]], cost);
		}
	}

	private void offerEndings(Place place, String typed, int count, Offers offers) {
		String plain = letters.fold(typed);
		if (plain.isEmpty()) return;
		Vocabulary vocabulary = place.vocabulary;
		Named named = place.before.named(vocabulary);
		boolean asksAccents = letters.hasAccent(typed);
		byte[] plainBytes = Vocabulary.bytes(plain);
		Costs starting = new Costs();
		for (int i = 0; i < named.words.length; i++) {
			int word = named.words[i];
			if (named.starts(i, plainBytes) && (!asksAccents || keepsAccents(typed, vocabulary.word(word)))) starting.keep(word, 0);
		}
		// One more than wanted: the typed word itself is not offered.
		int[] best = new int[count + 1];
		int found = 0;
		int first = vocabulary.firstFold(plainBytes);
		int end = vocabulary.endOfFolds(first, plainBytes, plainBytes.length);
		for (int i = first; i < end; i++) {
			if (found == best.length) {
				i = vocabulary.nextReaching(i, vocabulary.alone(best[found - 1]));
				if (i >= end) break;
			}
			int alone = vocabulary.aloneAtFold(i);
			int word = vocabulary.placeAtFold(i);
			if (found == best.length && !comesBefore(vocabulary, alone, word, best[found - 1])) continue;
			if (asksAccents && !keepsAccents(typed, vocabulary.word(word))) continue;
			if (found < best.length) found++;
			int at = found - 1;
			for (; at > 0 && comesBefore(vocabulary, alone, word, best[at - 1]); at--) best[at] = best[at - 1];
			best[at] = word;
		}
		for (int i = 0; i < found; i++) starting.keep(best[i], 0);
		if (typed.length() >= minLengthMistake) keepMistaken(vocabulary, named, plain, starting);
		offerAll(place, starting, offers);
	}

	private static boolean comesBefore(Vocabulary vocabulary, int alone, int word, int other) {
		int against = vocabulary.alone(other);
		return alone > against || (alone == against && vocabulary.compareWords(word, other) < 0);
	}

	/** For each spelling a mistake away, the one word most likely to start so. */
	private void keepMistaken(final Vocabulary vocabulary, final Named named, final String plain, final Costs found) {
		final byte[] prefix = new byte[plain.length() + 1];
		collectEdits(plain, BASE_LETTERS, null, new Edit() {
			@Override
			public void found(char[] word, int length, int cost) {
				if (length == 0 || isPlain(word, length)) return;
				for (int i = 0; i < length; i++) prefix[i] = (byte) word[i];
				int best = likeliest(vocabulary, prefix, length);
				if (best >= 0) found.keep(best, cost);
				named.keep(prefix, length, cost, found);
			}

			private boolean isPlain(char[] word, int length) {
				if (length != plain.length()) return false;
				for (int i = 0; i < length; i++) if (word[i] != plain.charAt(i)) return false;
				return true;
			}
		});
	}

	/** The first of the most frequent words that start with these letters, or -1. */
	private static int likeliest(Vocabulary vocabulary, byte[] prefix, int length) {
		int first = vocabulary.firstFold(prefix, length);
		if (!vocabulary.foldStarts(first, prefix, length)) return -1;
		int end = vocabulary.endOfFolds(first, prefix, length);
		int best = first;
		for (int i = vocabulary.nextReaching(first + 1, vocabulary.aloneAtFold(best) + 1); i < end;
			i = vocabulary.nextReaching(i + 1, vocabulary.aloneAtFold(best) + 1)) {
			if (vocabulary.aloneAtFold(i) > vocabulary.aloneAtFold(best)) best = i;
		}
		return vocabulary.placeAtFold(best);
	}

	/** An accent typed on purpose is kept; one left out is forgiven. */
	private boolean keepsAccents(String typed, String word) {
		for (int i = 0; i < typed.length() && i < word.length(); i++) {
			char asked = typed.charAt(i);
			char given = word.charAt(i);
			if (asked == given) continue;
			if (letters.isAccented(asked)) return false;
			if (!letters.sameBase(asked, given)) return true;
		}
		return true;
	}

	private void offerLearned(List<Place> places, Map<String, Integer> learnedAfter, String typed, Offers offers) {
		Map<String, Integer> found = new HashMap<String, Integer>(learnedAfter);
		String plain = letters.fold(typed);
		if (!typed.isEmpty()) {
			found = user.startingWith(plain);
			for (Map.Entry<String, Integer> after : learnedAfter.entrySet()) {
				if (letters.fold(after.getKey()).startsWith(plain)) found.put(after.getKey(), after.getValue());
			}
		}
		for (String word : found.keySet()) {
			boolean listed = false;
			for (Place place : places) {
				int known = place.vocabulary.placeOf(word);
				if (known < 0) continue;
				listed = true;
				offer(place, known, 0, offers);
			}
			int extra = user.extraOf(word);
			if (!listed && extra >= 0) offers.add(word, word, withPair(learnedAfter.get(word), newWordScore + extra));
		}
	}

	// ======= Next letter =======

	/**
	 * How likely each letter is to come next, for key areas that follow it: the
	 * shares add up to one. Empty when the typed letters start no word.
	 */
	public Map<Character, Float> nextLetters(Context context) {
		Map<Character, Float> shares = new HashMap<Character, Float>();
		String typed = letters.toLower(context.typed);
		if (typed == null) return shares;
		String plain = letters.fold(typed);
		String all = letters.all();
		byte[] plainBytes = Vocabulary.bytes(plain);
		boolean asksAccents = letters.hasAccent(typed);
		double[] byLetter = new double[all.length()];
		Map<String, Integer> learnedAfter = user.after(context.second);
		for (Vocabulary vocabulary : languages) {
			Place place = new Place(vocabulary, context, learnedAfter);
			double[] anywhere = lettersAfter(vocabulary, typed, plainBytes, asksAccents);
			double lost = likelihoodOf(CERTAIN_SCORE + place.withoutContext(0));
			for (int i = 0; i < byLetter.length; i++) byLetter[i] += anywhere[i] * lost;
			Named named = place.before.named(vocabulary);
			for (int i = 0; i < named.words.length; i++) {
				if (!named.starts(i, plainBytes)) continue;
				addNext(byLetter, vocabulary, named.words[i], typed, asksAccents, place.score(named.words[i]));
			}
		}
		double total = 0;
		for (double share : byLetter) total += share;
		for (int i = 0; i < byLetter.length; i++) {
			if (byLetter[i] > 0) shares.put(all.charAt(i), (float) (byLetter[i] / total));
		}
		return shares;
	}

	/** The letters that follow a start, whatever stands before; kept for the short starts, which thousands of words share. */
	private double[] lettersAfter(Vocabulary vocabulary, String typed, byte[] plain, boolean asksAccents) {
		boolean kept = typed.length() <= KEPT_START;
		String key = vocabulary.language + typed;
		double[] known = kept ? afterStart.get(key) : null;
		if (known != null) return known;
		double[] byLetter = new double[letters.all().length()];
		int first = vocabulary.firstFold(plain);
		int end = vocabulary.endOfFolds(first, plain, plain.length);
		for (int i = first; i < end; i++) {
			addNext(byLetter, vocabulary, vocabulary.placeAtFold(i), typed, asksAccents, vocabulary.aloneAtFold(i));
		}
		if (kept) afterStart.put(key, byLetter);
		return byLetter;
	}

	private void addNext(double[] byLetter, Vocabulary vocabulary, int word, String typed, boolean asksAccents, int score) {
		char next = vocabulary.letter(word, typed.length());
		if (next == 0 || (asksAccents && !keepsAccents(typed, vocabulary.word(word)))) return;
		int letter = letters.indexOf(next);
		if (letter >= 0) byLetter[letter] += likelihoodOf(score);
	}

	private double likelihoodOf(int score) {
		return likelihood[Math.max(0, Math.min(CERTAIN_SCORE, score))];
	}

	// ======= Correction =======

	private interface Edit {
		/** The spelling is the first letters of an array that the next one overwrites. */
		void found(char[] word, int length, int cost);
	}

	/** What typing one letter for another costs, from where the finger fell when it is known. */
	private int costOf(KeyNeighbours near, char typed, char meant, float[] touches, int index) {
		if (letters.sameBase(typed, meant)) return costNeighbour;
		if (touches != null) {
			float toMeant = near.squareFrom(meant, touches[2 * index], touches[2 * index + 1]);
			float toTyped = near.squareFrom(typed, touches[2 * index], touches[2 * index + 1]);
			if (toMeant >= 0 && toTyped >= 0) {
				return Math.max(0, Math.min(costOther, Math.round((toMeant - toTyped) * costTouchSquare)));
			}
		}
		return near.touching(typed, meant) ? costNeighbour : costOther;
	}

	/** Every spelling one mistake away, with what the mistake costs. */
	private void collectEdits(String word, String alphabet, float[] touches, Edit edit) {
		KeyNeighbours near = neighbours;
		int n = word.length();
		char[] typed = word.toCharArray();
		char[] tried = new char[n + 1];
		for (int i = 0; i < n; i++) {
			char c = typed[i];
			char before = i > 0 ? typed[i - 1] : 0;
			char after = i + 1 < n ? typed[i + 1] : 0;
			boolean slipped = near.touching(c, before) || near.touching(c, after);
			System.arraycopy(typed, 0, tried, 0, i);
			System.arraycopy(typed, i + 1, tried, i, n - i - 1);
			edit.found(tried, n - 1, c == before || c == after ? costDoubled : slipped ? costNeighbour : costOther);
			System.arraycopy(typed, 0, tried, 0, n);
			if (after != 0 && c != after) {
				tried[i] = after;
				tried[i + 1] = c;
				edit.found(tried, n, costSwapped);
				tried[i + 1] = after;
			}
			for (int k = 0; k < alphabet.length(); k++) {
				char letter = alphabet.charAt(k);
				if (letter == c) continue;
				tried[i] = letter;
				edit.found(tried, n, costOf(near, c, letter, touches, i));
			}
		}
		for (int i = 0; i <= n; i++) {
			char before = i > 0 ? typed[i - 1] : 0;
			char after = i < n ? typed[i] : 0;
			System.arraycopy(typed, 0, tried, 0, i);
			System.arraycopy(typed, i, tried, i + 1, n - i);
			for (int k = 0; k < alphabet.length(); k++) {
				char letter = alphabet.charAt(k);
				tried[i] = letter;
				edit.found(tried, n + 1, letter == before || letter == after ? costDoubled : costMissing);
			}
		}
	}

	/** Whether a word is right as it is typed: « Etat » may be a name, « etat » is « état ». */
	private boolean isRight(String word, Letters.Shape shape) {
		if (!knows(word)) return false;
		if (shape != Letters.Shape.LOWER || user.knows(word) || names.contains(word)) return true;
		boolean hidesAccent = false;
		for (Vocabulary vocabulary : guards) {
			if (vocabulary.knows(word) && !vocabulary.isOnlyName(word)) return true;
			hidesAccent |= vocabulary.accented(word) != null;
		}
		return !hidesAccent;
	}

	/** Whether a lower-case word exists for this user. */
	public boolean knows(String word) {
		if (user.knows(word) || names.contains(word)) return true;
		// The word lists write « coeur »: « cœur » is the same word, better written.
		String apart = word.replace("œ", "oe").replace("æ", "ae");
		for (Vocabulary vocabulary : guards) if (vocabulary.knows(word) || vocabulary.knows(apart)) return true;
		return false;
	}

	/** The best and second-best answers, to refuse a guess between two. */
	private static class Contest {
		String word;
		String shown;
		Kind kind;
		int score = NEVER;
		int second = NEVER;

		void add(String candidate, String display, Kind reason, int value) {
			if (candidate.equals(word)) {
				if (value <= score) return;
				// Two languages may write it otherwise (« Cloud », « cloud »): the likelier one says how.
				shown = display;
				kind = reason;
				score = value;
			} else if (value > score || (value == score && candidate.compareTo(word) < 0)) {
				second = score;
				word = candidate;
				shown = display;
				kind = reason;
				score = value;
			} else second = Math.max(second, value);
		}
	}

	/** Every answer of a contest, not its winner alone. */
	private static final class Listing extends Contest {
		final Offers offers = new Offers();

		@Override
		void add(String candidate, String display, Kind reason, int value) {
			if (reason != null) offers.add(candidate, display, value);
		}
	}

	/**
	 * What a word already written could have been, best first: its other accents, then the words a mistake away.
	 * Unlike a correction, it answers for a right word too: the user asked.
	 */
	public List<String> alternatives(Context context, int count) {
		if (count < 1) throw new IllegalArgumentException("alternatives wanted: " + count);
		List<String> chosen = new ArrayList<String>();
		String typed = letters.toLower(context.typed);
		Letters.Shape shape = letters.shape(context.typed);
		if (typed == null || typed.isEmpty() || shape == Letters.Shape.MIXED) return chosen;
		String plain = letters.fold(typed);
		Map<String, Integer> learnedAfter = user.after(context.second);
		Listing accents = new Listing();
		Listing mistakes = new Listing();
		for (Vocabulary vocabulary : languages) {
			Place place = new Place(vocabulary, context, learnedAfter);
			compareSameLetters(place, plain, accents);
			compareAccents(place, typed, plain, accents);
			if (typed.length() < minWordLength) continue;
			compareEdits(place, typed, shape != Letters.Shape.LOWER, null, mistakes);
			if (!isRight(typed, shape)) compareSplits(place, context, typed, true, mistakes);
		}
		for (Listing listing : new Listing[] { accents, mistakes }) {
			for (Map.Entry<String, Suggestion> entry : listing.offers.ranked()) {
				Suggestion offer = entry.getValue();
				String text = letters.write(offer.text, shape);
				if (chosen.size() == count || (listing == mistakes && offer.score < minScore)) break;
				if (!text.equals(context.typed) && !chosen.contains(text)) chosen.add(text);
			}
		}
		return chosen;
	}

	/**
	 * What a finished word should have been, or null to leave it alone.
	 *
	 * @param touches Where the finger fell for each typed letter, x then y, in
	 *     the unit of the keys; null when it is not known (a physical keyboard).
	 */
	public Correction correct(Context context, Rules.Strength strength, float[] touches) {
		String typed = letters.toLower(context.typed);
		Letters.Shape shape = letters.shape(context.typed);
		if (typed == null || typed.length() < minLengthAccent) return null;
		if (touches != null && touches.length != 2 * typed.length()) {
			throw new IllegalArgumentException(touches.length / 2 + " touches for " + typed.length() + " letters");
		}
		// A capital inside a sentence is a name, but in a language that writes every noun with one.
		boolean inside = shape == Letters.Shape.TITLE && !context.startsSentence();
		if (shape == Letters.Shape.MIXED || (inside && capitalNouns == 0)) return null;
		if (typed.indexOf(Letters.APOSTROPHE) >= 0) return null;
		Map<String, Integer> learnedAfter = user.after(context.second);
		String accented = withAccents(context, typed, learnedAfter, rules.number("correction.accent_margin", strength));
		if (accented != null && isCapital(accented, inside)) return new Correction(letters.write(accented, shape), Kind.ACCENT);
		if (typed.length() < minWordLength || isRight(typed, shape)) return null;
		if (inside && (typed.length() < capitalNouns || isPossessive(typed))) return null;

		Contest contest = new Contest();
		String plain = letters.fold(typed);
		// Short capitals are initials more often than a mistake.
		if (shape == Letters.Shape.UPPER) return null;

		for (Vocabulary vocabulary : languages) {
			Place place = new Place(vocabulary, context, learnedAfter);
			compareSameLetters(place, plain, contest);
			compareEdits(place, typed, shape != Letters.Shape.LOWER, touches, contest);
			compareSplits(place, context, typed, false, contest);
			compareUnfinished(place, typed, contest);
		}
		if (contest.score < minScore) {
			contest = new Contest();
			for (Vocabulary vocabulary : languages) {
				Place place = new Place(vocabulary, context, learnedAfter);
				compareSplits(place, context, typed, true, contest);
				compareUnfinished(place, typed, contest);
			}
		}
		if (contest.kind == null || contest.score < minScore) return null;
		boolean close = contest.second != NEVER
			&& contest.score - contest.second < rules.number("correction.margin", strength);
		if (close || !isCapital(contest.shown, inside)) return null;
		return new Correction(letters.write(contest.shown, shape), contest.kind);
	}

	/** Whether a word is a known one with the « s » of « Berlins ». */
	private boolean isPossessive(String lower) {
		int end = lower.length() - 1;
		return lower.charAt(end) == 's' && isRight(lower.substring(0, end), Letters.Shape.TITLE);
	}

	/** Whether an answer has a capital of its own, which one inside a sentence needs: a name is no noun mistyped. */
	private boolean isCapital(String shown, boolean needed) {
		return !needed || letters.shape(shown) == Letters.Shape.TITLE;
	}

	/**
	 * The word typed without its accents, as it is shown, or null. What the user took back is left as typed,
	 * and so is a word that is right without them: in its own language unless the accented one is much
	 * likelier here, in another one unless it is as likely.
	 */
	private String withAccents(Context context, String typed, Map<String, Integer> learnedAfter, int margin) {
		if (names.contains(typed) || user.isKept(typed)) return null;
		String plain = letters.fold(typed);
		Contest contest = new Contest();
		for (Vocabulary vocabulary : languages) compareAccents(new Place(vocabulary, context, learnedAfter), typed, plain, contest);
		if (contest.word == null) return null;
		int common = NEVER;
		for (Vocabulary vocabulary : languages) common = Math.max(common, aloneOf(vocabulary, contest.word));
		for (Vocabulary vocabulary : guards) {
			if (!vocabulary.knows(typed)) continue;
			if (!languages.contains(vocabulary)) {
				if (common < aloneOf(vocabulary, typed) - foreignAccent) return null;
				continue;
			}
			int itself = vocabulary.placeOf(typed);
			// A rare word with no known frequency (« anticipe ») cannot be weighed: it is left alone.
			if (itself < 0) return null;
			int own = new Place(vocabulary, context, learnedAfter).score(itself);
			// « voila » is written now and then; « voilà » is what is meant nearly every time.
			boolean seldom = typed.equals(plain) && common - vocabulary.alone(itself) >= seldomBare;
			if (contest.score - own < (!vocabulary.knows(contest.word) ? 0 : seldom ? margin / 2 : margin)) return null;
		}
		return contest.shown;
	}

	private static int aloneOf(Vocabulary vocabulary, String word) {
		int place = vocabulary.placeOf(word);
		return place < 0 ? 0 : vocabulary.alone(place);
	}

	/** The words that differ from the typed one by the accents left out. */
	private void compareAccents(Place place, String typed, String plain, Contest contest) {
		Vocabulary vocabulary = place.vocabulary;
		byte[] plainBytes = Vocabulary.bytes(plain);
		for (int i = vocabulary.firstFold(plainBytes); vocabulary.foldIs(i, plainBytes); i++) {
			int word = vocabulary.placeAtFold(i);
			String accented = vocabulary.word(word);
			boolean isAccent = accented.length() == typed.length() && !accented.equals(typed) && keepsAccents(typed, accented);
			if (isAccent) contest.add(accented, vocabulary.shown(word), Kind.ACCENT, place.score(word));
		}
		String listed = vocabulary.accented(plain);
		if (listed == null || listed.equals(typed) || vocabulary.placeOf(listed) >= 0 || !keepsAccents(typed, listed)) return;
		contest.add(listed, listed, Kind.ACCENT, 0);
	}

	/** Whether a spelling is a word without its accents, and no word by itself in a language the user writes. */
	public boolean lacksAccents(String lower) {
		return withAccents(new Context("", Context.BREAK, ""), lower, new HashMap<String, Integer>(), CERTAIN_SCORE) != null;
	}

	/** The words that differ by accents or an apostrophe alone. */
	private void compareSameLetters(Place place, String plain, Contest contest) {
		Vocabulary vocabulary = place.vocabulary;
		byte[] plainBytes = Vocabulary.bytes(plain);
		for (int i = vocabulary.firstFold(plainBytes); vocabulary.foldIs(i, plainBytes); i++) {
			int word = vocabulary.placeAtFold(i);
			contest.add(vocabulary.word(word), vocabulary.shown(word), Kind.ACCENT, place.score(word));
		}
	}

	/** The user may have stopped before the end of a longer word: that answer competes, and changes nothing. */
	private void compareUnfinished(Place place, String typed, Contest contest) {
		Vocabulary vocabulary = place.vocabulary;
		byte[] start = Vocabulary.bytes(letters.fold(typed));
		int at = vocabulary.firstFold(start);
		int end = vocabulary.endOfFolds(at, start, start.length);
		while (vocabulary.foldIs(at, start)) at++;
		int best = -1;
		for (; at < end; at = vocabulary.nextReaching(at + 1, vocabulary.alone(best) + 1)) {
			if (best < 0 || vocabulary.aloneAtFold(at) > vocabulary.alone(best)) best = vocabulary.placeAtFold(at);
		}
		if (best >= 0) contest.add(typed, typed, null, place.score(best) - costUnfinished);
	}

	private void compareEdits(Place place, String typed, boolean capital, float[] touches, Contest contest) {
		final Vocabulary vocabulary = place.vocabulary;
		final Costs costs = new Costs();
		collectEdits(typed, vocabulary.alphabet(), touches, new Edit() {
			@Override
			public void found(char[] word, int length, int cost) {
				int known = vocabulary.placeOf(word, length);
				if (known >= 0) costs.keep(known, cost);
			}
		});
		for (int slot = 0; slot < costs.slots(); slot++) {
			int word = costs.placeAt(slot);
			if (word < 0) continue;
			// A name is written with its capital: a word without one is no mistake for it.
			if (!capital && vocabulary.isOnlyName(vocabulary.word(word))) continue;
			contest.add(vocabulary.word(word), vocabulary.shown(word), Kind.EDIT, place.score(word) - costs.costAt(slot));
		}
	}

	/**
	 * Two words typed without their space, or with a key beside the space bar.
	 * @param glued Whether nothing else explains the letters, which makes two words of them likelier.
	 */
	private void compareSplits(Place place, Context context, String typed, boolean glued, Contest contest) {
		KeyNeighbours near = neighbours;
		for (int cut = 1; cut < typed.length(); cut++) {
			String head = typed.substring(0, cut);
			split(place, context, head + Letters.APOSTROPHE, typed.substring(cut), "", glued, contest);
			// « qu » never stands alone: « quil » is « qu’il ».
			if (cut < minPartLength || place.vocabulary.placeOf(head + Letters.APOSTROPHE) >= 0) continue;
			if (typed.length() - cut >= minPartLength) split(place, context, head, typed.substring(cut), " ", glued, contest);
			if (typed.length() - cut - 1 >= minPartLength && near.besideSpace(typed.charAt(cut))) {
				split(place, context, head, typed.substring(cut + 1), " ", glued, contest);
			}
		}
	}

	private void split(Place place, Context context, String head, String tail, String between, boolean glued,
			Contest contest) {
		Vocabulary vocabulary = place.vocabulary;
		int first = vocabulary.placeOf(head);
		int second = vocabulary.placeOf(tail);
		if (first < 0 || second < 0) return;
		boolean spaced = !between.isEmpty();
		String group = glued ? "languages." + vocabulary.language + ".glued" : "correction";
		if (spaced && Math.min(vocabulary.alone(first), vocabulary.alone(second)) < rules.number(group + ".min_part_score")) return;
		int after = new Place(vocabulary, new Before(vocabulary, new Context(context.second, head, "")), user.after(head)).score(second);
		// Both scores are per billion: together they count that twice.
		int score = place.score(first) + after - CERTAIN_SCORE - (spaced ? rules.number(group + ".cost_space") : costApostrophe);
		contest.add(head + between + tail, vocabulary.shown(first) + between + vocabulary.shown(second), Kind.SPLIT, score);
	}
}
