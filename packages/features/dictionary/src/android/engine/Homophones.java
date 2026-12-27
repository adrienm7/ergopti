// packages/features/dictionary/src/android/engine/Homophones.java
package ergopti.dictionary;

import java.util.ArrayList;
import java.util.Arrays;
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
	/** Joins two words that bind together: « elle_est ». */
	private static final char PAIR = '_';
	/** No ending at all; alone in its list, that of a plural is one too many. */
	private static final String NONE = "-";
	private static final List<String> PLURALS = Arrays.asList("s", "x");

	/** For each language, sets of whole words, then sets of endings that sound the same. */
	private final Map<String, List<List<String>>> words = new HashMap<String, List<List<String>>>();
	private final Map<String, List<List<String>>> endings = new HashMap<String, List<List<String>>>();
	/** The endings only who writes can choose: « je suis arrivé », « je suis arrivée ». */
	private final Map<String, List<List<String>>> chosen = new HashMap<String, List<List<String>>>();
	/** For each group and language, the endings that alone may follow some words, « é » after « avez »; then those words. */
	private final Map<String, List<List<String>>> allowed = new HashMap<String, List<List<String>>>();
	private final Map<String, List<List<String>>> binding = new HashMap<String, List<List<String>>>();
	/** What may stand between such a word and the one it binds. */
	private final Map<String, List<String>> between = new HashMap<String, List<String>>();
	/** The subjects that a question puts after such a word: « as-tu mangé ». */
	private final Map<String, List<String>> subjects = new HashMap<String, List<String>>();
	/** The articles that are pronouns too: « les voitures », « je les mange ». */
	private final Map<String, List<String>> articles = new HashMap<String, List<String>>();
	/** The letters a word keeps when its ending changes. */
	private final int stem;

	Homophones(Rules rules, Collection<Vocabulary> languages) {
		stem = rules.number("correction.min_stem");
		for (Vocabulary vocabulary : languages) {
			words.put(vocabulary.language, sets(rules, "languages." + vocabulary.language + ".homophones"));
			endings.put(vocabulary.language, sets(rules, "languages." + vocabulary.language + ".silent_endings"));
			chosen.put(vocabulary.language, sets(rules, "languages." + vocabulary.language + ".chosen_endings"));
			for (String group : new String[] { BOUND, AGREED }) {
				String named = "languages." + vocabulary.language + "." + group;
				allowed.put(named, sets(rules, named + "_endings"));
				binding.put(named, sets(rules, named + "_by"));
				if (allowed.get(named).size() != binding.get(named).size()) throw new IllegalArgumentException(named + ": as many endings as words");
			}
			between.put(vocabulary.language, Arrays.asList(rules.texts("languages." + vocabulary.language + ".between")));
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
		Set<String> found = ending(endings, vocabulary, word);
		found.removeAll(chosen(vocabulary, word));
		return found;
	}

	/** Those that differ by an ending only who writes can choose. */
	Set<String> chosen(Vocabulary vocabulary, String word) {
		return ending(chosen, vocabulary, word);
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
		boolean isParted = small.contains(context.second);
		String binder = isParted ? context.first : context.second;
		String older = isParted ? context.third : context.first;
		if (isArticle(vocabulary, context)) {
			binder = context.second;
			older = "";
		}
		if (subjects.get(vocabulary.language).contains(context.second) && binds(context.first, vocabulary)) {
			if (group.equals(AGREED)) return found;
			binder = context.first;
		}
		String named = "languages." + vocabulary.language + "." + group;
		// « elle est parti » tells more than « est » alone, gender too.
		String pair = older + PAIR + binder;
		boolean isPair = isNamed(binding.get(named), pair);
		if (group.equals(AGREED) && isNamed(binding.get("languages." + vocabulary.language + "." + BOUND), pair)) return found;
		Set<String> alike = endings(vocabulary, word);
		if (isPair) alike.addAll(chosen(vocabulary, word));
		for (int i = 0; i < binding.get(named).size(); i++) {
			List<String> endings = allowed.get(named).get(i);
			if (!binding.get(named).get(i).contains(isPair ? pair : binder)) continue;
			if (endings.contains(NONE)) {
				if (!endsWithAny(word, PLURALS)) continue;
				// « un chiens »: the ending is one too many, and nothing takes its place.
				for (String other : alike) if (word.startsWith(other) && !endsWithAny(other, PLURALS)) found.add(other);
			} else if (!endsWithAny(word, endings)) {
				for (String other : alike) if (endsWithAny(other, endings)) found.add(other);
			}
		}
		return found;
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

	private Set<String> ending(Map<String, List<List<String>>> sets, Vocabulary vocabulary, String word) {
		Set<String> found = new LinkedHashSet<String>();
		for (List<String> set : sets.get(vocabulary.language)) {
			for (String ending : set) {
				String end = ending.equals(NONE) ? "" : ending;
				if (!word.endsWith(end) || word.length() - end.length() < stem) continue;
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
