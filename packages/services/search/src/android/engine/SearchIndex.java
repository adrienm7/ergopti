package ergopti.search;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Finds what someone means in a list of entries, as index.js and search.js do: the same cases hold the three ports. Read
 * once, then asked for each letter typed. To be made when a search opens, not before.
 */
public final class SearchIndex {

	/** The scores are given with this many steps, so that the ports agree. */
	private static final double STEPS = 10000;
	private static final String[] FIELDS = { "title", "synonyms", "keywords", "description", "section" };
	private static final int TITLE = 0,
		SYNONYMS = 1,
		DESCRIPTION = 3;

	/** A written word, once for each language. */
	static final class Word {

		final int at;
		final String text, stem, sound;
		final boolean empty;
		private int entries;
		private int lastEntry = -1;
		private double weight;

		private Word(int at, String text, Language language) {
			this.at = at;
			this.text = text;
			stem = SearchText.stem(text, language);
			sound = SearchText.sound(text, language);
			empty = language.empty.contains(text);
		}
	}

	/** A typed word. */
	static final class Typed {

		final String text, stem, sound;
		final boolean isLast, empty;
		private double weight;
		private SearchWords.Answer[] answers;

		private Typed(String text, boolean isLast, Language language) {
			this.text = text;
			this.isLast = isLast;
			stem = SearchText.stem(text, language);
			sound = SearchText.sound(text, language);
			empty = language.empty.contains(text);
		}
	}

	private static final class Phrase {

		final int field;
		final Word[] words;
		final List<SearchText.Token> tokens;
		double weight;

		Phrase(int field, Word[] words, List<SearchText.Token> tokens) {
			this.field = field;
			this.words = words;
			this.tokens = tokens;
		}
	}

	private static final class Entry {

		final String id;
		final int order;
		final List<Phrase> phrases = new ArrayList<Phrase>();

		Entry(String id, int order) {
			this.id = id;
			this.order = order;
		}
	}

	private static final class Group {

		final String code;
		final Language language;
		final Map<String, Word> byText = new HashMap<String, Word>();
		final List<Word> words = new ArrayList<Word>();
		final List<Entry> entries = new ArrayList<Entry>();

		Group(String code) {
			this.code = code;
			language = SearchData.language(code);
		}

		private Word word(String text) {
			Word known = byText.get(text);
			if (known != null) return known;
			Word word = new Word(words.size(), text, language);
			byText.put(text, word);
			words.add(word);
			return word;
		}

		private void add(Entry entry, int field, String text) {
			List<SearchText.Token> tokens = SearchText.split(text);
			if (tokens.isEmpty()) return;
			Word[] said = new Word[tokens.size()];
			for (int i = 0; i < said.length; i++) {
				said[i] = word(tokens.get(i).text);
				if (said[i].lastEntry != entry.order) said[i].entries++;
				said[i].lastEntry = entry.order;
			}
			entry.phrases.add(new Phrase(field, said, tokens));
		}

		private void add(SearchEntry given, int order) {
			Entry entry = new Entry(given.id, order);
			add(entry, TITLE, given.title);
			for (String text : given.synonyms) add(entry, SYNONYMS, text);
			for (String text : given.keywords) add(entry, SYNONYMS + 1, text);
			add(entry, DESCRIPTION, given.description);
			add(entry, DESCRIPTION + 1, given.section);
			entries.add(entry);
		}

		/** Weighs the words, then the phrases, once every entry is known. */
		private void weigh() {
			for (Word word : words) word.weight = word.empty
				? SearchData.EMPTY_WEIGHT
				: 1 / Math.sqrt(1 + (word.entries - 1) / (double) SearchData.COMMON_FROM);
			for (Entry entry : entries) for (Phrase phrase : entry.phrases) for (Word word : phrase.words) phrase.weight +=
				word.weight;
		}
	}

	/** What answered one typed word best in an entry. */
	private static final class Best {

		final double value;
		final String kind;
		final int field;

		Best(double value, String kind, int field) {
			this.value = value;
			this.kind = kind;
			this.field = field;
		}
	}

	private static final class Hit {

