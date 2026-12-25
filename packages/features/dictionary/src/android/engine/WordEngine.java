// packages/features/dictionary/src/android/engine/WordEngine.java
package ergopti.dictionary;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Predicts, completes and corrects words from the ones before them. One
 * ranking serves the three: the score of a word in its context, minus what the
 * mistakes between it and the typed letters cost. Not for the main thread of
 * an app: a caller asks from its own and drops an answer that comes late.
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

	private final Letters letters;
	private final Rules rules;
	private final List<Vocabulary> languages;
	private final List<Vocabulary> guards;
	private final UserWords user;
	/** Names left out of the word data because its authors overuse them: known, never offered. */
	private final Set<String> names = new HashSet<>();
	private KeyNeighbours neighbours;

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
	}

	/** The layout or its shape changed. */
	public void setNeighbours(KeyNeighbours changed) {
		neighbours = changed;
	}

	// ======= Ranking =======

	/** The words before, looked up once per question. */
	private final class Place {
		final Vocabulary vocabulary;
		final Vocabulary.Followers pair;
		final Vocabulary.Followers triple;
		final String before;

		Place(Vocabulary vocabulary, Context context) {
			this.vocabulary = vocabulary;
			before = context.second;
			pair = vocabulary.after(context.second);
			triple = vocabulary.after(context.first, context.second);
		}

		int score(int place) {
			int step = rules.number("ranking.fallback_cost");
			int lost = triple == null ? 0 : step;
			int best = vocabulary.alone(place) - step - lost;
			if (triple != null) best = Math.max(best, triple.scoreOf(place));
			if (pair != null) best = Math.max(best, pair.scoreOf(place) - lost);
			String word = vocabulary.word(place);
			int alone = user.extraOf(word);
			return withPair(before, word, alone < 0 ? best : best + rules.number("learning.gain") + alone);
		}
	}

	private int scoreOfNewWord(String before, String word) {
		return withPair(before, word, rules.number("learning.new_word_score") + user.extraOf(word));
	}

	/** A pair the user types often is likely, whatever the word data say. */
	private int withPair(String before, String word, int score) {
		int paired = user.extraOf(before, word);
		return paired < 0 ? score : Math.max(score, rules.number("learning.pair_score") + paired);
	}

	// ======= Suggestions =======

	private static final class Offers {
		final Map<String, Suggestion> best = new HashMap<>();

		void add(String word, String shown, int score) {
			Suggestion known = best.get(word);
			if (known == null || known.score < score) best.put(word, new Suggestion(shown, score));
		}
	}

	/**
	 * The words to offer, best first: the next word after a space, else the
	 * endings of the typed letters, a mistake among them forgiven.
	 */
	public List<Suggestion> suggest(Context context, Rules.Strength strength) {
		List<Suggestion> none = new ArrayList<>();
		String typed = letters.toLower(context.typed);
		Letters.Shape shape = letters.shape(context.typed);
		if (typed == null || shape == Letters.Shape.MIXED) return none;
		Offers offers = new Offers();
		for (Vocabulary vocabulary : languages) {
			Place place = new Place(vocabulary, context);
			if (typed.isEmpty()) offerNext(place, offers);
			else offerEndings(place, typed, offers);
		}
		offerLearned(context, typed, offers);
		offers.best.remove(typed);
		if (typed.isEmpty() && context.startsSentence()) shape = Letters.Shape.TITLE;
		int least = rules.number("suggestion.min_score", strength);
		List<Map.Entry<String, Suggestion>> ranked = new ArrayList<>(offers.best.entrySet());
		ranked.sort((a, b) -> a.getValue().score != b.getValue().score
			? b.getValue().score - a.getValue().score : a.getKey().compareTo(b.getKey()));
		for (Map.Entry<String, Suggestion> entry : ranked) {
			Suggestion offer = entry.getValue();
			if (none.size() == rules.number("suggestion.count") || offer.score < least) break;
			// A single capital typed so far is the start of a name or a sentence, not of capitals.
			none.add(new Suggestion(letters.write(offer.text, shape), offer.score));
		}
		return none;
	}

	private void offer(Place place, int word, int cost, Offers offers) {
		Vocabulary vocabulary = place.vocabulary;
		offers.add(vocabulary.word(word), vocabulary.shown(word), place.score(word) - cost);
	}

	private void offerNext(Place place, Offers offers) {
		if (place.triple != null) for (int word : place.triple.words) offer(place, word, 0, offers);
		if (place.pair != null) for (int word : place.pair.words) offer(place, word, 0, offers);
		int top = Math.min(TOP_WORDS, place.vocabulary.predictedCount());
		for (int word = 0; word < top; word++) offer(place, word, 0, offers);
	}

	private void offerEndings(Place place, String typed, Offers offers) {
		offerStarting(place, typed, letters.fold(typed), 0, offers);
		if (typed.length() < rules.number("suggestion.min_length_mistake")) return;
		Map<String, Integer> variants = new HashMap<>();
		collectEdits(typed, place.vocabulary.alphabet(), (word, cost) -> variants.merge(letters.fold(word), cost, Math::min));
		String plain = letters.fold(typed);
		for (Map.Entry<String, Integer> variant : variants.entrySet()) {
			if (variant.getKey().equals(plain)) continue;
			offerStarting(place, null, variant.getKey(), variant.getValue(), offers);
		}
	}

	private void offerStarting(Place place, String typed, String prefix, int cost, Offers offers) {
		Vocabulary vocabulary = place.vocabulary;
		if (prefix.isEmpty()) return;
		int best = -1;
		for (int i = vocabulary.firstFold(prefix); i < vocabulary.foldCount(); i++) {
			if (!vocabulary.fold(i).startsWith(prefix)) break;
			int word = vocabulary.placeAtFold(i);
			if (typed != null && !keepsAccents(typed, vocabulary.word(word))) continue;
			// A mistaken start gives one word, its best: the bar is for the likely ones.
			if (typed != null) offer(place, word, cost, offers);
			else if (best < 0 || place.score(word) > place.score(best)) best = word;
		}
		if (best >= 0) offer(place, best, cost, offers);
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

	private void offerLearned(Context context, String typed, Offers offers) {
		String prefix = letters.fold(typed);
		List<String> found = typed.isEmpty() ? user.after(context.second) : user.startingWith(prefix);
		for (String word : found) {
			boolean listed = false;
			for (Vocabulary vocabulary : languages) {
				int place = vocabulary.placeOf(word);
				if (place < 0) continue;
				listed = true;
				offer(new Place(vocabulary, context), place, 0, offers);
			}
			if (!listed && user.knows(word)) offers.add(word, word, scoreOfNewWord(context.second, word));
		}
	}

	// ======= Correction =======

	private interface Edit {
		void found(String word, int cost);
	}

	/** Every spelling one mistake away, with what the mistake costs. */
	private void collectEdits(String word, String alphabet, Edit edit) {
		int neighbour = rules.number("correction.cost_neighbour");
		int doubled = rules.number("correction.cost_doubled");
		int swapped = rules.number("correction.cost_swapped");
		int missing = rules.number("correction.cost_missing");
		int other = rules.number("correction.cost_other");
		int n = word.length();
		for (int i = 0; i < n; i++) {
			char c = word.charAt(i);
			char before = i > 0 ? word.charAt(i - 1) : 0;
			char after = i + 1 < n ? word.charAt(i + 1) : 0;
			String head = word.substring(0, i);
			String tail = word.substring(i + 1);
			boolean slipped = neighbours.touching(c, before) || neighbours.touching(c, after);
			edit.found(head + tail, c == before || c == after ? doubled : slipped ? neighbour : other);
			if (after != 0 && c != after) edit.found(head + after + c + word.substring(i + 2), swapped);
			for (int k = 0; k < alphabet.length(); k++) {
				char letter = alphabet.charAt(k);
				if (letter == c) continue;
				boolean near = neighbours.touching(c, letter) || letters.sameBase(c, letter);
				edit.found(head + letter + tail, near ? neighbour : other);
			}
		}
		for (int i = 0; i <= n; i++) {
			char before = i > 0 ? word.charAt(i - 1) : 0;
			char after = i < n ? word.charAt(i) : 0;
			for (int k = 0; k < alphabet.length(); k++) {
				char letter = alphabet.charAt(k);
				edit.found(word.substring(0, i) + letter + word.substring(i),
					letter == before || letter == after ? doubled : missing);
			}
		}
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
	private static final class Contest {
		String word;
		String shown;
		Kind kind;
		int score = Integer.MIN_VALUE;
		int second = Integer.MIN_VALUE;

		void add(String candidate, String display, Kind reason, int value) {
			if (candidate.equals(word)) {
				score = Math.max(score, value);
			} else if (value > score || (value == score && candidate.compareTo(word) < 0)) {
				second = score;
				word = candidate;
				shown = display;
				kind = reason;
				score = value;
			} else second = Math.max(second, value);
		}
	}

	/** What a finished word should have been, or null to leave it alone. */
	public Correction correct(Context context, Rules.Strength strength) {
		String typed = letters.toLower(context.typed);
		Letters.Shape shape = letters.shape(context.typed);
		if (typed == null || typed.length() < rules.number("correction.min_word_length")) return null;
		// A capital inside a sentence is a name.
		if (shape == Letters.Shape.MIXED || (shape == Letters.Shape.TITLE && !context.startsSentence())) return null;
		if (typed.indexOf(Letters.APOSTROPHE) >= 0 || knows(typed)) return null;

		Contest contest = new Contest();
		String plain = letters.fold(typed);
		for (Vocabulary vocabulary : languages) {
			String accented = vocabulary.accented(plain);
			int place = accented == null ? -1 : vocabulary.placeOf(accented);
			if (place >= 0) contest.add(accented, accented, Kind.ACCENT, vocabulary.alone(place));
			else if (accented != null) contest.add(accented, accented, Kind.ACCENT, 0);
		}
		if (contest.word != null) return new Correction(letters.write(contest.shown, shape), contest.kind);
		// Short capitals are initials more often than a mistake.
		if (shape == Letters.Shape.UPPER) return null;

		for (Vocabulary vocabulary : languages) {
			Place place = new Place(vocabulary, context);
			compareSameLetters(place, plain, contest);
			compareEdits(place, typed, contest);
			compareSplits(place, context, typed, contest);
		}
		if (contest.word == null || contest.score < rules.number("correction.min_score")) return null;
		boolean close = contest.second != Integer.MIN_VALUE
			&& contest.score - contest.second < rules.number("correction.margin", strength);
		return close ? null : new Correction(letters.write(contest.shown, shape), contest.kind);
	}

	/** The words that differ by accents or an apostrophe alone. */
	private void compareSameLetters(Place place, String plain, Contest contest) {
		Vocabulary vocabulary = place.vocabulary;
		for (int i = vocabulary.firstFold(plain); i < vocabulary.foldCount() && vocabulary.fold(i).equals(plain); i++) {
			int word = vocabulary.placeAtFold(i);
			contest.add(vocabulary.word(word), vocabulary.shown(word), Kind.ACCENT, place.score(word));
		}
	}

	private void compareEdits(Place place, String typed, Contest contest) {
		Vocabulary vocabulary = place.vocabulary;
		Map<Integer, Integer> found = new HashMap<>();
		collectEdits(typed, vocabulary.alphabet(), (word, cost) -> {
			int known = vocabulary.placeOf(word);
			if (known >= 0) found.merge(known, cost, Math::min);
		});
		for (Map.Entry<Integer, Integer> entry : found.entrySet()) {
			int word = entry.getKey();
			contest.add(vocabulary.word(word), vocabulary.shown(word), Kind.EDIT, place.score(word) - entry.getValue());
		}
	}

	/** Two words typed without their space, or with a key beside the space bar. */
	private void compareSplits(Place place, Context context, String typed, Contest contest) {
		int shortest = rules.number("correction.min_part_length");
		for (int cut = 1; cut < typed.length(); cut++) {
			String head = typed.substring(0, cut);
			split(place, head + Letters.APOSTROPHE, typed.substring(cut), "", 0, contest);
			if (cut < shortest) continue;
			if (typed.length() - cut >= shortest) split(place, head, typed.substring(cut), " ", shortest, contest);
			if (typed.length() - cut - 1 >= shortest && neighbours.besideSpace(typed.charAt(cut))) {
				split(place, head, typed.substring(cut + 1), " ", shortest, contest);
			}
		}
	}

	private void split(Place place, String head, String tail, String between, int shortest, Contest contest) {
		Vocabulary vocabulary = place.vocabulary;
		int first = vocabulary.placeOf(head);
		int second = vocabulary.placeOf(tail);
		if (first < 0 || second < 0) return;
		int least = rules.number("correction.min_part_score");
		if (shortest > 0 && (vocabulary.alone(first) < least || vocabulary.alone(second) < least)) return;
		int after = new Place(vocabulary, new Context(place.before, head, "")).score(second);
		// Both scores are per billion: together they count that twice.
		int score = place.score(first) + after - CERTAIN_SCORE;
		int cost = shortest > 0 ? rules.number("correction.cost_space") : rules.number("correction.cost_apostrophe");
		contest.add(head + between + tail, vocabulary.shown(first) + between + vocabulary.shown(second), Kind.SPLIT,
			score - cost);
	}
}
