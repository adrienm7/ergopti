// packages/features/dictionary/src/android/engine/Homophones.java
package ergopti.dictionary;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Collection;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * The words that sound the same in a language: « tu peu » is « tu peux », « il
 * a manger » is « il a mangé ». The hand types one for the other without a slip,
 * so the words around tell them apart with less proof than two unlike ones.
 */
final class Homophones {
	/** The groups of words that allow some endings alone, as context.toml names them. */
	static final String BOUND = "bound";
	static final String AGREED = "agreed";
	/** What a subject and the verb that helps tell of the ending, gender too: « elle est partie ». */
	static final String TOLD = "told";
	/** What an article asks of the word after its noun: « des voitures rouges ». */
	static final String GROUPED = "grouped";
	/** The groups that rules of grammar make. */
	static final List<String> RULES = Arrays.asList(BOUND, AGREED, TOLD, GROUPED);
	/** No ending at all; alone in its list, that of a plural is one too many. */
	private static final String NONE = "-";
	private static final List<String> PLURALS = Arrays.asList("s", "x");

	/** For each language, sets of whole words, then sets of endings that sound the same. */
	private final Map<String, List<List<String>>> words = new HashMap<String, List<List<String>>>();
	private final Map<String, List<List<String>>> endings = new HashMap<String, List<List<String>>>();
	/** The endings only who writes can choose: « je suis arrivé », « je suis arrivée ». */
	private final Map<String, List<List<String>>> chosen = new HashMap<String, List<List<String>>>();
	/** The endings that tell the gender and the number, between which the words before may choose: « elles sont parties ». */
	private final Map<String, List<List<String>>> told = new HashMap<String, List<List<String>>>();
	/** Endings that only a word before calls for, and that are no mistake elsewhere: « las casa », « mit einem neue ». */
	private final Map<String, List<List<String>>> agreedForms = new HashMap<String, List<List<String>>>();
	/** The other endings that make another form of a word: « voiture », « voitures ». */
	private final Map<String, List<List<String>>> other = new HashMap<String, List<List<String>>>();
	/** For each group and language, the endings that alone may follow some words, « é » after « avez »; then those words. */
	private final Map<String, List<List<String>>> allowed = new HashMap<String, List<List<String>>>();
	private final Map<String, List<List<String>>> binding = new HashMap<String, List<List<String>>>();
	/** What may stand between such a word and the one it binds. */
	private final Map<String, List<String>> between = new HashMap<String, List<String>>();
	/** The subjects that a question puts after such a word: « as-tu mangé ». */
	private final Map<String, List<String>> subjects = new HashMap<String, List<String>>();
	/** The articles that are pronouns too: « les voitures », « je les mange ». */
	private final Map<String, List<String>> articles = new HashMap<String, List<String>>();
	/** The pronouns that stand between a subject and its verb. */
	private final Map<String, List<String>> pronouns = new HashMap<String, List<String>>();
	/** The words that agree with nothing, though they could: « elle est fort jolie ». */
	private final Map<String, List<String>> unchanged = new HashMap<String, List<String>>();
	/** The endings a participle takes from what was named before it, after these words: « les photos que j’ai prises ». */
	private final Map<String, List<String>> objectEndings = new HashMap<String, List<String>>();
	private final Map<String, List<String>> objectBy = new HashMap<String, List<String>>();
	private final Map<String, List<String>> objectNotAfter = new HashMap<String, List<String>>();
	/** The letters a word keeps when its ending changes. */
	private final int stem;
	private final Subjects nouns;