		final Group group;
		final Entry entry;
		final double score;
		final Typed[] typed;
		final Best[] best;

		Hit(Group group, Entry entry, double score, Typed[] typed, Best[] best) {
			this.group = group;
			this.entry = entry;
			this.score = score;
			this.typed = typed;
			this.best = best;
		}
	}

	private final Map<String, Group> groups = new LinkedHashMap<String, Group>();
	private final Map<Character, String> near;

	public SearchIndex(List<SearchEntry> entries) {
		this(entries, Collections.<Character, String>emptyMap());
	}

	/** @param near The letters around each letter of the layout in use: a slip onto one of them counts less. */
	public SearchIndex(List<SearchEntry> entries, Map<Character, String> near) {
		this.near = near;
		for (int i = 0; i < entries.size(); i++) {
			SearchEntry entry = entries.get(i);
			Group group = groups.get(entry.language);
			if (group == null) groups.put(entry.language, group = new Group(entry.language));
			group.add(entry, i);
		}
		for (Group group : groups.values()) group.weigh();
	}

	/** The entries that answer, the best first; the order of the entries settles a tie. */
	public List<SearchResult> search(String query) {
		return search(query, SearchData.LIMIT);
	}

	public List<SearchResult> search(String query, int limit) {
		List<Hit> hits = new ArrayList<Hit>();
		for (Group group : groups.values()) search(query, group, hits);
		Collections.sort(
			hits,
			new Comparator<Hit>() {
				public int compare(Hit a, Hit b) {
					int by = Double.compare(b.score, a.score);
					return by != 0 ? by : a.entry.order - b.entry.order;
				}
			}
		);
		List<SearchResult> results = new ArrayList<SearchResult>();
		Set<String> seen = new HashSet<String>();
		for (Hit hit : hits) {
			if (results.size() == limit) break;
			if (seen.add(hit.entry.id)) results.add(shown(hit));
		}
		return results;
	}

	private static void keep(SearchWords.Answer[] answers, Word word, SearchWords.Answer found) {
		if (answers[word.at] == null || found.value > answers[word.at].value) answers[word.at] = found;
	}

	/** What the vocabulary answers to one typed word; slips only when nothing answers it as it is. */
	private SearchWords.Answer[] answers(Typed typed, Group group) {
		SearchWords.Answer[] answers = new SearchWords.Answer[group.words.size()];
		boolean whole = false;
		for (Word word : group.words) {
			SearchWords.Answer found = SearchWords.match(typed, word);
			if (found == null) continue;
			answers[word.at] = found;
			whole |= !found.kind.equals("slip");
		}
		if (whole) return answers;
		for (Word word : group.words) {
			SearchWords.Answer found = SearchWords.matchSlip(typed, word, near);
			if (found != null) keep(answers, word, found);
		}
		cut(typed.text, group, answers);
		return answers;
	}

	/** Two written words typed as one: each answers it. */
	private static void cut(String typed, Group group, SearchWords.Answer[] answers) {
		for (int at = SearchData.PART_FROM; at <= typed.length() - SearchData.PART_FROM; at++) {
			Word left = group.byText.get(typed.substring(0, at)),
				right = group.byText.get(typed.substring(at));
			if (left == null || right == null) continue;
			SearchWords.Answer found = new SearchWords.Answer(SearchData.JOINED, "word");
			keep(answers, left, found);
			keep(answers, right, found);
		}
	}

	private static double weight(Typed typed, Group group) {
		if (typed.empty) return SearchData.EMPTY_WEIGHT;
		Word known = group.byText.get(typed.text);
		if (known != null) return known.weight;
		double best = 0,
			weight = SearchData.UNKNOWN_WEIGHT;
		for (int i = 0; i < typed.answers.length; i++) {
			if (typed.answers[i] == null || typed.answers[i].value <= best) continue;
			best = typed.answers[i].value;
			weight = group.words.get(i).weight;
		}
		return weight;
	}

