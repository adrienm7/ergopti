// packages/features/dictionary/src/android/engine/WordEngine.java
package ergopti.dictionary;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collection;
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
	public enum Kind { ACCENT, EDIT, SPLIT, JOIN, GRAMMAR }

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
		/** Whether a rule leaves no other word: « il faut que tu fasses ». */
		final boolean isSure;
		/** Whether a verb after its pronoun tells more than a slip that wrote another word: « il ai » is « il a », not « ait ». */
		final boolean isFirm;

		Correction(String text, Kind kind) {
			this(text, kind, false, false);
		}

		Correction(String text, Kind kind, boolean isSure, boolean isFirm) {
			this.text = text;
			this.kind = kind;
			this.isSure = isSure;
			this.isFirm = isFirm;
		}
	}

	private static final int CERTAIN_SCORE = 90;
	private static final int TOP_WORDS = 30;
	private static final String BASE_LETTERS = "abcdefghijklmnopqrstuvwxyz";
	/** The longest start whose next letters are kept once counted. */
	private static final int KEPT_START = 2;
	/** How far from a letter a touch may fall for it, squared, in key widths. */
	private static final float STRAY_REACH = 1;
	private static final int NEVER = Integer.MIN_VALUE;
	private static final float PERCENT = 100;
	/** Which of the words around stands after the one judged. */
	private static final int AFTER = Vocabulary.POSITIONS - 1;

	private final Letters letters;
	private final Rules rules;
	private final List<Vocabulary> languages;
	private final List<Vocabulary> guards;
	private final UserWords user;
	/** Names left out of the word data because its authors overuse them: known, never offered. */
	private final Set<String> names = new HashSet<String>();
	/** For each language, how another country writes some letters inside a word, and how the dictionary does. */
	private final Map<Vocabulary, String[][]> spellings = new HashMap<Vocabulary, String[][]>();
	/** For each language, two ways to write one sound, without accents: « o », « au ». */
	private final Map<Vocabulary, String[][]> sounds = new HashMap<Vocabulary, String[][]>();
	/** The likelihood each score stands for. */
	private final double[] likelihood = new double[CERTAIN_SCORE + 1];
	private final Map<String, double[]> afterStart = new ConcurrentHashMap<String, double[]>();
	private volatile KeyNeighbours neighbours;
	/** Words that are neither offered nor written by a correction, unless the user wants them like any other. */
	private volatile Set<String> coarse = Collections.emptySet();
	/** What stands before an apostrophe as a word of its own, in every language. */
	private final String[] elisions;
	private final String[] shortened;

	private final int step;
	/** How much each witness counts when a word is corrected, between two forms of one word, and for the ends offered. */
	private final Shares sentence;
	private final Shares form;
	private final Shares ending;
	private final int compared;
	private final int detected;
	private final int maxForeign;
	private final int unknown;
	private final int offered;
	private final int minLengthMistake;
	private final int gain;
	private final int newWordScore;
	private final int pairScore;
	private final int costNeighbour;
	private final int costBrushed;
	private final int costDoubled;
	private final int costSwapped;
	private final int costSpaceHit;
	private final int gainStray;
	private final int costMissing;
	private final int costOther;
	private final int costUnfinished;
	private final int costName;
	private final int costSound;
	private final int costApostrophe;
	private final int costTouchSquare;
	private final int minPartLength;
	private final Homophones homophones;
	private final Conjugations conjugations;
	/** For each language, the words that written alone are always another one: « u » is « you ». */
	private final Map<String, Map<String, String>> shorthands = new HashMap<String, Map<String, String>>();
	/** Whether the words are made to agree with each other: on unless the user turns it off. */
	private volatile boolean grammar = true;
	private final int minWordLength;
	private final int minLengthJoined;
	private final int homophoneAhead;
	private final int maxBeyond;
	/** What two mistakes cost besides each of them, and from how many letters they are looked for. */
	private final int costAdded;
	private final int costSecond;
	private final int costSecondBefore;
	private final int minLengthTwo;
	private final int minLengthAccent;
	private final int foreignAccent;
	private final int seldomBare;
	private final int usual;
	private final int minScore;
	private final int minScoreFar;
	private final int minScoreFarBefore;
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
		List<String> heads = new ArrayList<String>();
		List<String> cut = new ArrayList<String>();
		for (Vocabulary vocabulary : languages) {
			heads.addAll(Arrays.asList(rules.elisions(vocabulary.language)));
			cut.addAll(Arrays.asList(rules.shortened(vocabulary.language)));
		}
		elisions = heads.toArray(new String[0]);
		shortened = cut.toArray(new String[0]);
		for (Vocabulary vocabulary : guards) {
			spellings.put(vocabulary, pairs(rules, "languages." + vocabulary.language + ".spellings"));
			sounds.put(vocabulary, pairs(rules, "languages." + vocabulary.language + ".sounds"));
			names.addAll(Arrays.asList(rules.list("languages." + vocabulary.language + ".stock_names")));
			names.addAll(Arrays.asList(rules.texts("languages." + vocabulary.language + ".abbreviations")));
		}
		names.addAll(Arrays.asList(rules.list("correction.abbreviations")));
		Subjects subjects = new Subjects(rules, languages, letters);
		homophones = new Homophones(rules, languages, subjects);
		conjugations = new Conjugations(rules, languages, letters, subjects, homophones);
		for (Vocabulary vocabulary : languages) {
			Map<String, String> whole = new HashMap<String, String>();
			for (String pair : rules.texts("languages." + vocabulary.language + ".shorthands")) {
				String[] two = pair.split(" ");
				whole.put(two[0], two[1]);
			}
			shorthands.put(vocabulary.language, whole);
		}
		for (int i = 0; i < likelihood.length; i++) likelihood[i] = Math.pow(10, (i - CERTAIN_SCORE) / 10.0);
		int nouns = 0;
		for (Vocabulary vocabulary : languages) nouns = Math.max(nouns, rules.numberIfAny("languages." + vocabulary.language + ".capital_nouns"));
		capitalNouns = nouns;
		step = rules.number("ranking.fallback_cost");
		sentence = new Shares(rules, "sentence");
		form = new Shares(rules, "form");
		ending = new Shares(rules, "ending");
		compared = rules.number("suggestion.compared");
		detected = rules.number("detection.words");
		maxForeign = rules.number("detection.max_cost");
		unknown = rules.number("detection.unknown");
		offered = rules.number("suggestion.count");
		minLengthMistake = rules.number("suggestion.min_length_mistake");
		gain = rules.number("learning.gain");
		newWordScore = rules.number("learning.new_word_score");
		pairScore = rules.number("learning.pair_score");
		costNeighbour = rules.number("correction.cost_neighbour");
		costBrushed = rules.number("correction.cost_brushed");
		costDoubled = rules.number("correction.cost_doubled");
		costSwapped = rules.number("correction.cost_swapped");
		gainStray = rules.number("correction.gain_stray");
		costSpaceHit = rules.number("correction.cost_space_hit");
		costMissing = rules.number("correction.cost_missing");
		costOther = rules.number("correction.cost_other");
		costSound = rules.number("correction.cost_sound");
		costName = rules.number("correction.cost_name");
		costUnfinished = rules.number("correction.cost_unfinished");
		costApostrophe = rules.number("correction.cost_apostrophe");
		costTouchSquare = rules.number("correction.cost_touch_square");
		minPartLength = rules.number("correction.min_part_length");
		costAdded = rules.number("correction.cost_added");
		costSecond = rules.number("correction.cost_second");
		costSecondBefore = rules.number("correction.cost_second_before");
		minLengthTwo = rules.number("correction.min_length_two");
		minWordLength = rules.number("correction.min_word_length");
		maxBeyond = rules.number("shares.max_beyond");
		homophoneAhead = rules.number("correction.homophone_ahead");
		minLengthJoined = rules.number("correction.min_length_joined");
		minLengthAccent = rules.number("correction.min_length_accent");
		foreignAccent = rules.number("correction.accent_foreign");
		seldomBare = rules.number("correction.accent_seldom");
		usual = rules.number("correction.accent_usual");
		minScoreFar = rules.number("correction.min_score_far");
		minScoreFarBefore = rules.number("correction.min_score_far_before");
		minScore = rules.number("correction.min_score");
	}

	private static String[][] pairs(Rules rules, String key) {
		String[] pairs = rules.texts(key);
		String[][] split = new String[pairs.length][];
		for (int i = 0; i < pairs.length; i++) split[i] = pairs[i].split(" ");
		return split;
	}

	/**
	 * The words that are never offered nor the result of a correction: those of never_suggested.txt, unless the user wants
	 * them like any other (then an empty map). Typed as they are, they stay: they are words. One that another language of
	 * the user has too, and uses more, is an everyday word there: « con » is « with » in Spanish.
	 *
	 * @param words In lower case, by language.
	 */
	public void setCoarse(Map<String, ? extends Collection<String>> words) {
		Set<String> held = new HashSet<String>();
		for (Map.Entry<String, ? extends Collection<String>> list : words.entrySet())
			for (String word : list.getValue())
				if (!isUsualElsewhere(word, list.getKey(), words)) held.add(word);
		coarse = Collections.unmodifiableSet(held);
	}

	private boolean isUsualElsewhere(String word, String language, Map<String, ? extends Collection<String>> coarser) {
		int own = NEVER;
		int elsewhere = NEVER;
		for (Vocabulary vocabulary : languages) {
			int place = vocabulary.placeOf(word);
			if (place < 0) continue;
			Collection<String> held = coarser.get(vocabulary.language);
			if (vocabulary.language.equals(language)) own = vocabulary.alone(place);
			else if (held == null || !held.contains(word)) elsewhere = Math.max(elsewhere, vocabulary.alone(place));
		}
		return elsewhere > own;
	}

	/** Whether the last words are certainly not in this language: they say as much against it as they ever can. */
	public boolean isForeign(String language, Context context) {
		for (Vocabulary vocabulary : languages)
			if (vocabulary.language.equals(language)) return behind(vocabulary, context) >= maxForeign;
		return false;
	}

	/** The language the last words are in, or null when they do not tell one from the others. */
	public String languageOf(Context context) {
		String best = null;
		boolean isTied = false;
		for (Vocabulary vocabulary : languages) {
			if (behind(vocabulary, context) > 0) continue;
			isTied = best != null;
			best = vocabulary.language;
		}
		return context.earlier.isEmpty() || isTied ? null : best;
	}

	/** Whether a word may be offered or written by a correction of what was typed. */
	private boolean isOffered(String shown, String typed) {
		String lower = letters.toLower(shown);
		return lower == null || !coarse.contains(lower) || isRepeating(letters.toLower(typed), lower);
	}

	/** Whether what was typed is this word with a letter held too long: nobody else's word, the user wrote it. */
	private static boolean isRepeating(String typed, String word) {
		if (typed.length() <= word.length()) return false;
		int at = 0;
		for (int i = 0; i < typed.length(); i++) {
			if (at < word.length() && typed.charAt(i) == word.charAt(at)) at++;
			else if (at == 0 || typed.charAt(i) != word.charAt(at - 1)) return false;
		}
		return at == word.length();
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

	/** How much what stands around a word counts, in percent. */
	private static final class Shares {
		final int before;
		final int next;
		final int grammar;
		/** The second word after, seen behind the word and the next one. */
		final int beyond;

		Shares(Rules rules, String group) {
			before = rules.number("shares." + group + ".before");
			next = rules.number("shares." + group + ".next");
			grammar = rules.number("shares." + group + ".grammar");
			beyond = rules.number("shares." + group + ".beyond");
		}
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

		/** The word that follows, when it is known: its place, and its score after any word. */
		private int next = -1;
		private int nextAnywhere;
		/** The place of the word after the next one, or -1, and its score after the next one alone. */
		private int beyond = -1;
		private int beyondUsual;
		/** The class of each word around, or -1 while it is not known; null when the grammar is not asked. */
		private int[] around;
		private Shares shares = sentence;
		/** Whether what the user types often is likelier here. */
		private boolean countsUse = true;

		/** The same place for whoever types: often typed is not right (« j’ai manger », « bon jour »). */
		Place forAnyone() {
			countsUse = false;
			return this;
		}

		/** The place of a word being typed, which nothing follows yet. The start of a sentence says too little of its kind. */
		Place(Vocabulary vocabulary, Context context, Map<String, Integer> learnedAfter, Shares shares) {
			this(vocabulary, context, learnedAfter, (String) null);
			this.shares = shares;
			if (context.startsSentence()) around = null;
		}

		/** The place of a word to correct, where the grammar speaks too. */
		Place(Vocabulary vocabulary, Context context, Map<String, Integer> learnedAfter, String following) {
			this(vocabulary, context, learnedAfter);
			around = new int[] { vocabulary.classOf(context.third), vocabulary.classOf(context.first),
				vocabulary.classOf(context.second), following == null ? -1 : vocabulary.classOf(following) };
			previous = context.second;
			if (following == null) return;
			next = vocabulary.placeOf(following);
			if (next >= 0) nextAnywhere = vocabulary.alone(next) - step;
		}

		/** The same place once the word after the next one is known too. */
		Place reaching(String second) {
			beyond = next < 0 ? -1 : vocabulary.placeOf(second);
			if (beyond < 0) return this;
			Vocabulary.Followers after = vocabulary.after(vocabulary.word(next));
			beyondUsual = Math.max(vocabulary.alone(beyond) - step, after == null ? 0 : after.scoreOf(beyond)) - step;
			return this;
		}

		/** How much likelier the second word after is behind this one than behind the next one alone. */
		private int reachesOn(String word) {
			if (beyond < 0) return 0;
			Vocabulary.Followers both = vocabulary.after(word, vocabulary.word(next));
			return both == null ? 0 : Math.max(0, Math.min(maxBeyond, both.scoreOf(beyond) - beyondUsual));
		}

		/** The word before, which tells the next one too: « tout à fait ». */
		private String previous = "";

		/** How much likelier the next word is after this one than anywhere. */
		private int leadsOn(String word) {
			if (next < 0) return 0;
			Vocabulary.Followers after = vocabulary.after(word);
			if (after == null) return 0;
			int best = after.scoreOf(next);
			Vocabulary.Followers both = vocabulary.after(previous, word);
			if (both != null) best = Math.max(best, both.scoreOf(next));
			return Math.max(0, best - nextAnywhere);
		}

		/** Whether what stands after the word is known. */
		boolean isFollowed() {
			return around[AFTER] >= 0;
		}

		/** The same place when another word follows. */
		Place followedBy(String following) {
			Place place = new Place(vocabulary, before, learnedAfter);
			place.countsUse = countsUse;
			if (around == null) return place;
			place.around = around.clone();
			place.around[AFTER] = vocabulary.classOf(following);
			return place;
		}

		/** The place that follows this one once a word stands there. */
		Place after(Context context, String word) {
			Place place = new Place(vocabulary, new Before(vocabulary, new Context(context.second, word, "")), user.after(word));
			place.countsUse = countsUse;
			place.next = next;
			place.nextAnywhere = nextAnywhere;
			place.previous = word;
			if (around == null) return place;
			boolean isFirst = context.second.equals(Context.START) || context.second.equals(Context.BREAK);
			place.around = new int[] { isFirst ? vocabulary.classOf("") : around[1], around[2], vocabulary.classOf(word), around[AFTER] };
			return place;
		}

		/** What the words around say of a word by their kinds. */
		private int agreement(int place) {
			int total = 0;
			for (int i = 0; i < around.length; i++) if (around[i] >= 0) total += vocabulary.agreement(i, around[i], place);
			return total;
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
			return around == null ? known(place, vocabulary.word(place)) : weighed(place, shares);
		}

		/**
		 * The score of a word against another form of it. That a rare form was never seen before the next word says little
		 * (« vous parlez allemand » beside « parler allemand »): what kind of word stands there says more.
		 */
		int scoreAsForm(int place) {
			return weighed(place, form);
		}

		/** What each witness says of a word to correct, each for its share: the words around seen with it, and its kind. */
		private int weighed(int place, Shares shares) {
			String word = vocabulary.word(place);
			int anywhere = withoutContext(vocabulary.alone(place));
			int seen = Math.max(0, known(place, word) - anywhere);
			return anywhere + Math.round((seen * shares.before + leadsOn(word) * shares.next + reachesOn(word) * shares.beyond
				+ agreement(place) * shares.grammar) / PERCENT);
		}

		private int known(int place, String word) {
			int best = withoutContext(vocabulary.alone(place));
			if (triple != null) best = Math.max(best, triple.scoreOf(place) - foreign);
			if (pair != null) best = Math.max(best, pair.scoreOf(place) - lost - foreign);
			if (!countsUse) return best;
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
			Place place = typed.isEmpty() ? new Place(vocabulary, context, learnedAfter) : new Place(vocabulary, context, learnedAfter, ending);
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
			if (isOffered(offer.text, context.typed)) chosen.add(new Suggestion(letters.write(offer.text, shape), offer.score));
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
		// One more than wanted, since the typed word itself is not offered; and more than that, since the most frequent
		// ones are not always the kind of word that stands here.
		int[] best = new int[Math.max(count + 1, compared)];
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
				for (int i = 0; i < length; i++) prefix[i] = (byte) word[i];
				int best = likeliest(vocabulary, prefix, length);
				if (best >= 0) found.keep(best, cost);
				named.keep(prefix, length, cost, found);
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

	/**
	 * Some words from the likeliest to the least here, for keys that each write several letters. The kinds of the words
	 * before count as they do for the ends of a word being typed: the words before alone say no more than KeySearch knows.
	 *
	 * @param candidates In lower case; those no language offers are left out.
	 * @param count The most wanted.
	 */
	public List<Suggestion> rank(Context context, List<String> candidates, int count) {
		Offers offers = new Offers();
		Map<String, Integer> learnedAfter = user.after(context.second);
		for (Vocabulary vocabulary : languages) {
			Place place = new Place(vocabulary, context, learnedAfter, ending);
			for (String word : candidates) {
				int known = vocabulary.placeOf(word);
				if (known >= 0) offers.add(word, vocabulary.shown(known), place.score(known));
			}
		}
		List<Suggestion> found = new ArrayList<Suggestion>();
		for (Map.Entry<String, Suggestion> entry : offers.ranked()) if (found.size() < count) found.add(entry.getValue());
		return found;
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

	/** What a letter too many costs when the finger aimed at the one beside it: nobody brushes a key in its middle. */
	private int brushed(KeyNeighbours near, char typed, char aimed, float[] touches, int index) {
		if (!near.touching(typed, aimed)) return costOther;
		return touches == null ? costBrushed : Math.max(costNeighbour, costOf(near, typed, aimed, touches, index));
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
			System.arraycopy(typed, 0, tried, 0, i);
			System.arraycopy(typed, i + 1, tried, i, n - i - 1);
			edit.found(tried, n - 1, c == before || c == after ? costDoubled : Math.min(brushed(near, c, before, touches, i), brushed(near, c, after, touches, i)));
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
		return user.knows(word) || names.contains(word) || isListed(word);
	}

	/** How likely a lower-case word is without its sentence, in zipf10; 1 when no text shows it, 0 when it does not exist. */
	public int likely(String word) {
		int most = knows(word) ? 1 : 0;
		if (most > 0) for (Vocabulary vocabulary : languages) most = Math.max(most, aloneOf(vocabulary, word));
		return most;
	}

	/** Whether the user alone writes a lower-case word, often enough to be one. */
	private boolean isOwn(String word) {
		return user.knows(word) && !isListed(word);
	}

	/** Whether a language has a lower-case word, whatever the user typed: such a word may still be the wrong one. */
	public boolean isListed(String word) {
		// The word lists write « coeur »: « cœur » is the same word, better written.
		String apart = word.replace("œ", "oe").replace("æ", "ae");
		for (Vocabulary vocabulary : guards) {
			if (vocabulary.knows(word) || vocabulary.knows(apart) || isOtherSpelling(vocabulary, word)) return true;
		}
		return false;
	}

	/** The languages that have a lower-case word. */
	public List<String> languagesOf(String word) {
		List<String> known = new ArrayList<String>();
		if (word != null) for (Vocabulary vocabulary : languages) if (vocabulary.knows(word)) known.add(vocabulary.language);
		return known;
	}

	/** Whether a word is a known one as another country writes it: « realised », « colour ». */
	private boolean isOtherSpelling(Vocabulary vocabulary, String word) {
		for (String[] pair : spellings.get(vocabulary)) {
			int at = word.lastIndexOf(pair[0]);
			if (at >= minLengthAccent && vocabulary.knows(word.substring(0, at) + pair[1] + word.substring(at + pair[0].length()))) return true;
		}
		return false;
	}

	/** The best and second-best answers, to refuse a guess between two. */
	private static class Contest {
		/** Whether its answers are far from the letters, which asks for more proof. */
		boolean isFar;
		/** The letters whose accents alone are no answer, or null. */
		String refused;
		String word;
		String shown;
		Kind kind;
		int score = NEVER;
		int second = NEVER;

		void add(String candidate, String display, Kind reason, int value) {
			// « d’ » leads to a word: it never stands before a space.
			if (candidate.charAt(candidate.length() - 1) != Letters.APOSTROPHE) take(candidate, display, reason, value);
		}

		void take(String candidate, String display, Kind reason, int value) {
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
		void take(String candidate, String display, Kind reason, int value) {
			if (reason != null) offers.add(candidate, display, value);
		}
	}

	/**
	 * What a word already written could have been, best first: its other accents, then its other forms (« voiture » and
	 * « voitures », « mange » and « mangent »), then the words a mistake away.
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
		Listing forms = new Listing();
		Listing mistakes = new Listing();
		for (Vocabulary vocabulary : languages) {
			Place place = new Place(vocabulary, context, learnedAfter);
			compareSameLetters(place, plain, accents);
			compareAccents(place, typed, plain, accents);
			if (vocabulary.placeOf(typed) >= 0) {
				compareAll(place, typed, homophones.others(vocabulary, typed), false, forms);
				compareAll(place, typed, conjugations.others(vocabulary, typed), false, forms);
			}
			if (typed.length() < minWordLength) continue;
			compareEdits(place, typed, shape != Letters.Shape.LOWER, null, mistakes);
			if (!isRight(typed, shape)) compareSplits(place, context, typed, true, mistakes);
		}
		for (Listing listing : new Listing[] { accents, forms, mistakes }) {
			for (Map.Entry<String, Suggestion> entry : listing.offers.ranked()) {
				Suggestion offer = entry.getValue();
				String text = letters.write(offer.text, shape);
				if (chosen.size() == count || (listing == mistakes && offer.score < minScore)) break;
				if (!text.equals(context.typed) && !chosen.contains(text) && isOffered(text, context.typed)) chosen.add(text);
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
		return correct(context, null, strength, touches);
	}

	/**
	 * The same once the next word is known, which tells more: « ca va » is « ça va », « qe tu » is « que tu ».
	 *
	 * @param next The word after it, in lower case; Context.START when the sentence ends there, Context.BREAK before a
	 *     comma, a quote or a number; null while it is not known.
	 */
	public Correction correct(Context context, String next, Rules.Strength strength, float[] touches) {
		return correct(context, next, null, strength, touches);
	}

	/**
	 * The same for a word left as it was typed, once a second word stands after it: to ask only then, and with a next word.
	 *
	 * @param beyond The word after the next one, in lower case, or a mark of Context; null while it is not known.
	 */
	public Correction correct(Context context, String next, String beyond, Rules.Strength strength, float[] touches) {
		return correct(context, next, beyond, strength, touches, Collections.<Stray>emptyList());
	}

	/**
	 * The same when some touches wrote no letter: each may be for one the word lacks.
	 *
	 * @param strays Those near the edge of their key, on the side of a letter, that the user did not mean.
	 */
	public Correction correct(Context context, String next, String beyond, Rules.Strength strength, float[] touches,
			List<Stray> strays) {
		Correction made = judged(context, next, beyond, strength, touches, strays);
		return made == null || isOffered(made.text, context.typed) ? made : null;
	}

	/** What the words around say of a word, then whether its verb agrees with its subject. */
	private Correction judged(Context context, String next, String beyond, Rules.Strength strength, float[] touches,
			List<Stray> strays) {
		Correction alone = judgedAlone(context, next, beyond, strength, touches, strays);
		String typed = letters.toLower(context.typed);
		if (typed == null || user.isKept(typed)) return alone;
		// « yo esta », « tu etait »: the accent the words around give back makes the verb, which then agrees.
		String accented = alone != null && alone.kind == Kind.ACCENT ? letters.toLower(alone.text) : typed;
		Correction agreeing = agreeing(context, accented, next, beyond, strength);
		if (agreeing == null && !accented.equals(typed)) agreeing = agreeing(context, typed, next, beyond, strength);
		// « on es voit » is « les », that stands before the verb.
		if (alone != null && isBetween(alone.text)) return alone;
		if (agreeing == null || alone == null || agreeing.isSure) return agreeing == null ? alone : agreeing;
		boolean tellsMore = alone.kind == Kind.ACCENT ? !isMixed(context.typed, alone.text) : agreeing.isFirm;
		return tellsMore || agreeing.text.equals(letters.toLower(alone.text)) ? agreeing : alone;
	}

	/** Whether a word may stand between a subject and its verb. */
	private boolean isBetween(String word) {
		for (Vocabulary vocabulary : languages) if (conjugations.isBetween(vocabulary, letters.toLower(word))) return true;
		return false;
	}

	/** Whether the language names two words as mixed up: « a » and « à » tell nothing of a person. */
	private boolean isMixed(String typed, String other) {
		for (Vocabulary vocabulary : languages) {
			if (homophones.mixed(vocabulary, letters.toLower(typed)).contains(letters.toLower(other))) return true;
		}
		return false;
	}

	private Correction judgedAlone(Context context, String next, String beyond, Rules.Strength strength, float[] touches,
			List<Stray> strays) {
		if (beyond != null && next == null) throw new IllegalArgumentException("a second word after no next one: " + beyond);
		String typed = letters.toLower(context.typed);
		Letters.Shape shape = letters.shape(context.typed);
		if (typed == null || typed.isEmpty()) return null;
		if (touches != null && touches.length != 2 * typed.length()) {
			throw new IllegalArgumentException(touches.length / 2 + " touches for " + typed.length() + " letters");
		}
		Correction whole = shorthand(context, typed, shape);
		if (whole != null) return whole;
		// « A » alone starts a sentence more often than it is an initial.
		if (typed.length() == 1 && next == null) return null;
		// A capital inside a sentence is a name, but in a language that writes every noun with one.
		boolean inside = shape == Letters.Shape.TITLE && !context.startsSentence();
		if (shape == Letters.Shape.MIXED || (inside && capitalNouns == 0)) return null;
		List<Place> places = new ArrayList<Place>();
		Map<String, Integer> learnedAfter = user.after(context.second);
		boolean isListed = isListed(typed);
		for (Vocabulary vocabulary : languages) {
			Place place = new Place(vocabulary, context, learnedAfter, next);
			if (beyond != null) place.reaching(beyond);
			places.add(isListed ? place.forAnyone() : place);
		}

		boolean known = knows(typed);
		if (typed.indexOf(Letters.APOSTROPHE) >= 0) return known || inside ? null : joined(places, typed, shape, strength);
		boolean isBrief = typed.length() < minLengthAccent;
		String accented = null;
		if (!isBrief || known) {
			accented = withAccents(places, typed, isBrief ? "accent_before_margin" : next == null ? "accent_alone_margin" : "accent_margin", strength, isBrief && next == null, beyond != null);
			if (accented != null && !isCapital(accented, inside)) accented = null;
		}
		boolean rest = typed.length() < minWordLength || (known && isRight(typed, shape))
			|| (inside && (typed.length() < capitalNouns || isPossessive(typed)))
			// Short capitals are initials more often than a mistake.
			|| shape == Letters.Shape.UPPER;
		if (accented != null && known && typed.length() > 1 && next != null && shape == Letters.Shape.LOWER) {
			// « tu mange » is « tu manges » rather than « mangé »: the accents are not the only ending left out.
			Correction form = outOfPlace(places, context, typed, next, beyond != null, touches, strength);
			if (form != null && formScore(places, form.text) > formScore(places, letters.toLower(accented)) + leastMargin(places, form.text, "form", strength)) return form;
		}
		if (accented != null && (known || rest)) return new Correction(letters.write(accented, shape), Kind.ACCENT);
		if (user.isKept(typed)) return null;
		if (rest) {
			boolean isDoubtful = isListed && next != null && shape == Letters.Shape.LOWER && !names.contains(typed);
			return isDoubtful ? outOfPlace(places, context, typed, next, beyond != null, touches, strength) : null;
		}

		if (isSound(typed)) return null;
		Contest contest = repeated(places, typed, shape, touches);
		if (contest.kind == null) {
			contest = mistaken(places, context, typed, shape, touches, strays, isBrief && next == null);
			boolean isFar = contest.isFar && contest.kind == Kind.EDIT;
			boolean isFound = contest.kind != null && contest.score >= (isFar ? next == null ? minScoreFar : minScoreFarBefore : minScore);
			String once = inside || isBrief ? null : withoutRepeat(typed);
			int margin = rules.number("correction.margin" + marginOf(typed, isFar, next == null, touches == null), strength);
			if (isFound && typed.length() > minLengthAccent + 1 && contest.word.equals(once)) margin /= 2;
			// The accents alone, or two words that an apostrophe joins, are no guess between two.
			boolean isSure = !isBrief && ((contest.kind == Kind.ACCENT && accented != null)
				|| (contest.kind == Kind.SPLIT && contest.word.indexOf(Letters.APOSTROPHE) >= 0));
			boolean close = contest.second != NEVER && contest.score - contest.second < margin;
			if (!isFound || (close && !isSure)) {
				if (accented != null) return new Correction(letters.write(accented, shape), Kind.ACCENT);
				return isFound || once == null ? null : new Correction(letters.write(once, shape), Kind.EDIT);
			}
		}
		if (!isCapital(contest.shown, inside)) return null;
		return new Correction(letters.write(contest.shown, shape) + lostComma(typed, contest.word, next), contest.kind);
	}

	/** The word a short one written alone always stands for, with its capital at the start of a sentence: « u » is « you ». */
	private Correction shorthand(Context context, String typed, Letters.Shape shape) {
		if (shape == Letters.Shape.MIXED || user.isKept(typed)) return null;
		for (Vocabulary vocabulary : languages) {
			String whole = shorthands.get(vocabulary.language).get(typed);
			// Only while the text is in that language: « u » means nothing in French, but it is no « you ».
			if (whole == null || (languages.size() > 1 && behind(vocabulary, context) > 0)) continue;
			boolean isCapital = shape != Letters.Shape.LOWER || context.startsSentence();
			String written = isCapital ? letters.write(whole, Letters.Shape.TITLE) : whole;
			return written.equals(context.typed) ? null : new Correction(written, Kind.EDIT);
		}
		return null;
	}

	/**
	 * The comma a finger missed for the last letter: « ouik je » is « oui, je » where « k » is beside « , ». A letter
	 * beside the one before it was only brushed, and before another sign no comma was meant.
	 */
	private String lostComma(String typed, String word, String next) {
		int last = typed.length() - 1;
		if (Context.START.equals(next) || Context.BREAK.equals(next) || !typed.substring(0, last).equals(word)) return "";
		char hit = typed.charAt(last);
		char before = typed.charAt(last - 1);
		return hit != before && !neighbours.touching(hit, before) && neighbours.touching(hit, COMMA) ? String.valueOf(COMMA) : "";
	}

	/**
	 * The one word that a space cut in two (« bon jour », « impor tant »), or null: it takes the place of the word typed
	 * and of the one before it. To ask only when a space alone parts them: a dash is there on purpose.
	 *
	 * @param context The word just typed, after the one it may belong to.
	 * @param next As correct() is told it.
	 */
	public Correction join(Context context, String next, Rules.Strength strength) {
		Correction made = joinAny(context, next, strength);
		return made == null || isOffered(made.text, context.typed) ? made : null;
	}

	private Correction joinAny(Context context, String next, Rules.Strength strength) {
		String end = letters.toLower(context.typed);
		String start = context.second;
		boolean isWord = end != null && !end.isEmpty() && letters.shape(context.typed) == Letters.Shape.LOWER
			&& end.indexOf(Letters.APOSTROPHE) < 0 && Character.isLetter(start.charAt(0)) && start.indexOf(Letters.APOSTROPHE) < 0;
		if (!isWord || start.length() + end.length() < minLengthJoined || user.isKept(end) || user.isKept(start)) return null;
		if (names.contains(start) || names.contains(end) || isOwn(end) || isOwn(start)) return null;
		Context before = context.ofPrevious();
		Map<String, Integer> learnedAfter = user.after(before.second);
		int apart = NEVER;
		for (Vocabulary other : languages) {
			int first = other.placeOf(start);
			int second = other.placeOf(end);
			Place there = new Place(other, before, learnedAfter, next).forAnyone();
			int one = first < 0 ? strangerScore(start) : there.followedBy(end).score(first);
			int two = second < 0 ? strangerScore(end) : there.after(before, start).score(second);
			apart = Math.max(apart, one + two - CERTAIN_SCORE);
		}
		Correction best = null;
		int most = 0;
		for (Vocabulary vocabulary : languages) {
			Place place = new Place(vocabulary, before, learnedAfter, next).forAnyone();
			int least = margin(vocabulary, "joined", strength);
			int joined = joinedScore(place, start + end);
			if (joined - apart >= least && joined - apart > most) {
				most = joined - apart;
				best = new Correction(vocabulary.shown(vocabulary.placeOf(start + end)), Kind.JOIN);
			}
			if (joined - apart >= least) continue;
			// « bo jour »: the finger hit the space bar for a letter just above it.
			for (char missed : neighbours.around(' ').toCharArray()) {
				String whole = start + missed + end;
				int gained = joinedScore(place, whole) - (isListed(start) ? costSpaceHit : costNeighbour) - apart;
				if (gained < least || gained <= most) continue;
				most = gained;
				best = new Correction(vocabulary.shown(vocabulary.placeOf(whole)), Kind.JOIN);
			}
		}
		return best;
	}

	// ======= A sign in the place of a letter =======

	/**
	 * What letters and one sign or digit among them should have been when the finger missed a letter for the sign's key:
	 * « ;e » is « Je » where « ; » is beside « j »; or null. To ask before correct(), for what stands since the last space.
	 *
	 * @param before The text before the cursor, up to the last character of these.
	 * @param next As correct() is told it.
	 * @param touches As correct() is told them, for each character since the last space.
	 * @return All that stands since the last space, written right.
	 */
	public Correction mend(String before, String next, Rules.Strength strength, float[] touches) {
		Correction made = mendAny(before, next, strength, touches);
		return made == null || isOffered(made.text, "") ? made : null;
	}

	private Correction mendAny(String before, String next, Rules.Strength strength, float[] touches) {
		int start = before.length();
		while (start > 0 && !Character.isWhitespace(before.charAt(start - 1))) start--;
		String token = before.substring(start);
		if (touches != null && touches.length != 2 * token.length()) {
			throw new IllegalArgumentException(touches.length / 2 + " touches for « " + token + " »");
		}
		int at = loneSign(token);
		if (at < 0 && loneApostrophe(token) >= 0) {
			// « pou' » is « pour », and « g'and » is « grand »: no word stands on both sides of it.
			int mark = loneApostrophe(token);
			String whole = letters.toLower(Context.of(before, elisions, shortened, letters).typed);
			if (mark == 0 || (whole != null && whole.indexOf(Letters.APOSTROPHE) >= 0 && !knows(whole))) at = mark;
		}
		if (at < 0 || token.length() == 1) return null;
		// « word, » ends with a sign that was meant, unless what it leaves is no word: « bonjou. ».
		boolean isEnd = at == token.length() - 1 && ENDS.indexOf(token.charAt(at)) >= 0;
		String left = letters.toLower(Context.of(before.substring(0, start + at), elisions, shortened, letters).typed);
		if (isEnd && (left == null || left.isEmpty() || knows(left))) return null;
		// « M. », « J. »: a letter and its dot are an initial.
		if (token.length() == 2 && token.charAt(1) == '.') return null;
		// « :s » is a smiley, and « ;e » says nothing before the word after it.
		if (token.length() < minLengthAccent && (next == null || next.equals(Context.START) || next.equals(Context.BREAK))) return null;
		KeyNeighbours near = neighbours;
		char sign = token.charAt(at);
		Contest contest = new Contest();
		int apart = apart(before, start + at, next);
		// « TO.JOURS » wants a capital; the only one of « .N » tells nothing.
		Letters.Shape written = token.length() > 2 && letters.shape(token) == Letters.Shape.UPPER ? Letters.Shape.UPPER : Letters.Shape.LOWER;
		for (char letter : near.around(sign).toCharArray()) {
			if (!isWritten(letter) || (at == 0 && isApostrophe(letter))) continue;
			String text = before.substring(0, start + at) + letters.write(String.valueOf(letter), written) + before.substring(start + at + 1);
			compareMended(text, start, next, costOf(near, near.plain(sign), letter, touches, at), contest);
		}
		if (contest.kind == null || contest.score < minScore) return null;
		if (contest.score - Math.max(0, Math.max(apart, contest.second)) < rules.number("correction.margin_sign", strength)) return null;
		boolean isCapital = at == 0 && ((near.plain(sign) != sign && !isApostrophe(sign)) || Context.of(before.substring(0, start), elisions, shortened, letters).startsSentence());
		return new Correction(isCapital ? letters.write(contest.shown, Letters.Shape.TITLE) : contest.shown, Kind.EDIT);
	}

	private static final char COMMA = ',';
	/** The signs that end a word, which is then seldom cut short. */
	private static final String ENDS = ".,;:!?…)»\"";

	private static boolean isApostrophe(char c) {
		return c == '\'' || c == Letters.APOSTROPHE;
	}

	/** Whether a character is a part of a word. */
	private static boolean isWritten(char c) {
		return Character.isLetter(c) || isApostrophe(c);
	}

	/** Where the only character of a word that is no letter stands, or -1 when there is none, or several. */
	private static int loneSign(String token) {
		int found = -1;
		for (int i = 0; i < token.length(); i++) {
			if (isWritten(token.charAt(i))) continue;
			if (found >= 0) return -1;
			found = i;
		}
		return found;
	}

	private static int loneApostrophe(String token) {
		int at = Math.max(token.indexOf('\''), token.indexOf(Letters.APOSTROPHE));
		return at == Math.max(token.lastIndexOf('\''), token.lastIndexOf(Letters.APOSTROPHE)) ? at : -1;
	}

	/** How likely the sign was meant, both sides of it being words: « fin,il ». */
	private int apart(String before, int at, String next) {
		int start = at;
		while (start > 0 && Character.isLetter(before.charAt(start - 1))) start--;
		String left = letters.toLower(before.substring(start, at));
		Context after = Context.of(before, elisions, shortened, letters);
		String right = letters.toLower(after.typed);
		if (left == null || right == null) return CERTAIN_SCORE;
		int best = NEVER;
		for (Vocabulary vocabulary : languages) {
			int first = vocabulary.placeOf(left);
			int second = vocabulary.placeOf(right);
			if ((first < 0 && !left.isEmpty()) || (second < 0 && !right.isEmpty())) continue;
			int one = left.isEmpty() ? CERTAIN_SCORE : vocabulary.alone(first);
			int two = right.isEmpty() ? CERTAIN_SCORE
				: new Place(vocabulary, after, Collections.<String, Integer>emptyMap(), next).score(second);
			best = Math.max(best, one + two - CERTAIN_SCORE);
		}
		return best;
	}

	/** Adds to a contest the words that a text ends with, once a letter stands where the sign was. */
	private void compareMended(String text, int start, String next, int cost, Contest contest) {
		Context context = Context.of(text, elisions, shortened, letters);
		String typed = letters.toLower(context.typed);
		Letters.Shape shape = letters.shape(context.typed);
		if (typed == null || typed.isEmpty() || shape == Letters.Shape.MIXED) return;
		// « m/s » is no « m’s ».
		if (typed.length() == 1 && isApostrophe(text.charAt(text.length() - 2))) return;
		String head = text.substring(start, text.length() - context.typed.length());
		String plain = letters.fold(typed);
		for (Vocabulary vocabulary : languages) {
			Place place = new Place(vocabulary, context, Collections.<String, Integer>emptyMap(), next);
			byte[] bytes = Vocabulary.bytes(plain);
			for (int i = vocabulary.firstFold(bytes); vocabulary.foldIs(i, bytes); i++) {
				int word = vocabulary.placeAtFold(i);
				String meant = vocabulary.word(word);
				if (typed.indexOf(Letters.APOSTROPHE) >= 0 ? !typed.equals(meant) : !keepsAccents(typed, meant)) continue;
				String shown = head + letters.write(vocabulary.shown(word), shape);
				contest.add(shown, shown, Kind.EDIT, place.score(word) - cost);
			}
		}
	}

	private static int joinedScore(Place place, String whole) {
		int joined = place.vocabulary.placeOf(whole);
		return joined < 0 || place.vocabulary.isOnlyName(whole) ? NEVER / 2 : place.score(joined);
	}

	/** What a word no text shows scores: much less when no dictionary has it either. */
	private int strangerScore(String word) {
		return knows(word) ? minScore : 0;
	}

	/**
	 * Turns on or off what makes the words agree with each other: the verb with its subject, and the endings that the
	 * word before allows alone (« vous avez mangé », « des voitures »).
	 */
	public void grammar(boolean on) {
		grammar = on;
	}

	/**
	 * The form of a verb that agrees with its subject (« tu a » is « tu as »), when it is likelier there.
	 *
	 * @param typed The verb, in lower case: the word of the context, or that word with its accents.
	 */
	private Correction agreeing(Context context, String typed, String next, String beyond, Rules.Strength strength) {
		// Only the next word tells that the subject was no question's: « tu as… », « as-tu ».
		if (!grammar || next == null || letters.shape(context.typed) != Letters.Shape.LOWER) return null;
		Correction best = null;
		int most = NEVER;
		for (Vocabulary vocabulary : languages) {
			int own = vocabulary.placeOf(typed);
			if (own < 0) continue;
			Conjugations.Agreement agreement = conjugations.agreeing(vocabulary, context, typed, next);
			if (agreement == null) continue;
			Place place = new Place(vocabulary, context, user.after(context.second), next);
			if (beyond != null) place.reaching(beyond);
			if (isListed(typed)) place = place.forAnyone();
			int word = vocabulary.placeOf(agreement.form);
			int gained = place.score(word) - place.score(own);
			if (gained < margin(vocabulary, agreement.reason, strength) || gained <= most) continue;
			most = gained;
			best = new Correction(vocabulary.shown(word), Kind.GRAMMAR, agreement.isSure, agreement.isFirm);
		}
		return best;
	}

	/** The words one is written for, by the group of the reasons why. */
	private Set<String> alike(Vocabulary vocabulary, String group, Context context, String typed) {
		if (group.equals(MIXED)) return homophones.mixed(vocabulary, typed);
		if (group.equals(HOMOPHONE)) return homophones.endings(vocabulary, typed);
		if (group.equals(CHOSEN)) return homophones.chosen(vocabulary, typed);
		boolean isBrief = typed.length() < minLengthAccent;
		return isBrief || group.equals(ELIDED) ? Collections.<String>emptySet() : homophones.after(context, group, vocabulary, typed);
	}

	private void compareAll(Place place, String typed, Iterable<String> words, boolean areForms, Contest contest) {
		for (String other : words) {
			// An accent is never typed by mistake: « là » is not « la ».
			if (other.equals(letters.fold(typed))) continue;
			int word = place.vocabulary.placeOf(other);
			contest.add(other, place.vocabulary.shown(word), Kind.EDIT, areForms ? place.scoreAsForm(word) : place.score(word));
		}
	}

	/** Which margin a word that does not exist needs, by its length and while neither the next word nor the fingers tell more. */
	private String marginOf(String typed, boolean isFar, boolean isAlone, boolean isBlind) {
		if (typed.length() < minLengthAccent) return isAlone ? "_brief_alone" : "_brief";
		if (!isAlone) return "";
		return isFar ? "_far" : isBlind && typed.length() == minLengthAccent ? "_short_alone" : "";
	}

	/** The words a hand writes one for the other, by how much proof they need: the names of the margins in context.toml. */
	private static final String MIXED = "mixed";
	/** « elle ma dit »: an apostrophe left out wrote another word. */
	private static final String ELIDED = "elided";
	private static final String HOMOPHONE = "homophone";
	private static final String CHOSEN = "chosen";

	/** A word that exists, but that both its neighbors deny: « je pense que sa va » is « ça va ». */
	private Correction outOfPlace(List<Place> places, Context context, String typed, String next, boolean isLate,
			float[] touches, Rules.Strength strength) {
		if (isRightThere(places, context, typed, next)) return null;
		int own = NEVER;
		int ownForm = NEVER;
		Contest contest = new Contest();
		for (Place place : places) {
			int itself = place.vocabulary.placeOf(typed);
			if (itself >= 0) {
				own = Math.max(own, place.score(itself));
				ownForm = Math.max(ownForm, place.scoreAsForm(itself));
			}
			compareEdits(place, typed, false, touches, contest);
		}
		if (own == NEVER) {
			for (Vocabulary vocabulary : guards) if (isOtherSpelling(vocabulary, typed)) return null;
			// A dictionary may list a word no text shows (« je ne dais pas »).
			own = ownForm = strangerScore(typed);
		}
		int least = Math.max(own, contest.score == NEVER ? NEVER : contest.score - homophoneAhead);
		// « elle a continue » lacks an accent: it is not « continu ».
		Contest accented = new Contest();
		for (Place place : places) compareAccents(place, typed, letters.fold(typed), accented);
		boolean isAccented = accented.word != null;
		boolean isKept = isKept(places, context, typed, next);
		for (String group : new String[] { MIXED, ELIDED, Homophones.TOLD, Homophones.BOUND, Homophones.AGREED, Homophones.GROUPED, HOMOPHONE, CHOSEN }) {
			// What a subject and its verb leave alone need not be likelier than the word typed: « elle est parti ».
			boolean isTold = group.equals(Homophones.TOLD);
			if (!grammar && Homophones.RULES.contains(group)) continue;
			Contest alike = new Contest();
			for (Place place : places) {
				Contest found = new Contest();
				Vocabulary vocabulary = place.vocabulary;
				if (group.equals(ELIDED)) compareElided(place, context, typed, found);
				boolean areForms = !group.equals(MIXED) && !group.equals(ELIDED);
				compareAll(place, typed, alike(vocabulary, group, context, typed), areForms, found);
				if (found.kind == null || found.score - (areForms ? ownForm : own) < margin(vocabulary, group, strength) + late(vocabulary, isLate, strength) + (areForms && isKept ? margin(vocabulary, "kept", strength) : 0)) continue;
				alike.add(found.word, found.shown, found.kind, areForms ? place.score(vocabulary.placeOf(found.word)) : found.score);
			}
			if (alike.kind != null && (isTold ? !isAccented : alike.score >= least)) return new Correction(alike.shown, alike.kind);
		}
		// « tu es à » is a sentence cut short more often than « tu es là ».
		if (typed.length() == 1 && Context.START.equals(next)) return null;
		if (contest.kind == null || contest.score - own < leastMargin(places, contest.word, "real", strength)
			+ (isLate ? leastMargin(places, contest.word, "beyond", strength) : 0)) return null;
		if (contest.second != NEVER && contest.score - contest.second < rules.number("correction.margin", strength)) return null;
		return new Correction(contest.shown, contest.kind);
	}

	/** Whether the rules alone tell that a word is right, however seldom it is written: « il faut que je voie ». */
	private boolean isRightThere(List<Place> places, Context context, String typed, String next) {
		if (!grammar) return false;
		for (Place place : places) {
			if (conjugations.isSettled(place.vocabulary, context, typed, next)
				|| homophones.agreesWithObject(place.vocabulary, context, typed)) return true;
		}
		return false;
	}

	/** Whether the rules find a word right where it stands: « que je voie » asks for more proof than « voie » alone. */
	private boolean isKept(List<Place> places, Context context, String typed, String next) {
		if (!grammar) return false;
		for (Place place : places) if (conjugations.agrees(place.vocabulary, context, typed, next)) return true;
		return false;
	}

	/** The best score of a word as a form of another one, in any language; NEVER for two words. */
	private int formScore(List<Place> places, String shown) {
		int best = NEVER;
		String word = letters.toLower(shown);
		for (Place place : places) {
			int known = word == null ? -1 : place.vocabulary.placeOf(word);
			if (known >= 0) best = Math.max(best, place.scoreAsForm(known));
		}
		return best;
	}

	/** How much likelier another word must be here than one that exists: what its language says, else all of them. */
	private int margin(Vocabulary vocabulary, String group, Rules.Strength strength) {
		return number(vocabulary, "margin_" + group, strength);
	}

	/** What a word left alone so far needs besides, once two words stand after it. */
	private int late(Vocabulary vocabulary, boolean isLate, Rules.Strength strength) {
		return isLate ? margin(vocabulary, "beyond", strength) : 0;
	}

	private int number(Vocabulary vocabulary, String name, Rules.Strength strength) {
		String own = "languages." + vocabulary.language + "." + name;
		return rules.has(own, strength) ? rules.number(own, strength) : rules.number("correction." + name, strength);
	}

	/** The least of a margin among the languages that have a word. */
	private int leastMargin(List<Place> places, String shown, String group, Rules.Strength strength) {
		int least = Integer.MAX_VALUE;
		String word = letters.toLower(shown);
		for (Place place : places) if (place.vocabulary.placeOf(word) >= 0) least = Math.min(least, margin(place.vocabulary, group, strength));
		return least;
	}

	/**
	 * What a word that does not exist could be: a mistake away, then two words, then two mistakes away.
	 *
	 * @param isAlone Whether it is short and no next word tells more yet.
	 */
	private Contest mistaken(List<Place> places, Context context, String typed, Letters.Shape shape, float[] touches,
			List<Stray> strays, boolean isAlone) {
		String plain = letters.fold(typed);
		boolean isBrief = typed.length() < minLengthAccent;
		Contest contest = new Contest();
		for (Place place : places) {
			if (isAlone) contest.refused = plain;
			else compareSameLetters(place, plain, contest);
			compareEdits(place, typed, shape != Letters.Shape.LOWER, touches, contest);
			for (Stray stray : strays) compareStray(place, context, typed, stray, contest);
			if (!isBrief) compareSounds(place, plain, shape != Letters.Shape.LOWER, contest);
			compareSplits(place, context, typed, false, contest);
			if (!isBrief || isAlone) compareUnfinished(place, typed, contest);
		}
		if (contest.score >= minScore || isBrief) return contest;
		contest = new Contest();
		contest.isFar = true;
		for (Place place : places) {
			compareSplits(place, context, typed, true, contest);
			compareUnfinished(place, typed, contest);
			// A capital may be that of a name nobody listed: one mistake explains it, two do not.
			compareDistant(place, typed, touches, shape == Letters.Shape.LOWER && typed.length() >= minLengthTwo ? 2 : 1, contest);
		}
		return contest;
	}

	/** The words with one more letter, or a space, where a finger touched a key that writes none. */
	private void compareStray(Place place, Context context, String typed, Stray stray, Contest contest) {
		if (stray.at > typed.length()) return;
		Vocabulary vocabulary = place.vocabulary;
		if (neighbours.isBesideSpaceBar(stray.x, stray.y)) {
			int first = vocabulary.placeOf(typed.substring(0, stray.at));
			int second = vocabulary.placeOf(typed.substring(stray.at));
			if (first >= 0 && second >= 0) splitAt(place, context, first, second, " ", true, gainStray, contest);
		}
		String alphabet = vocabulary.alphabet();
		for (int k = 0; k < alphabet.length(); k++) {
			char letter = alphabet.charAt(k);
			// An accented letter without a key of its own is held on the plain one.
			float square = neighbours.squareFrom(letter, stray.x, stray.y);
			if (square < 0) square = neighbours.squareFrom(letters.fold(String.valueOf(letter)).charAt(0), stray.x, stray.y);
			if (square < 0 || square > STRAY_REACH) continue;
			String lower = letters.toLower(stray.erased);
			int word = vocabulary.placeOf(typed.substring(0, stray.at) + lower + letter + typed.substring(stray.at));
			if (word < 0 || vocabulary.isOnlyName(vocabulary.word(word))) continue;
			contest.add(vocabulary.word(word), vocabulary.shown(word), Kind.EDIT, place.score(word) + gainStray - Math.round(square * costTouchSquare));
		}
	}

	/** A word whose apostrophe joins no two words: « aujourd’hiu ». */
	private Correction joined(List<Place> places, String typed, Letters.Shape shape, Rules.Strength strength) {
		if (shape == Letters.Shape.UPPER) return null;
		Contest contest = new Contest();
		for (Place place : places) compareDistant(place, typed, null, 2, contest);
		boolean isIt = contest.kind != null && contest.word.indexOf(Letters.APOSTROPHE) > 0 && contest.score >= minScore
			&& (contest.second == NEVER || contest.score - contest.second >= rules.number("correction.margin_far", strength));
		return isIt ? new Correction(letters.write(contest.shown, shape), contest.kind) : null;
	}

	private void compareDistant(Place place, String typed, float[] touches, int mistakes, Contest contest) {
		Vocabulary vocabulary = place.vocabulary;
		byte[] plain = Vocabulary.bytes(letters.fold(typed));
		// Few words are that near: most letters find none.
		Costs costs = new Costs(1 << 4);
		final KeyNeighbours near = neighbours;
		// A letter that folds into two has no touch of its own.
		final float[] fell = touches != null && touches.length == 2 * plain.length ? touches : null;
		Distant.Slip slip = new Distant.Slip() {
			@Override
			public int cost(char hit, char meant, int index) {
				return costOf(near, hit, meant, fell, index);
			}

			@Override
			public int brushed(char hit, char aimed, int index) {
				return WordEngine.this.brushed(near, hit, aimed, fell, index);
			}
		};
		new Distant(near, slip, costDoubled, costSwapped, costMissing, costAdded)
			.find(vocabulary, plain, mistakes, costs);
		for (int slot = 0; slot < costs.slots(); slot++) {
			int word = costs.placeAt(slot);
			if (word < 0 || vocabulary.isOnlyName(vocabulary.word(word))) continue;
			int score = place.score(word) - costs.costAt(slot) - (place.isFollowed() ? costSecondBefore : costSecond);
			contest.add(vocabulary.word(word), vocabulary.shown(word), Kind.EDIT, score);
		}
	}

	/** No word has three times the same letter: the likeliest one with two or one of them. */
	private Contest repeated(List<Place> places, String typed, Letters.Shape shape, float[] touches) {
		Contest contest = new Contest();
		for (int start = 0, end; start < typed.length(); start = end) {
			end = endOfRun(typed, start);
			if (end - start < 3) continue;
			for (Place place : places) compareEdits(place, typed, shape != Letters.Shape.LOWER, touches, contest);
			for (int kept = 1; kept <= 2; kept++) {
				String shorter = typed.substring(0, start + kept) + typed.substring(end);
				for (Place place : places) {
					int word = place.vocabulary.placeOf(shorter);
					if (word >= 0) contest.add(shorter, place.vocabulary.shown(word), Kind.EDIT, place.score(word) - (end - start - kept) * costDoubled);
					else if (place.vocabulary.knows(shorter)) contest.add(shorter, shorter, Kind.EDIT, 0);
					else compareAccents(place, shorter, letters.fold(shorter), contest);
				}
			}
		}
		return contest;
	}

	/** « Brrr », « pfff »: a sound held, without a vowel. */
	private boolean isSound(String typed) {
		boolean isHeld = false;
		for (int i = 0; i < typed.length(); i++) {
			if (VOWELS.indexOf(letters.fold(typed.substring(i, i + 1)).charAt(0)) >= 0) return false;
			isHeld |= endOfRun(typed, i) - i >= 3;
		}
		return isHeld;
	}

	private static final String VOWELS = "aeiouy";

	private static int endOfRun(String typed, int start) {
		int end = start + 1;
		while (end < typed.length() && typed.charAt(end) == typed.charAt(start)) end++;
		return end;
	}

	/**
	 * The only known word with a doubled letter written once. It may be a word that is never offered: the user is
	 * writing it.
	 */
	private String withoutRepeat(String typed) {
		String found = null;
		for (int start = 0, end; start < typed.length(); start = end) {
			end = endOfRun(typed, start);
			if (end - start < 2) continue;
			String shorter = typed.substring(0, start + 1) + typed.substring(end);
			boolean known = false;
			for (Vocabulary vocabulary : languages) {
				int place = vocabulary.placeOf(shorter);
				known |= place < 0 ? shorter.length() >= minLengthTwo && vocabulary.knows(shorter) : vocabulary.alone(place) >= usual;
			}
			if (!known) continue;
			if (found != null) return null;
			found = shorter;
		}
		return found;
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
	private String withAccents(List<Place> places, String typed, String margins, Rules.Strength strength, boolean onlySeldom,
			boolean isLate) {
		if (names.contains(typed) || user.isKept(typed)) return null;
		String plain = letters.fold(typed);
		Contest contest = new Contest();
		for (Place place : places) compareAccents(place, typed, plain, contest);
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
			// A rare word with no known frequency (« anticipe ») cannot be weighed: it is left alone, but beside a usual one
			// of another language (« derriere » is an English word too).
			if (itself < 0) {
				if (common >= usual && !vocabulary.knows(contest.word)) continue;
				return null;
			}
			int own = places.get(languages.indexOf(vocabulary)).score(itself);
			int margin = margins == null ? CERTAIN_SCORE : number(vocabulary, margins, strength);
			// « voila » is written now and then; « voilà » is what is meant nearly every time.
			int least = onlySeldom ? rules.numberIfAny("languages." + vocabulary.language + ".accent_seldom_brief") : seldomBare;
			boolean seldom = typed.equals(plain) && least > 0 && common - vocabulary.alone(itself) >= least;
			// « c’est a » is « à » at once when the words before leave no doubt, by far.
			if (onlySeldom && !seldom) margin = number(vocabulary, "accent_brief_alone_margin", strength);
			if (contest.score - own < (!vocabulary.knows(contest.word) ? 0 : seldom ? margin / 2 : margin) + late(vocabulary, isLate, strength)) return null;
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
		List<Place> places = new ArrayList<Place>();
		Context alone = new Context("", Context.BREAK, "");
		for (Vocabulary vocabulary : languages) places.add(new Place(vocabulary, alone, new HashMap<String, Integer>()));
		return withAccents(places, lower, null, null, false, false) != null;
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
			// A name is written with its capital: a word without one is no mistake for it. One with a capital may be
			// another name, which no list has.
			if (!capital && vocabulary.isOnlyName(vocabulary.word(word))) continue;
			if (vocabulary.isBareHead(word)) {
				// No answer, but a doubt: « ll » may be « l’ » as well as « il ».
				contest.add(typed, typed, null, place.score(word) - costs.costAt(slot));
				continue;
			}
			if (letters.fold(vocabulary.word(word)).equals(contest.refused)) continue;
			contest.add(vocabulary.word(word), vocabulary.shown(word), Kind.EDIT,
				place.score(word) - costs.costAt(slot) - (isName(vocabulary, word, capital) ? costName : 0));
		}
	}

	/** Whether a word typed with a capital could be this name; where every noun has one, a capital tells nothing. */
	private boolean isName(Vocabulary vocabulary, int word, boolean capital) {
		return capital && capitalNouns == 0 && letters.shape(vocabulary.shown(word)) == Letters.Shape.TITLE;
	}

	/** The words that sound like these letters: « restorant », « farmacie ». */
	private void compareSounds(Place place, String plain, boolean capital, Contest contest) {
		Vocabulary vocabulary = place.vocabulary;
		byte[] itself = Vocabulary.bytes(plain);
		// « daß » is « dass », not « das »: these letters are a word already but for its accents.
		if (vocabulary.foldIs(vocabulary.firstFold(itself), itself)) return;
		for (String[] pair : sounds.get(vocabulary)) {
			for (int way = 0; way < 2; way++) {
				String heard = pair[way];
				for (int at = plain.indexOf(heard); at >= 0; at = plain.indexOf(heard, at + 1)) {
					byte[] meant = Vocabulary.bytes(plain.substring(0, at) + pair[1 - way] + plain.substring(at + heard.length()));
					for (int i = vocabulary.firstFold(meant); vocabulary.foldIs(i, meant); i++) {
						int word = vocabulary.placeAtFold(i);
						if (isName(vocabulary, word, capital) || (!capital && vocabulary.isOnlyName(vocabulary.word(word)))) continue;
						contest.add(vocabulary.word(word), vocabulary.shown(word), Kind.EDIT, place.score(word) - costSound);
					}
				}
			}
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

	/** What these letters write with an apostrophe: two words it joins, or one that holds it (« theres »). */
	private void compareElided(Place place, Context context, String typed, Contest contest) {
		byte[] plain = Vocabulary.bytes(letters.fold(typed));
		for (int i = place.vocabulary.firstFold(plain); place.vocabulary.foldIs(i, plain); i++) {
			int word = place.vocabulary.placeAtFold(i);
			String held = place.vocabulary.word(word);
			if (held.indexOf(Letters.APOSTROPHE) >= 0) contest.add(held, place.vocabulary.shown(word), Kind.ACCENT, place.score(word));
		}
		for (int cut = 1; cut < typed.length(); cut++) {
			split(place, context, typed.substring(0, cut) + Letters.APOSTROPHE, typed.substring(cut), "", false, contest);
		}
	}

	private void split(Place place, Context context, String head, String tail, String between, boolean glued,
			Contest contest) {
		Vocabulary vocabulary = place.vocabulary;
		int first = vocabulary.placeOf(head);
		if (first < 0) return;
		boolean spaced = !between.isEmpty();
		int second = vocabulary.placeOf(tail);
		if (second >= 0 && (spaced || !vocabulary.isOnlyName(tail))) {
			splitAt(place, context, first, second, between, glued, 0, contest);
			return;
		}
		if (spaced) return;
		// « cetait », « lecole »: who leaves the apostrophe out leaves the accents out too, and « Ecole » is no word.
		byte[] plain = Vocabulary.bytes(letters.fold(tail));
		for (int i = vocabulary.firstFold(plain); vocabulary.foldIs(i, plain); i++) {
			int word = vocabulary.placeAtFold(i);
			if (keepsAccents(tail, vocabulary.word(word))) splitAt(place, context, first, word, between, glued, 0, contest);
		}
	}

	private void splitAt(Place place, Context context, int first, int second, String between, boolean glued, int gain,
			Contest contest) {
		Vocabulary vocabulary = place.vocabulary;
		String head = vocabulary.word(first);
		String tail = vocabulary.word(second);
		boolean spaced = !between.isEmpty();
		// « desue » is not « des UE »: initials are typed with their capitals.
		if (letters.shape(vocabulary.shown(second)) == Letters.Shape.UPPER) return;
		String group = glued ? "languages." + vocabulary.language + ".glued" : "correction";
		if (spaced && gain == 0 && Math.min(vocabulary.alone(first), vocabulary.alone(second)) < rules.number(group + ".min_part_score")) return;
		Place start = place.followedBy(tail);
		int after = place.after(context, head).score(second);
		// Both scores are per billion: together they count that twice.
		int score = start.score(first) + after - CERTAIN_SCORE - (spaced ? rules.number(group + ".cost_space") : costApostrophe) + gain;
		contest.add(head + between + tail, vocabulary.shown(first) + between + vocabulary.shown(second), Kind.SPLIT, score);
	}
}