	Homophones(Rules rules, Collection<Vocabulary> languages, Subjects nouns) {
		this.nouns = nouns;
		stem = rules.number("correction.min_stem");
		for (Vocabulary vocabulary : languages) {
			words.put(vocabulary.language, sets(rules, "languages." + vocabulary.language + ".homophones"));
			endings.put(vocabulary.language, sets(rules, "languages." + vocabulary.language + ".silent_endings"));
			chosen.put(vocabulary.language, sets(rules, "languages." + vocabulary.language + ".chosen_endings"));
			agreedForms.put(vocabulary.language, sets(rules, "languages." + vocabulary.language + ".agreed_forms"));
			told.put(vocabulary.language, sets(rules, "languages." + vocabulary.language + ".told_endings"));
			other.put(vocabulary.language, sets(rules, "languages." + vocabulary.language + ".other_endings"));
			for (String group : new String[] { BOUND, AGREED }) {
				String named = "languages." + vocabulary.language + "." + group;
				allowed.put(named, sets(rules, named + "_endings"));
				binding.put(named, sets(rules, named + "_by"));
				if (allowed.get(named).size() != binding.get(named).size()) throw new IllegalArgumentException(named + ": as many endings as words");
			}
			between.put(vocabulary.language, Arrays.asList(rules.texts("languages." + vocabulary.language + ".between")));
			pronouns.put(vocabulary.language, Arrays.asList(rules.texts("languages." + vocabulary.language + ".conjugation_between")));
			objectEndings.put(vocabulary.language, Arrays.asList(rules.texts("languages." + vocabulary.language + ".object_endings")));
			objectBy.put(vocabulary.language, Arrays.asList(rules.texts("languages." + vocabulary.language + ".object_by")));
			objectNotAfter.put(vocabulary.language, Arrays.asList(rules.texts("languages." + vocabulary.language + ".object_not_after")));
			unchanged.put(vocabulary.language, Arrays.asList(rules.texts("languages." + vocabulary.language + ".told_not")));
			subjects.put(vocabulary.language, Arrays.asList(rules.texts("languages." + vocabulary.language + ".subjects")));
			articles.put(vocabulary.language, Arrays.asList(rules.texts("languages." + vocabulary.language + ".articles")));
		}
	}

	/** « ["a à", "ces ses"] »: one text for each set; a dash is an ending of no letter. */
	private static List<List<String>> sets(Rules rules, String key) {
		List<List<String>> sets = new ArrayList<List<String>>();
		for (String set : rules.texts(key)) sets.add(Arrays.asList(set.split(" ")));
		return sets;
	}

	/** The words of a vocabulary that the language names as mixed up with this one: « sa » and « ça ». */
	Set<String> mixed(Vocabulary vocabulary, String word) {
		Set<String> found = new LinkedHashSet<String>();
		for (List<String> set : words.get(vocabulary.language)) if (set.contains(word)) found.addAll(set);
		return others(found, vocabulary, word);
	}

	/** The words of a vocabulary that sound like this one, but for an ending nobody hears. */
	Set<String> endings(Vocabulary vocabulary, String word) {
		Set<String> found = ending(endings, vocabulary, word, stem);
		found.removeAll(chosen(vocabulary, word));
		return found;
	}

	/** Those that differ by an ending only who writes can choose. */
	Set<String> chosen(Vocabulary vocabulary, String word) {
		return ending(chosen, vocabulary, word, stem);
	}

	/** The other forms of a word: its plural, its gender. */
	Set<String> others(Vocabulary vocabulary, String word) {
		Set<String> found = ending(other, vocabulary, word, stem);
		found.addAll(ending(told, vocabulary, word, stem));
		found.addAll(chosen(vocabulary, word));
		return found;
	}

	/**
	 * The words that sound like this one with the only ending the word before allows: « vous avez manger » is « mangé ».
	 *
	 * @param group BOUND for the verbs that help another one, AGREED for « tu », « ils », « des ».
	 */
	Set<String> after(Context context, String group, Vocabulary vocabulary, String word) {
		Set<String> found = new LinkedHashSet<String>();
		List<String> small = between.get(vocabulary.language);
		// « on les dé… »: a word that stands between them is not the bound one.
		if (small.contains(word)) return found;
		int at = small.contains(context.second) ? 1 : 0;
		boolean isNear = isArticle(vocabulary, context);
		if (isNear) at = 0;
		boolean isGroup = group.equals(GROUPED);
		if (subjects.get(vocabulary.language).contains(context.second) && binds(context.first, vocabulary)) {
			if (group.equals(AGREED) || isGroup) return found;
			at = 1;
		}
		boolean asksTold = group.equals(TOLD);
		if (asksTold && unchanged.get(vocabulary.language).contains(word)) return found;
		// « il est en mauvaise posture »: a pronoun stands before its verb, so this one is none.
		if (asksTold && pronouns.get(vocabulary.language).contains(context.second)) return found;
		String named = "languages." + vocabulary.language + "." + (asksTold ? BOUND : isGroup ? AGREED : group);
		String binder = context.back(at);
		// « des voitures rouge »: what the article asks of the noun, it asks of what follows the noun.
		if (isGroup) {
			if (at > 0 || !nouns.isPluralGroup(vocabulary, context)) return found;
			binder = context.first;
			isNear = true;
		}
		// « elle est parti » tells more than « est » alone, gender too: the most words named together say it.
		boolean isTold = false;
		String[] names = isNear ? new String[] { binder } : nouns.names(vocabulary, context, at);
		for (int i = names.length - 1; i > 0 && !isTold; i--) {
			if (group.equals(AGREED) && isNamed(binding.get("languages." + vocabulary.language + "." + BOUND), names[i])) return found;
			isTold = isNamed(binding.get(named), names[i]);
			if (isTold) binder = names[i];
		}
		if (isTold != asksTold && !group.equals(AGREED)) return found;
		// The gender and the number are told together, by endings that need not sound alike: « petit », « petite ».
		Set<String> alike = asksTold ? toldOf(vocabulary, word) : endings(vocabulary, word);
		if (!asksTold) alike.addAll(ending(agreedForms, vocabulary, word, stem));
		// « née » keeps one letter of its stem, but « que » is not « qu ».
		if (asksTold) for (java.util.Iterator<String> i = alike.iterator(); i.hasNext(); ) if (i.next().length() <= stem) i.remove();
		for (int i = 0; i < binding.get(named).size(); i++) {
			List<String> endings = allowed.get(named).get(i);
			if (!binding.get(named).get(i).contains(binder)) continue;
			if (endings.contains(NONE)) {
				if (!endsWithAny(word, PLURALS)) continue;
				// « un chiens »: the ending is one too many, and nothing takes its place.
				for (String other : alike) if (word.startsWith(other) && !endsWithAny(other, PLURALS)) found.add(other);
			} else if (!endsWithAny(word, endings)) {
				for (String other : alike) if (endsWithAny(other, endings) && (!isGroup || other.startsWith(word))) found.add(other);
			}
		}
		return found;
	}