	private Typed[] prepare(String query, Group group) {
		List<SearchText.Token> tokens = SearchText.split(query);
		Typed[] typed = new Typed[tokens.size()];
		for (int i = 0; i < typed.length; i++) {
			boolean isLast = i == typed.length - 1 && tokens.get(i).end == query.length();
			typed[i] = new Typed(tokens.get(i).text, isLast, group.language);
			typed[i].answers = answers(typed[i], group);
		}
		// Two typed words that are one written word answer it together.
		for (int i = 0; i + 1 < typed.length; i++) {
			Word word = group.byText.get(typed[i].text + typed[i + 1].text);
			if (word == null) continue;
			SearchWords.Answer found = new SearchWords.Answer(SearchData.JOINED, "word");
			keep(typed[i].answers, word, found);
			keep(typed[i + 1].answers, word, found);
		}
		for (Typed one : typed) one.weight = weight(one, group);
		return typed;
	}

	/** What one text answers: its part of the query, and the part of the text that is asked. */
	private static double score(Phrase phrase, Typed[] typed, double whole, Best[] best) {
		double field = SearchData.FIELDS[phrase.field],
			answered = 0,
			covered = 0;
		double[] said = new double[phrase.words.length];
		for (int place = 0; place < typed.length; place++) {
			double top = 0;
			for (int i = 0; i < said.length; i++) {
				SearchWords.Answer found = typed[place].answers[phrase.words[i].at];
				if (found == null) continue;
				said[i] = Math.max(said[i], found.value);
				top = Math.max(top, found.value);
				double value = found.value * field;
				if (best[place] == null || value > best[place].value) best[place] = new Best(value, found.kind, phrase.field);
			}
			answered += top * typed[place].weight;
		}
		for (int i = 0; i < said.length; i++) covered += said[i] * phrase.words[i].weight;
		double share = SearchData.COVER_LEAST + (1 - SearchData.COVER_LEAST) * (covered / phrase.weight);
		return field * (answered / whole) * share;
	}

	private void search(String query, Group group, List<Hit> hits) {
		Typed[] typed = prepare(query, group);
		if (typed.length == 0) return;
		double whole = 0;
		for (Typed one : typed) whole += one.weight;
		for (Entry entry : group.entries) {
			Best[] best = new Best[typed.length];
			double phrase = 0,
				together = 0;
			for (Phrase one : entry.phrases) phrase = Math.max(phrase, score(one, typed, whole, best));
			for (int i = 0; i < typed.length; i++) if (best[i] != null) together += best[i].value * typed[i].weight;
			double value = SearchData.PHRASE_SHARE * phrase + (1 - SearchData.PHRASE_SHARE) * (together / whole),
				score = Math.floor(value * STEPS + 0.5) / STEPS;
			if (score >= SearchData.SHOWN_FROM) hits.add(new Hit(group, entry, score, typed, best));
		}
	}

	/** What the caller gets of an answer: sure when it is worth enough and answers most of the words that say something. */
	private static SearchResult shown(Hit hit) {
		List<SearchResult.Reason> reasons = new ArrayList<SearchResult.Reason>();
		int asks = 0;
		for (int i = 0; i < hit.typed.length; i++) {
			Best found = hit.best[i];
			if (hit.typed[i].empty) continue;
			asks++;
			if (found == null) continue;
			String kind = found.field == SYNONYMS ? "synonym" : found.kind;
			reasons.add(new SearchResult.Reason(hit.typed[i].text, kind, FIELDS[found.field]));
		}
		return new SearchResult(
			hit.entry.id,
			hit.group.code,
			hit.score,
			hit.score >= SearchData.SURE_FROM && reasons.size() >= SearchData.SURE_SHARE * asks,
			reasons,
			places(hit, TITLE),
			places(hit, DESCRIPTION)
		);
	}

	private static List<int[]> places(Hit hit, int field) {
		List<int[]> places = new ArrayList<int[]>();
		for (Phrase phrase : hit.entry.phrases) {
			if (phrase.field != field) continue;
			for (int i = 0; i < phrase.words.length; i++) for (Typed one : hit.typed) {
				if (one.empty || one.answers[phrase.words[i].at] == null) continue;
				places.add(new int[] { phrase.tokens.get(i).start, phrase.tokens.get(i).end });
				break;
			}
		}
		return places;
	}
}
