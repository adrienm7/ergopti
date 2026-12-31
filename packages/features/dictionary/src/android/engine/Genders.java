// packages/features/dictionary/src/android/engine/Genders.java
package ergopti.dictionary;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collection;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * The form a noun asks of the word before it, by its gender and number: « die schönen Frau » is « die schöne Frau »,
 * « ein schönes Tag » is « ein schöner Tag », « de huis » is « het huis ». The classes of the nouns are the @nouns section
 * of context.txt (word-nouns.cjs), the rules the noun_endings and noun_articles lines of context.toml; a noun of no
 * class, or of two that ask for different forms, leaves the word as it is.
 */
final class Genders {
	/** The reason of what these rules change, the name of its margin in context.toml. */
	static final String REASON = "gender";

	/** A rule: after « die », before a noun of class f, an adjective ends in « e ». */
	private static final class Rule {
		final String word;
		final String nounClass;
		final String result;

		Rule(String line) {
			String[] parts = line.split(" ");
			if (parts.length != 3) throw new IllegalArgumentException("a noun rule is three words: " + line);
			word = parts[0];
			nounClass = parts[1];
			result = parts[2];
		}
	}

	/** What a language says of its nouns. */
	private static final class Language {
		/** The words before an adjective, the class of the noun after it and the ending it asks for. */
		final List<Rule> endings = new ArrayList<Rule>();
		/** The article typed, the class of the noun after it and the article it asks for. */
		final List<Rule> articles = new ArrayList<Rule>();
		/** The endings an adjective takes: a word whose stem lacks one is no adjective (« die haben »). */
		final List<String> forms;
		/** The words that take their own ending, whatever the noun: « die deine Freunde » is a question. */
		final Set<String> left;

		Language(Rules rules, String prefix) {
			for (String line : rules.texts(prefix + "noun_endings")) endings.add(new Rule(line));
			for (String line : rules.texts(prefix + "noun_articles")) articles.add(new Rule(line));
			forms = Arrays.asList(rules.texts(prefix + "noun_forms"));
			left = new HashSet<String>(Arrays.asList(rules.texts(prefix + "noun_left")));
		}
	}

	private final Map<String, Language> languages = new HashMap<String, Language>();
	private final int stem;

	Genders(Rules rules, Collection<Vocabulary> vocabularies) {
		stem = rules.number("correction.min_stem");
		for (Vocabulary vocabulary : vocabularies) {
			Language language = new Language(rules, "languages." + vocabulary.language + ".");
			List<Rule> all = new ArrayList<Rule>(language.endings);
			all.addAll(language.articles);
			// A rule of a class its nouns lack would never apply: the data and the rules are of two versions.
			for (Rule rule : all) {
				if (!vocabulary.hasNounClass(rule.nounClass)) {
					throw new IllegalArgumentException(vocabulary.language + ": no noun of class « " + rule.nounClass + " »");
				}
			}
			if (!all.isEmpty()) languages.put(vocabulary.language, language);
		}
	}

	/**
	 * The form the next word asks of the typed one, or null when it agrees, nothing is known or two forms could be meant.
	 *
	 * @param typed The word, in lower case.
	 * @param next The word after it, in lower case.
	 */
	Conjugations.Agreement agreeing(Vocabulary vocabulary, Context context, String typed, String next) {
		Language language = languages.get(vocabulary.language);
		int noun = vocabulary.placeOf(next);
		if (language == null || noun < 0 || !vocabulary.isNoun(noun)) return null;
		for (Rule rule : language.articles) {
			if (rule.word.equals(typed) && vocabulary.isNoun(noun, rule.nounClass)) return agreement(vocabulary, rule.result);
		}
		return adjective(language, vocabulary, context, typed, noun);
	}

	/** The ending the noun asks of an adjective between it and its article. */
	private Conjugations.Agreement adjective(Language language, Vocabulary vocabulary, Context context, String typed, int noun) {
		// « Studenten, die schriftliche Aufgaben mögen »: after a comma or a noun, « die » starts what tells of it.
		if (context.first.equals(Context.BREAK) || isNoun(vocabulary, context.first)) return null;
		if (language.left.contains(typed) || isNoun(vocabulary, typed)) return null;
		String ending = null;
		for (Rule rule : language.endings) {
			boolean isLonger = ending == null || rule.result.length() > ending.length();
			if (rule.word.equals(context.second) && typed.endsWith(rule.result) && isLonger) ending = rule.result;
		}
		if (ending == null || typed.length() - ending.length() < stem) return null;
		String start = typed.substring(0, typed.length() - ending.length());
		for (String form : language.forms) if (vocabulary.placeOf(start + form) < 0) return null;
		String asked = null;
		for (Rule rule : language.endings) {
			if (!rule.word.equals(context.second) || !vocabulary.isNoun(noun, rule.nounClass)) continue;
			if (asked != null && !asked.equals(rule.result)) return null;
			asked = rule.result;
		}
		return asked == null || asked.equals(ending) ? null : agreement(vocabulary, start + asked);
	}

	private static boolean isNoun(Vocabulary vocabulary, String word) {
		int place = vocabulary.placeOf(word);
		return place >= 0 && vocabulary.isNoun(place);
	}

	private static Conjugations.Agreement agreement(Vocabulary vocabulary, String form) {
		return vocabulary.placeOf(form) < 0 ? null : new Conjugations.Agreement(form, REASON, false, false);
	}
}