	/** Whether a participle agrees with what was named before its subject: « les photos que j’ai prises » is no « pris ». */
	boolean agreesWithObject(Vocabulary vocabulary, Context context, String word) {
		if (!endsWithAny(word, objectEndings.get(vocabulary.language))) return false;
		String[] names = nouns.names(vocabulary, context, 0);
		for (int i = 1; i < names.length; i++) {
			// « parce qu’on a fait »: these name nothing.
			if (objectBy.get(vocabulary.language).contains(names[i])) return !objectNotAfter.get(vocabulary.language).contains(context.back(i + 1));
		}
		return false;
	}

	/** Whether the word before is « les » before a noun, and not after a subject: « je les mange ». */
	private boolean isArticle(Vocabulary vocabulary, Context context) {
		String before = context.first;
		return articles.get(vocabulary.language).contains(context.second) && !between.get(vocabulary.language).contains(before)
			&& !subjects.get(vocabulary.language).contains(before);
	}

	/** Whether a word is a verb that helps another one. */
	private boolean binds(String word, Vocabulary vocabulary) {
		return isNamed(binding.get("languages." + vocabulary.language + "." + BOUND), word);
	}

	private static boolean isNamed(List<List<String>> sets, String word) {
		for (List<String> set : sets) if (set.contains(word)) return true;
		return false;
	}

	private static boolean endsWithAny(String word, List<String> endings) {
		for (String ending : endings) if (word.endsWith(ending)) return true;
		return false;
	}

	private Set<String> ending(Map<String, List<List<String>>> sets, Vocabulary vocabulary, String word, int least) {
		return ending(sets.get(vocabulary.language), vocabulary, word, least);
	}

	/** The other genders and numbers of a word, by the first line that gives one: « pris » is « prises », not « pries ». */
	private Set<String> toldOf(Vocabulary vocabulary, String word) {
		for (List<String> set : told.get(vocabulary.language)) {
			Set<String> found = ending(Collections.singletonList(set), vocabulary, word, 1);
			if (!found.isEmpty()) return found;
		}
		return new LinkedHashSet<String>();
	}

	private static Set<String> ending(List<List<String>> sets, Vocabulary vocabulary, String word, int least) {
		Set<String> found = new LinkedHashSet<String>();
		for (List<String> set : sets) {
			for (String ending : set) {
				String end = ending.equals(NONE) ? "" : ending;
				if (!word.endsWith(end) || word.length() - end.length() < least) continue;
				String start = word.substring(0, word.length() - end.length());
				for (String other : set) found.add(start + (other.equals(NONE) ? "" : other));
			}
		}
		return others(found, vocabulary, word);
	}

	private static Set<String> others(Set<String> found, Vocabulary vocabulary, String word) {
		found.remove(word);
		for (java.util.Iterator<String> i = found.iterator(); i.hasNext(); ) if (vocabulary.placeOf(i.next()) < 0) i.remove();
		return found;
	}
}
